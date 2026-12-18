# Experimental streaming observation contract. Not the public CLI or a workspace.
# Caller MUST treat each pair as provisional until Final, and discard on cancellation,
# interruption, partial coverage or changed roots. No writes and no cache.
. (Join-Path $PSScriptRoot 'pair-observation.ps1')
. (Join-Path $PSScriptRoot 'pair-scheduler.ps1')
function Invoke-BcRepositoryObservation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$A,
        [Parameter(Mandatory)][string]$B,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,268435456)][int]$MaxCaptureBytes=67108864,
        [ValidateRange(1,1000000)][int]$MaxLines=250000,
        [ValidateRange(1,32000000)][long]$MaxCells=8000000,
        [ValidateRange(1,8)][int]$MaxWorkers=1,[hashtable]$PackageLimits=@{},
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [switch]$ShowProgress,[switch]$SerializePairs,[string]$SpoolDirectory,[switch]$RecoverMemoryDiagnostic,[ValidateSet('InProcess','IsolatedZip','RetryZip')][string]$IsolationMode='InProcess',
        [Collections.IDictionary]$ScanScope
    )
    $ErrorActionPreference='Stop'
    $scopeEffective=$null;$scopeSelection=$null;$packageScope=$null;$scopeRequested=$null
    if($null -ne $ScanScope){
        . (Join-Path $PSScriptRoot 'scan-plan.ps1')
        $scopeEffective=Resolve-BcScanScope $ScanScope
        $scopeRequested=[ordered]@{};foreach($key in $ScanScope.Keys){$scopeRequested[$key]=$ScanScope[$key]}
        if(Test-BcScanScopeComplete $scopeEffective){$scopeEffective=$null}

    }
    $PackageLimits=Resolve-BcPackageLimits $PackageLimits
    $isolateZip=$IsolationMode -ceq 'IsolatedZip'
    $retryZip=$IsolationMode -ceq 'RetryZip'
    if($isolateZip -or $retryZip){
        if([string]::IsNullOrWhiteSpace($SpoolDirectory)){throw 'Isolated ZIP policies require temporary-file storage.'}
        Get-BcIsolationRuntime|Out-Null
    }
    # Admission includes the largest configured capture/member and scaled structural budgets.
    $memoryBasis=[Math]::Max($MaxCaptureBytes,[Math]::Max($PackageLimits.MaxZipEntryBytes,$PackageLimits.MaxXmlBytes))
    # Retained nested captures are bounded by the cumulative expanded quota.
    $nestedCaptureBasis=[Math]::Min([long]$PackageLimits.MaxZipTotalBytes,[long]$PackageLimits.MaxZipEntryBytes*[long]$PackageLimits.MaxNestedZipDepth)
    # Compute the entire estimate in Int64 before applying the 1 GiB cap.
    # With the capacity profile the raw estimate can exceed Int32.MaxValue;
    # an Int32 first operand selects the wrong Math.Min overload in PowerShell.
    [long]$rawMemoryBasis=[long]$memoryBasis+$nestedCaptureBasis+[long][Math]::Max(0,$PackageLimits.MaxXmlNodes-100000)*256+[long][Math]::Max(0,$PackageLimits.MaxHistoryRecords-20000)*512+[long][Math]::Max(0,$PackageLimits.MaxHistoryXmlCharacters-$PackageLimits.MaxXmlCharacters)*2+[long][Math]::Max(0,$PackageLimits.MaxPackageRows-200000)*128+[long][Math]::Max(0L,$MaxCells-4000000L)*4+[long][Math]::Max(0,$MaxLines-100000)*64
    $memoryBasis=[int][Math]::Min(1073741824L,$rawMemoryBasis)
    $start=[DateTime]::UtcNow
    $clock=[Diagnostics.Stopwatch]::StartNew()
    if($CancellationToken.IsCancellationRequested){
        [pscustomobject]@{contractVersion=1;event='Final';status='Cancelled';publishable=$false;finishedUtc=[DateTime]::UtcNow};return
    }
    if($ShowProgress){Write-Progress -Id 4 -Activity 'Inventariando A e B' -Status 'Inventario inicial' -PercentComplete -1}
    $ia=[CentralBC.Comparator.Discovery]::Inventory($A,$MaxEntries,$CancellationToken)
    $ib=[CentralBC.Comparator.Discovery]::Inventory($B,$MaxEntries,$CancellationToken)
    if($ShowProgress){Write-Progress -Id 4 -Activity 'Inventariando A e B' -Completed}
    if($CancellationToken.IsCancellationRequested){
        [pscustomobject]@{contractVersion=1;event='Final';status='Cancelled';publishable=$false;finishedUtc=[DateTime]::UtcNow};return
    }
    $inventoryMs=$clock.Elapsed.TotalMilliseconds
    $plan=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)
    $summary=[CentralBC.Comparator.Pairing]::Summarize($ia,$ib,$plan)
    if($null -ne $scopeEffective){
        $scopeSelection=Select-BcScanEarlyPlan $plan $scopeEffective $CancellationToken
        if($scopeEffective.ReviewVersion -ceq 'Disregard' -or $scopeEffective.ReviewEol -ceq 'Disregard' -or $scopeSelection.pendingZipClassification -gt 0 -or $scopeEffective.ComponentOperator -ne 'All' -or (Test-BcScanInvestigationActive $scopeEffective)){$packageScope=$scopeEffective}
        $plan=$scopeSelection.plan
    }
    $pairingEnd=$clock.Elapsed.TotalMilliseconds
    $workerLimit=[Math]::Min([Math]::Max(1,$plan.Length),[CentralBC.Comparator.WorkerCapacity]::Recommend($MaxWorkers,1)) # Light-task ceiling; actual admission is weighted.
    $outstandingLimit=[Math]::Min([Math]::Max(1,$plan.Length),2*$workerLimit)
    $loadedAssembly=[CentralBC.Comparator.ExactText].Assembly
    $runtimeIdentity=[pscustomobject]@{assembly=$loadedAssembly.FullName;moduleVersionId=$loadedAssembly.ManifestModule.ModuleVersionId.ToString();clrVersion=[Environment]::Version.ToString();processArchitecture=$env:PROCESSOR_ARCHITECTURE;identityPolicy='ObservedLoadedAssemblyNotSignature'}
    $pinned=[AppDomain]::CurrentDomain.GetData('BC.Comparator.PinnedRuntime.'+$runtimeIdentity.moduleVersionId)
    if($pinned -is [string[]] -and $pinned.Length -eq 2){
        $runtimeIdentity|Add-Member -NotePropertyName manifestSha256 -NotePropertyValue $pinned[0]
        $runtimeIdentity|Add-Member -NotePropertyName assemblySha256 -NotePropertyValue $pinned[1]
        $runtimeIdentity.identityPolicy='PinnedAssemblyBytesObservedNotSignature'
    }
    $initial=[pscustomobject]@{contractVersion=1;event='Initial';rootA=$ia.Root;rootB=$ib.Root;rootIdentityA=$ia.RootIdentity;rootIdentityB=$ib.RootIdentity;startedUtc=$start;policyVersion=2;runtimeIdentity=$runtimeIdentity;hostVersion=$PSVersionTable.PSVersion.ToString();processorCount=[Environment]::ProcessorCount;availablePhysicalBytes=[CentralBC.Comparator.WorkerCapacity]::AvailablePhysicalBytes();memoryAtStart=[CentralBC.Comparator.WorkerCapacity]::SampleMemory();parameters=[pscustomobject]@{maxEntries=$MaxEntries;maxCaptureBytes=$MaxCaptureBytes;maxLines=$MaxLines;maxCells=$MaxCells;maxWorkers=$MaxWorkers;isolationMode=$IsolationMode;packageLimits=[pscustomobject]$PackageLimits;workerMemoryBasisBytes=$memoryBasis};initialWorkerLimit=$workerLimit;workerPolicy='BoundedOrdinalWeightedAdmissionWithPhysicalAndCommitHeadroom';outstandingLimit=$outstandingLimit;complexTaskMemoryBasisBytes=$memoryBasis;serializationInWorker=[bool]$SerializePairs;inventorySummary=$summary;coverageA=$ia.Status;coverageB=$ib.Status;diagnosticsA=$ia.Diagnostics;diagnosticsB=$ib.Diagnostics;pairCount=$plan.Length}
    if($null -ne $scopeSelection){
        $initial|Add-Member -NotePropertyName scanScope -NotePropertyValue ([pscustomobject]@{requested=$scopeRequested;effective=$scopeEffective;summary=(Get-BcScanScopeSummary $scopeEffective);coverage=(Get-BcScanCoverageKind $scopeEffective);candidatePairCount=$plan.Length;pendingZipClassification=$scopeSelection.pendingZipClassification;selectedCommonPairs=($summary.commonPairs-$scopeSelection.excludedCommonPairs);originalPairCount=$scopeSelection.originalCount;excludedPairs=$scopeSelection.excludedPairs;excludedCommonPairs=$scopeSelection.excludedCommonPairs;excludedFilesA=$scopeSelection.excludedFilesA;excludedFilesB=$scopeSelection.excludedFilesB;excludedBytesA=$scopeSelection.excludedBytesA;excludedBytesB=$scopeSelection.excludedBytesB})
    }
    $initial
    $spoolContext=$null
    if($SpoolDirectory){$spoolContext=[pscustomobject]@{A=$ia.Root;B=$ib.Root;Directory=$SpoolDirectory;IdentityA=$ia.RootIdentity;IdentityB=$ib.RootIdentity}}
    $inconclusive=0
    $observed=New-Object 'System.Collections.Generic.List[object]'
    $processed=0;$scopeExcluded=0;$scopeExcludedCommon=0;$scopeExcludedA=0;$scopeExcludedB=0;[long]$scopeExcludedBytesA=0;[long]$scopeExcludedBytesB=0;$scopeIndeterminate=0;$pairedObserved=0;$exclusiveObserved=0;$conflictObserved=0;$scopeInvestigationExcluded=0;$scopeInvestigationMatched=0;$scopeInvestigationUnknown=0;$scopeInvestigationNoMatchRetained=0
    $lastProgressMs=-1000
    $etaModel=[CentralBC.Comparator.PairProgressEstimate]::new($plan)
    $etaSampleMs=$pairingEnd;$etaSmoothedMs=$null
    # Inclusive groups are labelled explicitly; no clocks enter Pair evidence.
    # Only bounded in-flight results can exist. Persistence remains in the caller,
    # in the exact ordinal plan order, with no timing information in Pair evidence.
    $stageTimings=New-BcPairStageTimings
    $pool=$null;$linked=$null;$peakInFlight=0;$next=0
    [long]$pendingBytes=0;[long]$peakReservedBytes=0;[long]$memoryAdmissionDeferrals=0
    [long]$completedSpoolBytes=0;[long]$peakCompletedSpoolBytes=0;[long]$completedSpoolReservationReduction=0
    [long]$completedSpoolDeferrals=0;[long]$reducedCompletedSpoolReservations=0
    $pending=New-Object 'System.Collections.Generic.Queue[object]'
    $peakReady=0;$headWaitMs=0.0;$earlyCollected=0;$lastEstimatedOrdinal=-1;[long]$nextEstimate=0;[long]$distinctDeferredItems=0;$lastDeferredOrdinal=-1
    $activity=[CentralBC.Comparator.WorkerActivity]::new()
    [long]$observedBytes=0
    $prepared=$null;$preparedReserve=0L;$profiledPairs=0;$reducedProfiles=0;[long]$profileReductionBytes=0
    try{
        if($workerLimit -gt 1){
            $linked=[Threading.CancellationTokenSource]::CreateLinkedTokenSource($CancellationToken,[Threading.CancellationToken]::None)
            $pool=[RunspaceFactory]::CreateRunspacePool(1,$workerLimit)
            $pool.Open()
        }
        for($index=0;$index -lt $plan.Length;$index++){
            if($CancellationToken.IsCancellationRequested){break}
            if($null -ne $pool){
                # Refill idle slots within a bounded completed window.
                # Only collected successful disk spools may reduce reservations.
                $waitStart=$clock.Elapsed.TotalMilliseconds
                do{
                    $limit=[Math]::Min($workerLimit,[CentralBC.Comparator.WorkerCapacity]::Recommend($MaxWorkers,1))
                    $running=0;$ready=0
                    foreach($queued in $pending){
                        if($queued.received){$ready++;continue}
                        if($queued.async.IsCompleted){
                            Complete-BcPlanItemTask $queued $linked.Token
                            $earlyCollected++;$ready++
                            if($queued.result.pair.spool){
                                $queued.completedSpoolBytes=[long]$queued.result.pair.spool.LogicalBytes
                                $completedSpoolBytes+=$queued.completedSpoolBytes
                                $peakCompletedSpoolBytes=[Math]::Max($peakCompletedSpoolBytes,$completedSpoolBytes)
                                if(-not $queued.result.pair.issue -and @($queued.result.pair.supplementary).Count -eq 0){
                                    $revised=[CentralBC.Comparator.WorkerCapacity]::CompletedSpoolReservation($queued.reservationBytes,$queued.result.pair.spool)
                                    $released=$queued.reservationBytes-$revised
                                    if($released -gt 0){
                                        $queued.reservationBytes=$revised;$pendingBytes-=$released
                                        $reducedCompletedSpoolReservations++;$completedSpoolReservationReduction+=$released
                                    }
                                }
                            }
                        }else{$running++}
                    }
                    $peakReady=[Math]::Max($peakReady,$ready)
                    while($next -lt $plan.Length -and $pending.Count -lt $outstandingLimit -and $running -lt $limit -and -not $CancellationToken.IsCancellationRequested){
                        # Backlog is a soft scheduling threshold, not a physical quota.
                        # Existing workers and the ordinal consumer may always finish.
                        if($completedSpoolBytes -ge [CentralBC.Comparator.EvidenceJsonSpool]::MaxLogicalRecordBytes){
                            $completedSpoolDeferrals++;break
                        }
                        # Reuse deterministic reservation across polls, not the RAM reading.
                        if($lastEstimatedOrdinal -ne $next){
                            $nextEstimate=[CentralBC.Comparator.WorkerCapacity]::EstimatePairBytes($plan[$next],$MaxCaptureBytes,$MaxLines,$MaxCells,$memoryBasis)
                            if($null -ne $packageScope){$nextEstimate=Get-BcScanScopedReservation $plan[$next] $packageScope $nextEstimate $memoryBasis}
                            $lastEstimatedOrdinal=$next
                        }
                        # Prepare at most one next ordinal package, within a
                        # separate bounded capture reserve. Reuse exact bytes,
                        # not a second source read or a cached external profile.
                        if($null -eq $prepared -and -not (($isolateZip -or $retryZip) -and (Test-BcIsolatedZipItem $plan[$next]))){
                            $prep=[CentralBC.Comparator.WorkerCapacity]::PackagePreparationBytes($plan[$next],$MaxCaptureBytes)
                            if($prep -gt 0 -and [CentralBC.Comparator.WorkerCapacity]::CanAdmit($pendingBytes,$prep,[CentralBC.Comparator.WorkerCapacity]::AdmissionAvailableBytes())){
                                $timer=[Diagnostics.Stopwatch]::StartNew()
                                $capture=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$plan[$next],[Math]::Min($MaxCaptureBytes,67108864),$linked.Token)
                                $captureMs=$timer.Elapsed.TotalMilliseconds;$timer.Restart()
                                $profile=[CentralBC.Comparator.WorkerCapacity]::ProfileCapturedPackage($capture,$nextEstimate,$PackageLimits.MaxZipEntries,$PackageLimits.MaxZipEntryBytes,$PackageLimits.MaxZipTotalBytes,$MaxCells,$linked.Token)
                                $prepared=[pscustomobject]@{captured=$capture;captureMs=$captureMs;profileMs=$timer.Elapsed.TotalMilliseconds;reservation=$profile}
                                $capture=$null;$preparedReserve=$prep;$profiledPairs++
                                $peakReservedBytes=[Math]::Max($peakReservedBytes,$pendingBytes+$preparedReserve)
                                if($profile -lt $nextEstimate){$reducedProfiles++;$profileReductionBytes+=($nextEstimate-$profile)}
                            }
                        }
                        $estimate=if($null -ne $prepared){$prepared.reservation}else{$nextEstimate}
                        if(-not [CentralBC.Comparator.WorkerCapacity]::CanAdmit($pendingBytes,$estimate,[CentralBC.Comparator.WorkerCapacity]::AdmissionAvailableBytes())){
                            $memoryAdmissionDeferrals++
                            if($lastDeferredOrdinal -ne $next){$distinctDeferredItems++;$lastDeferredOrdinal=$next}
                            break
                        }
                        $task=Start-BcPlanItemTask $pool (Join-Path $PSScriptRoot 'pair-observation.ps1') $ia $ib $plan[$next] $MaxCaptureBytes $MaxLines $MaxCells $linked.Token $activity $PackageLimits ([bool]$SerializePairs) $prepared $spoolContext ([bool]$RecoverMemoryDiagnostic) $isolateZip $retryZip $packageScope
                        $prepared=$null;$preparedReserve=0L
                        $task|Add-Member -NotePropertyName reservationBytes -NotePropertyValue $estimate
                        $task|Add-Member -NotePropertyName completedSpoolBytes -NotePropertyValue 0L
                        $pending.Enqueue($task);$next++;$pendingBytes+=$estimate;$running++
                        $peakReservedBytes=[Math]::Max($peakReservedBytes,$pendingBytes)
                        $peakInFlight=[Math]::Max($peakInFlight,$pending.Count)
                    }
                    if($CancellationToken.IsCancellationRequested){break}
                    if($pending.Count -eq 0){throw 'Scheduler lost the next ordinal item.'}
                    $head=$pending.Peek()
                    if($head.received -or $head.async.IsCompleted){break}
                    if($ShowProgress -and ($clock.ElapsedMilliseconds-$lastProgressMs -ge 1000)){
                        Write-Progress -Id 4 -Activity 'Comparando itens do plano' -Status ('{0}/{1} itens emitidos | ativos {2} | prontos aguardando ordem {3} | reserva {4:N1} MiB | estimativa em atualização' -f $processed,$plan.Length,$activity.Active,$ready,($pendingBytes/1MB)) -PercentComplete ([int](100*$processed/[Math]::Max(1,$plan.Length)))
                        $lastProgressMs=$clock.ElapsedMilliseconds
                    }
                    [void]$head.async.AsyncWaitHandle.WaitOne(100)
                }while(-not $CancellationToken.IsCancellationRequested)
                $headWaitMs+=$clock.Elapsed.TotalMilliseconds-$waitStart
                if($CancellationToken.IsCancellationRequested){break}
                $task=$pending.Dequeue()
                Complete-BcPlanItemTask $task $linked.Token
                $result=$task.result;$task.result=$null
                $consumedReservation=$task.reservationBytes
                $consumedSpoolBytes=$task.completedSpoolBytes
                $task=$null;$head=$null;$queued=$null
                if($CancellationToken.IsCancellationRequested){break}
                foreach($key in $result.stageTimings.Keys){$stageTimings[$key]+=$result.stageTimings[$key]}
            }else{
                $peakInFlight=1
                $estimate=[CentralBC.Comparator.WorkerCapacity]::EstimatePairBytes($plan[$index],$MaxCaptureBytes,$MaxLines,$MaxCells,$memoryBasis)
                if($null -ne $packageScope){$estimate=Get-BcScanScopedReservation $plan[$index] $packageScope $estimate $memoryBasis}
                $peakReservedBytes=[Math]::Max($peakReservedBytes,$estimate)
                $activity.Enter()
                try{$result=Get-BcPlanItemObservation $ia $ib $plan[$index] $MaxCaptureBytes $MaxLines $MaxCells $CancellationToken $stageTimings $PackageLimits ([bool]$SerializePairs) $null $spoolContext ([bool]$RecoverMemoryDiagnostic) $isolateZip $retryZip $packageScope}finally{$activity.Exit()}
                if($CancellationToken.IsCancellationRequested){break}
            }
            if($null -eq $result -or $null -eq $result.pair){throw 'Missing observation for planned item.'}
            foreach($entry in $result.observed){$observed.Add($entry);$observedBytes+=[long]$entry.metadata.Size}
            $pairedObserved+=$result.pairedObserved;$exclusiveObserved+=$result.exclusiveObserved
            $conflictObserved+=$result.conflictObserved;$inconclusive+=$result.inconclusive
            $etaModel.Record($index,[double]$result.elapsedItemMs)
            if($result.scanInvestigationDecision -ceq 'Match'){$scopeInvestigationMatched++}
            elseif($result.scanInvestigationDecision -ceq 'Indeterminate'){$scopeInvestigationUnknown++}
            elseif($result.scanInvestigationDecision -ceq 'NoMatch' -and $result.scanSelection -cne 'ExcludedByInvestigation'){$scopeInvestigationNoMatchRetained++}
            try{
                if($result.scanSelection -cin @('Excluded','ExcludedByInvestigation')){
                    $scopeExcluded++
                    if($result.scanSelection -ceq 'ExcludedByInvestigation'){$scopeInvestigationExcluded++}
                    $excludedItem=$plan[$index]
                    if($excludedItem.Condition -ceq 'PairedFile'){$scopeExcludedCommon++}
                    foreach($entry in $excludedItem.A){$scopeExcludedA++;$scopeExcludedBytesA+=[long]$entry.Size}
                    foreach($entry in $excludedItem.B){$scopeExcludedB++;$scopeExcludedBytesB+=[long]$entry.Size}
                }else{
                    if($result.scanSelection -ceq 'Indeterminate'){$scopeIndeterminate++}
                    $result.pair
                }
            }finally{if($result.pair.spool){$result.pair.spool.Dispose()}}
            $processed++
            $result=$null
            if($pool){
                $pendingBytes-=$consumedReservation;$completedSpoolBytes-=$consumedSpoolBytes
                if($pendingBytes -lt 0 -or $completedSpoolBytes -lt 0){throw 'Worker reservation accounting invariant failed.'}
            }
            if($ShowProgress -and ($clock.ElapsedMilliseconds-$lastProgressMs -ge 250)){
                $rate=$processed*60000/[Math]::Max(1,$clock.Elapsed.TotalMilliseconds-$pairingEnd)
                $now=$clock.Elapsed.TotalMilliseconds
                $etaRaw=$etaModel.EstimateRemainingMs(($now-$pairingEnd),$workerLimit)
                if($etaRaw -lt 0){$etaSmoothedMs=$null}
                elseif($null -eq $etaSmoothedMs -or ($now-$etaSampleMs) -ge 5000){
                    $etaSmoothedMs=if($null -eq $etaSmoothedMs){$etaRaw}else{0.35*$etaRaw+0.65*[Math]::Max(0,$etaSmoothedMs-($now-$etaSampleMs))}
                    $etaSampleMs=$now
                }
                $etaText=if($processed -eq $plan.Length){'00:00:00'}elseif($null -eq $etaSmoothedMs){'calculando (baixa confiança; grupos sem amostra: '+$etaModel.UntrainedRemaining+' itens)'}else{([TimeSpan]::FromMilliseconds([Math]::Min([TimeSpan]::MaxValue.TotalMilliseconds/2,[Math]::Max(0,$etaSmoothedMs-($now-$etaSampleMs))))).ToString('c')+' (aprox. por categoria/tamanho)'}
                $activeLimit=if($pool){$limit}else{1}
                $inFlight=$pending.Count
                Write-Progress -Id 4 -Activity 'Comparando itens do plano' -Status ('{0}/{1} itens | {2:N1}/min | estimativa desta etapa {3} | fila {4} (limite {5}) | ativos {6} | {7:N1} MiB observados' -f $processed,$plan.Length,$rate,$etaText,$inFlight,$activeLimit,$activity.Active,($observedBytes/1MB)) -PercentComplete ([int](100*$processed/[Math]::Max(1,$plan.Length)))
                $lastProgressMs=$clock.ElapsedMilliseconds
            }
        }
    }finally{
        if($null -ne $linked){$linked.Cancel()}
        $prepared=$null;$capture=$null
        # A failed consumer (including quota) also drains outstanding workers.
        while($pending.Count -gt 0){
            $task=$pending.Dequeue()
            if($null -ne $task.powerShell){
                try{$drained=$task.powerShell.EndInvoke($task.async);foreach($item in $drained){if($item.pair.spool){$item.pair.spool.Dispose()}}}catch{}finally{$task.powerShell.Dispose()}
            }
            if($task.result.pair.spool){$task.result.pair.spool.Dispose()}
            $task.result=$null
        }
        if($null -ne $result -and $result.pair.spool){$result.pair.spool.Dispose()}
        if($null -ne $pool){$pool.Dispose()}
        if($null -ne $linked){$linked.Dispose()}
    }
    if($ShowProgress){Write-Progress -Id 4 -Activity 'Comparando itens do plano' -Status "$processed / $($plan.Length)" -Completed}
    if($CancellationToken.IsCancellationRequested){
        [pscustomobject]@{contractVersion=1;event='Final';status='Cancelled';publishable=$false;finishedUtc=[DateTime]::UtcNow;processedPairs=$processed};return
    }
    $comparisonEnd=$clock.Elapsed.TotalMilliseconds
    # Rehash every successfully observed paired or exclusive file.
    $contentChanges=New-Object 'System.Collections.Generic.List[object]'
    $checked=0;$lastProgressMs=-1000
    $rehashWorkerLimit=1
    [long]$revalidatedBytes=0
    # Use the complete observed physical volume, not the early file count
    # alone; tiny files and large archives have very different hash costs.
    $rehashBatches=0
    # Batches preserve ordinal diagnostics, limit outstanding native work and
    # check cancellation/available RAM before every new batch.
    for($offset=0;$offset -lt $observed.Count;$offset+=128){
        if($CancellationToken.IsCancellationRequested){break}
        $size=[Math]::Min(128,$observed.Count-$offset)
        $batch=New-Object 'CentralBC.Comparator.RehashRequest[]' $size
        for($i=0;$i -lt $size;$i++){
            $entry=$observed[$offset+$i]
            $inventory=if($entry.side -ceq 'A'){$ia}else{$ib}
            $batch[$i]=[CentralBC.Comparator.RehashRequest]::new($inventory,$entry.metadata,$entry.side,$entry.sha256)
        }
        $limit=[Math]::Min($size,[CentralBC.Comparator.WorkerCapacity]::Recommend($MaxWorkers,1)) # Streaming hash: no captured content or DOM; retain native admission reserve.
        $rehashWorkerLimit=[Math]::Max($rehashWorkerLimit,$limit)
        $changes=[CentralBC.Comparator.RehashBatch]::Check($batch,$limit,$CancellationToken)
        if($CancellationToken.IsCancellationRequested){break}
        foreach($change in $changes){if($null -ne $change){$contentChanges.Add($change)}}
        $checked+=$size;$rehashBatches++
        foreach($request in $batch){$revalidatedBytes+=[long]$request.Metadata.Size}
        if($ShowProgress -and ($clock.ElapsedMilliseconds-$lastProgressMs -ge 250 -or $checked -eq $observed.Count)){
            $elapsed=[Math]::Max(1,$clock.Elapsed.TotalMilliseconds-$comparisonEnd)
            $rate=$checked*60000/$elapsed
            $etaText='calculando (baixa confiança)'
            if($checked -eq $observed.Count){$etaText='00:00:00'}
            elseif($rehashBatches -ge 2 -and $elapsed -ge 10000){
                $remainingMs=($observed.Count-$checked)*$elapsed/[Math]::Max(1,$checked)
                if($revalidatedBytes -gt 0 -and $observedBytes -gt $revalidatedBytes){
                    # The slower of observed item and byte throughput avoids
                    # treating a large remaining byte volume as tiny files.
                    $remainingMs=[Math]::Max($remainingMs,($observedBytes-$revalidatedBytes)*$elapsed/$revalidatedBytes)
                }
                if($observedBytes -eq $revalidatedBytes -or $revalidatedBytes -gt 0){
                    $etaText=[TimeSpan]::FromMilliseconds([Math]::Min([TimeSpan]::MaxValue.TotalMilliseconds/2,$remainingMs)).ToString('c')+' (aprox.)'
                }
            }
            Write-Progress -Id 4 -Activity 'Revalidando conteúdo' -Status ('{0}/{1} arquivos | {2:N1}/min | estimativa desta etapa {3} | limite {4} | {5:N1} MiB revalidados' -f $checked,$observed.Count,$rate,$etaText,$limit,($revalidatedBytes/1MB)) -PercentComplete ([int](100*$checked/[Math]::Max(1,$observed.Count)))
            $lastProgressMs=$clock.ElapsedMilliseconds
        }
    }
    if($ShowProgress){Write-Progress -Id 4 -Activity 'Revalidando conteudo' -Status "$checked / $($observed.Count)" -Completed}
    if($CancellationToken.IsCancellationRequested){
        [pscustomobject]@{contractVersion=1;event='Final';status='Cancelled';publishable=$false;finishedUtc=[DateTime]::UtcNow;processedPairs=$processed};return
    }
    $rehashEnd=$clock.Elapsed.TotalMilliseconds
    if($ShowProgress){Write-Progress -Id 4 -Activity 'Revalidando inventario' -Status 'Inventario final de A e B' -PercentComplete -1}
    $fa=[CentralBC.Comparator.Discovery]::Inventory($ia.Root,$MaxEntries,$CancellationToken)
    $fb=[CentralBC.Comparator.Discovery]::Inventory($ib.Root,$MaxEntries,$CancellationToken)
    $ra=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($ia,$fa)
    $rb=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($ib,$fb)
    $finalEnd=$clock.Elapsed.TotalMilliseconds
    if($ShowProgress){Write-Progress -Id 4 -Activity 'Revalidando inventario' -Completed}
    $status=if($CancellationToken.IsCancellationRequested){'Cancelled'}elseif($ra.Status -ne 'ObservedStable' -or $rb.Status -ne 'ObservedStable' -or $contentChanges.Count -gt 0){'Inconclusive'}elseif($inconclusive -gt 0){'Partial'}else{'ObservedStable'}
    $final=[pscustomobject]@{
        contractVersion=1;event='Final';status=$status;publishable=$false
        revalidationA=$ra;revalidationB=$rb;contentRevalidationChanges=$contentChanges.ToArray();revalidatedPairs=$pairedObserved;revalidatedExclusiveFiles=$exclusiveObserved;revalidatedConflictFiles=$conflictObserved;revalidatedFiles=$checked;finishedUtc=[DateTime]::UtcNow;inconclusivePairs=$inconclusive
        diagnosticsA=$fa.Diagnostics;diagnosticsB=$fb.Diagnostics
        timings=[pscustomobject]@{inventoryMs=$inventoryMs;pairingMs=($pairingEnd-$inventoryMs);comparisonAndConsumerMs=($comparisonEnd-$pairingEnd);rehashMs=($rehashEnd-$comparisonEnd);finalInventoryMs=($finalEnd-$rehashEnd);totalMs=$finalEnd;workerStageTotalsMs=[pscustomobject]$stageTimings;initialWorkerLimit=$workerLimit;peakInFlight=$peakInFlight;outstandingLimit=$outstandingLimit;peakCompletedWaiting=$peakReady;completedInvocationsCollectedEarly=$earlyCollected;ordinalHeadWaitMs=$headWaitMs;peakActiveWorkers=$activity.Peak;peakEstimatedReservationBytes=$peakReservedBytes;profiledPackagePairs=$profiledPairs;reducedPackageReservations=$reducedProfiles;estimatedReservationReductionBytes=$profileReductionBytes;reducedCompletedSpoolReservations=$reducedCompletedSpoolReservations;completedSpoolReservationReductionBytes=$completedSpoolReservationReduction;peakCompletedSpoolLogicalBytes=$peakCompletedSpoolBytes;completedSpoolBacklogDeferrals=$completedSpoolDeferrals;memoryAdmissionDeferrals=$memoryAdmissionDeferrals;distinctMemoryDeferredItems=$distinctDeferredItems;observedSourceBytes=$observedBytes;revalidatedSourceBytes=$revalidatedBytes;rehashWorkerLimit=$rehashWorkerLimit;timingPolicy='Worker stage elapsed totals may overlap; packageTotal includes package sub-stages; comparisonAndConsumer is wall time including pipeline consumer. Do not sum inclusive groups.'}
        limitation='Experimental observation only. Final observed-file hashes and inventory metadata are separate observations, not an atomic snapshot.'
    }
    if($null -ne $scopeSelection){
        $coverage=[pscustomobject]@{
            requested=$scopeRequested;effective=$scopeEffective;summary=(Get-BcScanScopeSummary $scopeEffective);coverage=(Get-BcScanCoverageKind $scopeEffective)
            originalPairCount=$scopeSelection.originalCount;candidatePairCount=$plan.Length;selectedPairCount=($plan.Length-$scopeExcluded)
            selectedCommonPairs=($summary.commonPairs-$scopeSelection.excludedCommonPairs-$scopeExcludedCommon)
            excludedPairs=($scopeSelection.excludedPairs+$scopeExcluded);excludedCommonPairs=($scopeSelection.excludedCommonPairs+$scopeExcludedCommon)
            excludedFilesA=($scopeSelection.excludedFilesA+$scopeExcludedA);excludedFilesB=($scopeSelection.excludedFilesB+$scopeExcludedB)
            excludedBytesA=($scopeSelection.excludedBytesA+$scopeExcludedBytesA);excludedBytesB=($scopeSelection.excludedBytesB+$scopeExcludedBytesB)
            earlyExcludedPairs=$scopeSelection.excludedPairs;observedCandidatePairs=$processed;retainedPairs=($plan.Length-$scopeExcluded);pendingZipClassification=0;structurallyExcludedPairs=($scopeExcluded-$scopeInvestigationExcluded);investigationExcludedPairs=$scopeInvestigationExcluded;investigationMatchedPairs=$scopeInvestigationMatched;investigationIndeterminatePairs=$scopeInvestigationUnknown;investigationNoMatchRetainedPairs=$scopeInvestigationNoMatchRetained;indeterminateZipPairs=$scopeIndeterminate
        }
        $final|Add-Member -NotePropertyName scanScope -NotePropertyValue $coverage
    }
    $final
}
