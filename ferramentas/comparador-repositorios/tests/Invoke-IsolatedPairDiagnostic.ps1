# Explicit engineering diagnostic; child process owns all captures and
# evidence. This is not a production scheduler or a resumable comparison.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$FileA,
    [Parameter(Mandatory)][string]$FileB,
    [Parameter(Mandatory)][string]$WorkspaceDirectory,
    [ValidateRange(1,86400)][int]$TimeoutSeconds=1800,
    [ValidateRange(1,268435456)][int]$MaxCaptureBytes=268435456,
    [ValidateRange(1,268435456)][int]$MaxEntryBytes=268435456,
    [ValidateRange(1,1073741824)][long]$MaxTotalBytes=1073741824,
    [ValidateRange(1,10000)][int]$MaxEntries=10000,
    [ValidateRange(1,134217728)][long]$MaxXmlCharacters=134217728,
    [ValidateRange(1,1000000)][int]$MaxLines=1000000,
    [ValidateRange(1,1000000)][int]$MaxXmlNodes=1000000,
    [ValidateRange(1,32000000)][long]$MaxCells=32000000,
    [ValidateRange(1,1000000)][int]$MaxPackageRows=1000000,
    [ValidateRange(1,8589934592)][long]$MaxEvidenceBytes=8589934592,
    [switch]$RunDiff,
    [switch]$RunCompactAlignment
)
$ErrorActionPreference='Stop'
$utf8=[Text.UTF8Encoding]::new($false,$true)
$arguments=@{FileA=[IO.Path]::GetFullPath($FileA);FileB=[IO.Path]::GetFullPath($FileB);WorkspaceDirectory=[IO.Path]::GetFullPath($WorkspaceDirectory);
    MaxCaptureBytes=$MaxCaptureBytes;MaxEntryBytes=$MaxEntryBytes;MaxTotalBytes=$MaxTotalBytes;MaxEntries=$MaxEntries;
    MaxXmlCharacters=$MaxXmlCharacters;MaxLines=$MaxLines;MaxXmlNodes=$MaxXmlNodes;MaxCells=$MaxCells;MaxPackageRows=$MaxPackageRows;MaxEvidenceBytes=$MaxEvidenceBytes;
    RunProductionEvidence=$true;RunDiff=[bool]$RunDiff;RunCompactAlignment=[bool]$RunCompactAlignment}
