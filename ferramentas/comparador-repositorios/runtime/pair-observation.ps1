# One item, same implementation in sequential and concurrent execution.
# No persistence, progress UI, source mutation or cross-pair caching.
. (Join-Path $PSScriptRoot 'compare-package.ps1')
. (Join-Path $PSScriptRoot 'comparator-config.ps1')
. (Join-Path $PSScriptRoot 'pair-wire-json.ps1')
. (Join-Path $PSScriptRoot 'pair-isolation.ps1')
function New-BcPairStageTimings {
    return [ordered]@{captureAndShaMs=0.0;admissionProfileMs=0.0;sourceStreamReadMs=0.0;sourceShaMs=0.0;sourceCaptureCopyMs=0.0;fileComparisonMs=0.0;packageTotalMs=0.0;standaloneXmlParseAndDiffMs=0.0;exclusiveReadAndShaMs=0.0;
        zipOpenAndValidateMs=0.0;zipMemberReadCrcShaMs=0.0;zipReadAndDecompressMs=0.0;zipCrcMs=0.0;zipShaMs=0.0;zipVerifiedMemberBytes=[long]0;zipStreamOnlyBytes=[long]0;zipEqualCandidateBytes=[long]0;zipCollisionRecaptureBytes=[long]0;zipTextDiffMs=0.0;zipOtherXmlParseAndDiffMs=0.0;zipHistoryMs=0.0;
        definitionReadAndParseMs=0.0;definitionInventoryAndUuidMs=0.0;definitionStructuralDiffMs=0.0;memoryRecoveryMs=0.0;memoryRecoveredPairs=[long]0;isolatedPairs=[long]0;isolatedChildMs=0.0;isolatedRetryAttempts=[long]0;isolatedRetryTransported=[long]0;isolatedRetryComplete=[long]0}
}
# Compact index projection: only evidence already produced by the investigation.
function Get-BcScanCorrespondenceSummary($Pair){
    $package=if($Pair.package){$Pair.package}else{$Pair.exclusiveFile.packagePreview}
    $decision=$Pair.scanInvestigationDecision
    if($Pair.scanSelection -ceq 'Indeterminate' -or $decision -ceq 'Indeterminate'){return 'Evidência inconclusiva'}
    if($decision -ceq 'NoMatch'){return 'Sem correspondência confirmada'}
    if($decision -cne 'Match'){return}
    $parts=[Collections.Generic.List[string]]::new()
    if($package.scanHistory.decision -ceq 'Match'){
        foreach($side in $package.scanHistory.sides){
            $count=@($side.matchedIndexes).Count
            if($count -gt 0){
                $fields=@(
                    if($side.firstMatch -and $package.scanHistory.userOperator -ne 'All'){'Usuário: '+$side.firstMatch.user}
                    if($side.firstMatch -and $package.scanHistory.attributeOperator -ne 'All'){'Atributo: '+$side.firstMatch.parentName}
                    if($package.scanHistory.textOperator -ne 'All'){'Texto livre'}
                    if($package.scanHistory.periodOperator -ne 'All'){if($side.firstMatch.timestampLiteral){'Data: '+$side.firstMatch.timestampLiteral}else{'Período'}}
                )
                $field=if($fields.Count){$fields -join '; '}else{'Histórico'}
                $parts.Add(('{0} · {1} · {2} registro(s)' -f $field,$side.side,$count))
            }
        }
    }
    if($package.scanComment.decision -ceq 'Match'){
        if($package.scanComment.operator -ceq 'Except'){$parts.Add('Comentários: exclusão comprovada')}
        else{
            foreach($member in $package.scanComment.members){
                if($member.found){$parts.Add(('Comentário: {0} · {1}' -f $member.matchedText,$member.side))}
            }
        }
    }
    if($package.scanVersion.decision -ceq 'Match'){
        $va=$package.scanVersion.versionA;$vb=$package.scanVersion.versionB
        if($package.scanVersion.change -ceq 'NoCounterpart'){
            if([string]::IsNullOrWhiteSpace($va)){$va='sem contraparte'}
            if([string]::IsNullOrWhiteSpace($vb)){$vb='sem contraparte'}
        }
        $parts.Add(('Versão A={0} · B={1}' -f $va,$vb))
    }
    $summary=$parts -join ' | '
    if($summary.Length -gt 512){return $summary.Substring(0,511)+'…'}
    if($summary){return $summary}
    'Correspondência confirmada'
}
# Investigation completeness is independent of physical equality/presence.
# Reuse the same captured summary for the index and diagnostic.
function Get-BcScanIncompleteMessages {
    param($Pair)
    if(-not $Pair.scanInvestigationDecision){return}
    $package=if($Pair.package){$Pair.package}else{$Pair.exclusiveFile.packagePreview}
    if($Pair.scanInvestigationDecision -ceq 'Indeterminate'){'Investigação: evidência inconclusiva.'}
    if($package.scanHistory.coverageIncomplete){
        foreach($side in $package.scanHistory.sides){
            if($side.state -cin @('OutsideScope','Inconclusive','PartialKnownFields') -or $side.indeterminateRecords -gt 0){
                ('Editor/History.log | {0} | {1} | Registros indeterminados: {2} | Datas não reconhecidas: {3}' -f $side.side,$side.state,$side.indeterminateRecords,$side.periodUnrecognizedRecords)
            }
        }
    }
    if($package.scanComment.state -ceq 'Incomplete'){'Comentários: cobertura de investigação incompleta.'}
    if($null -ne $Pair.exclusiveFile.packagePreview -and $package.status -cne 'ObservedInternalBytes'){
        ('ZIP unilateral: '+$package.status+' | '+$package.diagnostic)
    }
}
function Get-BcEvidenceIndexRow {
    param($Pair)
    $a=@($Pair.identity.A);$b=@($Pair.identity.B)
    $path=if($a.Count){$a[0].RelativePath}else{$b[0].RelativePath}
    $other=if($a.Count -and $b.Count -and $a[0].RelativePath -cne $b[0].RelativePath){$b[0].RelativePath}else{$null}
    $category=switch -CaseSensitive ($Pair.identity.Condition){
        'PairedFile' {$Pair.file.BinaryStatus}
        'PairedDirectory' {'Directory'}
        'AmbiguousPath' {'Inconclusive'}
        'InconclusiveCoverage' {'Inconclusive'}
        default {$Pair.identity.Condition}
    }
    $incomplete=$category -ceq 'Inconclusive' -or $Pair.scanSelection -ceq 'Indeterminate' -or
        ($null -ne $Pair.file -and $Pair.file.TextStatus -ceq 'Inconclusive') -or
        ($null -ne $Pair.package -and $Pair.package.status -cne 'ObservedInternalBytes') -or
        ($null -ne $Pair.xmlStructure -and $Pair.xmlStructure.status -ceq 'Inconclusive') -or
        ($null -ne $Pair.workbook -and $Pair.workbook.status -ceq 'Inconclusive') -or
        ($null -ne $Pair.exclusiveFile -and $Pair.exclusiveFile.status -cne 'Observed') -or
        ($null -ne $Pair.conflictFile -and $Pair.conflictFile.status -cne 'Observed')
    $investigationIncomplete=$false
    if($Pair.scanInvestigationDecision){$investigationIncomplete=@(Get-BcScanIncompleteMessages $Pair).Count -gt 0}
    $contentKind=if($null -ne $Pair.file){$Pair.file.ContentKind}
        elseif($null -ne $Pair.exclusiveFile){$Pair.exclusiveFile.contentKind}
        elseif($null -ne $Pair.conflictFile){$Pair.conflictFile.contentKind}
        elseif($category -ceq 'Directory' -or ($category -cin @('OnlyA','OnlyB') -and (($a.Count -eq 1 -and $a[0].Kind -ceq 'Directory') -or ($b.Count -eq 1 -and $b[0].Kind -ceq 'Directory')))){'Directory'}
        else{'Unclassified'}
    $sizeA=$null;$sizeB=$null
    if($null -ne $Pair.file){$sizeA=$Pair.file.SizeA;$sizeB=$Pair.file.SizeB}
    foreach($single in @($Pair.exclusiveFile,$Pair.conflictFile)){
        if($null -ne $single -and $single.status -ceq 'Observed'){
            if($single.side -ceq 'A'){$sizeA=$single.size}else{$sizeB=$single.size}
        }
    }
    $folder=$false
    foreach($entry in $a){if($entry.Kind -ceq 'Directory'){$folder=$true;break}}
    if(-not $folder){foreach($entry in $b){if($entry.Kind -ceq 'Directory'){$folder=$true;break}}}
    $investigation=if($Pair.scanSelection -ceq 'Indeterminate'){'Indeterminate'}elseif($Pair.scanInvestigationDecision){$Pair.scanInvestigationDecision}else{$null}
    [pscustomobject]@{scanInvestigation=$investigation;investigationIncomplete=$investigationIncomplete;scanCorrespondence=$(if($investigation){Get-BcScanCorrespondenceSummary $Pair});path=$path;alternatePath=$other;category=$category;contentKind=$contentKind;incomplete=[bool]$incomplete;sizeA=$sizeA;sizeB=$sizeB;hasDirectory=$folder;definitionReview=$(if($Pair.scanReview){$Pair.scanReview.priority}elseif($Pair.package.scanReview){$Pair.package.scanReview.priority}elseif($Pair.package.definitionReview){$Pair.package.definitionReview.priority}else{$Pair.file.FileReview})}
}
# Internal only: prepare one JSON payload in its producing runspace. The
# coordinator receives a compact envelope, never retains both object graph
# and JSON in the queue, and writes in exact plan order.
function ConvertTo-BcSerializedPair {
    param($Pair,[Threading.CancellationToken]$CancellationToken,$PreparedIndex,$SpoolContext)
    $CancellationToken.ThrowIfCancellationRequested()
    $projectionClock=[Diagnostics.Stopwatch]::StartNew()
    $index=if($null -ne $PreparedIndex){$PreparedIndex}else{Get-BcEvidenceIndexRow $Pair}
    $issue=$null
    if($index.incomplete){$issue=[pscustomobject]@{path=$index.path;condition=$Pair.identity.Condition;binary=$Pair.file.BinaryStatus;text=$Pair.file.TextStatus;inline=$Pair.file.Diff.InlineStatus;package=$Pair.package.status;xml=$Pair.xmlStructure.status;exclusive=$Pair.exclusiveFile.status;conflict=$Pair.conflictFile.status;diagnostic=@($(if($null -eq $Pair.package){$Pair.file.Diagnostic}),$Pair.package.diagnostic,$Pair.xmlStructure.diagnostic,$Pair.workbook.diagnostic,$Pair.exclusiveFile.diagnostic,$Pair.conflictFile.diagnostic,$Pair.scanDiagnostic | Where-Object {$_}) -join '; '}}
    if($issue){
        $issue | Add-Member -NotePropertyName details -NotePropertyValue @(Get-BcIncompletePackageMessages $Pair.package)
        $memberDiagnostics=@(Get-BcIncompleteMemberDiagnostics $Pair.package $index.path)
        if($null -eq $Pair.package){
            foreach($engine in @('file','xmlStructure','workbook','exclusiveFile','conflictFile')){
                $e=$Pair.$engine
                if($null -eq $e){continue}
                if($engine -ceq 'file'){
                    if($e.BinaryStatus -cne 'Inconclusive' -and $e.TextStatus -cne 'Inconclusive'){continue}
                }elseif($e.status -cne 'Inconclusive'){continue}
                foreach($cause in @(Get-BcIncompleteCauseRows ([pscustomobject]@{diagnostic=$e.diagnostic}) $index.path $index.contentKind)){
                    $memberDiagnostics+=@(New-BcMemberDiagnostic $null $(if($e.side){$e.side}else{'A/B'}) $engine $cause $e.diagnostic)
                }
            }
        }elseif($memberDiagnostics.Count -eq 0){
            foreach($cause in @(Get-BcIncompleteCauseRows ([pscustomobject]@{diagnostic=$Pair.package.diagnostic}) $index.path 'Zip')){
                $memberDiagnostics+=@(New-BcMemberDiagnostic $null 'A/B' 'package' $cause $Pair.package.diagnostic)
            }
        }
        $issue | Add-Member -NotePropertyName memberDiagnostics -NotePropertyValue $memberDiagnostics
    }
    $supplementary=@(Get-BcSupplementaryDiagnostics $Pair $index.path)
    $projectionClock.Stop()
    $CancellationToken.ThrowIfCancellationRequested()
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $spool=$null;$json=$null;$before=$null;$after=$null
    try{
        # Cheap directory/metadata-only pairs cannot contain dense evidence.
        # Avoid a leased spool open/close for these rows.
        $dense=$null -ne $Pair.package -or $null -ne $Pair.xmlStructure -or $null -ne $Pair.workbook -or
            $null -ne $Pair.file.Diff -or $null -ne $Pair.file.LiteralPreview -or
            $null -ne $Pair.exclusiveFile.preview -or $null -ne $Pair.exclusiveFile.packagePreview -or
            $null -ne $Pair.exclusiveFile.workbookPreview -or $null -ne $Pair.exclusiveFile.imagePreview
        if($dense){$before=[CentralBC.Comparator.WorkerCapacity]::SampleMemory()}
        if($null -ne $SpoolContext -and $dense){
            $spool=New-BcPairWireSpool $Pair $CancellationToken $SpoolContext
            $wire=[pscustomobject]@{nativeFragments=0;nativeChars=0;nativeOutcome='IncrementalSpool'}
        }else{$wire=ConvertTo-BcPairWireJson $Pair $CancellationToken;$json=$wire.json}
        $clock.Stop()
        if($dense){$after=[CentralBC.Comparator.WorkerCapacity]::SampleMemory()}
        $CancellationToken.ThrowIfCancellationRequested()
        [pscustomobject]@{event='Pair';provisional=$true;index=$index;json=$json;spool=$spool;serializationMemoryBefore=$before;serializationMemoryAfter=$after;serializationMs=$clock.Elapsed.TotalMilliseconds;projectionMs=$projectionClock.Elapsed.TotalMilliseconds;nativeFragments=$wire.nativeFragments;nativeChars=$wire.nativeChars;nativeOutcome=$wire.nativeOutcome;condition=$Pair.identity.Condition;packageCondition=$Pair.package.packageCondition;issue=$issue;supplementary=$supplementary}
    }catch{
        $cause=$_.Exception
        if($null -ne $spool){try{$spool.Dispose()}catch{}}
        $failure=[InvalidOperationException]::new(('Serialization failed for {0}: {1}' -f $index.path,$cause.Message),$cause)
        $failure.Data['BcFailurePath']=$index.path
        $failure.Data['BcFailurePhase']='Serialization'
        if($before){$failure.Data['BcSerializationMemoryBefore']=$before}
        try{$failure.Data['BcSerializationMemoryAfter']=[CentralBC.Comparator.WorkerCapacity]::SampleMemory()}catch{}
        throw $failure
    }
}
function Test-BcManagedMemoryFailure([Exception]$Exception){
    while($null -ne $Exception){
        if($Exception -is [OutOfMemoryException]){return $true}
        $Exception=$Exception.InnerException
    }
    return $false
}
function New-BcMemoryDiagnosticPair($Identity,[CentralBC.Comparator.PairEvidence]$Evidence){
    if($Identity.Condition -cne 'PairedFile' -or $Evidence.TextStatus -cne 'Inconclusive'){throw 'Invalid diagnostic recovery evidence.'}
    [pscustomobject]@{contractVersion=1;event='Pair';provisional=$true;identity=$Identity;file=$Evidence;package=$null;xmlStructure=$null;exclusiveFile=$null;conflictFile=$null;workbook=$null}
}
function Get-BcPlanItemObservation {
    param($ia,$ib,$item,[int]$MaxCaptureBytes,[int]$MaxLines,[long]$MaxCells,
          [Threading.CancellationToken]$CancellationToken,[System.Collections.IDictionary]$StageTimings,[hashtable]$PackageLimits=@{},[bool]$SerializePair=$false,$PreparedCapture=$null,$SpoolContext=$null,[bool]$RecoverMemoryDiagnostic=$false,[bool]$IsolateZip=$false,[bool]$RetryZip=$false,[Collections.IDictionary]$ScanScope)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    if($null -eq $StageTimings){$StageTimings=New-BcPairStageTimings}
    $eligibleZip=Test-BcIsolatedZipItem $item
    # In retry mode, ZIP serialization stays within the producer boundary.
    # This avoids retrying while the ordered coordinator holds the failed
    # package graph. Other items keep their selected placement.
    if($RetryZip -and $eligibleZip){$SerializePair=$true}
    try{
        if($IsolateZip -and $eligibleZip){
            Invoke-BcIsolatedPairObservation $ia $ib $item $MaxCaptureBytes $MaxLines $MaxCells $CancellationToken $StageTimings $PackageLimits $SpoolContext $ScanScope
        }else{Get-BcPlanItemObservationCore $ia $ib $item $MaxCaptureBytes $MaxLines $MaxCells $CancellationToken $StageTimings $PackageLimits $SerializePair $PreparedCapture $SpoolContext $ScanScope}
    }catch{
        $CancellationToken.ThrowIfCancellationRequested()
        # Retry at most once, and only in a fresh pinned child. Never retry
        # I/O/integrity/serialization contract failures or uncertain memory.
        $failure=$_.Exception
        if($RetryZip -and $eligibleZip -and $null -ne $SpoolContext -and
           (Test-BcManagedMemoryFailure $failure) -and [CentralBC.Comparator.WorkerCapacity]::AdmissionAvailableBytes() -ge 1GB){
            $PreparedCapture=$null
            $StageTimings['isolatedRetryAttempts']++
            try{
                $retried=Invoke-BcIsolatedPairObservation $ia $ib $item $MaxCaptureBytes $MaxLines $MaxCells $CancellationToken $StageTimings $PackageLimits $SpoolContext $ScanScope
                if($null -eq $retried -or $null -eq $retried.pair){throw 'Missing isolated retry result.'}
                $StageTimings['isolatedRetryTransported']++
                if($retried.inconclusive -eq 0){$StageTimings['isolatedRetryComplete']++}
                $retried.elapsedItemMs=$clock.Elapsed.TotalMilliseconds
                return $retried
            }catch{
                $CancellationToken.ThrowIfCancellationRequested()
                $failure=$_.Exception
                if(-not (Test-BcManagedMemoryFailure $failure)){
                    $failure.Data['BcFailurePath']=$item.A[0].RelativePath
                    $failure.Data['BcFailurePhase']='IsolatedRetry'
                    throw
                }
            }
        }
        # Optional binary-only diagnostic recovery is not a successful retry.
        if(-not $RecoverMemoryDiagnostic -or $null -eq $SpoolContext -or $item.Condition -cne 'PairedFile' -or
           -not (Test-BcManagedMemoryFailure $failure) -or [CentralBC.Comparator.WorkerCapacity]::AdmissionAvailableBytes() -lt 512MB){
            # Preserve the original exception chain, including typed OOM and
            # existing serialization phase metadata. Annotate only if absent.
            $entry=if($item.A.Count){$item.A[0]}elseif($item.B.Count){$item.B[0]}else{$null}
            if($entry -and -not $failure.Data.Contains('BcFailurePath')){$failure.Data['BcFailurePath']=$entry.RelativePath}
            if(-not $failure.Data.Contains('BcFailurePhase')){$failure.Data['BcFailurePhase']='Observation'}
            throw $failure
        }
        $PreparedCapture=$null
        $mark=$clock.Elapsed.TotalMilliseconds
        $evidence=[CentralBC.Comparator.PairCoordinator]::RecoverBinaryOnly($ia,$ib,$item,$CancellationToken)
        $CancellationToken.ThrowIfCancellationRequested()
        if($evidence.BinaryStatus -ceq 'Inconclusive'){
            $aborted=[InvalidOperationException]::new('Memory recovery could not re-establish stable binary evidence; discard attempt.',$failure)
            $aborted.Data['BcFailurePath']=$item.A[0].RelativePath
            $aborted.Data['BcFailurePhase']='MemoryRecovery'
            throw $aborted
        }
        $event=New-BcMemoryDiagnosticPair $item $evidence
        if($SerializePair){$event=ConvertTo-BcSerializedPair $event $CancellationToken $null $SpoolContext}
        $StageTimings['memoryRecoveryMs']+=($clock.Elapsed.TotalMilliseconds-$mark)
        $StageTimings['memoryRecoveredPairs']++
        [pscustomobject]@{pair=$event;observed=@(
            [pscustomobject]@{path=$evidence.RelativePath;side='A';sha256=$evidence.Sha256A;metadata=$item.A[0]}
            [pscustomobject]@{path=$evidence.RelativePath;side='B';sha256=$evidence.Sha256B;metadata=$item.B[0]}
        );inconclusive=1;pairedObserved=1;exclusiveObserved=0;conflictObserved=0;stageTimings=$StageTimings;elapsedItemMs=$clock.Elapsed.TotalMilliseconds}
    }
}
function Get-BcPlanItemObservationCore {
    param($ia,$ib,$item,[int]$MaxCaptureBytes,[int]$MaxLines,[long]$MaxCells,
          [Threading.CancellationToken]$CancellationToken,[System.Collections.IDictionary]$StageTimings,[hashtable]$PackageLimits=@{},[bool]$SerializePair=$false,$PreparedCapture=$null,$SpoolContext=$null,[Collections.IDictionary]$ScanScope)
    $ErrorActionPreference='Stop'
    if($CancellationToken.IsCancellationRequested){return}
    if($PackageLimits.Count -eq 0){$PackageLimits=Get-BcPackageLimitDefaults}
    $clock=[Diagnostics.Stopwatch]::StartNew();$preparedElapsed=0.0
    if($null -eq $StageTimings){$stageTimings=New-BcPairStageTimings}
    $observed=New-Object 'System.Collections.Generic.List[object]'
    $inconclusive=0;$pairedObserved=0;$exclusiveObserved=0;$conflictObserved=0
    $evidence=$null;$internal=$null;$xml=$null;$exclusive=$null;$conflict=$null;$workbook=$null
    $zipScope=$null;$zipSelectionRequired=$false;$scanSelection=$null;$scanDiagnostic=$null;$scanInvestigationDecision=$null
    if($null -ne $ScanScope -and $item.Condition -cin @('PairedFile','OnlyA','OnlyB')){
        . (Join-Path $PSScriptRoot 'scan-scope.ps1')
        $scopeEntry=if($item.A.Length){$item.A[0]}else{$item.B[0]}
        if($scopeEntry.Kind -ceq 'File' -and [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($scopeEntry.RelativePath)){
            $formatPolicy=New-BcScanFormatPolicy $ScanScope
            $zipSelectionRequired=$ScanScope.ComponentOperator -ne 'All' -or (Test-BcScanInvestigationActive $ScanScope) -or (Get-BcScanFileDecision $formatPolicy $scopeEntry.RelativePath) -ceq 'NeedsClassification'
            if($zipSelectionRequired -or ($item.Condition -ceq 'PairedFile' -and ($ScanScope.ReviewVersion -ceq 'Disregard' -or $ScanScope.ReviewEol -ceq 'Disregard'))){$zipScope=$ScanScope}
        }
    }
    if($item.Condition -ceq 'PairedFile'){
        if($null -ne $PreparedCapture){
            $captured=$PreparedCapture.captured
            $stageTimings['captureAndShaMs']+=$PreparedCapture.captureMs
            $stageTimings['admissionProfileMs']+=$PreparedCapture.profileMs
            $preparedElapsed=$PreparedCapture.captureMs+$PreparedCapture.profileMs
            $PreparedCapture=$null
        }else{
            $mark=$clock.Elapsed.TotalMilliseconds
            $captured=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$item,$MaxCaptureBytes,$CancellationToken)
            $stageTimings['captureAndShaMs']+=$clock.Elapsed.TotalMilliseconds-$mark
        }
        foreach($read in @($captured.Left,$captured.Right)){
            $stageTimings['sourceStreamReadMs']+=$read.StreamReadMs;$stageTimings['sourceShaMs']+=$read.ShaMs;$stageTimings['sourceCaptureCopyMs']+=$read.CaptureCopyMs
        }
        if($CancellationToken.IsCancellationRequested){return}
        $mark=$clock.Elapsed.TotalMilliseconds
        try{
            if($null -ne $SpoolContext){$evidence=[CentralBC.Comparator.PairCoordinator]::CompareCapturedForSpool($captured,$MaxCaptureBytes,$MaxLines,$MaxCells,$CancellationToken)}
            else{$evidence=[CentralBC.Comparator.PairCoordinator]::CompareCaptured($captured,$MaxCaptureBytes,$MaxLines,$MaxCells,$CancellationToken)}
        }catch{
            if($CancellationToken.IsCancellationRequested){return}
            throw
        }finally{$stageTimings['fileComparisonMs']+=$clock.Elapsed.TotalMilliseconds-$mark}
        if(($evidence.BinaryStatus -ceq 'Different' -or ($zipSelectionRequired -and $evidence.BinaryStatus -ceq 'Equal')) -and [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($evidence.RelativePath)){
            $mark=$clock.Elapsed.TotalMilliseconds
            try{$internal=Compare-BcCapturedPackage -Captured $captured -MaxCaptureBytes $MaxCaptureBytes -MaxEntries $PackageLimits.MaxZipEntries -MaxNestedZipDepth $PackageLimits.MaxNestedZipDepth -MaxEntryBytes $PackageLimits.MaxZipEntryBytes -MaxTotalBytes $PackageLimits.MaxZipTotalBytes -MaxXmlBytes $PackageLimits.MaxXmlBytes -MaxXmlCharacters $PackageLimits.MaxXmlCharacters -MaxXmlNodes $PackageLimits.MaxXmlNodes -MaxHistoryRecords $PackageLimits.MaxHistoryRecords -MaxHistoryXmlCharacters $PackageLimits.MaxHistoryXmlCharacters -MaxResultRows $PackageLimits.MaxPackageRows -MaxLines $MaxLines -MaxCells $MaxCells -CancellationToken $CancellationToken -StageTimings $stageTimings -CompactSpool:($null -ne $SpoolContext) -ScanScope $zipScope}
            finally{$stageTimings['packageTotalMs']+=$clock.Elapsed.TotalMilliseconds-$mark}
        }
        if($evidence.BinaryStatus -ceq 'Different' -and ($evidence.ContentKind -ceq 'SvgXml' -or [CentralBC.Comparator.ContentPolicy]::IsXmlCandidate($evidence.RelativePath))){
            $mark=$clock.Elapsed.TotalMilliseconds
            try{
                $xml=Compare-BcCapturedXml -A $captured.Left.Bytes -B $captured.Right.Bytes -RelativePath $evidence.RelativePath -MaxCharacters $PackageLimits.MaxXmlCharacters -MaxBytes $PackageLimits.MaxXmlBytes -MaxNodes $PackageLimits.MaxXmlNodes -CancellationToken $CancellationToken -BoundedSpool:($null -ne $SpoolContext)
                if($xml.PSObject.Properties['bcRetainedEstimateBytes']){$xml.PSObject.Properties.Remove('bcRetainedEstimateBytes')}
            }
            finally{$stageTimings['standaloneXmlParseAndDiffMs']+=$clock.Elapsed.TotalMilliseconds-$mark}
        }
        if($CancellationToken.IsCancellationRequested){return}
        if($evidence.BinaryStatus -cne 'Inconclusive'){
            $observed.Add([pscustomobject]@{path=$evidence.RelativePath;side='A';sha256=$evidence.Sha256A;metadata=$item.A[0]})
            $observed.Add([pscustomobject]@{path=$evidence.RelativePath;side='B';sha256=$evidence.Sha256B;metadata=$item.B[0]})
            $pairedObserved++
        }
        if($evidence.BinaryStatus -ceq 'Different' -and [IO.Path]::GetExtension($evidence.RelativePath) -iin @('.xls','.xlsx')){
            $workbook=Compare-BcCapturedWorkbook -Path $evidence.RelativePath -A $captured.Left.Bytes -B $captured.Right.Bytes -Limits $PackageLimits -CancellationToken $CancellationToken
        }
        # The observed hash/metadata and evidence are retained; neither original
        # capture nor the last raw reader belongs to the serializable Pair graph.
        $captured=$null;$read=$null;$PreparedCapture=$null
        if($evidence.BinaryStatus -ceq 'Inconclusive' -or $evidence.TextStatus -ceq 'Inconclusive' -or
           ($null -ne $internal -and $internal.status -cne 'ObservedInternalBytes') -or
           ($null -ne $xml -and $xml.status -ceq 'Inconclusive') -or
           ($null -ne $workbook -and $workbook.status -ceq 'Inconclusive')){$inconclusive++}
    }elseif($item.Condition -cin @('OnlyA','OnlyB','TypeConflict')){
        $side=if($item.Condition -ceq 'OnlyA' -or ($item.Condition -ceq 'TypeConflict' -and $item.A[0].Kind -ceq 'File')){'A'}else{'B'}
        $inventory=if($side -ceq 'A'){$ia}else{$ib}
        $entry=if($side -ceq 'A'){$item.A[0]}else{$item.B[0]}
        if($entry.Kind -ceq 'File'){
            $mark=$clock.Elapsed.TotalMilliseconds
            # Optional text preview is captured in the same hashed read. Bound
            # supplementary evidence independently of large pairwise budgets.
            $previewCandidate=$item.Condition -cin @('OnlyA','OnlyB') -and ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate($entry.RelativePath) -or [CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($entry.RelativePath))
            $zipPreviewCandidate=$item.Condition -cin @('OnlyA','OnlyB') -and [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($entry.RelativePath)
            $workbookPreviewCandidate=$item.Condition -cin @('OnlyA','OnlyB') -and [IO.Path]::GetExtension($entry.RelativePath) -iin @('.xls','.xlsx')
            $imagePreviewCandidate=$item.Condition -cin @('OnlyA','OnlyB') -and [CentralBC.Comparator.RasterPreview]::IsCandidate($entry.RelativePath)
            $previewBytes=[Math]::Min($MaxCaptureBytes,8388608)
            if($null -ne $zipScope){$previewBytes=$MaxCaptureBytes}
            if($imagePreviewCandidate){$previewBytes=[Math]::Min($previewBytes,4194304)}
            $previewLines=[Math]::Min($MaxLines,50000)
            $read=[CentralBC.Comparator.ReadOnlyFiles]::Read([IO.Path]::Combine($inventory.Root,$entry.RelativePath),$previewBytes,($previewCandidate -or $zipPreviewCandidate -or $workbookPreviewCandidate -or $imagePreviewCandidate),$inventory.Root,$inventory.RootIdentity,$CancellationToken)
            $stageTimings['exclusiveReadAndShaMs']+=$clock.Elapsed.TotalMilliseconds-$mark
            $stageTimings['sourceStreamReadMs']+=$read.StreamReadMs;$stageTimings['sourceShaMs']+=$read.ShaMs
            if($CancellationToken.IsCancellationRequested){return}
            $ok=$read.Status -ceq 'Observed' -and [CentralBC.Comparator.ConsistencyComparison]::SameMetadata($entry,$read.ObservedMetadata)
            $exclusive=[pscustomobject]@{side=$side;path=$entry.RelativePath;contentKind=[CentralBC.Comparator.ContentPolicy]::Kind($entry.RelativePath);status=$(if($ok){'Observed'}else{'Inconclusive'});sha256=$(if($ok){$read.Sha256});size=$(if($ok){$read.Size});diagnostic=$(if(-not $ok){'Exclusive file not stable: '+$read.Diagnostic})}
            if($ok -and $previewCandidate){
                $preview=New-BcExclusiveTextPreview $read.Bytes $read.Size $side $previewBytes $previewLines $CancellationToken
                $exclusive|Add-Member -NotePropertyName preview -NotePropertyValue $preview
            }
            if($ok -and $imagePreviewCandidate){
                $image=[CentralBC.Comparator.RasterPreview]::Capture($read.Bytes,$side,$previewBytes,$CancellationToken)
                $exclusive|Add-Member -NotePropertyName imagePreview -NotePropertyValue $image
            }
            if($ok -and $zipPreviewCandidate){
                if($read.CaptureStatus -ceq 'Captured'){
                    $capture=[pscustomobject]@{Evidence=[pscustomobject]@{BinaryStatus='Exclusive';RelativePath=$entry.RelativePath};Left=$(if($side -ceq 'A'){$read});Right=$(if($side -ceq 'B'){$read})}
                    $zipLimits=@{MaxEntries=[Math]::Min($PackageLimits.MaxZipEntries,2000);MaxEntryBytes=[Math]::Min($PackageLimits.MaxZipEntryBytes,33554432);MaxTotalBytes=[Math]::Min($PackageLimits.MaxZipTotalBytes,67108864);MaxXmlBytes=[Math]::Min($PackageLimits.MaxXmlBytes,8388608);MaxXmlCharacters=[Math]::Min($PackageLimits.MaxXmlCharacters,8388608);MaxXmlNodes=[Math]::Min($PackageLimits.MaxXmlNodes,100000);MaxHistoryRecords=[Math]::Min($PackageLimits.MaxHistoryRecords,20000);MaxLines=$previewLines;MaxResultRows=[Math]::Min($PackageLimits.MaxPackageRows,50000);MaxNestedZipDepth=[Math]::Min($PackageLimits.MaxNestedZipDepth,3)}
                    if($null -ne $zipScope){
                        $zipLimits=@{MaxEntries=$PackageLimits.MaxZipEntries;MaxEntryBytes=$PackageLimits.MaxZipEntryBytes;MaxTotalBytes=$PackageLimits.MaxZipTotalBytes;MaxXmlBytes=$PackageLimits.MaxXmlBytes;MaxXmlCharacters=$PackageLimits.MaxXmlCharacters;MaxXmlNodes=$PackageLimits.MaxXmlNodes;MaxHistoryRecords=$PackageLimits.MaxHistoryRecords;MaxHistoryXmlCharacters=$PackageLimits.MaxHistoryXmlCharacters;MaxLines=$MaxLines;MaxResultRows=$PackageLimits.MaxPackageRows;MaxNestedZipDepth=$PackageLimits.MaxNestedZipDepth}
                    }
                    $zipPreview=Compare-BcCapturedPackage -Captured $capture -ExclusiveSide $side -MaxCaptureBytes $previewBytes -MaxCells $MaxCells -CancellationToken $CancellationToken -StageTimings $stageTimings -ScanScope $zipScope @zipLimits
                    $exclusive|Add-Member -NotePropertyName packagePreview -NotePropertyValue $zipPreview
                }else{
                    $exclusive|Add-Member -NotePropertyName preview -NotePropertyValue ([pscustomobject]@{status='Unavailable';side=$side;diagnostic=('ZIP preview capture limit exceeded. Observed={0}; Limit={1}.' -f $read.Size,$previewBytes)})
                }
            }
            if($ok -and $workbookPreviewCandidate){
                $limits=@{MaxZipEntries=[Math]::Min($PackageLimits.MaxZipEntries,2000);MaxZipEntryBytes=[Math]::Min($PackageLimits.MaxZipEntryBytes,33554432);MaxZipTotalBytes=[Math]::Min($PackageLimits.MaxZipTotalBytes,67108864);MaxXmlBytes=[Math]::Min($PackageLimits.MaxXmlBytes,8388608);MaxXmlCharacters=[Math]::Min($PackageLimits.MaxXmlCharacters,8388608);MaxPackageRows=[Math]::Min($PackageLimits.MaxPackageRows,50000);ZipBudget=$null}
                $preview=Compare-BcCapturedWorkbook -Path $entry.RelativePath -A $(if($side -ceq 'A'){,$read.Bytes}) -B $(if($side -ceq 'B'){,$read.Bytes}) -Limits $limits -CancellationToken $CancellationToken -ExclusiveSide $side
                $exclusive|Add-Member -NotePropertyName workbookPreview -NotePropertyValue $preview
            }
            if($ok){
                $observed.Add([pscustomobject]@{path=$entry.RelativePath;side=$side;sha256=$read.Sha256;metadata=$entry})
                if($item.Condition -ceq 'TypeConflict'){$conflictObserved++}else{$exclusiveObserved++}
            }else{$inconclusive++}
            if($item.Condition -ceq 'TypeConflict'){$conflict=$exclusive;$exclusive=$null}
            $read=$null;$capture=$null
        }
    }elseif($item.Condition -cin @('AmbiguousPath','InconclusiveCoverage')){$inconclusive++}
    if($CancellationToken.IsCancellationRequested){return}
    $event=[pscustomobject]@{contractVersion=1;event='Pair';provisional=$true;identity=$item;file=$evidence;package=$internal;xmlStructure=$xml;exclusiveFile=$exclusive;conflictFile=$conflict;workbook=$workbook}
    if($ScanScope.ReviewEol -ceq 'Disregard' -and $null -ne $evidence -and $evidence.BinaryStatus -ceq 'Different' -and $evidence.TextStatus -cne 'Inconclusive' -and $evidence.FileReview -ceq 'ReviewIdeal' -and $evidence.HasEolConventionOnly() -and $null -eq $internal -and ($null -eq $xml -or $xml.status -cne 'Inconclusive')){
        $event|Add-Member -NotePropertyName scanReview -NotePropertyValue ([pscustomobject]@{priority='ReviewRecommendedEol';version=$false;eol=$true;originalPriority=$evidence.FileReview})
    }
    if($zipSelectionRequired -or $null -ne $internal -and $null -ne $zipScope){
        $packageEvidence=if($internal){$internal}else{$exclusive.packagePreview}
        $scanInvestigationDecision=$packageEvidence.scanInvestigationDecision
        if(-not $scanInvestigationDecision -and (Test-BcScanInvestigationActive $ScanScope)){
            $scanInvestigationDecision=if($null -eq $packageEvidence -or $packageEvidence.status -ne 'ObservedInternalBytes'){'Indeterminate'}else{'NotApplicable'}
        }
        $scanSelection=if($packageEvidence.scanSelection){$packageEvidence.scanSelection}else{'Indeterminate'}
        if($scanSelection -ceq 'Indeterminate'){
            $scanDiagnostic=if($packageEvidence.diagnostic){$packageEvidence.diagnostic}else{'Structural ZIP classification unavailable within capture or integrity limits.'}
            if($inconclusive -eq 0){$inconclusive++}
        }
        $event|Add-Member -NotePropertyName scanSelection -NotePropertyValue $scanSelection
        if($scanInvestigationDecision){$event|Add-Member -NotePropertyName scanInvestigationDecision -NotePropertyValue $scanInvestigationDecision}
        if($scanDiagnostic){$event|Add-Member -NotePropertyName scanDiagnostic -NotePropertyValue $scanDiagnostic}
    }
    if($SerializePair){
        if($CancellationToken.IsCancellationRequested){return}
        try{$event=ConvertTo-BcSerializedPair $event $CancellationToken $null $SpoolContext}catch{if($CancellationToken.IsCancellationRequested){return};throw}
    }
    [pscustomobject]@{pair=$event;scanSelection=$scanSelection;scanInvestigationDecision=$scanInvestigationDecision;observed=$observed.ToArray();inconclusive=$inconclusive;
        pairedObserved=$pairedObserved;exclusiveObserved=$exclusiveObserved;conflictObserved=$conflictObserved;stageTimings=$stageTimings;elapsedItemMs=($clock.Elapsed.TotalMilliseconds+$preparedElapsed)}
}


# Compact, per-pair diagnostic projection. Only explicit engine signatures identify a limit.
# This is not a new comparison rule; the original diagnostic remains in the evidence.
function Get-BcIncompleteCauseRows {
    param($Issue,[string]$Path,[string]$ContentKind)
    $message=(@($Issue.diagnostic)+@($Issue.details) | Where-Object {$_}) -join '; '
    $patterns=[ordered]@{
        ProcessMemoryExhausted='ProcessMemoryExhausted:\s*managed memory failure'
        MaxCaptureBytes='MaxCaptureBytes:\s*(?:file capture limit exceeded|nested ZIP capture budget exceeded|original ZIP capture unavailable[^;]*LimitExceeded)'
        MaxZipEntries='MaxZipEntries:\s*(?:ZIP count over limit|cumulative nested ZIP entry budget exceeded)'
        MaxZipEntryBytes='MaxZipEntryBytes:\s*ZIP expansion limit exceeded'
        MaxZipTotalBytes='MaxZipTotalBytes:\s*(?:ZIP expansion limit exceeded|cumulative nested ZIP expansion budget exceeded)'
        MaxNestedZipDepth='MaxNestedZipDepth:\s*nested ZIP depth limit exceeded'
        MaxXmlBytes='MaxXmlBytes:\s*XML byte limit exceeded'
        MaxXmlCharacters='MaxXmlCharacters:\s*[^;]*(?:limit|budget) exceeded|MaxCharactersInDocument'
        MaxHistoryXmlCharacters='MaxHistoryXmlCharacters:\s*XML character limit exceeded'
        MaxXmlNodes='MaxXmlNodes:\s*XML structure limit exceeded'
        MaxCompactXmlEvidenceBytes='MaxCompactXmlEvidenceBytes:\s*retained XML evidence budget exceeded'
        MaxHistoryRecords='MaxHistoryRecords:\s*History record limit exceeded'
        MaxPackageRows='MaxPackageRows:\s*[^;]*(?:budget|limit) exceeded'
        MaxLines='Line limit exceeded\.'
        MaxCells='Diff work/trace limit exceeded'
        ZipIntegrity='Truncated ZIP|ZIP end record unavailable|Malformed central ZIP entry|Local/central ZIP (?:size or CRC |name )?disagreement|ZIP entry length or CRC-32 mismatch|Missing or ambiguous ZIP data descriptor|ZIP member hash changed between verified reads|Overlapping or unindexed local ZIP data|Unindexed ZIP payload|Invalid or inconsistent internal ZIP path/size|Duplicate ZIP entry'
        ZipUnsupported='Multi-disk ZIP unsupported|ZIP64 unsupported|Unsupported ZIP flags or compression|ZIP link/reparse entry rejected|Non-ASCII legacy ZIP filename unsupported'
        TextEncoding='Unsupported control character; textual interpretation inconclusive|Encoding round-trip mismatch'
        SourceConsistency='Metadata differs from initial inventory|File changed during reading|File grew during reading|Size changed before reading'
        SourceRead='Read failure\.'
        XmlSyntax='Unexpected end of XML element|Root element is missing|Unexpected end of file|There are multiple root elements|does not match the end tag'
        XmlDepth='XML structure depth limit exceeded \(fixed safety limit'
        XmlDtd='DTD is prohibited|DTD processing is prohibited|DTD processing is disabled|DTD.*prohibited in this XML document|DTD.*proibid'
    }
    $found=$false
    foreach($key in $patterns.Keys){
        $hits=[regex]::Matches($message,$patterns[$key],[Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if($hits.Count -eq 0){continue}
        $found=$true
        $observed=$null;$lower=$false
        foreach($hit in $hits){
            $tail=$message.Substring($hit.Index+$hit.Length,[Math]::Min(180,$message.Length-$hit.Index-$hit.Length))
            $number=[regex]::Match($tail,'^[^;:]*\bObserved( at least)?=(\d+)\s*;')
            if($number.Success){
                $value=[long]0
                if([long]::TryParse($number.Groups[2].Value,[ref]$value)){
                    if($null -eq $observed -or $value -gt $observed){$observed=$value;$lower=$number.Groups[1].Success}
                    elseif($value -eq $observed -and $number.Groups[1].Success){$lower=$true}
                }
            }
        }
        if($key -ceq 'MaxCaptureBytes'){
            foreach($hit in [regex]::Matches($message,'[AB]=(\d+) bytes \(LimitExceeded\)')){
                $value=[long]0
                if([long]::TryParse($hit.Groups[1].Value,[ref]$value) -and ($null -eq $observed -or $value -gt $observed)){$observed=$value;$lower=$false}
            }
        }
        [pscustomobject]@{Cause=$key;Path=$Path;ContentKind=$ContentKind;Observed=$observed;LowerBound=$lower}
    }
    if(-not $found){
        [pscustomobject]@{Cause='Unclassified';Path=$Path;ContentKind=$ContentKind;Observed=$null;LowerBound=$false}
    }
}

# The engine supplies numeric-only profiling fields. Keep these separate
# from Observed: a theoretical matrix size is not actual work consumed.
function Get-BcLimitDiagnosticProfile([string]$Message){
    $metrics=[ordered]@{}
    foreach($key in @('Limit','Observed','LinesA','LinesB','Prefix','Suffix','MiddleA','MiddleB','MatrixCells','MatchingPairs','SharedValues','MatchableA','MatchableB','DenseMaskWordsUpper','CompactA','CompactB','BlocksAttempted','WorkRemaining','RequiredWork','MaskEntries','BlockA','BlockB','BitWorkRemaining','BitRequiredWork','BitMaskEntries','BitBlockA','BitBlockB','Nodes','NodesA','NodesB','Elements','ElementsA','ElementsB','Attributes','AttributesA','AttributesB','Comments','CommentsA','CommentsB','TextUnits','TextUnitsA','TextUnitsB','Depth','DepthA','DepthB','RequiredRows','RemainingRows','RemainingContextRows','ChangedRows','EqualRows','ExtendedScoreWorkLimit','CheckpointRequiredBytes','CheckpointRequiredWork','CheckpointWorkConsumed','CheckpointCompactA','CheckpointCompactB','OriginalLinesA','OriginalLinesB','CompactPrefix','CompactSuffix')){
        $hit=[regex]::Match($Message,('(?:^|[.;\s])'+$key+'=(\d+)(?=[;\.\s]|$)'))
        if($hit.Success){
            [long]$number=0
            if([long]::TryParse($hit.Groups[1].Value,[ref]$number)){$metrics[$key]=$number}
        }
    }
    $hit=[regex]::Match($Message,'(?:^|;\s*)BlockingSide=(A/B|A|B)(?=[;\.]|$)')
    if($hit.Success){$metrics['BlockingSide']=$hit.Groups[1].Value}
    foreach($key in @('BitFallback','LastFallback')){
        $hit=[regex]::Match($Message,('(?:^|;\s*)'+$key+'=(PreparationBudget|NoReduction|CompactLcsBudgetOrMaskLimit|ScorePreparationBudget|ScoreProfileBudget|SparseScorePreparationBudget|SparseScoreMatchBudget|SparseScoreSearchBudget|SparseScoreOutputBudget|SparseMaskEntryLimit|MaskConstructionBudget|ScoreWordBudget|EqualBoundaryBudget|SingleRowBudget|SingleColumnBudget|SplitSelectionBudget|Unknown)(?=[;\.]|$)'))
        if($hit.Success){$metrics[$key]=$hit.Groups[1].Value}
    }
    $hit=[regex]::Match($Message,'(?:^|;\s*)BudgetScope=(MemberAlignment|PackageTree)(?=[;\.]|$)')
    if($hit.Success){$metrics['BudgetScope']=$hit.Groups[1].Value}
    $hit=[regex]::Match($Message,'(?:^|;\s*)CheckpointFallback=(CheckpointAdmission|CheckpointMemoryLimit|CheckpointWordLimit|CheckpointMaskLimit|NotAdmitted)(?=[;\.]|$)')
    if($hit.Success){$metrics['CheckpointFallback']=$hit.Groups[1].Value}
    if($metrics.Count){return [pscustomobject]$metrics}
    return $null
}
function New-BcMemberDiagnostic($Member,[string]$Side,[string]$Engine,$Cause,[string]$Message){
    $profile=Get-BcLimitDiagnosticProfile $Message
    if($Side -ceq 'A/B' -and $profile.BlockingSide){$Side=[string]$profile.BlockingSide}
    $scope=switch -CaseSensitive ($Cause.Cause){
        'MaxCells'{'MemberAlignment'}
        'MaxLines'{'MemberAlignment'}
        'MaxPackageRows'{'PackageTree'}
        'MaxZipTotalBytes'{'PackageTree'}
        'MaxZipEntries'{'PackageTree'}
        'MaxCompactXmlEvidenceBytes'{'PackageTree'}
        default{$null}
    }
    [pscustomobject]@{member=$Member;side=$Side;engine=$Engine;cause=$Cause.Cause;observed=$Cause.Observed;lowerBound=$Cause.LowerBound;budgetScope=$scope;profile=$profile;diagnostic=$Message}
}
# Independent structured metadata for every incomplete package member.
# The original per-file cause aggregation is intentionally unchanged.
function Get-BcIncompleteMemberDiagnostics($Package,[string]$Path,[string]$Prefix=''){
    if($null -eq $Package -or $Package.status -ceq 'ObservedInternalBytes'){return}
    foreach($entry in $Package.entries){
        $member=$Prefix+$entry.path
        foreach($engine in @('diff','xmlStructure','workbook','historyA','historyB')){
            $e=$entry.$engine
            if($engine -ceq 'workbook' -and $entry.condition -cin @('OnlyA','OnlyB')){continue}
            if($e.status -cne 'Inconclusive' -and -not ($engine -ceq 'diff' -and $entry.textStatus -ceq 'Inconclusive')){continue}
            $side=if($engine -ceq 'historyA'){'A'}elseif($engine -ceq 'historyB'){'B'}else{'A/B'}
            foreach($cause in @(Get-BcIncompleteCauseRows ([pscustomobject]@{diagnostic=$e.diagnostic}) $Path $entry.contentKind)){
                New-BcMemberDiagnostic $member $side $engine $cause $e.diagnostic
            }
        }
        if($entry.nestedPackage -and $entry.nestedPackage.status -cne 'ObservedInternalBytes' -and ($Package.exclusiveSide -or $entry.condition -ceq 'Different')){
            foreach($cause in @(Get-BcIncompleteCauseRows ([pscustomobject]@{diagnostic=$entry.nestedPackage.diagnostic}) $Path 'Zip')){
                New-BcMemberDiagnostic $member $(if($Package.exclusiveSide){$Package.exclusiveSide}else{'A/B'}) 'nestedPackage' $cause $entry.nestedPackage.diagnostic
            }
            Get-BcIncompleteMemberDiagnostics $entry.nestedPackage $Path ($member+'!/')
        }
    }
    foreach($side in @('A','B')){
        $d=$Package.('definition'+$side)
        foreach($engine in @('definition','inventory')){
            $e=if($engine -ceq 'definition'){$d}else{$d.inventory}
            if($e.status -cne 'Inconclusive'){continue}
            foreach($cause in @(Get-BcIncompleteCauseRows ([pscustomobject]@{diagnostic=$e.diagnostic}) $Path 'DeclaredText')){
                New-BcMemberDiagnostic ($Prefix+$d.entry) $side $engine $cause $e.diagnostic
            }
        }
    }
    if($Package.xmlStructure.status -ceq 'Inconclusive'){
        foreach($cause in @(Get-BcIncompleteCauseRows ([pscustomobject]@{diagnostic=$Package.xmlStructure.diagnostic}) $Path 'DeclaredText')){
            New-BcMemberDiagnostic ($Prefix+$Package.definitionA.entry) 'A/B' 'mainXml' $cause $Package.xmlStructure.diagnostic
        }
    }
}
# Read existing diagnostics only, including members omitted from the short package summary.
function Get-BcIncompletePackageMessages {
    param($Package,[string]$Prefix='')
    if($null -eq $Package -or $Package.status -ceq 'ObservedInternalBytes'){return}
    foreach($entry in @($Package.entries|Where-Object {$_})){
        $path=$Prefix+$entry.path
        if($entry.textStatus -ceq 'Inconclusive'){
            foreach($reason in @($entry.diff.diagnostic | Where-Object {$_})){ $path+': '+$reason }
        }
        foreach($name in @('xmlStructure','workbook','historyA','historyB')){
            $e=$entry.$name
            if($e.status -ceq 'Inconclusive' -and -not ($name -ceq 'workbook' -and $entry.condition -cin @('OnlyA','OnlyB'))){$path+' ['+$name+']: '+$e.diagnostic}
        }
        if($entry.nestedPackage -and $entry.nestedPackage.status -cne 'ObservedInternalBytes' -and ($Package.exclusiveSide -or $entry.condition -ceq 'Different')){
            $path+': '+$entry.nestedPackage.diagnostic
            Get-BcIncompletePackageMessages $entry.nestedPackage ($path+'!/')
        }
    }
    foreach($side in @('definitionA','definitionB')){
        $d=$Package.$side
        if($d.status -ceq 'Inconclusive'){$Prefix+$side+': '+$d.diagnostic}
        if($d.inventory.status -ceq 'Inconclusive'){$Prefix+$side+' inventory: '+$d.inventory.diagnostic}
    }
    if($Package.xmlStructure.status -ceq 'Inconclusive'){$Prefix+'XML: '+$Package.xmlStructure.diagnostic}
}

# Metadata-only technical events; never include text, formula or XML values.
function Get-BcSupplementaryDiagnostics($Pair,[string]$Path){
    if($Pair.scanInvestigationDecision){
        $messages=@(Get-BcScanIncompleteMessages $Pair)
        if($messages.Count){[pscustomobject]@{path=$Path;member=$null;kind='InvestigationCoverageIncomplete';decision=$Pair.scanInvestigationDecision;details=$messages}}
    }
    $plan=if($Pair.file -is [CentralBC.Comparator.PairEvidence]){$Pair.file.GetCompactRows()}else{$null}
    if($null -ne $plan){
        [pscustomobject]@{path=$Path;member=$null;kind='CompactTextEvidence';linesA=$plan.LinesA;linesB=$plan.LinesB;logicalRows=$plan.RowCount;changedRows=$plan.ChangedRows;runs=$plan.RunCount;indexBytes=$plan.IndexBytes;contextOverflowRows=$plan.ContextOverflowRows}
    }
    if($Pair.file.Diff.InlineStatus -ceq 'Inconclusive'){[pscustomobject]@{path=$Path;member=$null;kind='InlineLimit';architecturalWorkCeiling=4000000;detail='Full line diff retained.'}}
    if($Pair.file.LiteralPreview){[pscustomobject]@{path=$Path;member=$null;kind='LiteralPreviewWithoutAlignment';bytes=$Pair.file.LiteralPreview.CapturedBytes;linesA=$Pair.file.LiteralPreview.LineCountA;linesB=$Pair.file.LiteralPreview.LineCountB;maxLines=$Pair.file.LiteralPreview.MaxLines}}
    if($Pair.xmlStructure.doctypeIgnored){[pscustomobject]@{path=$Path;member=$null;kind='ExternalDoctypeIgnored';sideA=[bool]$Pair.xmlStructure.doctypeIgnored.A;sideB=[bool]$Pair.xmlStructure.doctypeIgnored.B}}
    $f=$Pair.exclusiveFile
    if($f.imagePreview -and $f.imagePreview.status -cne 'Captured'){[pscustomobject]@{path=$Path;member=$null;kind='ExclusiveImagePreviewUnavailable';side=$f.side;bytes=$f.size;maxBytes=$f.imagePreview.maxBytes;reason=$f.imagePreview.diagnostic}}
    if($f.preview.status -ceq 'Unavailable'){[pscustomobject]@{path=$Path;member=$null;kind='ExclusivePreviewUnavailable';side=$f.side;bytes=$f.size;maxBytes=$f.preview.maxBytes;maxLines=$f.preview.maxLines}}
    if($f.packagePreview -and $f.packagePreview.status -cne 'ObservedInternalBytes'){[pscustomobject]@{path=$Path;member=$null;kind='ExclusiveZipPreviewLimited';side=$f.side;status=$f.packagePreview.status}}
    if($f.workbookPreview -and ($f.workbookPreview.status -cne 'ObservedWorkbookFields' -or $f.workbookPreview.contentStatus -cne 'Observed')){[pscustomobject]@{path=$Path;member=$null;kind='ExclusiveWorkbookPreviewLimited';side=$f.side;status=$f.workbookPreview.status}}
    Get-BcSupplementaryPackageDiagnostics $Pair.package $Path
    Get-BcSupplementaryPackageDiagnostics $f.packagePreview $Path
}
function Get-BcSupplementaryPackageDiagnostics($Package,[string]$Path,[string]$Prefix=''){
    if($null -eq $Package){return}
    foreach($side in @('A','B')){
        $definition=$Package.('definition'+$side)
        if($definition.doctypeIgnored){[pscustomobject]@{path=$Path;member=($Prefix+$definition.entry);kind='ExternalDoctypeIgnored';side=$side}}
        if($definition.independentNodes -is [CentralBC.Comparator.XmlInventoryPages]){
            [pscustomobject]@{path=$Path;member=($Prefix+$definition.entry);kind='CompactXmlInventory';side=$side;nodes=$definition.independentNodes.Count;estimatedBytes=$definition.independentNodes.EstimatedBytes}
        }
    }
    foreach($entry in $Package.entries){
        $member=$Prefix+$entry.path
        if($entry.diff.rows -is [CentralBC.Comparator.CompactTextAlignment]){
            $plan=$entry.diff.rows
            [pscustomobject]@{path=$Path;member=$member;kind='CompactTextEvidence';linesA=$plan.LinesA;linesB=$plan.LinesB;logicalRows=$plan.RowCount;changedRows=$plan.ChangedRows;runs=$plan.RunCount;indexBytes=$plan.IndexBytes;contextOverflowRows=$plan.ContextOverflowRows}
        }
        if($entry.diff.inlineStatus -ceq 'Inconclusive'){[pscustomobject]@{path=$Path;member=$member;kind='InlineLimit';architecturalWorkCeiling=4000000;detail='Full line diff retained.'}}
        if($entry.imagePreview -and $entry.imagePreview.status -cne 'Captured'){[pscustomobject]@{path=$Path;member=$member;kind='ExclusiveImagePreviewUnavailable';side=$entry.imagePreview.side;bytes=$(if($entry.condition -ceq 'OnlyA'){$entry.sizeA}else{$entry.sizeB});maxBytes=$entry.imagePreview.maxBytes;reason=$entry.imagePreview.diagnostic}}
        if($entry.literalPreview){[pscustomobject]@{path=$Path;member=$member;kind='LiteralPreviewWithoutAlignment';bytes=$entry.literalPreview.CapturedBytes;linesA=$entry.literalPreview.LineCountA;linesB=$entry.literalPreview.LineCountB;maxLines=$entry.literalPreview.MaxLines}}
        if($entry.xmlStructure.doctypeIgnored -or $entry.historyA.doctypeIgnored -or $entry.historyB.doctypeIgnored){[pscustomobject]@{path=$Path;member=$member;kind='ExternalDoctypeIgnored';sideA=[bool]($entry.xmlStructure.doctypeIgnored.A -or $entry.historyA.doctypeIgnored);sideB=[bool]($entry.xmlStructure.doctypeIgnored.B -or $entry.historyB.doctypeIgnored)}}
        if($entry.preview.status -ceq 'Unavailable'){[pscustomobject]@{path=$Path;member=$member;kind='ExclusivePreviewUnavailable';side=$entry.preview.side;maxBytes=$entry.preview.maxBytes;maxLines=$entry.preview.maxLines}}
        if($entry.condition -cin @('OnlyA','OnlyB') -and $entry.workbook -and ($entry.workbook.status -cne 'ObservedWorkbookFields' -or $entry.workbook.contentStatus -cne 'Observed')){
            [pscustomobject]@{path=$Path;member=$member;kind='ExclusiveWorkbookPreviewLimited';side=$(if($entry.condition -ceq 'OnlyA'){'A'}else{'B'});status=$entry.workbook.status}
        }
        if($entry.nestedPackage){
            if($entry.condition -cin @('OnlyA','OnlyB') -and $entry.nestedPackage.status -cne 'ObservedInternalBytes'){[pscustomobject]@{path=$Path;member=$member;kind='ExclusiveNestedZipPreviewLimited';side=$(if($entry.condition -ceq 'OnlyA'){'A'}else{'B'});status=$entry.nestedPackage.status}}
            Get-BcSupplementaryPackageDiagnostics $entry.nestedPackage $Path ($member+'!/')
        }
    }
}
