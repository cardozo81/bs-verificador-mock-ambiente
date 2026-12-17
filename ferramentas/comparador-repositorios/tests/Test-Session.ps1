$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
. (Join-Path $runtime 'comparison-session.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-session-'+[guid]::NewGuid().ToString('N'))
$session=$null;$next=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$dest=Join-Path $root 'Output'
    foreach($dir in @($a,$b,$dest)){[void][IO.Directory]::CreateDirectory($dir)}
    Assert-True ([CentralBC.Comparator.DestinationPolicy]::Observe($a,$b,$dest).Status -ceq 'ObservedDisjoint') 'Disjoint destination observation'
    foreach($bad in @($a,$b,$root,(Join-Path $a 'missing'))){
        Assert-True ([CentralBC.Comparator.DestinationPolicy]::Observe($a,$b,$bad).Status -ceq 'Blocked') "Reject overlap or unobserved destination: $bad"
    }
    $nested=Join-Path $a 'nested';[void][IO.Directory]::CreateDirectory($nested)
    Assert-True ([CentralBC.Comparator.DestinationPolicy]::Observe($a,$b,$nested).Status -ceq 'Blocked') 'Reject existing descendant'
    $junction=Join-Path $dest 'alias'
    try{
        [void](New-Item -ItemType Junction -Path $junction -Target $a -ErrorAction Stop)
        Assert-True ([CentralBC.Comparator.DestinationPolicy]::Observe($a,$b,$junction).Status -ceq 'Blocked') 'Reject destination alias'
    }finally{if(Test-Path -LiteralPath $junction){[IO.Directory]::Delete($junction)}}
    [IO.File]::WriteAllText((Join-Path $a 'root.skye'),'A')
    [IO.File]::WriteAllText((Join-Path $b 'root.skye'),'B')
    [IO.File]::WriteAllText((Join-Path $a 'only.txt'),'exclusive')
    $session=New-BcComparisonSession -A $a -B $b
    Assert-True ($session.status -ceq 'ObservedStable' -and -not $session.publishable -and $session.store.IsSealed) "Stable session candidate: $($session.diagnostic)"
    Assert-True ($session.initial.event -ceq 'Initial' -and $session.final.event -ceq 'Final' -and $session.initial.pairCount -eq 3) 'Original event objects retained across switch dispatch'
    Assert-True ($session.observedCount -eq 3 -and $session.counts['Different'] -eq 1 -and $session.counts['OnlyA'] -eq 2) 'Counts use pair categories'
    $page=@(Get-BcComparisonSessionPage $session -Category Different -Query ROOT -Limit 1)
    Assert-True ($page.Count -eq 1 -and $page[0].Path -ceq 'root.skye') 'Search and category'
    $detail=Get-BcComparisonSessionDetail $session -Id $page[0].Id | ConvertFrom-Json
    Assert-True ($detail.file.Diff.Rows.Count -eq 2 -and $detail.file.Diff.Rows[0].Text -ceq 'A') 'Original evidence, no recomparison'
    $only=@(Get-BcComparisonSessionPage $session -Query only.txt)[0]
    $detail=Get-BcComparisonSessionDetail $session -Id $only.Id | ConvertFrom-Json
    Assert-True ($detail.exclusiveFile.sha256 -ceq (Get-FileHash (Join-Path $a 'only.txt')).Hash.ToLowerInvariant() -and $session.final.revalidatedExclusiveFiles -eq 1) 'Exclusive evidence and revalidation'
    [IO.File]::WriteAllText((Join-Path $b 'root.skye'),'A')
    $next=New-BcComparisonSession -A $a -B $b
    Assert-True ($next.status -ceq 'ObservedStable' -and $next.id -cne $session.id -and $next.counts['Equal'] -eq 1 -and $session.counts['Different'] -eq 1) 'Fresh comparison, prior evidence not reused'
    $limited=New-BcComparisonSession -A $a -B $b -MaxEvidenceBytes 1
    Assert-True ($limited.status -ceq 'Inconclusive' -and $null -eq $limited.store -and -not $limited.publishable) 'Budget failure never seals'
    Assert-True ($limited.failureKind -ceq 'EvidenceQuotaExceeded' -and $limited.failurePhase -ceq 'StoreAppend' -and $limited.failurePath) 'Quota failure distinguished from memory and associated with record'
    $partial=New-BcComparisonSession -A $a -B $b -MaxEntries 1
    Assert-True ($partial.status -ceq 'Inconclusive' -and $null -eq $partial.store) 'Partial coverage cannot seal'
    # Unaligned multiline edits are exact whole-line changes, not speculative character pairs.
    $multiA=Join-Path $a 'multi.skye';$multiB=Join-Path $b 'multi.skye'
    [IO.File]::WriteAllText($multiA,('a'+[char]10+'b'));[IO.File]::WriteAllText($multiB,('x'+[char]10+'y'))
    $multi=New-BcComparisonSession -A $a -B $b
    try{
        Assert-True ($multi.status -ceq 'ObservedStable' -and $multi.counts['Different'] -eq 1) 'Exact whole-line block remains available'
        $row=@(Get-BcComparisonSessionPage $multi -Query 'multi.skye')[0]
        $detail=Get-BcComparisonSessionDetail $multi -Id $row.Id|ConvertFrom-Json
        Assert-True ($detail.file.Diff.Status -ceq 'Complete' -and $detail.file.Diff.InlineStatus -ceq 'UnalignedBlocks' -and $detail.file.Diff.Rows.Count -eq 4) 'Explicit whole-line evidence, no inferred alignment'
    }finally{if($multi.store){$multi.store.Dispose()};[IO.File]::Delete($multiA);[IO.File]::Delete($multiB)}
    $longA=Join-Path $a 'inline.skye';$longB=Join-Path $b 'inline.skye'
    [IO.File]::WriteAllText($longA,('a'*5000));[IO.File]::WriteAllText($longB,('b'*5000))
    $highlight=New-BcComparisonSession -A $a -B $b -MaxCells 1000
    try{
        Assert-True ($highlight.status -ceq 'ObservedStable' -and $highlight.counts['Different'] -eq 1) 'Intraline limit alone does not invalidate complete line diff'
        $row=@(Get-BcComparisonSessionPage $highlight -Query 'inline.skye')[0]
        $detail=Get-BcComparisonSessionDetail $highlight -Id $row.Id|ConvertFrom-Json
        Assert-True ($detail.file.Diff.Status -ceq 'Complete' -and $detail.file.Diff.InlineStatus -ceq 'Inconclusive' -and $detail.file.Diff.Rows[0].Text -ceq ('a'*5000) -and $detail.file.Diff.Rows[1].Text -ceq ('b'*5000)) 'Complete line content and explicit unavailable highlight'
        . (Join-Path $runtime 'presentation.ps1')
        $log=Export-BcIncompleteDiagnosticLog $highlight $dest
        $logText=[IO.File]::ReadAllText($log.Path)
        Assert-True ($logText.Contains('ObservedStable') -and $logText.Contains('totalMs') -and -not $logText.Contains(('a'*5000))) 'Stable technical log without source content'
        Assert-True ((Get-FileHash -LiteralPath $log.Path).Hash -ieq $log.Sha256) 'Stable technical log hash verified'
        [IO.File]::Delete($log.Path)
    }finally{if($highlight.store){$highlight.store.Dispose()};[IO.File]::Delete($longA);[IO.File]::Delete($longB)}
    $confA=Join-Path $a 'conflict.bin';$confB=Join-Path $b 'conflict.bin'
    [IO.File]::WriteAllBytes($confA,[byte[]]@(1,2,3));[void][IO.Directory]::CreateDirectory($confB)
    $conflict=New-BcComparisonSession -A $a -B $b
    try{
        Assert-True ($conflict.status -ceq 'ObservedStable' -and $conflict.counts['TypeConflict'] -eq 1 -and $conflict.final.revalidatedConflictFiles -eq 1) 'Type conflict preserves separate file integrity'
        $row=@(Get-BcComparisonSessionPage $conflict -Category TypeConflict)[0]
        Assert-True ($row.SizeA -eq 3 -and $null -eq $row.SizeB -and $row.HasDirectory -and @($conflict.store.DirectoryFolderPage('',0,100)|Where-Object {$_.Path -ceq 'conflict.bin'}).Count -eq 1) 'Conflict directory remains navigable, file size stays on its side'
        $detail=Get-BcComparisonSessionDetail $conflict -Id $row.Id|ConvertFrom-Json
        Assert-True ($detail.conflictFile.side -ceq 'A' -and $detail.conflictFile.size -eq 3 -and $detail.conflictFile.sha256 -ceq (Get-FileHash -LiteralPath $confA).Hash.ToLowerInvariant() -and $null -eq $detail.exclusiveFile -and $null -eq $detail.file) 'No false pairing or exclusive status'
    }finally{if($conflict.store){$conflict.store.Dispose()};[IO.File]::Delete($confA);[IO.Directory]::Delete($confB)}
    $invalidA=Join-Path $a 'invalid.skye';$invalidB=Join-Path $b 'invalid.skye'
    [IO.File]::WriteAllText($invalidA,'valid');[IO.File]::WriteAllBytes($invalidB,[byte[]]@(255))
    $invalid=New-BcComparisonSession -A $a -B $b
    Assert-True ($invalid.status -ceq 'Partial' -and $null -eq $invalid.store -and $invalid.incompleteCount -eq 1 -and $invalid.incompleteDiagnostics[0].path -ceq 'invalid.skye' -and $invalid.incompleteDiagnostics[0].text -ceq 'Inconclusive') 'Partial diagnostic without publishing a partial session'
    # More than the envelope's 100 diagnostic samples, plus a real limited ZIP.
    . (Join-Path $runtime 'presentation.ps1')
    Add-Type -AssemblyName System.IO.Compression
    $fixtureNames=@(1..100|ForEach-Object {'invalid-{0:D3}.skye' -f $_})
    foreach($name in $fixtureNames){
        [IO.File]::WriteAllText((Join-Path $a $name),'valid')
        [IO.File]::WriteAllBytes((Join-Path $b $name),[byte[]]@(255))
    }
    foreach($side in @($a,$b)){
        $stream=[IO.File]::Open((Join-Path $side 'limited.zip'),[IO.FileMode]::CreateNew)
        $zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        try{
            foreach($name in @('one.txt','two.txt')){
                $member=$zip.CreateEntry($name);$data=$member.Open()
                try{$data.WriteByte($(if($side -ceq $a){65}else{66}))}finally{$data.Dispose()}
            }
        }finally{$zip.Dispose()}
    }
    $retained=New-BcComparisonSession -A $a -B $b -RetainDiagnosticPartial -PackageLimits @{MaxZipEntries=1}
    try{
        Assert-True ($retained.status -ceq 'Partial' -and $retained.incompleteCount -eq 102 -and $retained.incompleteDiagnostics.Count -eq 100 -and $retained.diagnosticsTruncated) 'Retained diagnostic sample boundary'
        $summary=Get-BcIncompleteSummary $retained
        $zipGroup=@($summary.Groups|Where-Object {$_.Cause -ceq 'MaxZipEntries'})[0]
        Assert-True ($summary.UniqueFiles -eq 102 -and $summary.Occurrences -eq 102 -and $zipGroup.Files -eq 1 -and $zipGroup.Effective -ceq '1' -and $zipGroup.Observed -ceq '2' -and $zipGroup.Rows[0].Path -ceq 'limited.zip') 'Complete diagnostic index independent of envelope sample; actual ZIP limit and value'
        Assert-True ($retained.allIncompleteDiagnostics.Count -eq 102) 'Technical diagnostics retain all incomplete pairs'
        $log=Export-BcIncompleteDiagnosticLog $retained $dest
        $logText=[IO.File]::ReadAllText($log.Path)
        Assert-True ([IO.Path]::GetFileName($log.Path) -like 'diagnostico-comparacao-*.txt' -and $logText.Contains('limited.zip') -and $logText.Contains('invalid-100.skye') -and $logText.Contains('Limites efetivos') -and $logText.Contains('MaxZipEntries')) 'Complete explicit technical log'
        Assert-True ((Get-FileHash -LiteralPath $log.Path).Hash -ieq $log.Sha256) 'Diagnostic log verified publication'
        [IO.File]::Delete($log.Path)
        $blocked=$false
        try{Export-BcIncompleteDiagnosticLog $retained $a|Out-Null}catch{$blocked=$true}
        Assert-True $blocked 'Diagnostic log cannot write into source'
    }finally{
        if($retained.store){$retained.store.Dispose()}
        foreach($name in @($fixtureNames)+'limited.zip'){[IO.File]::Delete((Join-Path $a $name));[IO.File]::Delete((Join-Path $b $name))}
    }
    [IO.File]::Delete($invalidA);[IO.File]::Delete($invalidB)
    $cts=[System.Threading.CancellationTokenSource]::new()
    try{
        $cts.Cancel()
        $cancel=New-BcComparisonSession -A $a -B $b -CancellationToken $cts.Token
        Assert-True ($cancel.status -ceq 'Cancelled' -and $null -eq $cancel.store) 'Cancellation cannot seal'
        Assert-True ([CentralBC.Comparator.ReadOnlyFiles]::Read((Join-Path $a 'root.skye'),100,$true,$a,$null,$cts.Token).Status -ceq 'Cancelled') 'Read observes token'
    }finally{$cts.Dispose()}
    $events=@(Invoke-BcRepositoryObservation $a $b | ForEach-Object {
        if($_.event -ceq 'Pair' -and $null -ne $_.exclusiveFile){
            $p=Join-Path $a 'only.txt';$stamp=[IO.File]::GetLastWriteTimeUtc($p)
            [IO.File]::WriteAllText($p,'EXCLUSIVE');[IO.File]::SetLastWriteTimeUtc($p,$stamp)
        }
        $_
    })
    Assert-True ($events[-1].status -ceq 'Inconclusive' -and @($events[-1].contentRevalidationChanges|Where-Object {$_.path -ceq 'only.txt'}).Count -eq 1) 'Exclusive same-size change detected'
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force).Count -eq 0) 'Destination observation never wrote'
    Write-Host 'PASS destination preflight and bounded experimental session'
}finally{
    if($session -and $session.store){$session.store.Dispose()}
    if($next -and $next.store){$next.store.Dispose()}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
