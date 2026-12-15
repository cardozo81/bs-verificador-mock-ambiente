$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
Add-Type -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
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
    $partial=New-BcComparisonSession -A $a -B $b -MaxEntries 1
    Assert-True ($partial.status -ceq 'Inconclusive' -and $null -eq $partial.store) 'Partial coverage cannot seal'
    $invalidA=Join-Path $a 'invalid.skye';$invalidB=Join-Path $b 'invalid.skye'
    [IO.File]::WriteAllText($invalidA,'valid');[IO.File]::WriteAllBytes($invalidB,[byte[]]@(255))
    $invalid=New-BcComparisonSession -A $a -B $b
    Assert-True ($invalid.status -ceq 'Partial' -and $null -eq $invalid.store -and $invalid.incompleteCount -eq 1 -and $invalid.incompleteDiagnostics[0].path -ceq 'invalid.skye' -and $invalid.incompleteDiagnostics[0].text -ceq 'Inconclusive') 'Partial diagnostic without publishing a partial session'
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
