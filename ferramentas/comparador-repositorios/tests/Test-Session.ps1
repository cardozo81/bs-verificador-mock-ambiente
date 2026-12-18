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
    Assert-True (@(Get-BcComparisonSessionPage $session -Category Different -ContentKind DeclaredText -SearchMode Exact -Query 'root.skye').Count -eq 1) 'Session page exposes posterior exact and content-kind filters'
    $detail=Get-BcComparisonSessionDetail $session -Id $page[0].Id | ConvertFrom-Json
    Assert-True ($detail.file.Diff.Rows.Count -eq 2 -and $detail.file.Diff.Rows[0].Text -ceq 'A') 'Original evidence, no recomparison'
    $only=@(Get-BcComparisonSessionPage $session -Query only.txt)[0]
    $detail=Get-BcComparisonSessionDetail $session -Id $only.Id | ConvertFrom-Json
    Assert-True ($detail.exclusiveFile.sha256 -ceq (Get-FileHash (Join-Path $a 'only.txt')).Hash.ToLowerInvariant() -and $session.final.revalidatedExclusiveFiles -eq 1) 'Exclusive evidence and revalidation'
    . (Join-Path $runtime 'presentation.ps1')
    $unilateral=Get-BcPresentationDetail $session $only.Id
    Assert-True ($unilateral.diffSections[0].rows.Count -eq 1 -and $unilateral.diffSections[0].rows[0].Kind -ceq 'Remove' -and $unilateral.diffSections[0].rows[0].Text -ceq 'exclusive' -and $null -eq $unilateral.diffSections[0].rows[0].LineB) 'Only A preview from sealed evidence'
    $rightOnly=Join-Path $b 'only-b.txt';$emptyOnly=Join-Path $b 'empty.txt'
    [IO.File]::WriteAllText($rightOnly,("one`r`ntwo`n"));[IO.File]::WriteAllText($emptyOnly,'')
    $oneSide=New-BcComparisonSession -A $a -B $b
    try{
        Assert-True ($oneSide.status -ceq 'ObservedStable') 'Unilateral preview does not alter stable coverage'
        $rightRow=@(Get-BcComparisonSessionPage $oneSide -Query 'only-b.txt')[0]
        [IO.File]::WriteAllText($rightOnly,'changed after observation')
        $view=Get-BcPresentationDetail $oneSide $rightRow.Id
        Assert-True ($view.diffSections[0].rows.Count -eq 2 -and ($view.diffSections[0].rows.Text -join '') -ceq "one`r`ntwo`n" -and @($view.diffSections[0].rows|Where-Object {$_.Kind -cne 'Add' -or $null -ne $_.LineA}).Count -eq 0) 'Only B preview is original verified text and EOL; no source reread'
        $emptyRow=@(Get-BcComparisonSessionPage $oneSide -Query 'empty.txt')[0]
        $view=Get-BcPresentationDetail $oneSide $emptyRow.Id
        Assert-True ($view.detail.exclusiveFile.preview.status -ceq 'Complete' -and $view.detail.exclusiveFile.preview.lineCount -eq 0 -and $view.diffSections[0].rows.Count -eq 0) 'Present zero-byte file distinct from absent side'
        $bounded=New-BcComparisonSession -A $a -B $b -MaxCaptureBytes 2
        try{
            $row=@(Get-BcComparisonSessionPage $bounded -Query 'only-b.txt')[0]
            $view=Get-BcPresentationDetail $bounded $row.Id
            Assert-True ($bounded.status -ceq 'ObservedStable' -and $view.detail.exclusiveFile.preview.status -ceq 'Unavailable' -and $view.detail.exclusiveFile.sha256) 'Preview limit never invalidates verified presence'
        }finally{if($bounded.store){$bounded.store.Dispose()}}
    }finally{if($oneSide.store){$oneSide.store.Dispose()};[IO.File]::Delete($rightOnly);[IO.File]::Delete($emptyOnly)}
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
        Assert-True ($logText.Contains('ObservedStable') -and $logText.Contains('totalMs') -and $logText.Contains('InlineLimit') -and -not $logText.Contains(('a'*5000))) 'Stable technical log without source content'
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
    $memberFixture=[pscustomobject]@{status='Partial';entries=@(
        [pscustomobject]@{path='Editor/History.log';condition='Different';contentKind='DeclaredText';historyB=[pscustomobject]@{status='Inconclusive';diagnostic='MaxHistoryRecords: History record limit exceeded. Observed=21; Limit=20.'}},
        [pscustomobject]@{path='nested.zip';condition='Different';contentKind='Zip';nestedPackage=[pscustomobject]@{status='Partial';diagnostic='MaxXmlNodes: XML structure limit exceeded. Observed at least=101; Limit=100.';entries=@([pscustomobject]@{path='doc.xml';condition='Different';contentKind='DeclaredText';xmlStructure=[pscustomobject]@{status='Inconclusive';diagnostic='MaxXmlNodes: XML structure limit exceeded. Observed at least=101; Limit=100.'}})}},
        [pscustomobject]@{path='optional.xlsx';condition='OnlyA';contentKind='BinaryDocument';workbook=[pscustomobject]@{status='Inconclusive';diagnostic='MaxPackageRows: workbook difference budget exceeded.'}}
    )}
    $memberRows=@(Get-BcIncompleteMemberDiagnostics $memberFixture 'package.zip')
    Assert-True (@($memberRows|Where-Object {$_.member -ceq 'Editor/History.log' -and $_.side -ceq 'B' -and $_.cause -ceq 'MaxHistoryRecords' -and $_.observed -eq 21}).Count -eq 1) 'Member diagnostic keeps side and exact observed limit'
    Assert-True (@($memberRows|Where-Object {$_.member -ceq 'nested.zip!/doc.xml' -and $_.cause -ceq 'MaxXmlNodes' -and $_.lowerBound}).Count -eq 1) 'Nested diagnostic retains full member identity and lower bound'
    Assert-True (@($memberRows|Where-Object {$_.member -ceq 'optional.xlsx'}).Count -eq 0) 'Optional workbook failures are not incomplete causes'
    $profile=Get-BcLimitDiagnosticProfile 'Diff work/trace limit exceeded (exact engines exhausted). Limit=32000000; LinesA=20000; LinesB=30000; MatrixCells=600050001; MatchingPairs=200000; LastFallback=CompactLcsBudgetOrMaskLimit; CompactA=10000; CompactB=12000; BlocksAttempted=2; WorkRemaining=0.'
    Assert-True ($profile.MatrixCells -eq 600050001 -and $profile.MatchingPairs -eq 200000 -and $profile.LastFallback -ceq 'CompactLcsBudgetOrMaskLimit' -and $profile.WorkRemaining -eq 0) 'Numeric work profile remains distinct from observed limit'
    $lineFixture=[pscustomobject]@{status='Partial';entries=@([pscustomobject]@{path='history.log';condition='Different';contentKind='DeclaredText';textStatus='Inconclusive';diff=[pscustomobject]@{status='Inconclusive';diagnostic='Line limit exceeded. Observed=40; Limit=10; LinesA=5; LinesB=40; BlockingSide=B.'}})}
    $lineRow=@(Get-BcIncompleteMemberDiagnostics $lineFixture 'package.zip')[0]
    Assert-True ($lineRow.side -ceq 'B' -and $lineRow.observed -eq 40 -and -not $lineRow.lowerBound -and $lineRow.profile.LinesA -eq 5 -and $lineRow.profile.LinesB -eq 40) 'Member profile identifies blocking side without inferring corruption'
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
