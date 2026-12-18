# Same-process worker runspace. No generated script text from user inputs.
# The graphical caller owns the session exclusively until the modal worker completes.
function Start-BcOperationWorker {
    param([Parameter(Mandatory)][ValidateSet('Compare','Export','ExportList')][string]$Operation,
          [Parameter(Mandatory)][hashtable]$Arguments,
          [System.Threading.CancellationTokenSource]$CancellationSource)
    $runspace=$null;$ps=$null
    $cts=if($null -ne $CancellationSource){$CancellationSource}else{[Threading.CancellationTokenSource]::new()}
    try{
        $runspace=[RunspaceFactory]::CreateRunspace();$runspace.Open()
        $ps=[PowerShell]::Create();$ps.Runspace=$runspace
        $Arguments.CancellationToken=$cts.Token
        if($Operation -ceq 'Compare'){
            $engine=Join-Path $PSScriptRoot 'current-comparison.ps1'
            $command='param($engine,$arguments) $ErrorActionPreference="Stop"; . $engine; Invoke-BcCurrentComparison @arguments'
        }else{
            $engine=Join-Path $PSScriptRoot 'bundle-export.ps1'
            $command=@'
param($engine,$arguments,$operation)
$ErrorActionPreference="Stop"
. $engine
$token=$arguments.CancellationToken
if($token.IsCancellationRequested){
    [pscustomobject]@{status="Cancelled";publishable=$false;diagnostic="Cancelled before export.";cancellationObserved=$true}
    return
}
try{if($operation -ceq "ExportList"){Export-BcChangedFileList @arguments}else{Export-BcComparisonBundle @arguments}}
catch{
    # Only a cancellation exception for this token is an expected outcome.
    # Do not mask an I/O, integrity or cleanup error merely because Cancel was pressed.
    $cause=$_.Exception
    while($null -ne $cause -and $cause -isnot [OperationCanceledException]){$cause=$cause.InnerException}
    if($token.IsCancellationRequested -and $null -ne $cause -and $cause.CancellationToken.Equals($token)){
        [pscustomobject]@{status="Cancelled";publishable=$false;diagnostic=$cause.Message;cancellationObserved=$true}
    }else{throw}
}
'@
        }
        [void]$ps.AddScript($command)
        [void]$ps.AddArgument($engine)
        [void]$ps.AddArgument($Arguments)
        if($Operation -cne "Compare"){[void]$ps.AddArgument($Operation)}
        $async=$ps.BeginInvoke()
        [pscustomobject]@{operation=$Operation;runspace=$runspace;powerShell=$ps;async=$async;cts=$cts;completed=$false}
    }catch{
        if($ps){$ps.Dispose()};if($runspace){$runspace.Dispose()};$cts.Dispose();throw
    }
}
function Start-BcComparisonWorker {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Controller,[Parameter(Mandatory)][string]$A,[Parameter(Mandatory)][string]$B,
        [string]$WorkspaceDirectory,[ValidateRange(1,8589934592)][long]$MaxEvidenceBytes,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,268435456)][int]$MaxCaptureBytes=67108864,
        [ValidateRange(1,1000000)][int]$MaxLines=250000,
        [ValidateRange(1,32000000)][long]$MaxCells=8000000,[ValidateRange(1,8)][int]$MaxWorkers=1,[ValidateSet('Coordinator','Workers')][string]$SerializationMode='Coordinator',[ValidateSet('InProcess','IsolatedZip','RetryZip')][string]$IsolationMode='InProcess',[hashtable]$PackageLimits=@{},[switch]$RetainDiagnosticPartial,[Collections.IDictionary]$ScanScope)
    if($Controller.disposed -or $Controller.busy){throw 'Controller unavailable.'}
    $params=@{Controller=$Controller;A=$A;B=$B;ShowProgress=$true;MaxEntries=$MaxEntries;MaxCaptureBytes=$MaxCaptureBytes;MaxLines=$MaxLines;MaxCells=$MaxCells;MaxWorkers=$MaxWorkers;SerializationMode=$SerializationMode;IsolationMode=$IsolationMode;PackageLimits=$PackageLimits;RetainDiagnosticPartial=[bool]$RetainDiagnosticPartial}
    foreach($key in @('WorkspaceDirectory','MaxEvidenceBytes','ScanScope')){
        if($PSBoundParameters.ContainsKey($key)){$params[$key]=$PSBoundParameters[$key]}
    }
    Start-BcOperationWorker -Operation Compare -Arguments $params
}
function Start-BcExportWorker {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][string]$Directory,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,8589934592)][long]$MaxUncompressedBytes=1073741824,
        [Threading.CancellationTokenSource]$CancellationSource,[hashtable]$Filter)
    if($Session.status -cne 'ObservedStable' -or $null -eq $Session.store -or -not $Session.store.IsSealed){
        throw 'Stable sealed session required for export.'
    }
    $params=@{Session=$Session;Directory=$Directory;MaxEntries=$MaxEntries;MaxUncompressedBytes=$MaxUncompressedBytes;ShowProgress=$true}
    if($PSBoundParameters.ContainsKey('Filter')){$params.Filter=$Filter.Clone()}
    # Ownership of an optional source is transferred to the worker.
    Start-BcOperationWorker -Operation Export -Arguments $params -CancellationSource $CancellationSource
}
function Start-BcListExportWorker {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][string]$Directory,[hashtable]$Filter=@{},[Threading.CancellationTokenSource]$CancellationSource)
    if($null -eq $Session.store -or -not $Session.store.IsSealed -or ($Session.status -cne 'ObservedStable' -and -not ($Session.status -ceq 'Partial' -and $Session.diagnosticOnly -eq $true -and $Session.publishable -eq $false))){throw 'Readable sealed session required for TXT export.'}
    Start-BcOperationWorker -Operation ExportList -Arguments @{Session=$Session;Directory=$Directory;Filter=$Filter.Clone()} -CancellationSource $CancellationSource
}
function Stop-BcComparisonWorker {
    param([Parameter(Mandatory)]$Worker)
    if(-not $Worker.completed){$Worker.cts.Cancel()}
}
function Complete-BcComparisonWorker {
    param([Parameter(Mandatory)]$Worker)
    if($Worker.completed -or -not $Worker.async.IsCompleted){throw 'Worker is not ready for completion.'}
    try{
        $output=$Worker.powerShell.EndInvoke($Worker.async)
        $errors=@($Worker.powerShell.Streams.Error)
        if($output.Count -ne 1 -or $errors.Count -ne 0){
            $detail=if($errors.Count){' Primeiro erro: '+$errors[0].Exception.Message}else{''}
            throw ("Worker {0}: invalid result (outputs={1}; errors={2}).{3}" -f $Worker.operation,$output.Count,$errors.Count,$detail)
        }
        $result=$output[0]
        # HadErrors also reflects terminating errors handled inside the pipeline.
        # Only the explicit, verified cooperative cancellation can be accepted.
        $expectedCancellation=$Worker.operation -cin @('Export','ExportList') -and $Worker.cts.IsCancellationRequested -and
            $result.status -ceq 'Cancelled' -and $result.cancellationObserved -eq $true -and $result.publishable -eq $false
        if($Worker.powerShell.HadErrors -and -not $expectedCancellation){throw "Worker $($Worker.operation): unexpected error state."}
        return $result
    }finally{
        $Worker.completed=$true
        $Worker.powerShell.Dispose();$Worker.runspace.Dispose();$Worker.cts.Dispose()
    }
}
