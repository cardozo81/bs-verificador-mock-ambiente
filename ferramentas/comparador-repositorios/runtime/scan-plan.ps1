# Early path-only selection on the original nominal A/B plan. Never filter
# inventories independently. The structural ZIP gate is deliberately separate:
# a candidate must reach the verified package index before a structural decision.
. (Join-Path $PSScriptRoot 'scan-scope.ps1')
function Select-BcScanEarlyPlan {
    param([CentralBC.Comparator.PairItem[]]$Plan,$Scope,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    if($Scope.FormatOperator -eq 'All'){
        return [pscustomobject]@{plan=$Plan;originalCount=$Plan.Length;excludedPairs=0;excludedCommonPairs=0;excludedFilesA=0;excludedFilesB=0;excludedBytesA=0L;excludedBytesB=0L;pendingZipClassification=0}
    }
    $policy=New-BcScanFormatPolicy $Scope
    $selected=[Collections.Generic.List[CentralBC.Comparator.PairItem]]::new()
    $excluded=0;$excludedA=0;$excludedB=0;$excludedCommon=0;[long]$bytesA=0;[long]$bytesB=0;$pending=0
    foreach($item in $Plan){
        $CancellationToken.ThrowIfCancellationRequested()
        # Keep nominal structural context and safety/coverage diagnostics.
        if($item.Condition -cnotin @('PairedFile','OnlyA','OnlyB') -or
           ($item.A.Length -gt 0 -and $item.A[0].Kind -cne 'File') -or
           ($item.B.Length -gt 0 -and $item.B[0].Kind -cne 'File')){
            $selected.Add($item);continue
        }
        $decisions=@(foreach($entry in $item.A){Get-BcScanFileDecision $policy $entry.RelativePath}
                     foreach($entry in $item.B){Get-BcScanFileDecision $policy $entry.RelativePath})
        $decision=Get-BcScanPairDecision $decisions
        if($decision -eq 'Excluded'){
            $excluded++
            if($item.Condition -ceq 'PairedFile'){$excludedCommon++}
            foreach($entry in $item.A){$excludedA++;$bytesA+=[long]$entry.Size}
            foreach($entry in $item.B){$excludedB++;$bytesB+=[long]$entry.Size}
        }else{
            if($decision -eq 'NeedsClassification'){$pending++}
            $selected.Add($item)
        }
    }
    [pscustomobject]@{plan=$selected.ToArray();originalCount=$Plan.Length;excludedPairs=$excluded;excludedCommonPairs=$excludedCommon;excludedFilesA=$excludedA;excludedFilesB=$excludedB;excludedBytesA=$bytesA;excludedBytesB=$bytesB;pendingZipClassification=$pending}
}
