$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-stability-'+[guid]::NewGuid().ToString('N'))
try{
    [void][IO.Directory]::CreateDirectory($root)
    [IO.File]::WriteAllText((Join-Path $root 'a.skye'),'a')
    $a=[CentralBC.Comparator.Discovery]::Inventory($root,100)
    $b=[CentralBC.Comparator.Discovery]::Inventory($root,100)
    $result=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($a,$b)
    Assert-True ($result.Status -ceq 'ObservedStable') 'Stable observation'
    [IO.File]::WriteAllText((Join-Path $root 'b.skye'),'b')
    $b=[CentralBC.Comparator.Discovery]::Inventory($root,100)
    $result=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($a,$b)
    Assert-True ($result.Status -ceq 'Changed' -and $result.ChangedPaths -ccontains 'b.skye') 'New entry'
    $b=[CentralBC.Comparator.Discovery]::Inventory($root,1)
    $result=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($a,$b)
    Assert-True ($result.Status -ceq 'Inconclusive') 'Incomplete final coverage'
    Remove-Item -LiteralPath (Join-Path $root 'b.skye')
    [IO.File]::SetLastWriteTimeUtc((Join-Path $root 'a.skye'),[DateTime]::UtcNow.AddHours(-1))
    $b=[CentralBC.Comparator.Discovery]::Inventory($root,100)
    $result=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($a,$b)
    Assert-True ($result.Status -ceq 'Changed' -and $result.ChangedPaths -ccontains 'a.skye') 'Same size metadata drift'
    Write-Host 'PASS final inventory consistency primitive'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
