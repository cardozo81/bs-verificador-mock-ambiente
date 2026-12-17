# Focused production-path regression: no original repository data or heavy benchmark.
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'comparison-session.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-capacity-admission-'+[guid]::NewGuid().ToString('N'))
$session=$null
try{
    [void][IO.Directory]::CreateDirectory($root)
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$workspace=Join-Path $root 'Output'
    foreach($dir in @($a,$b,$workspace)){[void][IO.Directory]::CreateDirectory($dir)}
    $fileA=Join-Path $a 'sample.txt';$fileB=Join-Path $b 'sample.txt'
    [IO.File]::WriteAllText($fileA,'original',[Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText($fileB,'changed',[Text.UTF8Encoding]::new($false))
    $shaA=(Get-FileHash -LiteralPath $fileA).Hash;$shaB=(Get-FileHash -LiteralPath $fileB).Hash
    $candidate=Get-BcComparatorLimits -Path (Join-Path $runtime 'config.homologacao.example.psd1')
    $candidate.Remove('ExportLimits')
    # Check the exact failing boundary independently of the production cap.
    $oldRaw=[long]268435456+1073741824L+900000L*256+80000L*512+134217728L*2+800000L*128+28000000L*4+900000L*64
    Assert-True ($oldRaw -eq 2153972736L -and $oldRaw -gt [int]::MaxValue) 'Fixture reproduces reported Int32 overflow'
    foreach($mode in @('Coordinator','Workers')){
        $candidate.SerializationMode=$mode
        $session=New-BcComparisonSession -A $a -B $b -WorkspaceDirectory $workspace @candidate
        Assert-True ($session.status -ceq 'ObservedStable') ('Capacity profile failed: '+$session.diagnostic)
        Assert-True ($session.initial.parameters.workerMemoryBasisBytes -eq 1GB -and $session.initial.parameters.maxCaptureBytes -eq 128MB -and $session.initial.parameters.maxLines -eq 1000000 -and $session.initial.parameters.packageLimits.MaxHistoryXmlCharacters -eq 268435456) 'Full profile reached production scheduler and bounded estimate'
        Assert-True ($session.counts.Different -eq 1 -and $session.final.revalidatedFiles -eq 2 -and $session.incompleteCount -in @($null,0)) 'Stable complete comparison after admission'
        $wire=ConvertFrom-Json -InputObject ($session.store.Read(1))
        Assert-True ($wire.file.BinaryStatus -ceq 'Different' -and $wire.file.Diff.Status -ceq 'Complete') 'Exact text evidence retained'
        $session.store.Dispose();$session=$null
        Assert-True (@(Get-ChildItem -LiteralPath $workspace -Force).Count -eq 0) 'Workspace disposed'
        Write-Host ('PASS capacity admission '+$mode+' raw='+$oldRaw+' bounded=1073741824')
    }
    Assert-True ((Get-FileHash -LiteralPath $fileA).Hash -ceq $shaA -and (Get-FileHash -LiteralPath $fileB).Hash -ceq $shaB) 'Sources unchanged'
    # Low budgets must not be silently raised to the cap.
    $session=New-BcComparisonSession -A $a -B $b -MaxWorkers 1 -MaxCaptureBytes 1MB -MaxLines 100 -MaxCells 1000 -PackageLimits @{MaxZipEntryBytes=1MB;MaxZipTotalBytes=1MB;MaxXmlBytes=1MB;MaxXmlNodes=1000;MaxHistoryRecords=100;MaxPackageRows=100}
    Assert-True ($session.status -ceq 'ObservedStable' -and $session.initial.parameters.workerMemoryBasisBytes -eq 2MB) ('Small estimate unchanged: '+$session.diagnostic)
    $session.store.Dispose();$session=$null
    Write-Host 'PASS low admission budget remains unchanged'
}finally{
    if($session.store){$session.store.Dispose()}
    if([IO.Directory]::Exists($root)){Remove-Item -LiteralPath $root -Recurse -Force}
}
