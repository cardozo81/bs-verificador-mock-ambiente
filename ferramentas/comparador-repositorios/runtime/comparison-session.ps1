# Internal experimental read-only session. Requires comparator types preloaded.
# Bounded RAM or explicitly selected leased temporary stream; no public CLI.
. (Join-Path $PSScriptRoot 'observe-repositories.ps1')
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
    $incomplete=$category -ceq 'Inconclusive' -or
        ($null -ne $Pair.file -and ($Pair.file.TextStatus -ceq 'Inconclusive' -or ($null -ne $Pair.file.Diff -and $Pair.file.Diff.InlineStatus -ceq 'Inconclusive'))) -or
        ($null -ne $Pair.package -and $Pair.package.status -cne 'ObservedInternalBytes') -or
        ($null -ne $Pair.xmlStructure -and $Pair.xmlStructure.status -ceq 'Inconclusive') -or
        ($null -ne $Pair.exclusiveFile -and $Pair.exclusiveFile.status -cne 'Observed') -or
        ($null -ne $Pair.conflictFile -and $Pair.conflictFile.status -cne 'Observed')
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
    $folder=@(($a+$b)|Where-Object {$_.Kind -ceq 'Directory'}).Count -gt 0
    [pscustomobject]@{path=$path;alternatePath=$other;category=$category;contentKind=$contentKind;incomplete=[bool]$incomplete;sizeA=$sizeA;sizeB=$sizeB;hasDirectory=$folder}
}
function New-BcComparisonSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$A,
        [Parameter(Mandatory)][string]$B,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,8589934592)][long]$MaxEvidenceBytes=67108864,
        [string]$WorkspaceDirectory,
        [ValidateRange(1,134217728)][int]$MaxCaptureBytes=33554432,
        [ValidateRange(1,1000000)][int]$MaxLines=100000,
        [ValidateRange(1,16000000)][long]$MaxCells=4000000,[ValidateRange(1,8)][int]$MaxWorkers=1,[hashtable]$PackageLimits=@{},
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [switch]$ShowProgress,
        [switch]$RetainDiagnosticPartial
    )
    $ErrorActionPreference='Stop'
    $id=[guid]::NewGuid().ToString('N')
    $store=$null;$backing=$null
    $storageMode='RAM';$workspacePath=$null
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $state=[pscustomobject]@{initial=$null;final=$null;count=0;incomplete=0;pairsProcessed=0;equal=0;different=0;lastProgressMs=-1000;serializationMs=0.0;storeAppendMs=0.0;currentPath=$null;currentPhase='Preparation';issues=(New-Object 'System.Collections.Generic.List[object]')}
    $keep=$false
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
        Invoke-BcRepositoryObservation -A $A -B $B -MaxEntries $MaxEntries -MaxCaptureBytes $MaxCaptureBytes -MaxLines $MaxLines -MaxCells $MaxCells -MaxWorkers $MaxWorkers -PackageLimits $PackageLimits -CancellationToken $CancellationToken -ShowProgress:$ShowProgress | ForEach-Object {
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
                    $index=Get-BcEvidenceIndexRow $observationEvent
                    $state.currentPath=$index.path;$state.currentPhase='Serialization'
                    $mark=$clock.Elapsed.TotalMilliseconds
                    $json=ConvertTo-Json -InputObject $observationEvent -Depth 100 -Compress -WarningAction Stop
                    $state.serializationMs+=$clock.Elapsed.TotalMilliseconds-$mark
                    $mark=$clock.Elapsed.TotalMilliseconds
                    $state.currentPhase='StoreAppend'
                    $store.Append($index.path,$index.alternatePath,$index.category,$index.contentKind,$index.incomplete,$json,$index.sizeA,$index.sizeB,$index.hasDirectory,$observationEvent.package.packageCondition)
                    $state.storeAppendMs+=$clock.Elapsed.TotalMilliseconds-$mark
                    $state.count++;$state.currentPhase='Observation';$state.currentPath=$null
                    if($observationEvent.identity.Condition -ceq 'PairedFile'){
                        $state.pairsProcessed++
                        if($index.category -ceq 'Equal'){$state.equal++}
                        elseif($index.category -ceq 'Different'){$state.different++}
                    }
                    if($index.incomplete){
                        $state.incomplete++
                        if($state.issues.Count -lt 100){
                            $state.issues.Add([pscustomobject]@{path=$index.path;condition=$observationEvent.identity.Condition;binary=$observationEvent.file.BinaryStatus;text=$observationEvent.file.TextStatus;inline=$observationEvent.file.Diff.InlineStatus;package=$observationEvent.package.status;xml=$observationEvent.xmlStructure.status;exclusive=$observationEvent.exclusiveFile.status;conflict=$observationEvent.conflictFile.status;diagnostic=@($(if($null -eq $observationEvent.package){$observationEvent.file.Diagnostic}),$observationEvent.file.Diff.InlineDiagnostic,$observationEvent.package.diagnostic,$observationEvent.xmlStructure.diagnostic,$observationEvent.exclusiveFile.diagnostic,$observationEvent.conflictFile.diagnostic | Where-Object {$_}) -join '; '})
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
                        Write-Progress -Id 7 -Activity 'Pares físicos' -Status ('{0}/{1} pares processados | restantes {2} | iguais {3} | diferentes {4}' -f $state.pairsProcessed,$state.initial.inventorySummary.commonPairs,($state.initial.inventorySummary.commonPairs-$state.pairsProcessed),$state.equal,$state.different) -PercentComplete -1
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
        if($state.final.timings){
            $state.final.timings|Add-Member -NotePropertyName serializationMs -NotePropertyValue $state.serializationMs
            $state.final.timings|Add-Member -NotePropertyName storeAppendIncludingCompressionMs -NotePropertyValue $state.storeAppendMs
            $state.final.timings|Add-Member -NotePropertyName storeCompressionMs -NotePropertyValue $store.CompressionMs
            $state.final.timings|Add-Member -NotePropertyName storePayloadHashMs -NotePropertyValue $store.PayloadHashMs
            $state.final.timings|Add-Member -NotePropertyName storeStreamWriteMs -NotePropertyValue $store.StreamWriteMs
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
                incompleteCount=$state.incomplete;incompleteDiagnostics=$state.issues.ToArray();diagnosticsTruncated=($state.incomplete -gt $state.issues.Count);
                diagnostic='Diagnostic observation only. Incomplete evidence; not a valid comparison or export.'}
        }
        if($state.final.status -cne 'ObservedStable'){
            return [pscustomobject]@{contractVersion=1;id=$id;status=$state.final.status;publishable=$false;initial=$state.initial;final=$state.final;observedCount=$state.count;store=$null;incompleteCount=$state.incomplete;incompleteDiagnostics=$state.issues.ToArray();diagnosticsTruncated=($state.incomplete -gt $state.issues.Count);diagnostic='No complete stable session retained.'}
        }
        if($null -eq $state.initial -or $state.incomplete -ne 0 -or $CancellationToken.IsCancellationRequested){throw 'Session cannot be sealed.'}
        $store.Seal($state.initial.pairCount)
        $keep=$true
        [pscustomobject]@{contractVersion=1;id=$id;status='ObservedStable';publishable=$false;initial=$state.initial;final=$state.final;observedCount=$state.count;counts=$store.Counts();store=$store;storageMode=$storageMode;workspaceDirectory=$workspacePath;payloadBytes=$store.PayloadBytes;logicalPayloadBytes=$store.LogicalPayloadBytes;maxEvidenceBytes=$MaxEvidenceBytes;diagnostic='Experimental in-process session only; dispose when finished.'}
    }catch{
        $failureMessage=$_.Exception.Message
        $cause=$_.Exception;$outOfMemory=$false
        while($null -ne $cause){if($cause -is [OutOfMemoryException]){$outOfMemory=$true;break};$cause=$cause.InnerException}
        $failureKind=if($outOfMemory){'ProcessMemoryExhausted'}elseif($failureMessage -like '*Evidence byte limit exceeded*'){'EvidenceQuotaExceeded'}elseif($state.currentPhase -ceq 'StoreAppend'){'StorageOrRecordFailure'}else{'ObservationFailure'}
        if($state.currentPath){$failureMessage=('Phase={0}; Path={1}; {2}' -f $state.currentPhase,$state.currentPath,$failureMessage)}
        $used=$null;$logical=$null
        if($null -ne $store){try{$used=$store.PayloadBytes;$logical=$store.LogicalPayloadBytes}catch{}}
        [pscustomobject]@{contractVersion=1;id=$id;status=$(if($CancellationToken.IsCancellationRequested){'Cancelled'}else{'Inconclusive'});publishable=$false;initial=$state.initial;final=$state.final;observedCount=$state.count;store=$null;incompleteCount=$state.incomplete;incompleteDiagnostics=$state.issues.ToArray();diagnosticsTruncated=($state.incomplete -gt $state.issues.Count);diagnostic=$failureMessage;failureKind=$failureKind;failurePath=$state.currentPath;failurePhase=$state.currentPhase;payloadBytes=$used;logicalPayloadBytes=$logical;maxEvidenceBytes=$MaxEvidenceBytes;storageMode=$storageMode}
    }finally{
        if(-not $keep -and $null -ne $store){$store.Dispose()}
        if($null -ne $backing){$backing.Dispose()}
    }
}
function Get-BcComparisonSessionPage {
    param([Parameter(Mandatory)]$Session,[string]$Category,[string]$Query,[switch]$IncompleteOnly,
          [string]$ContentKind,
          [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    if($Session.status -cne 'ObservedStable' -or $null -eq $Session.store -or -not $Session.store.IsSealed){throw 'No sealed session.'}
    $Session.store.Page($Category,$Query,$ContentKind,[bool]$IncompleteOnly,$Offset,$Limit)
}
function Get-BcComparisonSessionDetail {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][ValidateRange(1,1000000)][int]$Id)
    if($Session.status -cne 'ObservedStable' -or $null -eq $Session.store -or -not $Session.store.IsSealed){throw 'No sealed session.'}
    $Session.store.Read($Id)
}
