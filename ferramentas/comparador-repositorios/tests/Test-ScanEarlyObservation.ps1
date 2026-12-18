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
    $events=@(Invoke-BcRepositoryObservation $a $b -ScanScope @{FormatOperator='Only';FormatKeys=@('zip-definition')})
    Assert-BcEarly ($events[-1].status -eq 'Partial' -and $events[-1].scanScope.indeterminateZipPairs -eq 1) 'Corrupt ZIP classification is indeterminate, not excluded.'
    foreach($dir in @($a,$b)){[IO.File]::Delete((Join-Path $dir 'not-a-valid.zip'))}
    function New-BcScopeZip([string]$Path,[Collections.IDictionary]$Entries){
        $stream=[IO.File]::Create($Path)
        try{
            $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$true)
            try{
                foreach($name in $Entries.Keys){
                    $entry=$archive.CreateEntry($name)
                    $entry.LastWriteTime=[DateTimeOffset]::new(2020,1,1,0,0,0,[TimeSpan]::Zero)
                    $writer=[IO.StreamWriter]::new($entry.Open(),[Text.UTF8Encoding]::new($false))
                    try{$writer.Write([string]$Entries[$name])}finally{$writer.Dispose()}
                }
            }finally{$archive.Dispose()}
        }finally{$stream.Dispose()}
    }
    $definition=[ordered]@{'Definition_Synthetic.xml'='<Product name="Synthetic" modelType="api" skyeEditorVersion="1"><Item>same</Item></Product>'; 'Editor/Comment.txt'='comment'; 'data.txt'='same'}
    $generic=[ordered]@{'data.txt'='generic'}
    New-BcScopeZip (Join-Path $a 'definition.zip') $definition
    [IO.File]::Copy((Join-Path $a 'definition.zip'),(Join-Path $b 'definition.zip'))
    New-BcScopeZip (Join-Path $a 'mixed.zip') $definition
    New-BcScopeZip (Join-Path $b 'mixed.zip') $generic
    New-BcScopeZip (Join-Path $a 'generic.zip') $generic
    [IO.File]::Copy((Join-Path $a 'generic.zip'),(Join-Path $b 'generic.zip'))
    New-BcScopeZip (Join-Path $a 'only-generic.zip') $generic
    New-BcScopeZip (Join-Path $b 'only-definition.zip') $definition
    $events=@(Invoke-BcRepositoryObservation $a $b -ScanScope @{FormatOperator='Only';FormatKeys=@('zip-definition')})
    Assert-BcEarly ($events[-1].scanScope.structurallyExcludedPairs -eq 2) 'Generic equal pair and exclusive generic excluded.'
    Assert-BcEarly ($events[-1].scanScope.selectedPairCount -eq 3 -and $events[-1].scanScope.indeterminateZipPairs -eq 0) 'Equal, mixed and exclusive Definition retained.'
    $definition['Editor/History.log']='not valid history'
    New-BcScopeZip (Join-Path $a 'components.zip') $definition
    $definition['data.txt']='changed outside detailed scope'
    New-BcScopeZip (Join-Path $b 'components.zip') $definition
    $events=@(Invoke-BcRepositoryObservation $a $b -ScanScope @{FormatOperator='Only';FormatKeys=@('zip-definition');ComponentOperator='Only';ComponentKeys=@('Main')})
    Assert-BcEarly ($events[-1].scanScope.selectedPairCount -eq 4 -and $events[-1].scanScope.indeterminateZipPairs -eq 0) 'Component selection preserves classified pairs.'

}finally{
    if([IO.Directory]::Exists($root)){[IO.Directory]::Delete($root,$true)}
}
'Scan early observation fixtures passed.'