$payload=[Convert]::ToBase64String($utf8.GetBytes((ConvertTo-Json -InputObject $arguments -Compress)))
$scriptPath=[Convert]::ToBase64String($utf8.GetBytes((Join-Path $PSScriptRoot 'Measure-IncompletePair.ps1')))
# Base64 literals contain no PowerShell metacharacters. Paths are never
# interpolated as commands or interpreted through a shell.
$command=@'
$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
try{
    $parameters=@{}
    $json=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__ARGS__'))|ConvertFrom-Json
    foreach($property in $json.PSObject.Properties){$parameters[$property.Name]=$property.Value}
    $scriptPath=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__SCRIPT__'))
    & $scriptPath @parameters
    exit 0
}catch{
    # Fixed numeric exit classes; a bounded metadata envelope contains only
    # exception type and script line, never the exception message or path.
    $cause=$_.Exception;$oom=$false
    while($cause.InnerException){if($cause -is [OutOfMemoryException]){$oom=$true};$cause=$cause.InnerException}
    if($cause -is [OutOfMemoryException]){$oom=$true}
    if($oom){exit 91}
    [pscustomobject]@{status='ChildFailed';type=$cause.GetType().Name;line=$_.InvocationInfo.ScriptLineNumber}|ConvertTo-Json -Compress
    exit 92
}
'@
$command=$command.Replace('__ARGS__',$payload).Replace('__SCRIPT__',$scriptPath)
$encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
$info=[Diagnostics.ProcessStartInfo]::new()
$info.FileName=Join-Path $PSHOME $(if($PSVersionTable.PSEdition -ceq 'Core'){'pwsh.exe'}else{'powershell.exe'})
$info.Arguments='-NoProfile -NonInteractive -EncodedCommand '+$encoded
$info.UseShellExecute=$false;$info.CreateNoWindow=$true
$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
$info.StandardOutputEncoding=$utf8;$info.StandardErrorEncoding=$utf8
$child=[Diagnostics.Process]::new();$child.StartInfo=$info
$clock=[Diagnostics.Stopwatch]::StartNew()
$started=$false;$status='ChildFailed';$exitCode=$null;$profile=$null;$failure=$null;$peakPrivate=0L
# Concurrent bounded drains avoid pipe deadlock. Never return stderr or
# partial stdout. Bound even a malfunctioning trusted diagnostic.
$outBuffer=New-Object char[] 8192;$errBuffer=New-Object char[] 4096
$output=[Text.StringBuilder]::new();$errCount=0L
try{
    if(-not $child.Start()){throw 'Child start failed.'};$started=$true
    $outTask=$child.StandardOutput.ReadAsync($outBuffer,0,$outBuffer.Length)
    $errTask=$child.StandardError.ReadAsync($errBuffer,0,$errBuffer.Length)
    while($true){
        if($clock.Elapsed.TotalSeconds -ge $TimeoutSeconds){$status='TimedOut';break}
        if($outTask -and $outTask.IsCompleted){
            $n=$outTask.GetAwaiter().GetResult()
            if($n -eq 0){$outTask=$null}
            elseif($output.Length+$n -gt 4194304){$status='ChildOutputLimit';break}
            else{[void]$output.Append($outBuffer,0,$n);$outTask=$child.StandardOutput.ReadAsync($outBuffer,0,$outBuffer.Length)}
        }
        if($errTask -and $errTask.IsCompleted){
            $n=$errTask.GetAwaiter().GetResult()
            if($n -eq 0){$errTask=$null}
            else{
                $errCount+=$n
                if($errCount -gt 65536){$status='ChildOutputLimit';break}
                $errTask=$child.StandardError.ReadAsync($errBuffer,0,$errBuffer.Length)
            }
        }
        if($child.HasExited -and -not $outTask -and -not $errTask){
            $exitCode=$child.ExitCode
            if($exitCode -eq 91){$status='ProcessMemoryExhausted'}
            elseif($exitCode -eq 92){
                try{
                    $parsed=ConvertFrom-Json -InputObject $output.ToString() -ErrorAction Stop
                    if($parsed.status -ceq 'ChildFailed' -and [string]$parsed.type -cmatch '^[A-Za-z][A-Za-z0-9_]{0,79}$' -and $parsed.line -ge 0 -and $parsed.line -le 1000000){
                        $failure=[pscustomobject]@{type=[string]$parsed.type;line=[int]$parsed.line}
                    }
                }catch{}
            }
            elseif($exitCode -eq 0){
                try{
                    $parsed=ConvertFrom-Json -InputObject $output.ToString() -ErrorAction Stop
                    if($parsed.status -cne 'ObservedDiagnosticOnly' -or $null -eq $parsed.production){throw 'Invalid child contract.'}
                    $profile=$parsed;$status='ObservedDiagnosticOnly'
                }catch{$status='InvalidChildResult'}
            }
            break
        }
        if(-not $child.HasExited){
            try{$child.Refresh();$peakPrivate=[Math]::Max($peakPrivate,$child.PrivateMemorySize64)}catch{}
        }
        Start-Sleep -Milliseconds 25
    }
}catch{
    # Startup/transport errors are not child results. Suppress raw process
    # exception details, which may contain local paths or source text.
    $status=if($started){'ChildTransportFailed'}else{'ChildStartFailed'}
    $profile=$null
}finally{
    if($started -and -not $child.HasExited){
        try{$child.Kill();[void]$child.WaitForExit(5000)}catch{}
    }
    $child.Dispose()
}
[pscustomobject]@{status=$status;childExitCode=$exitCode;elapsedMs=$clock.Elapsed.TotalMilliseconds;sampledPeakPrivateBytes=$peakPrivate;profile=$profile;failure=$failure;publishable=$false;policy='Fresh supervised child; bounded diagnostic output; no certified repository comparison'}
