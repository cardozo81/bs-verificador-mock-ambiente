# Engineering diagnostic only. No extraction, repository writes, source data
# export, directory traversal, network calls or claim of certified comparison.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$FileA,
    [Parameter(Mandatory)][string]$FileB,
    [string[]]$Members=@(),
    [switch]$RunDiff,
    [switch]$RunCompactAlignment,
    [switch]$IncludeMemberNames,
    [switch]$RunProductionEvidence,
    [string]$WorkspaceDirectory,
    [ValidateRange(1,8589934592)][long]$MaxEvidenceBytes=8589934592,
    [ValidateRange(1,1000000)][int]$MaxPackageRows=1000000,
    [ValidateRange(1,100000)][int]$MaxHistoryRecords=100000,
    [ValidateRange(1,268435456)][long]$MaxHistoryXmlCharacters=268435456,
    [ValidateRange(1,6)][int]$MaxNestedZipDepth=6,
    [ValidateRange(1,268435456)][int]$MaxCaptureBytes=134217728,
    [ValidateRange(1,268435456)][int]$MaxEntryBytes=268435456,
    [ValidateRange(1,1073741824)][long]$MaxTotalBytes=536870912,
    [ValidateRange(1,10000)][int]$MaxEntries=10000,
    [ValidateRange(1,268435456)][long]$MaxXmlCharacters=134217728,
    [ValidateRange(1,1000000)][int]$MaxLines=1000000,
    [ValidateRange(1,1000000)][int]$MaxXmlNodes=1000000,
    [ValidateRange(1,32000000)][long]$MaxCells=32000000
)
$ErrorActionPreference='Stop'
if($RunProductionEvidence -and [string]::IsNullOrWhiteSpace($WorkspaceDirectory)){throw 'Production evidence requires an explicit separate workspace.'}
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'pair-observation.ps1')
$token=[Threading.CancellationToken]::None
$clock=[Diagnostics.Stopwatch]::StartNew()
function Get-SafeSideProfile($capture,[string]$name){
    $profile=[ordered]@{bytes=$capture.size;decode='NotEstablished';lines=$null;encoding=$null;hasBom=$null;xmlStatus='NotApplicable';xml=$null}
    $decoded=$null
    try{
        $decoded=[CentralBC.Comparator.ExactText]::Decode($capture.bytes,$MaxEntryBytes,$token)
        $profile.decode='Observed';$profile.lines=[CentralBC.Comparator.ExactText]::CountLines($decoded.Text,[int]::MaxValue,$token)
        $profile.encoding=$decoded.EncodingName;$profile.hasBom=$decoded.HasBom
    }catch{
        $cause=$_.Exception;while($cause.InnerException){$cause=$cause.InnerException}
        if($cause -is [OutOfMemoryException]){throw}
        $profile.decode='Unavailable'
    }
    if($name -match '^Definition_[^/\\]+\.xml$' -or $name -ceq 'Editor/History.log' -or [CentralBC.Comparator.ContentPolicy]::IsXmlCandidate($name)){
        try{
            $profile.xml=[CentralBC.Comparator.StreamingXmlComparison]::ProfileCaptured($capture.bytes,$MaxXmlCharacters,128,$token)
            $profile.xmlStatus='Observed'
        }catch{
            $cause=$_.Exception;while($cause.InnerException){$cause=$cause.InnerException}
            if($cause -is [OutOfMemoryException]){throw}
            # No raw exception messages: XML syntax diagnostics can include
            # source text. Do not broaden the parser or load external DTDs.
            $profile.xmlStatus='UnavailableSecureStreamingProfile'
        }
    }
    [pscustomobject]@{profile=[pscustomobject]$profile;decoded=$decoded}
}
$left=$null;$right=$null;$a=$null;$b=$null;$production=$null
$results=[Collections.Generic.List[object]]::new()
try{
    $a=[CentralBC.Comparator.ReadOnlyFiles]::Read($FileA,$MaxCaptureBytes,$true)
    $b=[CentralBC.Comparator.ReadOnlyFiles]::Read($FileB,$MaxCaptureBytes,$true)
    if($a.Status -cne 'Observed' -or $b.Status -cne 'Observed' -or $null -eq $a.Bytes -or $null -eq $b.Bytes){throw 'Both explicit ZIP files require stable bounded captures.'}
    if($a.ObservedMetadata.PhysicalIdentity -ceq $b.ObservedMetadata.PhysicalIdentity){throw 'A and B must be distinct physical files.'}
    $left=Open-BcComparisonPackage $a.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes $null 'A' $token
    $right=Open-BcComparisonPackage $b.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes $null 'B' $token
    if(-not $Members.Count){
        $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach($pack in @($left,$right)){foreach($name in $pack.index.Keys){
            if($name -match '^Definition_[^/\\]+\.xml$' -or $name -ceq 'Editor/History.log'){[void]$names.Add($name)}
        }}
        [string[]]$Members=@($names);[Array]::Sort($Members,[StringComparer]::Ordinal)
    }
    if(-not $Members.Count){throw 'No default Definition or history members found; specify explicit member names.'}
    $ordinal=0
    foreach($name in $Members){
        $ordinal++
        $entry=[ordered]@{ordinal=$ordinal;role=$(if($name -ceq 'Editor/History.log'){'History'}elseif($name -match '^Definition_[^/\\]+\.xml$'){'MainDefinition'}else{'ExplicitMember'});A=$null;B=$null;binaryEqual=$null;diffStatus='NotRequested';diffProfile=$null;elapsedMs=0}
        if($IncludeMemberNames){$entry['member']=$name}
        $mark=$clock.Elapsed.TotalMilliseconds
        $x=$null;$y=$null;$px=$null;$py=$null;$diff=$null
        try{
            if($left.index.ContainsKey($name)){$x=Read-BcVerifiedPackageEntry $left.index[$name] $MaxEntryBytes $token $true;$px=Get-SafeSideProfile $x $name;$entry.A=$px.profile}
            if($right.index.ContainsKey($name)){$y=Read-BcVerifiedPackageEntry $right.index[$name] $MaxEntryBytes $token $true;$py=Get-SafeSideProfile $y $name;$entry.B=$py.profile}
            if($null -eq $x -and $null -eq $y){throw 'Requested member not present on either side.'}
            if($null -ne $x -and $null -ne $y){
                $entry.binaryEqual=$x.sha256 -ceq $y.sha256
                if($RunDiff){
                    if($px.decoded -and $py.decoded){
                        $diff=[CentralBC.Comparator.ExactText]::Compare($px.decoded.Text,$py.decoded.Text,$MaxLines,$MaxCells,$token)
                        $entry.diffStatus=$diff.Status
                        $entry.diffProfile=Get-BcLimitDiagnosticProfile $diff.Diagnostic
                        if($diff.Status -ceq 'Complete'){$entry.diffProfile=[pscustomobject]@{rows=$diff.Rows.Length;inlineStatus=$diff.InlineStatus}}
                    }else{$entry.diffStatus='DecodeUnavailable'}
                }
                if($RunCompactAlignment -and $px.decoded -and $py.decoded){
                    $compact=[CentralBC.Comparator.ExactText]::PlanCompactAlignment($px.decoded.Text,$py.decoded.Text,$MaxLines,$MaxCells,32MB,$token)
                    $reason=if($compact.Status -ceq 'Aligned'){$null}elseif($compact.Diagnostic -like 'Compact line index byte budget exceeded*'){'IndexBudget'}elseif($compact.Diagnostic -like 'Compact divergent middle exceeds*'){'MiddleBudget'}elseif($compact.Diagnostic -like 'Diff work/trace limit exceeded*'){'ExactWorkBudget'}else{'NotEstablished'}
                    $entry['compactAlignment']=[pscustomobject]@{status=$compact.Status;reason=$reason;linesA=$compact.LinesA;linesB=$compact.LinesB;indexBytes=$compact.IndexBytes;indexBudgetBytes=32MB;rows=$compact.RowCount;changedRows=$compact.ChangedRows;runs=$compact.RunCount;policy='ExactLiteralAlignmentOnly; no inline or certified evidence';profile=(Get-BcLimitDiagnosticProfile $compact.Diagnostic)}
                    $compact=$null
                }
            }elseif($RunDiff){$entry.diffStatus='Unpaired'}
        }finally{$x=$null;$y=$null;$px=$null;$py=$null;$diff=$null}
        $entry.elapsedMs=$clock.Elapsed.TotalMilliseconds-$mark
        $results.Add([pscustomobject]$entry)
    }
    if($RunProductionEvidence){
        # Close the profiling archives and reuse the exact verified captures.
        # A production probe includes the actual package producer, indexed
        # spool, authenticated append and seal, not just a candidate algorithm.
        $left.archive.Dispose();$right.archive.Dispose();$left=$null;$right=$null
        $aRoot=[IO.Path]::GetDirectoryName([CentralBC.Comparator.ReadOnlyFiles]::LocalPath($FileA))
        $bRoot=[IO.Path]::GetDirectoryName([CentralBC.Comparator.ReadOnlyFiles]::LocalPath($FileB))
        $workspace=[CentralBC.Comparator.ReadOnlyFiles]::LocalPath($WorkspaceDirectory)
        $identityA=[CentralBC.Comparator.TemporaryWorkspace]::ObserveDirectoryIdentity($aRoot)
        $identityB=[CentralBC.Comparator.TemporaryWorkspace]::ObserveDirectoryIdentity($bRoot)
        $spool=$null;$backing=$null;$store=$null;$package=$null
        $before=[CentralBC.Comparator.WorkerCapacity]::SampleMemory()
        $productionClock=[Diagnostics.Stopwatch]::StartNew()
        try{
            # Establish a leased workspace outside both source directories
            # before any production processing or temporary evidence write.
            $backing=[CentralBC.Comparator.TemporaryWorkspace]::Open($aRoot,$bRoot,$workspace,$identityA,$identityB)
            $store=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,$MaxEvidenceBytes,1,$true);$backing=$null
            if($a.Size -eq $b.Size -and $a.Sha256 -ceq $b.Sha256){
                $production=[pscustomobject]@{status='IdenticalOriginalBytes';memberCoverage='NotRequired';serialized=$false;elapsedMs=$productionClock.Elapsed.TotalMilliseconds}
            }else{
                $capture=[pscustomobject]@{Evidence=[pscustomobject]@{BinaryStatus='Different';RelativePath='diagnostic.zip'};Left=$a;Right=$b}
                $timings=New-BcPairStageTimings
                $package=Compare-BcCapturedPackage -Captured $capture -MaxEntries $MaxEntries -MaxCaptureBytes $MaxCaptureBytes -MaxEntryBytes $MaxEntryBytes -MaxTotalBytes $MaxTotalBytes -MaxXmlBytes $MaxEntryBytes -MaxXmlCharacters ([Math]::Min($MaxXmlCharacters,134217728)) -MaxXmlNodes $MaxXmlNodes -MaxHistoryRecords $MaxHistoryRecords -MaxHistoryXmlCharacters ([int]$MaxHistoryXmlCharacters) -MaxLines $MaxLines -MaxCells $MaxCells -MaxResultRows $MaxPackageRows -MaxNestedZipDepth $MaxNestedZipDepth -CancellationToken $token -StageTimings $timings -CompactSpool
                $issues=@(foreach($issue in @(Get-BcIncompleteMemberDiagnostics $package 'diagnostic.zip')){
                    # Only allowlisted categorical/numeric fields. No names,
                    # paths, raw parser diagnostics, UUIDs or source content.
                    [pscustomobject]@{side=$issue.side;engine=$issue.engine;cause=$issue.cause;observed=$issue.observed;lowerBound=$issue.lowerBound;profile=$issue.profile}
                })
                if($package.status -cne 'ObservedInternalBytes' -and $issues.Count -eq 0){
                    $issues=@(foreach($cause in @(Get-BcIncompleteCauseRows ([pscustomobject]@{diagnostic=$package.diagnostic}) 'diagnostic.zip' 'Zip')){
                        [pscustomobject]@{side='A/B';engine='package';cause=$cause.Cause;observed=$cause.Observed;lowerBound=$cause.LowerBound;profile=(Get-BcLimitDiagnosticProfile $package.diagnostic)}
                    })
                }
                $notices=@(foreach($notice in @(Get-BcSupplementaryPackageDiagnostics $package 'diagnostic.zip')){
                    if($notice.kind -ceq 'CompactXmlInventory'){[pscustomobject]@{kind=$notice.kind;side=$notice.side;nodes=$notice.nodes;estimatedBytes=$notice.estimatedBytes}}
                    elseif($notice.kind -ceq 'CompactTextEvidence'){[pscustomobject]@{kind=$notice.kind;linesA=$notice.linesA;linesB=$notice.linesB;logicalRows=$notice.logicalRows;changedRows=$notice.changedRows;indexBytes=$notice.indexBytes}}
                })
                $spool=New-BcPairWireSpool ([pscustomobject]@{package=$package}) $token ([pscustomobject]@{A=$aRoot;B=$bRoot;Directory=$workspace;IdentityA=$identityA;IdentityB=$identityB})
                $logical=$spool.LogicalBytes
                $store.AppendSpool('diagnostic.zip',$null,'Different','Zip',($package.status -cne 'ObservedInternalBytes'),$spool,$a.Size,$b.Size,$false,$package.packageCondition,$null,$token)
                $store.Seal(1)
                $production=[pscustomobject]@{status=$package.status;memberCoverage=$package.memberCoverage;serialized=$true;logicalBytes=$logical;physicalBytes=$store.PayloadBytes;segments=$store.IndexedSegmentCount;incomplete=$issues;compact=$notices;timings=[pscustomobject]$timings;elapsedMs=$productionClock.Elapsed.TotalMilliseconds;memoryBefore=$before;memoryAfter=[CentralBC.Comparator.WorkerCapacity]::SampleMemory()}
            }
        }finally{
            if($spool){$spool.Dispose()};if($store){$store.Dispose()};if($backing){$backing.Dispose()}
            $package=$null;$capture=$null
        }
    }
    # Final re-read verifies both explicit captures. This is not a full
    # repository inventory/revalidation and cannot certify a session.
    $againA=[CentralBC.Comparator.ReadOnlyFiles]::Read($FileA,0,$false)
    $againB=[CentralBC.Comparator.ReadOnlyFiles]::Read($FileB,0,$false)
    $stable=$againA.Status -ceq 'Observed' -and $againB.Status -ceq 'Observed' -and $againA.Sha256 -ceq $a.Sha256 -and $againB.Sha256 -ceq $b.Sha256 -and
        [CentralBC.Comparator.ConsistencyComparison]::SameMetadata($a.ObservedMetadata,$againA.ObservedMetadata) -and [CentralBC.Comparator.ConsistencyComparison]::SameMetadata($b.ObservedMetadata,$againB.ObservedMetadata)
    if(-not $stable){throw 'Explicit source pair changed; profile not established.'}
    [pscustomobject]@{status='ObservedDiagnosticOnly';policy='Explicit verified ZIP pair; no full repository comparison or source contents';sourceABytes=$a.Size;sourceBBytes=$b.Size;
        limits=[pscustomobject]@{maxCaptureBytes=$MaxCaptureBytes;maxEntryBytes=$MaxEntryBytes;maxTotalBytes=$MaxTotalBytes;maxEntries=$MaxEntries;maxXmlCharacters=$MaxXmlCharacters;maxLines=$MaxLines;maxXmlNodes=$MaxXmlNodes;maxCells=$MaxCells};
        members=$results.ToArray();production=$production;elapsedMs=$clock.Elapsed.TotalMilliseconds;memory=[CentralBC.Comparator.WorkerCapacity]::SampleMemory()}|ConvertTo-Json -Depth 10
}finally{
    if($left){$left.archive.Dispose()};if($right){$right.archive.Dispose()}
}
