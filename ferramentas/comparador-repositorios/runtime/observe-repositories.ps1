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
    if($CancellationToken.IsCancellationRequested){
        [pscustomobject]@{contractVersion=1;event='Final';status='Cancelled';publishable=$false;finishedUtc=[DateTime]::UtcNow};return
    }
    $ia=[CentralBC.Comparator.Discovery]::Inventory($A,$MaxEntries)
    $ib=[CentralBC.Comparator.Discovery]::Inventory($B,$MaxEntries)
    $plan=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)
    [pscustomobject]@{contractVersion=1;event='Initial';rootA=$ia.Root;rootB=$ib.Root;startedUtc=$start;coverageA=$ia.Status;coverageB=$ib.Status;diagnosticsA=$ia.Diagnostics;diagnosticsB=$ib.Diagnostics;pairCount=$plan.Length}
    $inconclusive=0
    $observed=New-Object 'System.Collections.Generic.List[object]'
    $processed=0
    foreach($item in $plan){
        if($CancellationToken.IsCancellationRequested){break}
        if($ShowProgress){Write-Progress -Id 4 -Activity 'Comparando pares' -Status "$processed / $($plan.Length)" -PercentComplete ([int](100*$processed/[Math]::Max(1,$plan.Length)))}
        $evidence=$null;$internal=$null;$xml=$null
        if($item.Condition -ceq 'PairedFile'){
            $captured=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$item,$MaxCaptureBytes)
            $evidence=[CentralBC.Comparator.PairCoordinator]::CompareCaptured($captured,$MaxCaptureBytes,$MaxLines,$MaxCells)
            if($evidence.BinaryStatus -ceq 'Different' -and [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($evidence.RelativePath)){
                $internal=Compare-BcCapturedPackage -Captured $captured -MaxLines $MaxLines -MaxCells $MaxCells
            }
            if($evidence.BinaryStatus -ceq 'Different' -and [IO.Path]::GetExtension($evidence.RelativePath) -ieq '.xml'){
                $xml=Compare-BcCapturedXml -A $captured.Left.Bytes -B $captured.Right.Bytes
            }
            if($evidence.BinaryStatus -cne 'Inconclusive'){
                $observed.Add([pscustomobject]@{path=$evidence.RelativePath;A=$evidence.Sha256A;B=$evidence.Sha256B;metadataA=$item.A[0];metadataB=$item.B[0]})
            }
            $captured=$null
            if($evidence.BinaryStatus -ceq 'Inconclusive' -or $evidence.TextStatus -ceq 'Inconclusive' -or
               ($null -ne $internal -and $internal.status -cne 'ObservedInternalBytes') -or
               ($null -ne $xml -and $xml.status -ceq 'Inconclusive') -or
               ($null -ne $evidence.Diff -and $evidence.Diff.InlineStatus -cne 'Complete')){$inconclusive++}
        }elseif($item.Condition -cin @('AmbiguousPath','InconclusiveCoverage')){$inconclusive++}
        [pscustomobject]@{contractVersion=1;event='Pair';provisional=$true;identity=$item;file=$evidence;package=$internal;xmlStructure=$xml}
        $processed++
    }
    if($ShowProgress){Write-Progress -Id 4 -Activity 'Comparando pares' -Completed}
    if($CancellationToken.IsCancellationRequested){
        [pscustomobject]@{contractVersion=1;event='Final';status='Cancelled';publishable=$false;finishedUtc=[DateTime]::UtcNow;processedPairs=$processed};return
    }
    # Rehash all successfully observed pairs, even equal ones; retain only
    # hash/metadata references, not original buffers or diff rows.
    $contentChanges=New-Object 'System.Collections.Generic.List[object]'
    foreach($entry in $observed){
        if($CancellationToken.IsCancellationRequested){break}
        foreach($side in @('A','B')){
            $inventory=if($side -ceq 'A'){$ia}else{$ib}
            $expected=if($side -ceq 'A'){$entry.metadataA}else{$entry.metadataB}
            $fresh=[CentralBC.Comparator.ReadOnlyFiles]::Read([IO.Path]::Combine($inventory.Root,$entry.path),0,$false)
            if($fresh.Status -cne 'Observed' -or $fresh.Sha256 -cne $entry.$side -or
               -not [CentralBC.Comparator.ConsistencyComparison]::SameMetadata($expected,$fresh.ObservedMetadata)){
                $contentChanges.Add([pscustomobject]@{side=$side;path=$entry.path;status=$fresh.Status;diagnostic=$fresh.Diagnostic;expectedSha256=$entry.$side;observedSha256=$fresh.Sha256})
            }
        }
    }
    if($CancellationToken.IsCancellationRequested){
        [pscustomobject]@{contractVersion=1;event='Final';status='Cancelled';publishable=$false;finishedUtc=[DateTime]::UtcNow;processedPairs=$processed};return
    }
    $fa=[CentralBC.Comparator.Discovery]::Inventory($ia.Root,$MaxEntries)
    $fb=[CentralBC.Comparator.Discovery]::Inventory($ib.Root,$MaxEntries)
    $ra=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($ia,$fa)
    $rb=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($ib,$fb)
    $status=if($CancellationToken.IsCancellationRequested){'Cancelled'}elseif($ra.Status -ne 'ObservedStable' -or $rb.Status -ne 'ObservedStable' -or $contentChanges.Count -gt 0){'Inconclusive'}elseif($inconclusive -gt 0){'Partial'}else{'ObservedStable'}
    [pscustomobject]@{
        contractVersion=1;event='Final';status=$status;publishable=$false
        revalidationA=$ra;revalidationB=$rb;contentRevalidationChanges=$contentChanges.ToArray();revalidatedPairs=$observed.Count;finishedUtc=[DateTime]::UtcNow;inconclusivePairs=$inconclusive
        diagnosticsA=$fa.Diagnostics;diagnosticsB=$fb.Diagnostics
        limitation='Experimental observation only. Final paired-content hashes and inventory metadata are sequential observations, not an atomic snapshot; exclusive files are not rehashed.'
    }
}
