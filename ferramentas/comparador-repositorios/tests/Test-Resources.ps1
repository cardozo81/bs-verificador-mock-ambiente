$ErrorActionPreference='Stop'
$repo=Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
. (Join-Path $repo 'compartilhado/recursos-tecnicos/gerenciador.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$production=Get-BcResourcePlan -ProjectDirectory $repo -ToolId 'comparador-repositorios' -Architecture x64
Assert-True ($production.status -ceq 'NoDependencies') 'No fictitious production dependencies'
. (Join-Path $PSScriptRoot '../runtime/resource-preflight.ps1')
$native=Get-BcComparatorResourcePreflight -ProjectDirectory $repo -ProcessArchitecture AMD64
Assert-True ($native.status -ceq 'NoDependencies') 'Shared preflight uses the real GRT manifest'
$blocked=$false;try{Get-BcComparatorResourcePreflight -ProjectDirectory $repo -ProcessArchitecture unsupported|Out-Null}catch{$blocked=$true}
Assert-True $blocked 'Unsupported host architecture rejected'
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-grt-'+[guid]::NewGuid().ToString('N'))
try{
    $manifestDir=Join-Path $root 'dependencias/manifestos'
    $packageDir=Join-Path $root 'dependencias/pacotes/synthetic/1.0/x64'
    $localDir=Join-Path $root 'dependencias/locais/synthetic/1.0/x64'
    foreach($dir in @($manifestDir,$packageDir,$localDir)){[void][IO.Directory]::CreateDirectory($dir)}
    $package=Join-Path $packageDir 'package.zip'
    $file=Join-Path $localDir 'resource.dat'
    # Synthetic bytes, never loaded or extracted; tests verify planning only.
    [IO.File]::WriteAllText($package,'synthetic package')
    [IO.File]::WriteAllText($file,'synthetic resource')
    $packageHash=(Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash
    $fileHash=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
    $manifestPath=Join-Path $manifestDir 'fixture.psd1'
    $manifest=@"
@{
 schemaVersion=1
 toolId='fixture'
 resources=@(
  @{id='synthetic';version='1.0';architecture='x64';packageSha256='$packageHash';files=@{'resource.dat'='$fileHash'}}
 )
}
"@
    [IO.File]::WriteAllText($manifestPath,$manifest)
    $plan=Get-BcResourcePlan $root fixture x64
    Assert-True ($plan.status -ceq 'PlanOnly' -and $plan.resources[0].action -ceq 'ValidateLocal') 'Prefer installed portable resource, no network'
    $plan=Get-BcResourcePlan $root fixture arm64
    Assert-True ($plan.status -ceq 'Blocked') 'Architecture not declared'
    [IO.File]::WriteAllText($file,'corrupt')
    $plan=Get-BcResourcePlan $root fixture x64
    Assert-True ($plan.resources[0].action -ceq 'RecoverFromLocalPackage' -and $plan.resources[0].files[0].status -ceq 'HashMismatch') 'Prefer pinned local package'
    Assert-True ([IO.File]::ReadAllText($file) -ceq 'corrupt') 'Plan must not write or activate'
    [IO.File]::WriteAllText($package,'corrupt')
    $plan=Get-BcResourcePlan $root fixture x64
    Assert-True ($plan.resources[0].action -ceq 'ProvisionRequired' -and $plan.resources[0].packageStatus -ceq 'HashMismatch') 'Do not trust corrupt package'
    Remove-Item -LiteralPath $file,$package -Force
    $plan=Get-BcResourcePlan $root fixture x64
    Assert-True ($plan.resources[0].action -ceq 'ProvisionRequired' -and $plan.resources[0].packageStatus -ceq 'Missing') 'Missing resource and package'
    [IO.File]::WriteAllText($manifestPath,$manifest.Replace('resource.dat','../outside.dat'))
    $blocked=$false
    try{Get-BcResourcePlan $root fixture x64 | Out-Null}catch{$blocked=$true}
    Assert-True $blocked 'Manifest traversal rejected'
    Write-Host 'PASS portable resource planning, local precedence and integrity'
}finally{
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
