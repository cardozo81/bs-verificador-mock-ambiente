# Only the observation coordinator owns the pool and the ordered bounded queue.
# Workers receive trusted functions, immutable inventory/plan inputs and the token.
function Start-BcPlanItemTask {
    param($Pool,[string]$Engine,$A,$B,$Item,[int]$MaxCaptureBytes,[int]$MaxLines,[long]$MaxCells,[Threading.CancellationToken]$Token,$Activity,$PackageLimits,[bool]$SerializePair=$false,$PreparedCapture=$null,$SpoolContext=$null,[bool]$RecoverMemoryDiagnostic=$false,[bool]$IsolateZip=$false,[bool]$RetryZip=$false,[Collections.IDictionary]$ScanScope)
    $ps=[PowerShell]::Create()
    try{
        $ps.RunspacePool=$Pool
        $command=@'
param($engine,$a,$b,$item,$maxCaptureBytes,$maxLines,$maxCells,$token,$activity,$packageLimits,$serializePair,$preparedCapture,$spoolContext,$recoverMemoryDiagnostic,$isolateZip,$retryZip,$scanScope)
$ErrorActionPreference='Stop'
if(-not (Test-Path Function:\Get-BcPlanItemObservation)){. $engine}
$activity.Enter()
try{Get-BcPlanItemObservation $a $b $item $maxCaptureBytes $maxLines $maxCells $token $null $packageLimits $serializePair $preparedCapture $spoolContext $recoverMemoryDiagnostic $isolateZip $retryZip $scanScope}
finally{
    # Reusable runspace scope caches trusted functions, not prior captures.
    $activity.Exit()
    $preparedCapture=$null;$item=$null;$a=$null;$b=$null;$spoolContext=$null;$packageLimits=$null;$scanScope=$null
}
'@
        [void]$ps.AddScript($command,$false)
        foreach($arg in @($Engine,$A,$B,$Item,$MaxCaptureBytes,$MaxLines,$MaxCells,$Token,$Activity,$PackageLimits,$SerializePair)){[void]$ps.AddArgument($arg)}
        [void]$ps.AddArgument($PreparedCapture)
        [void]$ps.AddArgument($SpoolContext)
        [void]$ps.AddArgument($RecoverMemoryDiagnostic)
        [void]$ps.AddArgument($IsolateZip)
        [void]$ps.AddArgument($RetryZip)
        [void]$ps.AddArgument($ScanScope)
        $async=$ps.BeginInvoke()
        [pscustomobject]@{powerShell=$ps;async=$async;received=$false;result=$null}
    }catch{$ps.Dispose();throw}
}
function Receive-BcPlanItemTask {
    param($Task,[Threading.CancellationToken]$Token)
    try{
        $result=$Task.powerShell.EndInvoke($Task.async)
        if($Task.powerShell.Streams.Error.Count -gt 0){foreach($item in $result){if($item.pair.spool){$item.pair.spool.Dispose()}};throw $Task.powerShell.Streams.Error[0]}
        if($Token.IsCancellationRequested){foreach($item in $result){if($item.pair.spool){$item.pair.spool.Dispose()}};return}
        if($result.Count -ne 1 -or $null -eq $result[0].pair){
            foreach($item in $result){if($item.pair.spool){$item.pair.spool.Dispose()}}
            throw 'Invalid plan item worker result.'
        }
        return $result[0]
    }finally{
        $Task.powerShell.Dispose()
        $Task.powerShell=$null;$Task.async=$null
    }
}
# Release the invocation and arguments as soon as a task has completed.
# Result stays in the ordered window; only completed disk spools qualify for reduced reservation.
function Complete-BcPlanItemTask {
    param($Task,[Threading.CancellationToken]$Token)
    if($Task.received){return}
    $Task.result=Receive-BcPlanItemTask $Task $Token
    $Task.received=$true
}
