# Code-confirmed XML history fields from the existing usage consumer.
# No DefaultValue filter, latest-record selection or assumed proprietary schema.
# Read only the bytes already verified by the package engine.
function Get-BcHistoryLiteralAttributes {
    param([Xml.XmlElement]$Element)
    foreach($attr in $Element.PSBase.Attributes){
        [pscustomobject]@{name=$attr.PSBase.Name;namespaceUri=$attr.PSBase.NamespaceURI;value=$attr.PSBase.Value}
    }
}
function Get-BcCapturedHistory {
    param([byte[]]$Bytes,[ValidateRange(1,100000)][int]$MaxRecords=20000,[int]$MaxBytes=33554432,[int]$MaxCharacters=33554432)
    if($null -eq $Bytes){return [pscustomobject]@{status='Absent';records=@();diagnostic=$null}}
    try{
        $doc=Read-BcCapturedXml -Bytes $Bytes -MaxBytes $MaxBytes -MaxCharacters $MaxCharacters
        $nodes=$doc.SelectNodes("//*[local-name()='Entry']")
        if($nodes.Count -eq 0){throw 'No Entry records recognized by the existing history vocabulary.'}
        if($nodes.Count -gt $MaxRecords){throw ('MaxHistoryRecords: History record limit exceeded. Observed={0}; Limit={1}.' -f $nodes.Count,$MaxRecords)}
        $index=0;$unrecognized=0
        $records=@(foreach($entry in $nodes){
            $index++
            $node=@($entry.SelectNodes("./*[local-name()='Node']"))
            $parent=if($node.Count -eq 1){@($node[0].SelectNodes("./*[local-name()='Parent']"))}else{@()}
            $parent=@($parent)
            $recordStatus=if($entry.HasAttribute('Prop') -and $node.Count -eq 1){'RecognizedFields'}else{'UnrecognizedShape'}
            if($recordStatus -eq 'UnrecognizedShape'){$unrecognized++}
            [pscustomobject]@{
                index=$index;status=$recordStatus
                property=$(if($entry.HasAttribute('Prop')){$entry.GetAttribute('Prop')})
                user=$(if($entry.HasAttribute('User')){$entry.GetAttribute('User')})
                timestampLiteral=$(if($entry.HasAttribute('Timestamp')){$entry.GetAttribute('Timestamp')})
                newValue=$(if($entry.HasAttribute('NewStr')){$entry.GetAttribute('NewStr')})
                nodeName=$(if($node.Count -eq 1 -and $node[0].HasAttribute('Name')){$node[0].GetAttribute('Name')})
                nodeType=$(if($node.Count -eq 1 -and $node[0].HasAttribute('Type')){$node[0].GetAttribute('Type')})
                parentName=$(if($parent.Count -eq 1 -and $parent[0].HasAttribute('Name')){$parent[0].GetAttribute('Name')})
                attributes=@(Get-BcHistoryLiteralAttributes $entry)
                nodeAttributes=@(if($node.Count -eq 1){Get-BcHistoryLiteralAttributes $node[0]})
                parentAttributes=@(if($parent.Count -eq 1){Get-BcHistoryLiteralAttributes $parent[0]})
            }
        })
        [pscustomobject]@{status=$(if($unrecognized){'PartialKnownFields'}else{'ObservedKnownFields'});records=$records;diagnostic='Literal attributes only; complete proprietary semantics and variants not certified.'}
    }catch{
        [pscustomobject]@{status='Inconclusive';records=@();diagnostic=$_.Exception.Message}
    }
}
