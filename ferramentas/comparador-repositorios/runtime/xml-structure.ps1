# Structural positional evidence from secure DOMs supplied by the shared reader.
# Native traversal preserves positions, attributes and original DOM values.
function Get-BcXmlStructure {
    param([Parameter(Mandatory)][Xml.XmlDocument]$Document,[int]$MaxNodes=100000,[int]$MaxDepth=128)
    return ,([CentralBC.Comparator.XmlStructuralObservation]::Observe($Document,$MaxNodes,$MaxDepth,$false,[Threading.CancellationToken]::None).Nodes)
}
function Get-BcDefinitionInventory {
    param([Parameter(Mandatory)][Xml.XmlDocument]$Document,[int]$MaxNodes=100000,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    [CentralBC.Comparator.XmlStructuralObservation]::Observe($Document,$MaxNodes,128,$true,$CancellationToken)
}
function Compare-BcObservedXmlTrees {
    param($Left,$Right,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    $differences=[CentralBC.Comparator.XmlStructuralObservation]::Compare($Left,$Right,$CancellationToken)
    [pscustomobject]@{status=$(if($differences.Length){'Different'}else{'Equal'});alignment='OrdinalChildPosition';differences=$differences;
        xmlComments=[pscustomobject]@{status='ObservedXmlNodes';A=$Left.Comments;B=$Right.Comments;limitation='XML comment nodes only; no proprietary comment file semantics inferred.'};diagnostic=$null}
}
function Compare-BcXmlStructure {
    param([Parameter(Mandatory)][Xml.XmlDocument]$A,[Parameter(Mandatory)][Xml.XmlDocument]$B,[int]$MaxNodes=100000,
          [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    try{
        $left=[CentralBC.Comparator.XmlStructuralObservation]::Observe($A,$MaxNodes,128,$false,$CancellationToken)
        if([object]::ReferenceEquals($A,$B)){$right=$left}else{$right=[CentralBC.Comparator.XmlStructuralObservation]::Observe($B,$MaxNodes,128,$false,$CancellationToken)}
        Compare-BcObservedXmlTrees $left $right -CancellationToken $CancellationToken
    }catch{
        [pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=$_.Exception.Message}
    }
}

# External XML has no archive entry; use the same native reader policy as
# Read-BcDefinitionXmlEntry, without changing its legacy contract.
function Read-BcCapturedXml {
    param([byte[]]$Bytes,[long]$MaxCharacters=33554432,[int]$MaxBytes=33554432)
    if($null -eq $Bytes){throw 'Original XML capture unavailable.'}
    if($Bytes.LongLength -gt $MaxBytes){throw ('MaxXmlBytes: XML byte limit exceeded. Observed={0}; Limit={1}.' -f $Bytes.LongLength,$MaxBytes)}
    $stream=[IO.MemoryStream]::new($Bytes,$false)
    $reader=$null
    try{
        $settings=New-Object Xml.XmlReaderSettings
        $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver=$null
        $settings.MaxCharactersInDocument=$MaxCharacters
        $reader=[Xml.XmlReader]::Create($stream,$settings)
        $xml=New-Object Xml.XmlDocument
        $xml.XmlResolver=$null
        $xml.PreserveWhitespace=$true
        $xml.Load($reader)
        return ,$xml
    }finally{
        if($null -ne $reader){$reader.Dispose()}
        $stream.Dispose()
    }
}
function Compare-BcCapturedXml {
    param([byte[]]$A,[byte[]]$B,[long]$MaxCharacters=33554432,[int]$MaxBytes=33554432,[int]$MaxNodes=100000,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    try{
        $left=Read-BcCapturedXml -Bytes $A -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes
        $right=Read-BcCapturedXml -Bytes $B -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes
        Compare-BcXmlStructure -A $left -B $right -MaxNodes $MaxNodes -CancellationToken $CancellationToken
    }catch{
        [pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=$_.Exception.Message}
    }
}
