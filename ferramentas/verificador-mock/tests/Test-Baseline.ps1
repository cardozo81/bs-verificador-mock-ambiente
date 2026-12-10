$ErrorActionPreference='Stop'
$repo=Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$expected=@{
    'ferramentas/verificador-mock/runtime/motores/utilizacao/motor.ps1'='afdcf3863eeb5295d8e57e574dcecd331e36990b'
    'ferramentas/verificador-mock/runtime/motores/utilizacao/auditoria.ps1'='c8597ece94f4dcfd3213cafc88c5bcd11404286f'
}
$phase3=$env:GITHUB_REF_NAME -eq 'estudo/interpretacao-estrutural-definitions'
if($phase3){
    git -C $repo merge-base --is-ancestor 6d850bf62cc5be8bd16f10f4525c587791f70674 HEAD
    if($LASTEXITCODE -ne 0){throw 'Phase 2 baseline is not an ancestor.'}
}
foreach($path in $expected.Keys){
    $reference=if($phase3){'6d850bf62cc5be8bd16f10f4525c587791f70674'}else{'HEAD'}
    $actual=git -C $repo rev-parse "${reference}:$path"
    if($LASTEXITCODE -ne 0 -or $actual -cne $expected[$path]){throw "Protected Git blob mismatch: $path"}
    Write-Host "PASS protected blob: $path $actual"
}
git -C $repo merge-base --is-ancestor 72fd9690e0bebbcea3b51d11ba613c0b9d732ca8 HEAD
if($LASTEXITCODE -ne 0){throw 'Authorized base is not an ancestor.'}
Write-Host 'PASS authorized ancestry.'

# Phase 3 allows named structural integration and explicitly authorized endpoint-purpose changes.
# Usage exceptions remain unchanged; endpoint parsing and body validation remain protected.
if($phase3){
    $allowed=@{
        'ferramentas/verificador-mock/runtime/motores/utilizacao/motor.ps1'=@('Read-ZipXmlEntry','Get-HistoryAudit','New-ZipResult','Get-ZipAnalysis')
        'ferramentas/verificador-mock/runtime/motores/utilizacao/auditoria.ps1'=@('New-MockUsagePayload')
        'ferramentas/verificador-mock/runtime/motores/endpoints/motor.ps1'=@('Read-EndpointDefinitionXml','Get-EndpointDefinitionResult','Get-EndpointSeverity')
        'ferramentas/verificador-mock/runtime/motores/endpoints/auditoria.ps1'=@('Invoke-MockEndpointAudit')
    }
    function Get-FunctionMap([string]$Source){
        $Source=$Source.TrimStart([char]0xFEFF)
        $tokens=$null;$errors=$null
        $ast=[System.Management.Automation.Language.Parser]::ParseInput($Source,[ref]$tokens,[ref]$errors)
        if($errors.Count){throw 'Invalid PowerShell source in baseline comparison.'}
        $map=@{}
        foreach($fn in $ast.EndBlock.Statements){
            if($fn -is [System.Management.Automation.Language.FunctionDefinitionAst]){
                $map[$fn.Name]=$fn.Extent.Text.Replace([string][char]13,'')
            }
        }
        return $map
    }
    foreach($path in $allowed.Keys){
        $previousEncoding=[Console]::OutputEncoding
        try {
            [Console]::OutputEncoding=New-Object System.Text.UTF8Encoding($false)
            $oldText=(& git -C $repo show "6d850bf62cc5be8bd16f10f4525c587791f70674:$path") -join [string][char]10
        } finally { [Console]::OutputEncoding=$previousEncoding }
        if($LASTEXITCODE -ne 0){throw "Missing phase 2 baseline: $path"}
        $newText=[IO.File]::ReadAllText((Join-Path $repo $path))
        $old=Get-FunctionMap $oldText
        $new=Get-FunctionMap $newText
        foreach($name in @($old.Keys)+@($new.Keys)){
            if($name -in $allowed[$path]){continue}
            if(-not $old.ContainsKey($name) -or -not $new.ContainsKey($name) -or $old[$name] -cne $new[$name]){
                throw "Unauthorized business function difference: $path :: $name"
            }
        }
        Write-Host "PASS phase 2 business function protection: $path"
    }
}
