# Internal experimental read-only session. Requires comparator types preloaded.
# Bounded RAM or explicitly selected leased temporary stream; no public CLI.
. (Join-Path $PSScriptRoot 'observe-repositories.ps1')
function New-BcComparisonSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$A,
        [Parameter(Mandatory)][string]$B,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,8589934592)][long]$MaxEvidenceBytes=67108864,
        [string]$WorkspaceDirectory,
        [ValidateRange(1,268435456)][int]$MaxCaptureBytes=67108864,
        [ValidateRange(1,1000000)][int]$MaxLines=250000,
        [ValidateRange(1,32000000)][long]$MaxCells=8000000,[ValidateRange(1,8)][int]$MaxWorkers=1,[ValidateSet('Coordinator','Workers')][string]$SerializationMode='Coordinator',[ValidateSet('InProcess','IsolatedZip','RetryZip')][string]$IsolationMode='InProcess',[hashtable]$PackageLimits=@{},
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [switch]$ShowProgress,
        [switch]$RetainDiagnosticPartial,[Collections.IDictionary]$ScanScope
    )
    $ErrorActionPreference='Stop'
    $id=[guid]::NewGuid().ToString('N')
    $store=$null;$backing=$null
    $storageMode='RAM';$workspacePath=$null
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $state=[pscustomobject]@{initial=$null;final=$null;count=0;incomplete=0;pairsProcessed=0;equal=0;different=0;lastProgressMs=-1000;serializationMs=0.0;projectionMs=0.0;serializedChars=[long]0;largestSerializedChars=0;nativeFragments=[long]0;nativeChars=[long]0;nativeOutcomes=@{};storeAppendMs=0.0;currentPath=$null;currentPhase='Preparation';issues=(New-Object 'System.Collections.Generic.List[object]');causeRows=(New-Object 'System.Collections.Generic.List[object]');allIssues=(New-Object 'System.Collections.Generic.List[object]');supplementary=(New-Object 'System.Collections.Generic.List[object]')}
    $keep=$false;$observationEvent=$null;$coordinatorMemoryRecoveries=0;$coordinatorNewIncomplete=0
    $memorySamples=0L;$peakPrivate=-1L;$peakWorking=-1L;$peakManaged=-1L;$minPhysical=-1L;$minCommit=-1L;$largestSpool=0L;$spoolTotal=0L
    $hostBatchCount=0L;$hostBatchRows=0L;$hostBatchChars=0L;$nativeArrayCount=0L;$nativeArrayRows=0L;$hostSingleFallbackCount=0L
    try{
        if($CancellationToken.IsCancellationRequested){
            return [pscustomobject]@{contractVersion=1;id=$id;status='Cancelled';publishable=$false;store=$null;diagnostic='Cancelled before opening storage.'}
        }
        if($PSBoundParameters.ContainsKey('WorkspaceDirectory')){
            if([string]::IsNullOrWhiteSpace($WorkspaceDirectory)){throw 'Explicit existing workspace directory required.'}
            $storageMode='TemporaryFile'
            if(-not $PSBoundParameters.ContainsKey('MaxEvidenceBytes')){$MaxEvidenceBytes=1073741824}
            $workspacePath=[CentralBC.Comparator.ReadOnlyFiles]::LocalPath($WorkspaceDirectory)
            $backing=[CentralBC.Comparator.TemporaryWorkspace]::Open($A,$B,$workspacePath)
        }else{
            if($MaxEvidenceBytes -gt 268435456){throw 'RAM evidence limit cannot exceed 256 MiB.'}
            $backing=[IO.MemoryStream]::new()
        }
        $store=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,$MaxEvidenceBytes,1000000,($storageMode -ceq 'TemporaryFile'))
        $backing=$null
        Invoke-BcRepositoryObservation -ScanScope $ScanScope -A $A -B $B -MaxEntries $MaxEntries -MaxCaptureBytes $MaxCaptureBytes -MaxLines $MaxLines -MaxCells $MaxCells -MaxWorkers $MaxWorkers -PackageLimits $PackageLimits -CancellationToken $CancellationToken -ShowProgress:$ShowProgress -SerializePairs:($SerializationMode -ceq 'Workers') -SpoolDirectory $workspacePath -IsolationMode $IsolationMode -RecoverMemoryDiagnostic:($RetainDiagnosticPartial -and $storageMode -ceq 'TemporaryFile') | ForEach-Object {
            # switch sets $_ to the selector; preserve the pipeline object explicitly.
            $observationEvent=$_
            switch -CaseSensitive ($observationEvent.event){
                'Initial' {
                    if($null -ne $state.initial -or $null -ne $state.final){throw 'Unexpected Initial event.'}
                    $state.initial=$observationEvent
                    if($ShowProgress){
                        $s=$state.initial.inventorySummary
                        Write-Progress -Id 6 -Activity 'Inventário observado' -Status ('A: {0} arquivos | B: {1} arquivos | {2} pares comuns | exclusivos A/B: {3}/{4} | {5:N1} MiB' -f $s.filesA,$s.filesB,$s.commonPairs,$s.onlyA,$s.onlyB,(($s.bytesA+$s.bytesB)/1MB)) -PercentComplete -1
                    }
                }
                'Pair' {
                    if($null -eq $state.initial -or $null -ne $state.final -or -not $observationEvent.provisional){throw 'Unexpected Pair event.'}
                    if($SerializationMode -ceq 'Coordinator' -and $null -eq $observationEvent.index){
                        $projectionStart=$clock.Elapsed.TotalMilliseconds
                        $preparedIndex=Get-BcEvidenceIndexRow $observationEvent
                        $state.projectionMs+=$clock.Elapsed.TotalMilliseconds-$projectionStart
                        $state.currentPath=$preparedIndex.path;$state.currentPhase='Serialization'
                        $spoolContext=if($storageMode -ceq 'TemporaryFile'){[pscustomobject]@{A=$state.initial.rootA;B=$state.initial.rootB;Directory=$workspacePath;IdentityA=$state.initial.rootIdentityA;IdentityB=$state.initial.rootIdentityB}}else{$null}
                        try{$observationEvent=ConvertTo-BcSerializedPair $observationEvent $CancellationToken $preparedIndex $spoolContext}
                        catch{
                            $CancellationToken.ThrowIfCancellationRequested()
                            if(-not $RetainDiagnosticPartial -or $null -eq $spoolContext -or
                               $observationEvent.identity.Condition -cne 'PairedFile' -or
                               $observationEvent.file.BinaryStatus -cnotin @('Equal','Different') -or
                               -not (Test-BcManagedMemoryFailure $_.Exception) -or
                               [CentralBC.Comparator.WorkerCapacity]::AdmissionAvailableBytes() -lt 512MB){throw}
                            # The observer already retained both original SHA256s
                            # for final rehash. No re-read and no second deep spool.
                            $reduced=[CentralBC.Comparator.PairCoordinator]::MemoryFailureEvidence($observationEvent.file,'CoordinatorSerialization')
                            $identity=$observationEvent.identity
                            if(-not $preparedIndex.incomplete){$coordinatorNewIncomplete++}
                            $observationEvent=New-BcMemoryDiagnosticPair $identity $reduced
                            $coordinatorMemoryRecoveries++
                            $observationEvent=ConvertTo-BcSerializedPair $observationEvent $CancellationToken $null $spoolContext
                        }
                        $preparedIndex=$null
                    }
                    $index=$observationEvent.index
                    if($null -eq $index -or ($null -eq $observationEvent.spool -and [string]::IsNullOrEmpty($observationEvent.json))){throw 'Missing serialized pair transport.'}
                    $state.currentPath=$index.path
                    $json=$observationEvent.json
                    $state.serializationMs+=$observationEvent.serializationMs
                    $state.projectionMs+=$observationEvent.projectionMs
                    $state.nativeFragments+=[long]$observationEvent.nativeFragments
                    $state.nativeChars+=[long]$observationEvent.nativeChars
                    $outcome=[string]$observationEvent.nativeOutcome
                    if(-not $outcome){$outcome='NotReported'}
                    $state.nativeOutcomes[$outcome]=1+[int]$state.nativeOutcomes[$outcome]
                    foreach($sample in @($observationEvent.serializationMemoryBefore,$observationEvent.serializationMemoryAfter)){
                        if($null -eq $sample){continue}
                        $memorySamples++
                        $peakPrivate=[Math]::Max($peakPrivate,[long]$sample.privateBytes)
                        $peakWorking=[Math]::Max($peakWorking,[long]$sample.workingSetBytes)
                        $peakManaged=[Math]::Max($peakManaged,[long]$sample.managedBytes)
                        if($sample.availablePhysicalBytes -ge 0 -and ($minPhysical -lt 0 -or $sample.availablePhysicalBytes -lt $minPhysical)){$minPhysical=[long]$sample.availablePhysicalBytes}
                        if($sample.availableCommitBytes -ge 0 -and ($minCommit -lt 0 -or $sample.availableCommitBytes -lt $minCommit)){$minCommit=[long]$sample.availableCommitBytes}
                    }
                    $spool=$observationEvent.spool
                    if($null -ne $spool){
                        $spoolTotal+=[long]$spool.LogicalBytes;$largestSpool=[Math]::Max($largestSpool,[long]$spool.LogicalBytes)
                        $hostBatchCount+=$spool.HostBatchCount;$hostBatchRows+=$spool.HostBatchRows;$hostBatchChars+=$spool.HostBatchCharacters
                        $nativeArrayCount+=$spool.NativeArrayCount;$nativeArrayRows+=$spool.NativeArrayRows;$hostSingleFallbackCount+=$spool.HostSingleFallbackCount
                    }
                    $chars=if($null -ne $spool){[long]$spool.Characters}else{[long]$json.Length}
                    $state.serializedChars+=$chars
                    $state.largestSerializedChars=[Math]::Max([long]$state.largestSerializedChars,$chars)
                    $mark=$clock.Elapsed.TotalMilliseconds
                    $state.currentPhase='StoreAppend'
                    if($null -ne $spool){
                        try{$store.AppendSpool($index.path,$index.alternatePath,$index.category,$index.contentKind,$index.incomplete,$spool,$index.sizeA,$index.sizeB,$index.hasDirectory,$observationEvent.packageCondition,$index.definitionReview,$CancellationToken)}
                        finally{$spool.Dispose()}
                    }else{$store.Append($index.path,$index.alternatePath,$index.category,$index.contentKind,$index.incomplete,$json,$index.sizeA,$index.sizeB,$index.hasDirectory,$observationEvent.packageCondition,$index.definitionReview,$CancellationToken)}
                    if($state.initial.scanScope.coverage -ceq 'SelectedInvestigation'){
                        $decision=if($index.scanInvestigation){[string]$index.scanInvestigation}elseif($index.incomplete -and $index.contentKind -ceq 'Zip'){'Indeterminate'}else{'NotApplicable'}
                        $store.SetLastScanInvestigation($state.count+1,$decision,[string]$index.scanCorrespondence,[bool]$index.investigationIncomplete)
                    }
                    $state.storeAppendMs+=$clock.Elapsed.TotalMilliseconds-$mark
                    foreach($notice in @($observationEvent.supplementary)){if($null -ne $notice){$state.supplementary.Add($notice)}}
                    $state.count++;$state.currentPhase='Observation';$state.currentPath=$null
                    if($observationEvent.condition -ceq 'PairedFile'){
                        $state.pairsProcessed++
                        if($index.category -ceq 'Equal'){$state.equal++}
                        elseif($index.category -ceq 'Different'){$state.different++}
                    }
                    if($index.incomplete){
                        $state.incomplete++
                        if($RetainDiagnosticPartial){
                            $state.allIssues.Add($observationEvent.issue)
                            foreach($cause in @(Get-BcIncompleteCauseRows $observationEvent.issue $index.path $index.contentKind)){$state.causeRows.Add($cause)}
                        }
                        if($state.issues.Count -lt 100){
                            $state.issues.Add($observationEvent.issue)
                        }
                    }
                    if($ShowProgress -and ($clock.ElapsedMilliseconds-$state.lastProgressMs -ge 500 -or $state.count -eq $state.initial.pairCount)){
                        $percent=[int](100*$state.count/[Math]::Max(1,$state.initial.pairCount))
                        $used=[Math]::Round($store.PayloadBytes/1MB,1)
                        $limit=[Math]::Round($MaxEvidenceBytes/1MB,1)
                        $freeText=''
                        if($storageMode -ceq 'TemporaryFile'){
                            try{
                                $free=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($workspacePath)).AvailableFreeSpace
                                $freeText=(' | disco livre {0:N1} MiB' -f ($free/1MB))
                                if($free -lt ($MaxEvidenceBytes-$store.PayloadBytes)){$freeText+=' (inferior ao saldo da quota)'}
                            }catch{}
                        }
                        $warning=if($store.PayloadBytes -ge ($MaxEvidenceBytes*0.8)){' | atenção: 80% ou mais da quota'}else{''}
                        Write-Progress -Id 5 -Activity 'Evidências armazenadas' -Status ('{0}/{1} itens | {2}/{3} MiB | incompletos {4}{5}{6}' -f $state.count,$state.initial.pairCount,$used,$limit,$state.incomplete,$freeText,$warning) -PercentComplete $percent
                        $commonCount=if($state.initial.scanScope){$state.initial.scanScope.selectedCommonPairs}else{$state.initial.inventorySummary.commonPairs}
                        Write-Progress -Id 7 -Activity 'Pares físicos' -Status ('{0}/{1} pares processados | restantes {2} | iguais {3} | diferentes {4}' -f $state.pairsProcessed,$commonCount,($commonCount-$state.pairsProcessed),$state.equal,$state.different) -PercentComplete -1
                        $state.lastProgressMs=$clock.ElapsedMilliseconds
                    }
                }
                'Final' {
                    if($null -ne $state.final){throw 'Duplicate Final event.'}
                    $state.final=$observationEvent
                }
                default {throw 'Unknown observation event.'}
            }
        }
        if($null -eq $state.final){throw 'Missing Final event.'}
        if($state.final.scanScope -and $state.initial){
            $state.initial.scanScope=$state.final.scanScope
            $state.initial.pairCount=$state.final.scanScope.selectedPairCount
        }
        if($coordinatorNewIncomplete -gt 0 -and $state.final.status -cin @('ObservedStable','Partial')){
            $state.final.status='Partial'
            $state.final.inconclusivePairs+=$coordinatorNewIncomplete
        }
        if($state.final.timings){
            $state.final.timings|Add-Member -NotePropertyName coordinatorMemoryRecoveries -NotePropertyValue $coordinatorMemoryRecoveries
            $producerRecoveries=[long]$state.final.timings.workerStageTotalsMs.memoryRecoveredPairs
            $state.final.timings|Add-Member -NotePropertyName totalMemoryRecoveredPairs -NotePropertyValue ($producerRecoveries+$coordinatorMemoryRecoveries)
            $state.final.timings|Add-Member -NotePropertyName serializationMs -NotePropertyValue $state.serializationMs
            $state.final.timings|Add-Member -NotePropertyName serializationProjectionMs -NotePropertyValue $state.projectionMs
            $state.final.timings|Add-Member -NotePropertyName nativeSerializedFragments -NotePropertyValue $state.nativeFragments
            $state.final.timings|Add-Member -NotePropertyName nativeSerializedUtf16Chars -NotePropertyValue $state.nativeChars
            $state.final.timings|Add-Member -NotePropertyName nativeSerializationOutcomes -NotePropertyValue ([pscustomobject]$state.nativeOutcomes)
            $state.final.timings|Add-Member -NotePropertyName serializedUtf16Chars -NotePropertyValue $state.serializedChars
            $state.final.timings|Add-Member -NotePropertyName largestSerializedPairUtf16Chars -NotePropertyValue $state.largestSerializedChars
            $state.final.timings|Add-Member -NotePropertyName serializationMemorySamples -NotePropertyValue ([pscustomobject]@{count=$memorySamples;peakPrivateBytes=$peakPrivate;peakWorkingSetBytes=$peakWorking;peakManagedBytes=$peakManaged;minAvailablePhysicalBytes=$minPhysical;minAvailableCommitBytes=$minCommit;policy='Process-wide point samples at dense serialization boundaries; not exclusive worker cost or true continuous peak.'})
            $state.final.timings|Add-Member -NotePropertyName spoolLogicalBytesTotal -NotePropertyValue $spoolTotal
            $state.final.timings|Add-Member -NotePropertyName largestSpoolLogicalBytes -NotePropertyValue $largestSpool
            $state.final.timings|Add-Member -NotePropertyName spoolArraySerialization -NotePropertyValue ([pscustomobject]@{hostBatches=$hostBatchCount;hostRows=$hostBatchRows;hostUtf16Chars=$hostBatchChars;nativeArrays=$nativeArrayCount;nativeRows=$nativeArrayRows;hostSingleFallbacks=$hostSingleFallbackCount;policy='Successful bounded host batches and qualified native arrays in spools only; excludes reference-only pairs. Nested row counts may overlap.'})
            $state.final.timings|Add-Member -NotePropertyName framedEvidenceRecords -NotePropertyValue $store.FramedRecordCount
            $state.final.timings|Add-Member -NotePropertyName evidenceFrames -NotePropertyValue $store.FrameCount
            $state.final.timings|Add-Member -NotePropertyName indexedEvidenceSegments -NotePropertyValue $store.IndexedSegmentCount
            $state.final.timings|Add-Member -NotePropertyName serializationPolicy -NotePropertyValue $(if($IsolationMode -cin @('IsolatedZip','RetryZip')){'Mixed isolated producer and configured serialization; one ordered store consumer'}elseif($SerializationMode -ceq 'Workers'){'CumulativeWorkerElapsed; overlaps with other workers; one ordered store consumer'}else{'CoordinatorElapsed; one ordered store consumer'})
            $state.final.timings|Add-Member -NotePropertyName storeAppendIncludingCompressionMs -NotePropertyValue $state.storeAppendMs
            $state.final.timings|Add-Member -NotePropertyName storeCompressionMs -NotePropertyValue $store.CompressionMs
            $state.final.timings|Add-Member -NotePropertyName storePayloadHashMs -NotePropertyValue $store.PayloadHashMs
            $state.final.timings|Add-Member -NotePropertyName storeStreamWriteMs -NotePropertyValue $store.StreamWriteMs
            $state.final.timings|Add-Member -NotePropertyName storeTimingPolicy -NotePropertyValue 'Compression includes bounded UTF-8 encoding and logical hash; direct write includes UTF-8 encoding and hash; physical hash measured separately when buffered.'
        }
        # Optional diagnostic view only after complete inventory revalidation.
        # Never retain unstable, cancelled or coverage-incomplete attempts.
        if($RetainDiagnosticPartial -and $state.final.status -ceq 'Partial' -and
           $null -ne $state.initial -and $state.initial.coverageA -ceq 'Observed' -and $state.initial.coverageB -ceq 'Observed' -and
           $state.final.revalidationA.Status -ceq 'ObservedStable' -and $state.final.revalidationB.Status -ceq 'ObservedStable' -and
           $state.final.inconclusivePairs -gt 0 -and $state.incomplete -gt 0 -and
           -not $CancellationToken.IsCancellationRequested){
            $store.Seal($state.initial.pairCount)
            $keep=$true
            return [pscustomobject]@{contractVersion=1;id=$id;status='Partial';diagnosticOnly=$true;publishable=$false;
                initial=$state.initial;final=$state.final;observedCount=$state.count;counts=$store.Counts();store=$store;
                storageMode=$storageMode;workspaceDirectory=$workspacePath;payloadBytes=$store.PayloadBytes;logicalPayloadBytes=$store.LogicalPayloadBytes;maxEvidenceBytes=$MaxEvidenceBytes;
                incompleteCount=$state.incomplete;incompleteDiagnostics=$state.issues.ToArray();diagnosticsTruncated=($state.incomplete -gt $state.issues.Count);incompleteCauseRows=$state.causeRows.ToArray();allIncompleteDiagnostics=$state.allIssues.ToArray();supplementaryDiagnostics=$state.supplementary.ToArray();
                diagnostic='Diagnostic observation only. Incomplete evidence; not a valid comparison or export.'}
        }
        if($state.final.status -cne 'ObservedStable'){
            return [pscustomobject]@{contractVersion=1;id=$id;status=$state.final.status;publishable=$false;initial=$state.initial;final=$state.final;observedCount=$state.count;store=$null;incompleteCount=$state.incomplete;incompleteDiagnostics=$state.issues.ToArray();diagnosticsTruncated=($state.incomplete -gt $state.issues.Count);diagnostic='No complete stable session retained.'}
        }
        if($null -eq $state.initial -or $state.incomplete -ne 0 -or $CancellationToken.IsCancellationRequested){throw 'Session cannot be sealed.'}
        $store.Seal($state.initial.pairCount)
        $keep=$true
        [pscustomobject]@{contractVersion=1;id=$id;status='ObservedStable';publishable=$false;initial=$state.initial;final=$state.final;observedCount=$state.count;counts=$store.Counts();store=$store;storageMode=$storageMode;workspaceDirectory=$workspacePath;payloadBytes=$store.PayloadBytes;logicalPayloadBytes=$store.LogicalPayloadBytes;maxEvidenceBytes=$MaxEvidenceBytes;supplementaryDiagnostics=$state.supplementary.ToArray();diagnostic='Experimental in-process session only; dispose when finished.'}
    }catch{
        $failureMessage=$_.Exception.Message
        $cause=$_.Exception;$outOfMemory=$false;$serializationFailure=($state.currentPhase -ceq 'Serialization');$failureMemoryBefore=$null;$failureMemoryAfter=$null
        while($null -ne $cause){
            if($cause -is [OutOfMemoryException]){$outOfMemory=$true}
            if($cause.Message -like '*Serialization failed for *'){$serializationFailure=$true}
            if($cause.Data.Contains('BcFailurePath')){$state.currentPath=[string]$cause.Data['BcFailurePath']}
            if($cause.Data.Contains('BcFailurePhase')){$state.currentPhase=[string]$cause.Data['BcFailurePhase']}
            if($cause.Data.Contains('BcSerializationMemoryBefore')){$failureMemoryBefore=$cause.Data['BcSerializationMemoryBefore']}
            if($cause.Data.Contains('BcSerializationMemoryAfter')){$failureMemoryAfter=$cause.Data['BcSerializationMemoryAfter']}
            $cause=$cause.InnerException
        }
        $failureKind=if($outOfMemory){'ProcessMemoryExhausted'}elseif($failureMessage -like '*Evidence byte limit exceeded*'){'EvidenceQuotaExceeded'}elseif($state.currentPhase -ceq 'StoreAppend'){'StorageOrRecordFailure'}elseif($serializationFailure){'SerializationFailure'}else{'ObservationFailure'}
        if($serializationFailure -and $state.currentPhase -cne 'StoreAppend'){$state.currentPhase='Serialization'}
        if($state.currentPath){$failureMessage=('Phase={0}; Path={1}; {2}' -f $state.currentPhase,$state.currentPath,$failureMessage)}
        if($null -eq $failureMemoryAfter){try{$failureMemoryAfter=[CentralBC.Comparator.WorkerCapacity]::SampleMemory()}catch{}}
        $used=$null;$logical=$null
        if($null -ne $store){try{$used=$store.PayloadBytes;$logical=$store.LogicalPayloadBytes}catch{}}
        [pscustomobject]@{contractVersion=1;id=$id;status=$(if($CancellationToken.IsCancellationRequested){'Cancelled'}else{'Inconclusive'});publishable=$false;initial=$state.initial;final=$state.final;observedCount=$state.count;store=$null;incompleteCount=$state.incomplete;incompleteDiagnostics=$state.issues.ToArray();diagnosticsTruncated=($state.incomplete -gt $state.issues.Count);diagnostic=$failureMessage;failureKind=$failureKind;failurePath=$state.currentPath;failurePhase=$state.currentPhase;failureMemoryBefore=$failureMemoryBefore;failureMemoryAfter=$failureMemoryAfter;payloadBytes=$used;logicalPayloadBytes=$logical;maxEvidenceBytes=$MaxEvidenceBytes;storageMode=$storageMode}
    }finally{
        if($null -ne $observationEvent -and $observationEvent.spool){$observationEvent.spool.Dispose()}
        if(-not $keep -and $null -ne $store){$store.Dispose()}
        if($null -ne $backing){$backing.Dispose()}
    }
}
function Get-BcComparisonSessionPage {
    param([Parameter(Mandatory)]$Session,[string]$Category,[string]$Query,[switch]$IncompleteOnly,
          [string]$ContentKind,[string]$PackageCondition,[string]$ReviewPriority,
          [ValidateSet('','Match','NoMatch','Indeterminate','NotApplicable')][string]$ScanInvestigation,
          [switch]$FolderOnly,[string]$Directory='',[switch]$NameOnly,
          [ValidateSet('Contains','Exact','Starts','Ends')][string]$SearchMode='Contains',[switch]$CaseSensitive,
          [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    if($Session.status -cne 'ObservedStable' -or $null -eq $Session.store -or -not $Session.store.IsSealed){throw 'No sealed session.'}
    $Session.store.QueryPage($Category,$Query,$ContentKind,[bool]$IncompleteOnly,$PackageCondition,
        [bool]$FolderOnly,$Directory,[bool]$NameOnly,$SearchMode,[bool]$CaseSensitive,
        $Offset,$Limit,$ReviewPriority,$ScanInvestigation)
}
function Get-BcComparisonSessionDetail {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][ValidateRange(1,1000000)][int]$Id)
    if($Session.status -cne 'ObservedStable' -or $null -eq $Session.store -or -not $Session.store.IsSealed){throw 'No sealed session.'}
    $Session.store.Read($Id)
}
