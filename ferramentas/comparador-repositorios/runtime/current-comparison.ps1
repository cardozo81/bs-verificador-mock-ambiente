# Internal single-runspace owner. A sealed candidate replaces the current one
# only after success; failed attempts do not mix evidence. No cross-run cache,
# public CLI, process-wide singleton or persistence after process termination.
. (Join-Path $PSScriptRoot 'comparison-session.ps1')
function New-BcCurrentComparisonController {
    [pscustomobject]@{contractVersion=1;current=$null;diagnosticSession=$null;lastAttempt=$null;busy=$false;disposed=$false}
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
        [ValidateRange(1,268435456)][int]$MaxCaptureBytes=67108864,
        [ValidateRange(1,1000000)][int]$MaxLines=250000,
        [ValidateRange(1,32000000)][long]$MaxCells=8000000,[ValidateRange(1,8)][int]$MaxWorkers=1,[ValidateSet('Coordinator','Workers')][string]$SerializationMode='Coordinator',[ValidateSet('InProcess','IsolatedZip','RetryZip')][string]$IsolationMode='InProcess',[hashtable]$PackageLimits=@{},
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [switch]$ShowProgress,
        [switch]$RetainDiagnosticPartial,[Collections.IDictionary]$ScanScope
    )
    if($Controller.disposed -or $Controller.busy){throw 'Controller unavailable or already running.'}
    if($null -ne $Controller.diagnosticSession){throw 'Close the diagnostic view before another comparison.'}
    $Controller.busy=$true
    try{
        $params=@{A=$A;B=$B;MaxEntries=$MaxEntries;MaxCaptureBytes=$MaxCaptureBytes;MaxLines=$MaxLines;MaxCells=$MaxCells;MaxWorkers=$MaxWorkers;SerializationMode=$SerializationMode;IsolationMode=$IsolationMode;PackageLimits=$PackageLimits;CancellationToken=$CancellationToken;ShowProgress=[bool]$ShowProgress;RetainDiagnosticPartial=[bool]$RetainDiagnosticPartial}
        foreach($key in @('WorkspaceDirectory','MaxEvidenceBytes','ScanScope')){
            if($PSBoundParameters.ContainsKey($key)){$params[$key]=$PSBoundParameters[$key]}
        }
        # Do not let retained temporary files enter a new source tree.
        # Replacing a session deletes its owned backing file.
        $block=$null
        if(-not $CancellationToken.IsCancellationRequested -and $Controller.current){
            $previous=$Controller.current
            if($previous.storageMode -ceq 'TemporaryFile'){
                $check=[CentralBC.Comparator.DestinationPolicy]::Observe($A,$B,$previous.workspaceDirectory)
                if($check.Status -cne 'ObservedDisjoint'){$block='Previous workspace cannot overlap new sources: '+$check.Diagnostic}
            }
            if(-not $block -and $PSBoundParameters.ContainsKey('WorkspaceDirectory')){
                $check=[CentralBC.Comparator.DestinationPolicy]::Observe($previous.initial.rootA,$previous.initial.rootB,$WorkspaceDirectory)
                if($check.Status -cne 'ObservedDisjoint'){$block='New workspace cannot overlap current session sources: '+$check.Diagnostic}
            }
        }
        if($block){
            $candidate=[pscustomobject]@{id=[guid]::NewGuid().ToString('N');status='Inconclusive';store=$null;diagnostic=$block}
        }else{$candidate=New-BcComparisonSession @params}
        $Controller.lastAttempt=[pscustomobject]@{id=$candidate.id;status=$candidate.status;diagnostic=$candidate.diagnostic;failureKind=$candidate.failureKind;failurePath=$candidate.failurePath;failurePhase=$candidate.failurePhase;failureMemoryBefore=$candidate.failureMemoryBefore;failureMemoryAfter=$candidate.failureMemoryAfter;parameters=$candidate.initial.parameters;scanScope=$candidate.initial.scanScope;incompleteCount=$candidate.incompleteCount;incompleteDiagnostics=$candidate.incompleteDiagnostics;diagnosticsTruncated=$candidate.diagnosticsTruncated;final=$candidate.final;observedCount=$candidate.observedCount;plannedCount=$candidate.initial.pairCount;payloadBytes=$candidate.payloadBytes;logicalPayloadBytes=$candidate.logicalPayloadBytes;maxEvidenceBytes=$candidate.maxEvidenceBytes;storageMode=$candidate.storageMode}
        if($candidate.status -ceq 'ObservedStable' -and $null -ne $candidate.store -and $candidate.store.IsSealed -and -not $CancellationToken.IsCancellationRequested){
            $previous=$Controller.current
            $Controller.current=$candidate
            if($null -ne $previous -and $null -ne $previous.store){$previous.store.Dispose()}
        }elseif($RetainDiagnosticPartial -and $candidate.status -ceq 'Partial' -and $candidate.diagnosticOnly -eq $true -and
            $null -ne $candidate.store -and $candidate.store.IsSealed -and -not $CancellationToken.IsCancellationRequested){
            $Controller.diagnosticSession=$candidate
        }elseif($null -ne $candidate.store){
            $candidate.store.Dispose()
            $Controller.lastAttempt.status='Cancelled'
        }
        [pscustomobject]@{attempt=$Controller.lastAttempt;currentId=$(if($Controller.current){$Controller.current.id});replaced=($null -ne $Controller.current -and $Controller.current.id -ceq $candidate.id);diagnosticReady=($null -ne $Controller.diagnosticSession);publishable=$false}
    }finally{$Controller.busy=$false}
}
function Get-BcCurrentComparisonDirectoryCounts {
    param([Parameter(Mandatory)]$Controller,[string]$Directory='')
    if($Controller.disposed -or $null -eq $Controller.current){throw 'No current comparison.'}
    $Controller.current.store.DirectoryCounts($Directory)
}
function Close-BcDiagnosticComparison {
    param([Parameter(Mandatory)]$Controller)
    if($Controller.busy){throw 'Cannot close an active diagnostic comparison.'}
    if($null -ne $Controller.diagnosticSession){
        try{if($Controller.diagnosticSession.store){$Controller.diagnosticSession.store.Dispose()}}
        finally{$Controller.diagnosticSession=$null}
    }
}
function Close-BcCurrentComparisonController {
    param([Parameter(Mandatory)]$Controller)
    if($Controller.busy){throw 'Cannot close an active controller.'}
    if(-not $Controller.disposed){
        try{try{Close-BcDiagnosticComparison $Controller}finally{if($null -ne $Controller.current -and $null -ne $Controller.current.store){$Controller.current.store.Dispose()}}}
        finally{$Controller.current=$null;$Controller.lastAttempt=$null;$Controller.disposed=$true}
    }
}
