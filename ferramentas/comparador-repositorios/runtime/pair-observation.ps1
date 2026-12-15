# One item, same implementation in sequential and concurrent execution.
# No persistence, progress UI, source mutation or cross-pair caching.
. (Join-Path $PSScriptRoot 'compare-package.ps1')
. (Join-Path $PSScriptRoot 'comparator-config.ps1')
function New-BcPairStageTimings {
    return [ordered]@{captureAndShaMs=0.0;sourceStreamReadMs=0.0;sourceShaMs=0.0;sourceCaptureCopyMs=0.0;fileComparisonMs=0.0;packageTotalMs=0.0;standaloneXmlParseAndDiffMs=0.0;exclusiveReadAndShaMs=0.0;
        zipOpenAndValidateMs=0.0;zipMemberReadCrcShaMs=0.0;zipReadAndDecompressMs=0.0;zipCrcMs=0.0;zipShaMs=0.0;zipVerifiedMemberBytes=[long]0;zipTextDiffMs=0.0;zipOtherXmlParseAndDiffMs=0.0;zipHistoryMs=0.0;
        definitionReadAndParseMs=0.0;definitionInventoryAndUuidMs=0.0;definitionStructuralDiffMs=0.0}
}
function Get-BcPlanItemObservation {
    param($ia,$ib,$item,[int]$MaxCaptureBytes,[int]$MaxLines,[long]$MaxCells,
          [Threading.CancellationToken]$CancellationToken,[System.Collections.IDictionary]$StageTimings,[hashtable]$PackageLimits=@{})
    $ErrorActionPreference='Stop'
    if($CancellationToken.IsCancellationRequested){return}
    if($PackageLimits.Count -eq 0){$PackageLimits=Get-BcPackageLimitDefaults}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    if($null -eq $StageTimings){$stageTimings=New-BcPairStageTimings}
    $observed=New-Object 'System.Collections.Generic.List[object]'
    $inconclusive=0;$pairedObserved=0;$exclusiveObserved=0;$conflictObserved=0
    $evidence=$null;$internal=$null;$xml=$null;$exclusive=$null;$conflict=$null
    if($item.Condition -ceq 'PairedFile'){
        $mark=$clock.Elapsed.TotalMilliseconds
        $captured=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$item,$MaxCaptureBytes,$CancellationToken)
        $stageTimings['captureAndShaMs']+=$clock.Elapsed.TotalMilliseconds-$mark
        foreach($read in @($captured.Left,$captured.Right)){
            $stageTimings['sourceStreamReadMs']+=$read.StreamReadMs;$stageTimings['sourceShaMs']+=$read.ShaMs;$stageTimings['sourceCaptureCopyMs']+=$read.CaptureCopyMs
        }
        if($CancellationToken.IsCancellationRequested){return}
        $mark=$clock.Elapsed.TotalMilliseconds
        try{
            $evidence=[CentralBC.Comparator.PairCoordinator]::CompareCaptured($captured,$MaxCaptureBytes,$MaxLines,$MaxCells,$CancellationToken)
        }catch{
            if($CancellationToken.IsCancellationRequested){return}
            throw
        }finally{$stageTimings['fileComparisonMs']+=$clock.Elapsed.TotalMilliseconds-$mark}
        if($evidence.BinaryStatus -ceq 'Different' -and [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($evidence.RelativePath)){
            $mark=$clock.Elapsed.TotalMilliseconds
            try{$internal=Compare-BcCapturedPackage -Captured $captured -MaxCaptureBytes $MaxCaptureBytes -MaxEntries $PackageLimits.MaxZipEntries -MaxEntryBytes $PackageLimits.MaxZipEntryBytes -MaxTotalBytes $PackageLimits.MaxZipTotalBytes -MaxXmlBytes $PackageLimits.MaxXmlBytes -MaxXmlCharacters $PackageLimits.MaxXmlCharacters -MaxXmlNodes $PackageLimits.MaxXmlNodes -MaxHistoryRecords $PackageLimits.MaxHistoryRecords -MaxResultRows $PackageLimits.MaxPackageRows -MaxLines $MaxLines -MaxCells $MaxCells -CancellationToken $CancellationToken -StageTimings $stageTimings}
            finally{$stageTimings['packageTotalMs']+=$clock.Elapsed.TotalMilliseconds-$mark}
        }
        if($evidence.BinaryStatus -ceq 'Different' -and [CentralBC.Comparator.ContentPolicy]::IsXmlCandidate($evidence.RelativePath)){
            $mark=$clock.Elapsed.TotalMilliseconds
            try{$xml=Compare-BcCapturedXml -A $captured.Left.Bytes -B $captured.Right.Bytes -MaxCharacters $PackageLimits.MaxXmlCharacters -MaxBytes $PackageLimits.MaxXmlBytes -MaxNodes $PackageLimits.MaxXmlNodes -CancellationToken $CancellationToken}
            finally{$stageTimings['standaloneXmlParseAndDiffMs']+=$clock.Elapsed.TotalMilliseconds-$mark}
        }
        if($CancellationToken.IsCancellationRequested){return}
        if($evidence.BinaryStatus -cne 'Inconclusive'){
            $observed.Add([pscustomobject]@{path=$evidence.RelativePath;side='A';sha256=$evidence.Sha256A;metadata=$item.A[0]})
            $observed.Add([pscustomobject]@{path=$evidence.RelativePath;side='B';sha256=$evidence.Sha256B;metadata=$item.B[0]})
            $pairedObserved++
        }
        $captured=$null
        if($evidence.BinaryStatus -ceq 'Inconclusive' -or $evidence.TextStatus -ceq 'Inconclusive' -or
           ($null -ne $internal -and $internal.status -cne 'ObservedInternalBytes') -or
           ($null -ne $xml -and $xml.status -ceq 'Inconclusive') -or
           ($null -ne $evidence.Diff -and $evidence.Diff.InlineStatus -ceq 'Inconclusive')){$inconclusive++}
    }elseif($item.Condition -cin @('OnlyA','OnlyB','TypeConflict')){
        $side=if($item.Condition -ceq 'OnlyA' -or ($item.Condition -ceq 'TypeConflict' -and $item.A[0].Kind -ceq 'File')){'A'}else{'B'}
        $inventory=if($side -ceq 'A'){$ia}else{$ib}
        $entry=if($side -ceq 'A'){$item.A[0]}else{$item.B[0]}
        if($entry.Kind -ceq 'File'){
            $mark=$clock.Elapsed.TotalMilliseconds
            $read=[CentralBC.Comparator.ReadOnlyFiles]::Read([IO.Path]::Combine($inventory.Root,$entry.RelativePath),0,$false,$inventory.Root,$inventory.RootIdentity,$CancellationToken)
            $stageTimings['exclusiveReadAndShaMs']+=$clock.Elapsed.TotalMilliseconds-$mark
            $stageTimings['sourceStreamReadMs']+=$read.StreamReadMs;$stageTimings['sourceShaMs']+=$read.ShaMs
            if($CancellationToken.IsCancellationRequested){return}
            $ok=$read.Status -ceq 'Observed' -and [CentralBC.Comparator.ConsistencyComparison]::SameMetadata($entry,$read.ObservedMetadata)
            $exclusive=[pscustomobject]@{side=$side;path=$entry.RelativePath;contentKind=[CentralBC.Comparator.ContentPolicy]::Kind($entry.RelativePath);status=$(if($ok){'Observed'}else{'Inconclusive'});sha256=$(if($ok){$read.Sha256});size=$(if($ok){$read.Size});diagnostic=$(if(-not $ok){'Exclusive file not stable: '+$read.Diagnostic})}
            if($ok){
                $observed.Add([pscustomobject]@{path=$entry.RelativePath;side=$side;sha256=$read.Sha256;metadata=$entry})
                if($item.Condition -ceq 'TypeConflict'){$conflictObserved++}else{$exclusiveObserved++}
            }else{$inconclusive++}
            if($item.Condition -ceq 'TypeConflict'){$conflict=$exclusive;$exclusive=$null}
        }
    }elseif($item.Condition -cin @('AmbiguousPath','InconclusiveCoverage')){$inconclusive++}
    if($CancellationToken.IsCancellationRequested){return}
    $event=[pscustomobject]@{contractVersion=1;event='Pair';provisional=$true;identity=$item;file=$evidence;package=$internal;xmlStructure=$xml;exclusiveFile=$exclusive;conflictFile=$conflict}
    [pscustomobject]@{pair=$event;observed=$observed.ToArray();inconclusive=$inconclusive;
        pairedObserved=$pairedObserved;exclusiveObserved=$exclusiveObserved;conflictObserved=$conflictObserved;stageTimings=$stageTimings}
}
