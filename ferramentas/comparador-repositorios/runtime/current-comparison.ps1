# Internal single-runspace owner. A sealed candidate replaces the current one
# only after success; failed attempts do not mix evidence. No cross-run cache,
# public CLI, process-wide singleton or persistence after process termination.
. (Join-Path $PSScriptRoot 'comparison-session.ps1')
function New-BcCurrentComparisonController {
    [pscustomobject]@{contractVersion=1;current=$null;lastAttempt=$null;busy=$false;disposed=$false}
}
function Invoke-BcCurrentComparison {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Controller,
        [Parameter(Mandatory)][string]$A,
        [Parameter(Mandatory)][string]$B,
        [string]$WorkspaceDirectory,
        [ValidateRange(1,8589934592)][long]$MaxEvidenceBytes,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,134217728)][int]$MaxCaptureBytes=33554432,
        [ValidateRange(1,1000000)][int]$MaxLines=100000,
        [ValidateRange(1,16000000)][long]$MaxCells=4000000,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [switch]$ShowProgress
    )
    if($Controller.disposed -or $Controller.busy){throw 'Controller unavailable or already running.'}
    $Controller.busy=$true
    try{
        $params=@{A=$A;B=$B;MaxEntries=$MaxEntries;MaxCaptureBytes=$MaxCaptureBytes;MaxLines=$MaxLines;MaxCells=$MaxCells;CancellationToken=$CancellationToken;ShowProgress=[bool]$ShowProgress}
        foreach($key in @('WorkspaceDirectory','MaxEvidenceBytes')){
            if($PSBoundParameters.ContainsKey($key)){$params[$key]=$PSBoundParameters[$key]}
        }
        $candidate=New-BcComparisonSession @params
        $Controller.lastAttempt=[pscustomobject]@{id=$candidate.id;status=$candidate.status;diagnostic=$candidate.diagnostic;incompleteCount=$candidate.incompleteCount;incompleteDiagnostics=$candidate.incompleteDiagnostics;diagnosticsTruncated=$candidate.diagnosticsTruncated;final=$candidate.final}
        if($candidate.status -ceq 'ObservedStable' -and $null -ne $candidate.store -and $candidate.store.IsSealed -and -not $CancellationToken.IsCancellationRequested){
            $previous=$Controller.current
            $Controller.current=$candidate
            if($null -ne $previous -and $null -ne $previous.store){$previous.store.Dispose()}
        }elseif($null -ne $candidate.store){
            $candidate.store.Dispose()
            $Controller.lastAttempt.status='Cancelled'
        }
        [pscustomobject]@{attempt=$Controller.lastAttempt;currentId=$(if($Controller.current){$Controller.current.id});replaced=($null -ne $Controller.current -and $Controller.current.id -ceq $candidate.id);publishable=$false}
    }finally{$Controller.busy=$false}
}
function Get-BcCurrentComparisonDirectoryCounts {
    param([Parameter(Mandatory)]$Controller,[string]$Directory='')
    if($Controller.disposed -or $null -eq $Controller.current){throw 'No current comparison.'}
    $Controller.current.store.DirectoryCounts($Directory)
}
function Close-BcCurrentComparisonController {
    param([Parameter(Mandatory)]$Controller)
    if($Controller.busy){throw 'Cannot close an active controller.'}
    if(-not $Controller.disposed){
        try{if($null -ne $Controller.current -and $null -ne $Controller.current.store){$Controller.current.store.Dispose()}}
        finally{$Controller.current=$null;$Controller.lastAttempt=$null;$Controller.disposed=$true}
    }
}
