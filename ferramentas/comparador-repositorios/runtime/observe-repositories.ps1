# Experimental streaming observation contract. Not the public CLI or a workspace.
# Caller MUST treat each pair as provisional until Final, and discard on cancellation,
# interruption, partial coverage or changed roots. No writes and no cache.
. (Join-Path $PSScriptRoot 'compare-package.ps1')
function Invoke-BcRepositoryObservation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$A,
        [Parameter(Mandatory)][string]$B,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,134217728)][int]$MaxCaptureBytes=33554432,
        [ValidateRange(1,1000000)][int]$MaxLines=100000,
        [ValidateRange(1,16000000)][long]$MaxCells=4000000,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [switch]$ShowProgress
    )
    $ErrorActionPreference='Stop'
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
    $pairingEnd=$clock.Elapsed.TotalMilliseconds
    $loadedAssembly=[CentralBC.Comparator.ExactText].Assembly
    $runtimeIdentity=[pscustomobject]@{assembly=$loadedAssembly.FullName;moduleVersionId=$loadedAssembly.ManifestModule.ModuleVersionId.ToString();clrVersion=[Environment]::Version.ToString();processArchitecture=$env:PROCESSOR_ARCHITECTURE;identityPolicy='ObservedLoadedAssemblyNotSignature'}
    $pinned=[AppDomain]::CurrentDomain.GetData('BC.Comparator.PinnedRuntime.'+$runtimeIdentity.moduleVersionId)
    if($pinned -is [string[]] -and $pinned.Length -eq 2){
        $runtimeIdentity|Add-Member -NotePropertyName manifestSha256 -NotePropertyValue $pinned[0]
        $runtimeIdentity|Add-Member -NotePropertyName assemblySha256 -NotePropertyValue $pinned[1]
        $runtimeIdentity.identityPolicy='PinnedAssemblyBytesObservedNotSignature'
    }
    [pscustomobject]@{contractVersion=1;event='Initial';rootA=$ia.Root;rootB=$ib.Root;rootIdentityA=$ia.RootIdentity;rootIdentityB=$ib.RootIdentity;startedUtc=$start;policyVersion=2;runtimeIdentity=$runtimeIdentity;hostVersion=$PSVersionTable.PSVersion.ToString();parameters=[pscustomobject]@{maxEntries=$MaxEntries;maxCaptureBytes=$MaxCaptureBytes;maxLines=$MaxLines;maxCells=$MaxCells};coverageA=$ia.Status;coverageB=$ib.Status;diagnosticsA=$ia.Diagnostics;diagnosticsB=$ib.Diagnostics;pairCount=$plan.Length}
    $inconclusive=0
    $observed=New-Object 'System.Collections.Generic.List[object]'
    $processed=0;$pairedObserved=0;$exclusiveObserved=0;$conflictObserved=0
    $lastProgressMs=-1000
    foreach($item in $plan){
        if($CancellationToken.IsCancellationRequested){break}
        if($ShowProgress -and ($clock.ElapsedMilliseconds-$lastProgressMs -ge 250)){
            Write-Progress -Id 4 -Activity 'Comparando itens do plano' -Status "$processed / $($plan.Length)" -PercentComplete ([int](100*$processed/[Math]::Max(1,$plan.Length)))
            $lastProgressMs=$clock.ElapsedMilliseconds
        }
        $evidence=$null;$internal=$null;$xml=$null;$exclusive=$null;$conflict=$null
        if($item.Condition -ceq 'PairedFile'){
            $captured=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$item,$MaxCaptureBytes,$CancellationToken)
            if($CancellationToken.IsCancellationRequested){break}
            try{
                $evidence=[CentralBC.Comparator.PairCoordinator]::CompareCaptured($captured,$MaxCaptureBytes,$MaxLines,$MaxCells,$CancellationToken)
            }catch{
                if($CancellationToken.IsCancellationRequested){break}
                throw
            }
            if($evidence.BinaryStatus -ceq 'Different' -and [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($evidence.RelativePath)){
                $internal=Compare-BcCapturedPackage -Captured $captured -MaxLines $MaxLines -MaxCells $MaxCells -CancellationToken $CancellationToken
            }
            if($evidence.BinaryStatus -ceq 'Different' -and [CentralBC.Comparator.ContentPolicy]::IsXmlCandidate($evidence.RelativePath)){
                $xml=Compare-BcCapturedXml -A $captured.Left.Bytes -B $captured.Right.Bytes
            }
            if($CancellationToken.IsCancellationRequested){break}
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
                $read=[CentralBC.Comparator.ReadOnlyFiles]::Read([IO.Path]::Combine($inventory.Root,$entry.RelativePath),0,$false,$inventory.Root,$inventory.RootIdentity,$CancellationToken)
                if($CancellationToken.IsCancellationRequested){break}
                $ok=$read.Status -ceq 'Observed' -and [CentralBC.Comparator.ConsistencyComparison]::SameMetadata($entry,$read.ObservedMetadata)
                $exclusive=[pscustomobject]@{side=$side;path=$entry.RelativePath;contentKind=[CentralBC.Comparator.ContentPolicy]::Kind($entry.RelativePath);status=$(if($ok){'Observed'}else{'Inconclusive'});sha256=$(if($ok){$read.Sha256});size=$(if($ok){$read.Size});diagnostic=$(if(-not $ok){'Exclusive file not stable: '+$read.Diagnostic})}
                if($ok){
                    $observed.Add([pscustomobject]@{path=$entry.RelativePath;side=$side;sha256=$read.Sha256;metadata=$entry})
                    if($item.Condition -ceq 'TypeConflict'){$conflictObserved++}else{$exclusiveObserved++}
                }else{$inconclusive++}
                if($item.Condition -ceq 'TypeConflict'){$conflict=$exclusive;$exclusive=$null}
            }
        }elseif($item.Condition -cin @('AmbiguousPath','InconclusiveCoverage')){$inconclusive++}
        [pscustomobject]@{contractVersion=1;event='Pair';provisional=$true;identity=$item;file=$evidence;package=$internal;xmlStructure=$xml;exclusiveFile=$exclusive;conflictFile=$conflict}
        $processed++
    }
    if($ShowProgress){Write-Progress -Id 4 -Activity 'Comparando itens do plano' -Status "$processed / $($plan.Length)" -Completed}
    if($CancellationToken.IsCancellationRequested){
        [pscustomobject]@{contractVersion=1;event='Final';status='Cancelled';publishable=$false;finishedUtc=[DateTime]::UtcNow;processedPairs=$processed};return
    }
    $comparisonEnd=$clock.Elapsed.TotalMilliseconds
    # Rehash every successfully observed paired or exclusive file.
    $contentChanges=New-Object 'System.Collections.Generic.List[object]'
    $checked=0;$lastProgressMs=-1000
    foreach($entry in $observed){
        if($CancellationToken.IsCancellationRequested){break}
        if($ShowProgress -and ($clock.ElapsedMilliseconds-$lastProgressMs -ge 250)){
            Write-Progress -Id 4 -Activity 'Revalidando conteudo' -Status "$checked / $($observed.Count)" -PercentComplete ([int](100*$checked/[Math]::Max(1,$observed.Count)))
            $lastProgressMs=$clock.ElapsedMilliseconds
        }
        $inventory=if($entry.side -ceq 'A'){$ia}else{$ib}
        $fresh=[CentralBC.Comparator.ReadOnlyFiles]::Read([IO.Path]::Combine($inventory.Root,$entry.path),0,$false,$inventory.Root,$inventory.RootIdentity,$CancellationToken)
        if($fresh.Status -cne 'Observed' -or $fresh.Sha256 -cne $entry.sha256 -or
           -not [CentralBC.Comparator.ConsistencyComparison]::SameMetadata($entry.metadata,$fresh.ObservedMetadata)){
            $contentChanges.Add([pscustomobject]@{side=$entry.side;path=$entry.path;status=$fresh.Status;diagnostic=$fresh.Diagnostic;expectedSha256=$entry.sha256;observedSha256=$fresh.Sha256})
        }
        $checked++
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
    [pscustomobject]@{
        contractVersion=1;event='Final';status=$status;publishable=$false
        revalidationA=$ra;revalidationB=$rb;contentRevalidationChanges=$contentChanges.ToArray();revalidatedPairs=$pairedObserved;revalidatedExclusiveFiles=$exclusiveObserved;revalidatedConflictFiles=$conflictObserved;revalidatedFiles=$checked;finishedUtc=[DateTime]::UtcNow;inconclusivePairs=$inconclusive
        diagnosticsA=$fa.Diagnostics;diagnosticsB=$fb.Diagnostics
        timings=[pscustomobject]@{inventoryMs=$inventoryMs;pairingMs=($pairingEnd-$inventoryMs);comparisonAndConsumerMs=($comparisonEnd-$pairingEnd);rehashMs=($rehashEnd-$comparisonEnd);finalInventoryMs=($finalEnd-$rehashEnd);totalMs=$finalEnd}
        limitation='Experimental observation only. Final observed-file hashes and inventory metadata are sequential observations, not an atomic snapshot.'
    }
}
