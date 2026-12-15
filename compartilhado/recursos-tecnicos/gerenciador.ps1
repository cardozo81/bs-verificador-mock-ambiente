# Gerenciador de Recursos Tecnicos (GRT) -- contrato experimental v1.
# Read-only planning; no network, extraction, loading or activation in this stage.
# Reuse the existing literal Windows path policy and native Get-FileHash.
. (Join-Path $PSScriptRoot '../configuracao/caminhos.ps1')

function Assert-BcResourceSegment([string]$Value) {
    if ($Value -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,95}$' -or
        $Value.EndsWith('.') -or $Value -match '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(?:\.|$)') {
        throw "Invalid resource path segment: $Value"
    }
}
function Assert-BcResourceRelativePath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path) -or $Path.Contains('\')) {
        throw 'Resource manifest requires slash-separated relative paths.'
    }
    foreach ($part in $Path.Split('/')) { Assert-BcResourceSegment $part }
}
function Get-BcResourcePathObservation {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-AbsoluteWindowsPath $Path) -or $Path -notmatch '^[A-Za-z]:[\\/]') {
        throw 'Resource location must be an absolute local drive path.'
    }
    $full=[IO.Path]::GetFullPath($Path)
    $root=[IO.Path]::GetPathRoot($full)
    $current=$root
    $parts=@($full.Substring($root.Length).Split([char[]]@('\','/'),[StringSplitOptions]::RemoveEmptyEntries))
    try {
        $item=Get-Item -LiteralPath $root -Force -ErrorAction Stop
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Unsafe resource drive root.'
        }
        for ($i=0;$i -lt $parts.Count;$i++) {
            $current=Join-Path $current $parts[$i]
            $item=Get-Item -LiteralPath $current -Force -ErrorAction Stop
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Resource reparse point rejected.' }
            if ($i -lt $parts.Count-1 -and -not $item.PSIsContainer) { throw 'Resource ancestor is not a directory.' }
        }
        [pscustomobject]@{status='Observed';item=$item;detail=$null}
    } catch {
        $status=if ($_.CategoryInfo.Category -eq 'ObjectNotFound' -and $_.Exception -is [System.Management.Automation.ItemNotFoundException]) {'Missing'}else{'Blocked'}
        [pscustomobject]@{status=$status;item=$null;detail=$_.Exception.Message}
    }
}
function Get-BcResourceFileObservation {
    param([string]$Path,[string]$ExpectedSha256)
    if ($ExpectedSha256 -notmatch '^[0-9a-fA-F]{64}$') { throw 'Expected SHA-256 must be pinned in manifest.' }
    $observation=Get-BcResourcePathObservation $Path
    if ($observation.status -ne 'Observed') { return $observation }
    if ($observation.item.PSIsContainer) {
        return [pscustomobject]@{status='Blocked';detail='Expected a regular file.'}
    }
    try {
        $before=$observation.item
        $actual=(Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
        $after=Get-BcResourcePathObservation $Path
        if ($after.status -ne 'Observed' -or $after.item.PSIsContainer -or
            $before.Length -ne $after.item.Length -or $before.LastWriteTimeUtc -ne $after.item.LastWriteTimeUtc -or
            $before.CreationTimeUtc -ne $after.item.CreationTimeUtc) {
            throw 'Resource changed during integrity verification.'
        }
        $status=if ([string]::Equals($actual,$ExpectedSha256,[StringComparison]::OrdinalIgnoreCase)) {'HashVerified'}else{'HashMismatch'}
        [pscustomobject]@{status=$status;detail=$null;sha256=$actual}
    } catch {
        [pscustomobject]@{status='Blocked';detail=$_.Exception.Message}
    }
}
function Get-BcResourcePlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectDirectory,
        [Parameter(Mandatory)][string]$ToolId,
        [Parameter(Mandatory)][ValidateSet('x86','x64','arm64')][string]$Architecture
    )
    Assert-BcResourceSegment $ToolId
    $root=Get-BcResourcePathObservation $ProjectDirectory
    if ($root.status -ne 'Observed' -or -not $root.item.PSIsContainer) { throw 'Invalid project directory.' }
    $manifestPath=Join-Path $root.item.FullName ('dependencias/manifestos/'+$ToolId+'.psd1')
    $manifestState=Get-BcResourcePathObservation $manifestPath
    if ($manifestState.status -ne 'Observed' -or $manifestState.item.PSIsContainer) { throw 'Resource manifest unavailable or unsafe.' }
    $manifest=Import-PowerShellDataFile -LiteralPath $manifestPath -ErrorAction Stop
    if ($manifest.schemaVersion -ne 1 -or $manifest.toolId -cne $ToolId -or $manifest.resources -isnot [array]) {
        throw 'Invalid resource manifest contract.'
    }
    # Validate all declarations before inspecting any dependency files.
    $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($resource in $manifest.resources) {
        if ($resource -isnot [hashtable]) { throw 'Invalid resource record.' }
        foreach ($key in @('id','version','architecture','packageSha256')) {
            if ($resource[$key] -isnot [string]) { throw "Missing resource field: $key" }
        }
        Assert-BcResourceSegment $resource.id
        Assert-BcResourceSegment $resource.version
        if ($resource.architecture -cnotin @('x86','x64','arm64','any') -or $resource.packageSha256 -notmatch '^[0-9a-fA-F]{64}$') {
            throw 'Invalid pinned architecture or package hash.'
        }
        if (-not $seen.Add(($resource.id+'/'+$resource.architecture))) { throw 'Duplicate resource declaration.' }
        if ($resource.files -isnot [hashtable] -or $resource.files.Count -eq 0) { throw 'Pinned installed file manifest required.' }
        foreach ($file in $resource.files.Keys) {
            if ($file -isnot [string]) { throw 'Invalid file key.' }
            Assert-BcResourceRelativePath $file
            if ($resource.files[$file] -isnot [string] -or $resource.files[$file] -notmatch '^[0-9a-fA-F]{64}$') {
                throw 'Invalid pinned installed file hash.'
            }
        }
    }
    $results=@(foreach ($group in @($manifest.resources | Group-Object -Property { $_.id })) {
        $candidates=@($group.Group | Where-Object { $_.architecture -ceq $Architecture -or $_.architecture -ceq 'any' })
        if ($candidates.Count -ne 1) {
            [pscustomobject]@{id=$group.Name;action='Blocked';detail='No unique architecture-compatible declaration.'}
            continue
        }
        $resource=$candidates[0]
        $suffix=$resource.id+'/'+$resource.version+'/'+$resource.architecture
        $local=Join-Path $root.item.FullName ('dependencias/locais/'+$suffix)
        $package=Join-Path $root.item.FullName ('dependencias/pacotes/'+$suffix+'/package.zip')
        $files=@(foreach ($file in @($resource.files.Keys | Sort-Object)) {
            $observation=Get-BcResourceFileObservation (Join-Path $local $file) $resource.files[$file]
            [pscustomobject]@{path=$file;status=$observation.status;detail=$observation.detail}
        })
        $action='Blocked'; $detail=$null; $packageStatus='NotInspected'
        if (@($files | Where-Object { $_.status -eq 'Blocked' }).Count -gt 0) {
            $detail='Installed resource location or reading is unsafe.'
        } elseif (@($files | Where-Object { $_.status -ne 'HashVerified' }).Count -eq 0) {
            $action='ValidateLocal'; $detail='Declared file hashes verified; compatibility and functional probe still required.'
        } else {
            $observation=Get-BcResourceFileObservation $package $resource.packageSha256
            $packageStatus=$observation.status
            switch ($packageStatus) {
                'HashVerified' { $action='RecoverFromLocalPackage'; $detail='Pinned package verified; safe extraction and probe still required.' }
                'Missing' { $action='ProvisionRequired'; $detail='Pinned portable package is absent.' }
                'HashMismatch' { $action='ProvisionRequired'; $detail='Corrupt cached package must not be used.' }
                default { $detail='Package location or reading is unsafe.' }
            }
        }
        [pscustomobject]@{
            id=$resource.id;version=$resource.version;architecture=$resource.architecture
            action=$action;detail=$detail;localPath=$local;packagePath=$package;packageStatus=$packageStatus;files=$files
        }
    })
    [pscustomobject]@{
        contractVersion=1;toolId=$ToolId;architecture=$Architecture
        status=$(if ($results.Count -eq 0) {'NoDependencies'}elseif (@($results | Where-Object {$_.action -eq 'Blocked'}).Count -gt 0) {'Blocked'}else{'PlanOnly'})
        resources=$results
    }
}
