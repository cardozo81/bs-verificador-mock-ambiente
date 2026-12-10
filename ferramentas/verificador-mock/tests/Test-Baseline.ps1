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
