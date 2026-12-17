# Code-confirmed XML history fields from the existing usage consumer.
# No DefaultValue filter, latest-record selection or assumed proprietary schema.
# Read only the bytes already verified by the package engine.
function Get-BcCapturedHistory {
    param([byte[]]$Bytes,[ValidateRange(1,100000)][int]$MaxRecords=20000,[int]$MaxBytes=33554432,[int]$MaxCharacters=33554432,
          [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    if($null -eq $Bytes){return [pscustomobject]@{status='Absent';records=@();diagnostic=$null}}
    try{
        $CancellationToken.ThrowIfCancellationRequested()
        $ignored=$false
        $doc=Read-BcCapturedXml -Bytes $Bytes -MaxBytes $MaxBytes -MaxCharacters $MaxCharacters -RelativePath 'Editor/History.log' -DtdIgnored ([ref]$ignored)
        $history=[CentralBC.Comparator.HistoryObservation]::Observe($doc,$MaxRecords,$CancellationToken)
        if($ignored){$history.Add('doctypeIgnored',$true)}
        return ,$history
    }catch{
        $CancellationToken.ThrowIfCancellationRequested()
        $cause=$_.Exception
        while($null -ne $cause.InnerException){$cause=$cause.InnerException}
        [pscustomobject]@{status='Inconclusive';records=@();diagnostic=$cause.Message}
    }
}
