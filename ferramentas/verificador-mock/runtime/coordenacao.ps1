# Coordination only. The individual engines keep their result contracts.
function Invoke-MockAuditComposition {
    [CmdletBinding()]
    param(
        [ValidateSet('Endpoints','Ambos')][string]$Scope,
        [string]$EnvironmentName,[string[]]$Roots,[string[]]$UsageDirectories,
        [System.Collections.IDictionary]$Config,[hashtable]$DirectoryErrors=@{},
        [string[]]$InitialWarnings=@(),[string]$Discovery='Imediata',
        [DateTimeOffset]$StartedAt=[DateTimeOffset]::Now,
        [ValidateRange(1,512)][int]$HistoryMaxMiB=128
    )
    $usage=$null
    $endpoints=$null
    $failures=@()
    if ($Scope -eq 'Ambos') {
        try {
            . (Join-Path $PSScriptRoot 'motores\utilizacao\auditoria.ps1')
            if ($Config.attributeName -isnot [string] -or [string]::IsNullOrWhiteSpace($Config.attributeName)) { throw 'attributeName deve ser texto nao vazio.' }
            # Preserve independent usage results if the shared endpoint identifier is invalid.
            $usageIdentifier=if($Config.mockIdentifier -is [string] -and -not [string]::IsNullOrWhiteSpace($Config.mockIdentifier)){$Config.mockIdentifier}else{''}
            $usage=Invoke-MockUsageAudit -MockIdentifier $usageIdentifier -EnvironmentName $EnvironmentName -AttributeName $Config.attributeName -Directories $UsageDirectories -DirectoryErrors $DirectoryErrors -InitialWarnings $InitialWarnings -Discovery $Discovery -StartedAt $StartedAt -HistoryMaxMiB $HistoryMaxMiB
        } catch { $failures += [ordered]@{ engine='utilizacao'; status='Falha'; message=$_.Exception.Message } }
    }
    try {
        . (Join-Path $PSScriptRoot 'motores\endpoints\auditoria.ps1')
        if ($Config.mockIdentifier -isnot [string] -or [string]::IsNullOrWhiteSpace($Config.mockIdentifier)) { throw 'mockIdentifier deve ser texto nao vazio.' }
        $endpoints=Invoke-MockEndpointAudit -EnvironmentName $EnvironmentName -Directories $Roots -MockIdentifier $Config.mockIdentifier
    } catch { $failures += [ordered]@{ engine='endpoints'; status='Falha'; message=$_.Exception.Message } }
    $status='Concluido'
    $exitCode=0
    if ($null -eq $usage -and $null -eq $endpoints) { $status='Falha'; $exitCode=1 }
    elseif ($failures.Count -gt 0 -or ($null -ne $usage -and $usage.executionStatus -eq 'Parcial') -or ($null -ne $endpoints -and $endpoints.executionStatus -eq 'Parcial')) { $status='Parcial'; $exitCode=2 }
    elseif (($null -eq $usage -or $usage.executionStatus -eq 'SemDados') -and ($null -eq $endpoints -or $endpoints.executionStatus -eq 'SemDados')) { $status='SemDados' }
    $finish=[DateTimeOffset]::Now
    [ordered]@{
        contractVersion=1; engine='composicao'; scope=$Scope; environment=$EnvironmentName
        executionStatus=$status; exitCode=$exitCode; start=$StartedAt.ToString('o'); finish=$finish.ToString('o'); duration=($finish-$StartedAt).ToString()
        usage=$usage; endpoints=$endpoints; failures=$failures
    }
}
