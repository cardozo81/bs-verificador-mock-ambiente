# Same-process worker runspace. No generated script text from user inputs.
function Start-BcComparisonWorker {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Controller,[Parameter(Mandatory)][string]$A,[Parameter(Mandatory)][string]$B,
        [string]$WorkspaceDirectory,[ValidateRange(1,8589934592)][long]$MaxEvidenceBytes)
    if($Controller.disposed -or $Controller.busy){throw 'Controller unavailable.'}
    $runspace=$null;$ps=$null;$cts=[Threading.CancellationTokenSource]::new()
    try{
        $runspace=[RunspaceFactory]::CreateRunspace()
        $runspace.Open()
        $ps=[PowerShell]::Create();$ps.Runspace=$runspace
        $params=@{Controller=$Controller;A=$A;B=$B;CancellationToken=$cts.Token;ShowProgress=$true}
        foreach($key in @('WorkspaceDirectory','MaxEvidenceBytes')){
            if($PSBoundParameters.ContainsKey($key)){$params[$key]=$PSBoundParameters[$key]}
        }
        [void]$ps.AddScript('param($engine,$arguments) $ErrorActionPreference="Stop"; . $engine; Invoke-BcCurrentComparison @arguments')
        [void]$ps.AddArgument((Join-Path $PSScriptRoot 'current-comparison.ps1'))
        [void]$ps.AddArgument($params)
        $async=$ps.BeginInvoke()
        [pscustomobject]@{runspace=$runspace;powerShell=$ps;async=$async;cts=$cts;completed=$false}
    }catch{
        if($ps){$ps.Dispose()};if($runspace){$runspace.Dispose()};$cts.Dispose();throw
    }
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
