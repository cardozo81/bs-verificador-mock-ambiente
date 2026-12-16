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

# Exercise the actual CMD and menu in a synthetic checkout with spaces.
# Child scripts only emit markers; no real portal, repositories or audits are opened.
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('bc launcher '+[guid]::NewGuid().ToString('N'))
$process=$null
try{
    $runtimeDir=Join-Path $fixture 'ferramentas/synthetic/runtime'
    [void][IO.Directory]::CreateDirectory($runtimeDir)
    foreach($name in @('iniciar.cmd','menu-ferramentas.ps1')){Copy-Item -LiteralPath (Join-Path $repoRoot $name) -Destination (Join-Path $fixture $name)}
    [IO.File]::WriteAllText((Join-Path $fixture 'iniciar.ps1'),"Write-Output 'PORTAL_LAUNCH_OK'")
    [IO.File]::WriteAllText((Join-Path $runtimeDir 'launch.ps1'),"Write-Output 'TOOL_LAUNCH_OK'")
    [IO.File]::WriteAllText((Join-Path $fixture 'ferramentas/synthetic/launcher.psd1'),"@{Label='Synthetic tool'; Script='runtime/launch.ps1'}")
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=$env:ComSpec
    $info.Arguments='/d /c ""'+(Join-Path $fixture 'iniciar.cmd')+'""'
    $info.WorkingDirectory=[IO.Path]::GetTempPath()
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardInput=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $process=[Diagnostics.Process]::Start($info)
    $stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
    foreach($choice in @('invalid','2','1','0')){$process.StandardInput.WriteLine($choice)}
    $process.StandardInput.Close()
    if(-not $process.WaitForExit(30000)){$process.Kill();throw 'Central CMD interaction timed out.'}
    $output=$stdout.GetAwaiter().GetResult();$errors=$stderr.GetAwaiter().GetResult()
    Assert-True ($process.ExitCode -eq 0 -and $output.Contains('TOOL_LAUNCH_OK') -and $output.Contains('PORTAL_LAUNCH_OK') -and [regex]::Matches($output,'Central BC - Ferramentas').Count -ge 4) ('CMD interactive launch, invalid selection and return: '+$errors+' '+$output)
}finally{
    if($process){$process.Dispose()}
    if(Test-Path -LiteralPath $fixture){Remove-Item -LiteralPath $fixture -Recurse -Force}
}
Write-Host 'PASS actual CMD and synthetic interactive launcher from external directory'
