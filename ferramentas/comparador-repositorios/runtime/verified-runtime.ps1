# Optional pre-built runtime loader. The expected manifest hash must be
# acquired from an independently trusted release record, not from the package.
# Runs before A/B selection. No compilation, network, extraction or file writes.
. (Join-Path $PSScriptRoot '../../../compartilhado/recursos-tecnicos/gerenciador.ps1')
function Read-BcPinnedRuntimeBytes {
    param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][string]$ExpectedSha256,
          [Parameter(Mandatory)][ValidateRange(1,67108864)][int]$MaxBytes)
    if($ExpectedSha256 -cnotmatch '^[0-9a-fA-F]{64}$'){throw 'An independently trusted SHA-256 is required.'}
    $before=Get-BcResourcePathObservation $Path
    if($before.status -cne 'Observed' -or $before.item.PSIsContainer){throw 'Runtime resource unavailable or unsafe.'}
    $file=$null;$memory=$null;$sha=$null
    try{
        $file=[IO.File]::Open($before.item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        if($file.Length -lt 1 -or $file.Length -gt $MaxBytes){throw 'Runtime resource size exceeds policy.'}
        $size=$file.Length;$memory=[IO.MemoryStream]::new()
        $buffer=New-Object byte[] 65536
        while(($n=$file.Read($buffer,0,$buffer.Length)) -gt 0){
            if($memory.Length+$n -gt $size){throw 'Runtime resource grew.'}
            $memory.Write($buffer,0,$n)
        }
        if($memory.Length -ne $size -or $file.Length -ne $size){throw 'Runtime resource changed during capture.'}
        $after=Get-BcResourcePathObservation $Path
        if($after.status -cne 'Observed' -or $after.item.PSIsContainer -or $after.item.Length -ne $size -or
           $before.item.CreationTimeUtc -ne $after.item.CreationTimeUtc -or
           $before.item.LastWriteTimeUtc -ne $after.item.LastWriteTimeUtc){throw 'Runtime resource metadata changed.'}
        $bytes=$memory.ToArray()
        $sha=[Security.Cryptography.SHA256]::Create()
        $actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
        if(-not [string]::Equals($actual,$ExpectedSha256,[StringComparison]::OrdinalIgnoreCase)){throw 'Pinned runtime SHA-256 mismatch.'}
        return ,$bytes
    }finally{
        if($sha){$sha.Dispose()};if($memory){$memory.Dispose()};if($file){$file.Dispose()}
    }
}
function Get-BcRuntimeScriptInventory {
    $project=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
    $prefix=$project.TrimEnd([char[]]@([char]92,[char]47))+[IO.Path]::DirectorySeparatorChar
    foreach($file in @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' -File|Sort-Object Name)){
        [pscustomobject]@{path=$file.FullName.Substring($prefix.Length).Replace([char]92,[char]47);fullName=$file.FullName}
    }
    foreach($path in @('compartilhado/definitions/leitor-definition.ps1','compartilhado/configuracao/caminhos.ps1','compartilhado/recursos-tecnicos/gerenciador.ps1','dependencias/manifestos/comparador-repositorios.psd1')){
        [pscustomobject]@{path=$path;fullName=(Join-Path $project $path)}
    }
}
function Import-BcVerifiedComparatorRuntime {
    param([Parameter(Mandatory)][string]$ManifestPath,[Parameter(Mandatory)][string]$ExpectedManifestSha256)
    if('CentralBC.Comparator.IndexedEvidenceStore' -as [type]){throw 'Use a fresh host for verified runtime loading.'}
    $manifestBytes=Read-BcPinnedRuntimeBytes $ManifestPath $ExpectedManifestSha256 1048576
    $encoding=[Text.UTF8Encoding]::new($false,$true)
    $manifest=ConvertFrom-Json -InputObject ($encoding.GetString($manifestBytes)) -ErrorAction Stop
    if($manifest.schemaVersion -ne 2 -or $manifest.toolId -cne 'comparador-repositorios' -or
       $manifest.assembly -cne 'comparator.dll' -or $manifest.hostVersion -cne $PSVersionTable.PSVersion.ToString() -or
       $manifest.edition -cne $PSVersionTable.PSEdition -or $manifest.architecture -cne $env:PROCESSOR_ARCHITECTURE -or
       $manifest.size -lt 1 -or $manifest.size -gt 67108864 -or $manifest.sha256 -cnotmatch '^[0-9a-f]{64}$'){
        throw 'Pinned runtime is incompatible with this host or manifest contract.'
    }
    # Reject a pinned DLL built for a different checked-out C# source set.
    # This is compatibility, not authentication of the executing PowerShell scripts.
    $local=@(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cs' -File)
    $declared=@($manifest.sources)
    if($local.Count -eq 0 -or $local.Count -ne $declared.Count){throw 'Pinned runtime source set mismatch.'}
    foreach($source in $local){
        $match=@($declared|Where-Object {$_.name -ceq $source.Name})
        if($match.Count -ne 1 -or $match[0].sha256 -cnotmatch '^[0-9a-f]{64}$'){throw 'Pinned runtime source entry mismatch.'}
        [void](Read-BcPinnedRuntimeBytes $source.FullName $match[0].sha256 67108864)
    }
    $scripts=@(Get-BcRuntimeScriptInventory)
    if($scripts.Count -ne @($manifest.scripts).Count){throw 'Pinned runtime script set mismatch.'}
    foreach($script in $scripts){
        $match=@($manifest.scripts|Where-Object {$_.path -ceq $script.path})
        if($match.Count -ne 1 -or $match[0].sha256 -cnotmatch '^[0-9a-f]{64}$'){throw 'Pinned runtime script entry mismatch.'}
        [void](Read-BcPinnedRuntimeBytes $script.fullName $match[0].sha256 67108864)
    }
    $directory=[IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($ManifestPath))
    $bytes=Read-BcPinnedRuntimeBytes (Join-Path $directory 'comparator.dll') $manifest.sha256 67108864
    if($bytes.LongLength -ne $manifest.size){throw 'Pinned runtime assembly length mismatch.'}
    # Load exactly the verified bytes, not a subsequently reopened path.
    $assembly=[Reflection.Assembly]::Load($bytes)
    foreach($typeName in @('ExactText','IndexedEvidenceStore','TemporaryWorkspace','Discovery','PairCoordinator','ZipIntegrity','XmlStructuralObservation','HistoryObservation','WorkerCapacity','WorkerActivity','RehashBatch')){
        if($null -eq $assembly.GetType('CentralBC.Comparator.'+$typeName,$false,$false)){throw 'Required runtime type missing.'}
    }
    $probe=[CentralBC.Comparator.ExactText]::Compare('left','right',10,1000)
    if($probe.Status -cne 'Complete' -or $probe.Rows.Length -ne 2 -or $probe.Rows[0].Text -cne 'left' -or $probe.Rows[1].Text -cne 'right' -or
       -not [object]::ReferenceEquals([CentralBC.Comparator.ExactText].Assembly,$assembly)){throw 'Pinned runtime functional probe failed. Close this host.'}
    # In-process provenance only; the observation still identifies the loaded MVID.
    [AppDomain]::CurrentDomain.SetData(('BC.Comparator.PinnedRuntime.'+$assembly.ManifestModule.ModuleVersionId.ToString()),
        [string[]]@($ExpectedManifestSha256.ToLowerInvariant(),$manifest.sha256))
    # Process isolation reuses the exact verified artifact, never compiles
    # after source selection. Keep the manifest path separate from provenance.
    [AppDomain]::CurrentDomain.SetData(('BC.Comparator.PinnedManifestPath.'+$assembly.ManifestModule.ModuleVersionId.ToString()),[IO.Path]::GetFullPath($ManifestPath))
    [pscustomobject]@{status='PreparedVerifiedCandidate';runtimeFiles=@($manifest.sources).Count;
        hostVersion=$PSVersionTable.PSVersion.ToString();publishable=$false;assemblySha256=$manifest.sha256;
        manifestSha256=$ExpectedManifestSha256.ToLowerInvariant();moduleVersionId=$assembly.ManifestModule.ModuleVersionId.ToString()}
}
