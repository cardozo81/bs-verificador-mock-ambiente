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
        $observed=[CentralBC.Comparator.XmlStructuralObservation]::CompareDocuments($A,$B,$MaxNodes,128,$CancellationToken)
        [pscustomobject]@{status=$(if($observed.Differences.Length){'Different'}else{'Equal'});alignment='OrdinalChildPosition';differences=$observed.Differences;
            xmlComments=[pscustomobject]@{status='ObservedXmlNodes';A=$observed.CommentsA;B=$observed.CommentsB;limitation='XML comment nodes only; no proprietary comment file semantics inferred.'};diagnostic=$null}
    }catch{
        $CancellationToken.ThrowIfCancellationRequested()
        $cause=$_.Exception
        while($null -ne $cause.InnerException){$cause=$cause.InnerException}
        if($cause -is [OutOfMemoryException]){throw}
        [pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=$cause.Message}
    }
}

# External XML has no archive entry; use the same native reader policy as
# Read-BcDefinitionXmlEntry, without changing its legacy contract.
function Read-BcCapturedXml {
    param([byte[]]$Bytes,[long]$MaxCharacters=33554432,[int]$MaxBytes=33554432,[string]$RelativePath,[ref]$DtdIgnored)
    if($DtdIgnored){$DtdIgnored.Value=$false}
    if($null -eq $Bytes){throw 'Original XML capture unavailable.'}
    if($Bytes.LongLength -gt $MaxBytes){throw ('MaxXmlBytes: XML byte limit exceeded. Observed={0}; Limit={1}.' -f $Bytes.LongLength,$MaxBytes)}
    # Prefer the original secure native reader; preserve its encoding/limit policy.
    try{return ,(Read-BcDefinitionXmlBytes -Bytes $Bytes -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes)}
    catch{
        if(-not $RelativePath){throw}
        $original=$_
        $cause=$_.Exception
        while($null -ne $cause.InnerException){$cause=$cause.InnerException}
        if($cause -is [Xml.XmlException] -and $cause.Message.IndexOf('MaxCharactersInDocument',[StringComparison]::OrdinalIgnoreCase) -ge 0){throw}
        $decoded=[CentralBC.Comparator.ExactText]::Decode($Bytes,$MaxBytes)
        # Only a structurally external DOCTYPE in the prolog can be ignored.
        # A quoted system/public identifier is never resolved, regardless of its URI.
        # No internal subset is accepted here; other DTDs fall back to Prohibit.
        $pattern='\A(?:<\?xml[ \t\r\n][^?]*\?>)?(?:[ \t\r\n]|<!--(?:(?!--)[\s\S])*?-->|<\?(?!xml(?:[ \t\r\n]|\?>))[^?]*(?:\?(?!>)[^?]*)*\?>)*<!DOCTYPE[ \t\r\n]+[^\s<>\[\]''"=]+[ \t\r\n]+(?:SYSTEM[ \t\r\n]+(?:"[^"]*"|''[^'']*'')|PUBLIC[ \t\r\n]+(?:"[^"]*"|''[^'']*'')[ \t\r\n]+(?:"[^"]*"|''[^'']*''))[ \t\r\n]*>'
        $match=[regex]::Match($decoded.Text,$pattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant,[TimeSpan]::FromSeconds(2))
        if(-not $match.Success){throw $original}
        if($decoded.Text.Length -gt $MaxCharacters){throw ('MaxXmlCharacters: XML character limit exceeded. Observed={0}; Limit={1}.' -f $decoded.Text.Length,$MaxCharacters)}
        # The native XML parser still checks declaration syntax and the entire
        # document. Ignore discards external DTD, never loads or expands it.
        $settings=[Xml.XmlReaderSettings]::new()
        $settings.DtdProcessing=[Xml.DtdProcessing]::Ignore;$settings.XmlResolver=$null;$settings.MaxCharactersInDocument=$MaxCharacters
        $inputReader=[IO.StringReader]::new($decoded.Text);$reader=$null
        try{
            $reader=[Xml.XmlReader]::Create($inputReader,$settings)
            $doc=[Xml.XmlDocument]::new();$doc.XmlResolver=$null;$doc.PreserveWhitespace=$true;$doc.Load($reader)
            if($DtdIgnored){$DtdIgnored.Value=$true}
            return ,$doc
        }finally{if($reader){$reader.Dispose()};$inputReader.Dispose()}
    }
}
function Compare-BcCapturedXml {
    param([byte[]]$A,[byte[]]$B,[string]$RelativePath,[long]$MaxCharacters=33554432,[int]$MaxBytes=33554432,[int]$MaxNodes=100000,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None,
        [switch]$BoundedSpool,[ValidateRange(0,1000000)][int]$MaxDifferences=1000000,[long]$RemainingRetainedBytes=134217728)
    try{
        if($null -eq $A -or $null -eq $B){throw 'Original XML capture unavailable.'}
        $largest=[Math]::Max($A.LongLength,$B.LongLength)
        if($largest -gt $MaxBytes){throw ('MaxXmlBytes: XML byte limit exceeded. Observed={0}; Limit={1}.' -f $largest,$MaxBytes)}
        try{
            $bounded=$BoundedSpool -and $largest -ge 1048576
            if($bounded){
                if($RemainingRetainedBytes -le 0){throw 'MaxCompactXmlEvidenceBytes: retained XML evidence budget exceeded. Observed at least=1; Limit=0.'}
                $effectiveNodes=if($MaxNodes -eq 1000000){2000000}else{$MaxNodes}
                $observed=[CentralBC.Comparator.StreamingXmlComparison]::CompareBounded($A,$B,$MaxCharacters,$effectiveNodes,128,$MaxDifferences,[long][Math]::Min(134217728,$RemainingRetainedBytes),$CancellationToken)
            }else{$observed=[CentralBC.Comparator.StreamingXmlComparison]::Compare($A,$B,$MaxCharacters,$MaxNodes,128,$CancellationToken)}
            $result=[pscustomobject]@{status=$(if($observed.Differences.Length){'Different'}else{'Equal'});alignment='OrdinalChildPosition';differences=$observed.Differences;
                xmlComments=[pscustomobject]@{status='ObservedXmlNodes';A=$observed.CommentsA;B=$observed.CommentsB;limitation='XML comment nodes only; no proprietary comment file semantics inferred.'};diagnostic=$null}
            if($bounded){$result|Add-Member -NotePropertyName bcRetainedEstimateBytes -NotePropertyValue $observed.RetainedEstimateBytes}
            return $result
        }catch{
            $CancellationToken.ThrowIfCancellationRequested()
            $cause=$_.Exception
            while($null -ne $cause.InnerException){$cause=$cause.InnerException}
            if($cause -isnot [Xml.XmlException] -and $cause -isnot [NotSupportedException]){throw}
            if($cause -is [Xml.XmlException] -and $cause.Message.IndexOf('MaxCharactersInDocument',[StringComparison]::OrdinalIgnoreCase) -ge 0){throw}
        }
        $ignoredA=$false;$ignoredB=$false
        $left=Read-BcCapturedXml -Bytes $A -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes -RelativePath $RelativePath -DtdIgnored ([ref]$ignoredA)
        $right=Read-BcCapturedXml -Bytes $B -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes -RelativePath $RelativePath -DtdIgnored ([ref]$ignoredB)
        $result=Compare-BcXmlStructure -A $left -B $right -MaxNodes $MaxNodes -CancellationToken $CancellationToken
        if($ignoredA -or $ignoredB){$result|Add-Member -NotePropertyName doctypeIgnored -NotePropertyValue ([pscustomobject]@{A=$ignoredA;B=$ignoredB;policy='ExternalDeclarationNotResolved; original text retained; no DTD validation'})}
        $result
    }catch{
        $CancellationToken.ThrowIfCancellationRequested()
        $cause=$_.Exception
        while($null -ne $cause.InnerException){$cause=$cause.InnerException}
        if($cause -is [OutOfMemoryException]){throw}
        [pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=$cause.Message}
    }
}
