# Structural positional evidence from secure DOMs supplied by the shared reader.
# Native traversal preserves positions, attributes and original DOM values.
if(-not (Test-Path Function:\Read-BcDefinitionXmlBytes)){. (Join-Path $PSScriptRoot '../../../compartilhado/definitions/leitor-definition.ps1')}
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
    param([byte[]]$Bytes,[long]$MaxCharacters=33554432,[int]$MaxBytes=33554432,[string]$RelativePath)
    if($null -eq $Bytes){throw 'Original XML capture unavailable.'}
    if($Bytes.LongLength -gt $MaxBytes){throw ('MaxXmlBytes: XML byte limit exceeded. Observed={0}; Limit={1}.' -f $Bytes.LongLength,$MaxBytes)}
    # Only the two allowlisted SVG public identifiers with the exact W3C system URI are ignored, never resolved.
    # All other DTDs, internal subsets and entity references remain prohibited.
    if([IO.Path]::GetExtension($RelativePath) -ieq '.svg'){
        $decoded=[CentralBC.Comparator.ExactText]::Decode($Bytes,$MaxBytes)
        $pattern='\A(?:<\?xml\s[^?]*\?>)?\s*(?<dtd><!DOCTYPE\s+svg\s+PUBLIC\s+"-//W3C//DTD SVG (?:1\.0|20010904)//EN"\s+"http://www\.w3\.org/TR/2001/REC-SVG-20010904/DTD/svg10\.dtd"\s*>)'
        $match=[regex]::Match($decoded.Text,$pattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant)
        if($match.Success){
            if($decoded.Text.Length -gt $MaxCharacters){throw ('MaxXmlCharacters: XML character limit exceeded. Observed={0}; Limit={1}.' -f $decoded.Text.Length,$MaxCharacters)}
            $declaration=$match.Groups['dtd']
            $text=$decoded.Text.Remove($declaration.Index,$declaration.Length)
            $settings=[Xml.XmlReaderSettings]::new()
            $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit;$settings.XmlResolver=$null;$settings.MaxCharactersInDocument=$MaxCharacters
            $inputReader=[IO.StringReader]::new($text)
            $reader=$null
            try{
                $reader=[Xml.XmlReader]::Create($inputReader,$settings)
                $doc=[Xml.XmlDocument]::new();$doc.XmlResolver=$null;$doc.PreserveWhitespace=$true;$doc.Load($reader)
                if($doc.DocumentElement.LocalName -cne 'svg' -or $doc.DocumentElement.NamespaceURI -cne 'http://www.w3.org/2000/svg'){throw 'Standard SVG declaration without SVG root.'}
                return ,$doc
            }finally{if($reader){$reader.Dispose()};$inputReader.Dispose()}
        }
    }
    return ,(Read-BcDefinitionXmlBytes -Bytes $Bytes -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes)
}
function Compare-BcCapturedXml {
    param([byte[]]$A,[byte[]]$B,[string]$RelativePath,[long]$MaxCharacters=33554432,[int]$MaxBytes=33554432,[int]$MaxNodes=100000,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    try{
        $left=Read-BcCapturedXml -Bytes $A -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes -RelativePath $RelativePath
        $right=Read-BcCapturedXml -Bytes $B -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes -RelativePath $RelativePath
        Compare-BcXmlStructure -A $left -B $right -MaxNodes $MaxNodes -CancellationToken $CancellationToken
    }catch{
        [pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=$_.Exception.Message}
    }
}
