# Integration fixtures for the early plan and sealed session.
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
. (Join-Path $runtime 'comparison-session.ps1')
function Assert-BcEarly($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-scope-'+[guid]::NewGuid().ToString('N'))
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B'
    foreach($dir in @($a,$b)){[void][IO.Directory]::CreateDirectory($dir)}
    [IO.File]::WriteAllText((Join-Path $a 'style.css'),'a{}')
    [IO.File]::WriteAllText((Join-Path $b 'style.css'),'b{}')
    [IO.File]::WriteAllText((Join-Path $a 'only-a.css'),'a{}')
    [IO.File]::WriteAllText((Join-Path $b 'only-b.css'),'b{}')
    [IO.File]::WriteAllText((Join-Path $a 'script.js'),'a')
    [IO.File]::WriteAllText((Join-Path $b 'script.js'),'b')
    [IO.File]::WriteAllText((Join-Path $a 'not-a-valid.zip'),'bad')
    [IO.File]::WriteAllText((Join-Path $b 'not-a-valid.zip'),'other bad')
    $events=@(Invoke-BcRepositoryObservation $a $b -ScanScope @{FormatOperator='Only';FormatKeys=@('css')})
    Assert-BcEarly ($events[0].scanScope.coverage -eq 'SelectedFormats') 'Restricted coverage is explicit.'
    Assert-BcEarly ($events[0].scanScope.excludedPairs -eq 2) 'Excluded pairs counted.'
    Assert-BcEarly ($events[0].pairCount -eq 3 -and $events[-1].status -eq 'ObservedStable') 'Only selected pair and exclusives observed.'
    Assert-BcEarly ($events[-1].revalidatedFiles -eq 4) 'Only eligible file contents revalidated.'
    $pairs=@($events|Where-Object {$_.event -eq 'Pair'})
    Assert-BcEarly (@($pairs|Where-Object {$_.identity.Condition -eq 'PairedFile'}).Count -eq 1) 'Original pairing preserved.'
    Assert-BcEarly (@($pairs|Where-Object {$_.identity.Condition -eq 'OnlyA'}).Count -eq 1) 'Only A retained.'
    Assert-BcEarly (@($pairs|Where-Object {$_.identity.Condition -eq 'OnlyB'}).Count -eq 1) 'Only B retained.'
    $events=@(Invoke-BcRepositoryObservation $a $b -ScanScope @{FormatOperator='Except';FormatKeys=@('js');ExtraExtensions=@('zip')})
    Assert-BcEarly ($events[0].scanScope.excludedPairs -eq 2 -and $events[-1].status -eq 'ObservedStable') 'Except formats work.'
    $session=New-BcComparisonSession -A $a -B $b -ScanScope @{FormatOperator='Only';FormatKeys=@('css')}
    try{
        Assert-BcEarly ($session.status -eq 'ObservedStable' -and $session.store.IsSealed) 'Selected scope seals a stable session.'
        Assert-BcEarly ($session.observedCount -eq 3 -and $session.initial.scanScope.selectedCommonPairs -eq 1) 'Selected counts preserved.'
        Assert-BcEarly ($session.initial.scanScope.excludedPairs -eq 2 -and $session.final.revalidatedFiles -eq 4) 'Coverage and revalidation recorded.'
    }finally{if($session.store){$session.store.Dispose()}}
    $ordinary=@(Invoke-BcRepositoryObservation $a $b)
    $explicit=@(Invoke-BcRepositoryObservation $a $b -ScanScope @{FormatOperator='All'})
    Assert-BcEarly ($null -eq $ordinary[0].scanScope -and $null -eq $explicit[0].scanScope) 'Complete contract remains unchanged.'
    Assert-BcEarly ($ordinary[0].pairCount -eq $explicit[0].pairCount -and $ordinary[-1].status -eq $explicit[-1].status) 'Default and explicit All equivalent.'
    $rejected=$false
    try{Invoke-BcRepositoryObservation $a $b -ScanScope @{FormatOperator='Only';FormatKeys=@('zip-definition')}|Out-Null}catch{$rejected=$true}
    Assert-BcEarly $rejected 'Unwired structural gate must fail closed.'
}finally{
    if([IO.Directory]::Exists($root)){[IO.Directory]::Delete($root,$true)}
}
'Scan early observation fixtures passed.'
