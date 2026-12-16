$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
# No filesystem, pairing or UI is needed to certify text comparison.
$a=[byte[]]@(97,10)
$b=[byte[]]@(98,10)
$result=[CentralBC.Comparator.TextComparison]::Compare($a,$b,100,100,100)
Assert-True ($result.Status -ceq 'Different' -and $result.Diff.Rows.Count -eq 2) 'Independent text engine'
$result=[CentralBC.Comparator.TextComparison]::Compare($a,$a,100,100,100)
Assert-True ($result.Status -ceq 'Equal') 'Independent exact equality'
$result=[CentralBC.Comparator.TextComparison]::Compare($a,[byte[]]@(239,187,191,97,10),100,100,100)
Assert-True ($result.Status -ceq 'Equal' -and $result.A.HasBom -eq $false -and $result.B.HasBom -eq $true) 'Encoding representation independent'
$result=[CentralBC.Comparator.TextComparison]::Compare($null,$b,100,100,100)
Assert-True ($result.Status -ceq 'Inconclusive') 'Unavailable capture'
Assert-True ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate('Editor/asset.SKYE')) 'Internal skye policy reused'
Assert-True ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate('root.skye')) 'Root skye policy reused'
Assert-True ([CentralBC.Comparator.ContentPolicy]::IsZipCandidate('package.ZIP')) 'ZIP dispatch'
Assert-True (-not [CentralBC.Comparator.ContentPolicy]::IsTextCandidate('file.xlsx')) 'No fake Excel text'
Assert-True ([CentralBC.Comparator.IntegrityComparison]::Compare($null,$null) -ceq 'Inconclusive') 'Missing evidence cannot compare equal'
# Architecture gate: nominal pairing does not read or interpret files.
$nominal=Get-Content -LiteralPath (Join-Path $runtime 'Pairing.cs') -Raw
Assert-True ($nominal -notmatch 'ReadOnlyFiles|FileStream|ExactText|TextComparison|IntegrityComparison|CompareFile') 'Nominal engine must be pure'
Write-Host 'PASS independent module contracts'

# Central launcher discovery is independent of the working directory.
$repoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
Push-Location -LiteralPath ([IO.Path]::GetTempPath())
try{
    $catalog=@(& (Join-Path $repoRoot 'menu-ferramentas.ps1') -ListOnly)
    Assert-True ($catalog.Count -ge 3 -and @($catalog|Where-Object {$_.Id -ceq 'portal'}).Count -eq 1 -and @($catalog|Where-Object {$_.Id -ceq 'comparador-repositorios'}).Count -eq 1 -and @($catalog|Where-Object {$_.Id -ceq 'verificador-mock'}).Count -eq 1) 'Central launcher discovers all current tools'
    foreach($item in $catalog){Assert-True ([IO.File]::Exists($item.Path) -and [IO.Path]::IsPathRooted($item.Path)) 'Launcher path is absolute and exists'}
}finally{Pop-Location}
Write-Host 'PASS launcher descriptor discovery from external directory'
