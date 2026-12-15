# Same-process worker runspace. No generated script text from user inputs.
# The graphical caller owns the session exclusively until the modal worker completes.
function Start-BcOperationWorker {
    param([Parameter(Mandatory)][ValidateSet('Compare','Export')][string]$Operation,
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
            $command='param($engine,$arguments) $ErrorActionPreference="Stop"; . $engine; try{Export-BcComparisonBundle @arguments}catch{if($arguments.CancellationToken.IsCancellationRequested){[pscustomobject]@{status="Cancelled";publishable=$false;diagnostic=$_.Exception.Message}}else{throw}}'
        }
        [void]$ps.AddScript($command)
        [void]$ps.AddArgument($engine)
        [void]$ps.AddArgument($Arguments)
        $async=$ps.BeginInvoke()
        [pscustomobject]@{operation=$Operation;runspace=$runspace;powerShell=$ps;async=$async;cts=$cts;completed=$false}
    }catch{
        if($ps){$ps.Dispose()};if($runspace){$runspace.Dispose()};$cts.Dispose();throw
    }
}
function Start-BcComparisonWorker {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Controller,[Parameter(Mandatory)][string]$A,[Parameter(Mandatory)][string]$B,
        [string]$WorkspaceDirectory,[ValidateRange(1,8589934592)][long]$MaxEvidenceBytes)
    if($Controller.disposed -or $Controller.busy){throw 'Controller unavailable.'}
    $params=@{Controller=$Controller;A=$A;B=$B;ShowProgress=$true}
    foreach($key in @('WorkspaceDirectory','MaxEvidenceBytes')){
        if($PSBoundParameters.ContainsKey($key)){$params[$key]=$PSBoundParameters[$key]}
    }
    Start-BcOperationWorker -Operation Compare -Arguments $params
}
function Start-BcExportWorker {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][string]$Directory,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,8589934592)][long]$MaxUncompressedBytes=1073741824,
        [Threading.CancellationTokenSource]$CancellationSource)
    if($Session.status -cne 'ObservedStable' -or $null -eq $Session.store -or -not $Session.store.IsSealed){
        throw 'Stable sealed session required for export.'
    }
    $params=@{Session=$Session;Directory=$Directory;MaxEntries=$MaxEntries;MaxUncompressedBytes=$MaxUncompressedBytes;ShowProgress=$true}
    # Ownership of an optional source is transferred to the worker.
    Start-BcOperationWorker -Operation Export -Arguments $params -CancellationSource $CancellationSource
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
        if($Worker.powerShell.HadErrors -or $output.Count -ne 1){throw 'Comparison worker returned an invalid result.'}
        return $output[0]
    }finally{
        $Worker.completed=$true
        $Worker.powerShell.Dispose();$Worker.runspace.Dispose();$Worker.cts.Dispose()
    }
}
