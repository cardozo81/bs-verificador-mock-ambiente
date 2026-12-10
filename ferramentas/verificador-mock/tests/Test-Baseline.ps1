$ErrorActionPreference='Stop'
$repo=Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$expected=@{
    'ferramentas/verificador-mock/runtime/motores/utilizacao/motor.ps1'='afdcf3863eeb5295d8e57e574dcecd331e36990b'
    'ferramentas/verificador-mock/runtime/motores/utilizacao/auditoria.ps1'='c8597ece94f4dcfd3213cafc88c5bcd11404286f'
}
foreach($path in $expected.Keys){
    $actual=git -C $repo rev-parse "HEAD:$path"
    if($LASTEXITCODE -ne 0 -or $actual -cne $expected[$path]){throw "Protected Git blob mismatch: $path"}
    Write-Host "PASS protected blob: $path $actual"
}
git -C $repo merge-base --is-ancestor 72fd9690e0bebbcea3b51d11ba613c0b9d732ca8 HEAD
if($LASTEXITCODE -ne 0){throw 'Authorized base is not an ancestor.'}
Write-Host 'PASS authorized ancestry.'
