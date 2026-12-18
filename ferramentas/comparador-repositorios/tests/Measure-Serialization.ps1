# Synthetic isolated history serialization experiment; never changes the production serializer.
[CmdletBinding()]
param([ValidateRange(1,100000)][int]$Records=20000,[ValidateRange(1,10)][int]$Repetitions=3)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
$sample='<Entry Prop="p" User="" NewStr="&amp; &quot; &#xA; &#x85; &#x2028; &#x2029; &#x1F600;"><Node Name="n"><Parent Name=""/></Node></Entry>'
$bytes=[Text.Encoding]::UTF8.GetBytes('<History>'+($sample*$Records)+'</History>')
$graph=[CentralBC.Comparator.HistoryObservation]::ObserveCaptured($bytes,$Records,134217728,[Threading.CancellationToken]::None)
$oracle=ConvertTo-Json -InputObject $graph -Depth 100 -Compress -WarningAction Stop
# Native Json.NET is a candidate only when already present in the host.
# It may use different escape rules, and covers only this explicit wire map.
$nativeType='Newtonsoft.Json.JsonConvert' -as [type]
if($nativeType){$null=$nativeType::SerializeObject($graph)}
for($repeat=1;$repeat -le $Repetitions;$repeat++){
    $modes=if(-not $nativeType){@('PowerShell')}elseif($repeat%2){@('PowerShell','NativeJsonNet')}else{@('NativeJsonNet','PowerShell')}
    foreach($mode in $modes){
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $json=if($mode -ceq 'PowerShell'){ConvertTo-Json -InputObject $graph -Depth 100 -Compress -WarningAction Stop}else{$nativeType::SerializeObject($graph)}
        $timer.Stop()
        $exact=$json -ceq $oracle
        $sameLogical=$false
        try{
            $normalized=ConvertTo-Json -InputObject (ConvertFrom-Json -InputObject $json) -Depth 100 -Compress -WarningAction Stop
            $expected=ConvertTo-Json -InputObject (ConvertFrom-Json -InputObject $oracle) -Depth 100 -Compress -WarningAction Stop
            $sameLogical=$normalized -ceq $expected
        }catch{}
        if($mode -ceq 'PowerShell' -and -not $exact){throw 'Reference serializer is not deterministic.'}
        [pscustomobject]@{hostVersion=$PSVersionTable.PSVersion.ToString();mode=$mode;repeat=$repeat;records=$Records;elapsedMs=$timer.Elapsed.TotalMilliseconds;utf16Chars=$json.Length;exactWire=$exact;normalizedRoundTrip=$sameLogical;scope='Synthetic history map only; not full Pair contract or production certification'}
        $json=$null;$normalized=$null;$expected=$null
    }
}
if(-not $nativeType){Write-Warning 'Native candidate unavailable in this host; no assembly loaded externally.'}
