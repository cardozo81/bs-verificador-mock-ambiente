# Code-confirmed XML history fields from the existing usage consumer.
# No DefaultValue filter, latest-record selection or assumed proprietary schema.
# Read only the bytes already verified by the package engine.
function Get-BcCapturedHistory {
    param([byte[]]$Bytes,[ValidateRange(1,100000)][int]$MaxRecords=20000,[int]$MaxBytes=33554432,[int]$MaxCharacters=33554432,
          [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None,[ValidateRange(1,268435456)][int]$MaxDomCharacters=$MaxCharacters)
    if($null -eq $Bytes){return [pscustomobject]@{status='Absent';records=@();diagnostic=$null}}
    try{
        $CancellationToken.ThrowIfCancellationRequested()
        if($Bytes.LongLength -gt $MaxBytes){throw ('MaxXmlBytes: XML byte limit exceeded. Observed={0}; Limit={1}.' -f $Bytes.LongLength,$MaxBytes)}
        try{
            $history=[CentralBC.Comparator.HistoryObservation]::ObserveCaptured($Bytes,$MaxRecords,$MaxCharacters,$CancellationToken)
            return ,$history
        }catch{
            $CancellationToken.ThrowIfCancellationRequested()
            $cause=$_.Exception
            while($null -ne $cause.InnerException){$cause=$cause.InnerException}
            if($cause -isnot [Xml.XmlException]){throw}
            # A proven character quota cannot be lifted by the same-budget DTD fallback.
            if($cause.Message.IndexOf('MaxCharactersInDocument',[StringComparison]::OrdinalIgnoreCase) -ge 0){
                if($PSBoundParameters.ContainsKey('MaxDomCharacters')){throw ('MaxHistoryXmlCharacters: XML character limit exceeded. Limit={0}.' -f $MaxCharacters)}
                throw
            }
            # Existing restricted external DOCTYPE fallback; never retry record limits.
            $ignored=$false
            $doc=Read-BcCapturedXml -Bytes $Bytes -MaxBytes $MaxBytes -MaxCharacters ([Math]::Min($MaxCharacters,$MaxDomCharacters)) -RelativePath 'Editor/History.log' -DtdIgnored ([ref]$ignored)
            $history=[CentralBC.Comparator.HistoryObservation]::Observe($doc,$MaxRecords,$CancellationToken)
            if($ignored){$history.Add('doctypeIgnored',$true)}
            return ,$history
        }
    }catch{
        $CancellationToken.ThrowIfCancellationRequested()
        $cause=$_.Exception
        while($null -ne $cause.InnerException){$cause=$cause.InnerException}
        if($cause -is [OutOfMemoryException]){throw}
        [pscustomobject]@{status='Inconclusive';records=@();diagnostic=$cause.Message}
    }
}
