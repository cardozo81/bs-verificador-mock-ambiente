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
        [ValidateRange(1,16000000)][long]$MaxCells=4000000
    )
    $ErrorActionPreference='Stop'
    $start=[DateTime]::UtcNow
    $ia=[CentralBC.Comparator.Discovery]::Inventory($A,$MaxEntries)
    $ib=[CentralBC.Comparator.Discovery]::Inventory($B,$MaxEntries)
    $plan=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)
    [pscustomobject]@{contractVersion=1;event='Initial';rootA=$ia.Root;rootB=$ib.Root;startedUtc=$start;coverageA=$ia.Status;coverageB=$ib.Status;diagnosticsA=$ia.Diagnostics;diagnosticsB=$ib.Diagnostics;pairCount=$plan.Length}
    $inconclusive=0
    foreach($item in $plan){
        $evidence=$null;$internal=$null
        if($item.Condition -ceq 'PairedFile'){
            $captured=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$item,$MaxCaptureBytes)
            $evidence=[CentralBC.Comparator.PairCoordinator]::CompareCaptured($captured,$MaxCaptureBytes,$MaxLines,$MaxCells)
            if($evidence.BinaryStatus -ceq 'Different' -and [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($evidence.RelativePath)){
                $internal=Compare-BcCapturedPackage -Captured $captured -MaxLines $MaxLines -MaxCells $MaxCells
            }
            $captured=$null
            if($evidence.BinaryStatus -ceq 'Inconclusive' -or $evidence.TextStatus -ceq 'Inconclusive' -or
               ($null -ne $internal -and $internal.status -cne 'ObservedInternalBytes')){$inconclusive++}
        }elseif($item.Condition -cin @('AmbiguousPath','InconclusiveCoverage')){$inconclusive++}
        [pscustomobject]@{contractVersion=1;event='Pair';provisional=$true;identity=$item;file=$evidence;package=$internal}
    }
    $fa=[CentralBC.Comparator.Discovery]::Inventory($ia.Root,$MaxEntries)
    $fb=[CentralBC.Comparator.Discovery]::Inventory($ib.Root,$MaxEntries)
    $ra=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($ia,$fa)
    $rb=[CentralBC.Comparator.ConsistencyComparison]::Revalidate($ib,$fb)
    $status=if($ra.Status -ne 'ObservedStable' -or $rb.Status -ne 'ObservedStable'){'Inconclusive'}elseif($inconclusive -gt 0){'Partial'}else{'ObservedStable'}
    [pscustomobject]@{
        contractVersion=1;event='Final';status=$status;publishable=$false
        revalidationA=$ra;revalidationB=$rb;finishedUtc=[DateTime]::UtcNow;inconclusivePairs=$inconclusive
        diagnosticsA=$fa.Diagnostics;diagnosticsB=$fb.Diagnostics
        limitation='Experimental observation only. Metadata revalidation is not an atomic snapshot or final hash verification.'
    }
}
