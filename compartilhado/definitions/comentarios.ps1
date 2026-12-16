# Generic structural association. No dependency on Definition type, node type or name.
# One index per open package; no persistent cache, no extraction to disk.
function ConvertTo-BcCommentUuid {
    param([AllowNull()][AllowEmptyString()][string]$Value)
    $guid=[Guid]::Empty
    if($null -ne $Value -and $Value.Length -eq 36 -and [Guid]::TryParseExact($Value,'D',[ref]$guid)){return $guid.ToString('D')}
    return ''
}
function Get-BcAttributeUuidNodes {
    param([Xml.XmlElement]$Attribute)
    $Attribute.SelectNodes("./*[local-name()='UUID' and namespace-uri()=namespace-uri(..)]")
}
function New-BcDefinitionCommentIndex {
    param([Parameter(Mandatory)][IO.Compression.ZipArchive]$Archive,[Parameter(Mandatory)][Xml.XmlDocument]$Document)
    $index=[ordered]@{state='Unknown';reason='CommentFileUnavailable';source='Editor/Comments.xml';document=$Document;owners=@{};records=@{};complete=$false}
    try{
        $candidates=@($Archive.Entries | Where-Object { [string]::Equals($_.FullName,$index.source,[StringComparison]::OrdinalIgnoreCase) })
        if($candidates.Count -eq 0){$index.reason='CommentFileMissing';return $index}
        if($candidates.Count -ne 1 -or $candidates[0].FullName -cne $index.source){$index.reason='CommentFileAmbiguous';return $index}
        $entry=Get-BcPackageEntry -Archive $Archive -InternalPath $index.source
        $xml=Read-BcDefinitionXmlEntry -Entry $entry -MaxBytes 33554432 -MaxCharacters 33554432
        $root=$xml.DocumentElement
        if($null -eq $root -or $root.Name -cne 'Comments' -or $root.NamespaceURI -ne ''){$index.reason='CommentSchemaUnknown';return $index}
        foreach($node in $Document.SelectNodes("//*[local-name()='UUID' and namespace-uri()=namespace-uri(..)]")){
            if(@($node.SelectNodes('./*')).Count -gt 0){continue}
            $id=ConvertTo-BcCommentUuid $node.InnerText
            if($id){if($index.owners.ContainsKey($id)){$index.owners[$id]++}else{$index.owners[$id]=1}}
        }
        $index.complete=$true
        foreach($node in $root.ChildNodes){
            if($node.NodeType -ne [Xml.XmlNodeType]::Element){
                if($node.NodeType -in @([Xml.XmlNodeType]::Text,[Xml.XmlNodeType]::CDATA) -and -not [string]::IsNullOrWhiteSpace($node.Value)){$index.complete=$false}
                continue
            }
            if($node.Name -cne 'Comment' -or $node.NamespaceURI -ne ''){$index.complete=$false;continue}
            $id=ConvertTo-BcCommentUuid ($node.GetAttribute('Uuid'))
            if(-not $id){$index.complete=$false;continue}
            if($index.records.ContainsKey($id)){
                $index.records[$id]=[ordered]@{state='Unknown';original=$null;reason='DuplicateCommentUuid'}
                continue
            }
            $contents=@($node.SelectNodes('./Content'))
            if($contents.Count -ne 1 -or @($contents[0].SelectNodes('./*')).Count -ne 0 -or @($node.SelectNodes('./*')).Count -ne 1){
                $index.records[$id]=[ordered]@{state='Unknown';original=$null;reason='CommentContentUnknown'}
                continue
            }
            $index.records[$id]=[ordered]@{state='Present';original=$contents[0].InnerText;reason='UuidMatched'}
        }
        $index.state='Read';$index.reason=if($index.complete){'CommentFileRead'}else{'CommentSchemaPartial'}
    }catch{
        $index.state='Unknown';$index.reason='CommentFileUnreadable';$index.records.Clear();$index.complete=$false
    }
    return $index
}
function Get-BcDefinitionAttributeComment {
    param([Parameter(Mandatory)][Xml.XmlElement]$Attribute,$CommentIndex)
    $result=[ordered]@{state='Unknown';original=$null;reason='CommentIndexUnavailable';source='Editor/Comments.xml'}
    if($null -eq $CommentIndex){return $result}
    if(-not [object]::ReferenceEquals($Attribute.OwnerDocument,$CommentIndex.document)){$result.reason='AttributeOutsidePackage';return $result}
    if($CommentIndex.state -ne 'Read'){$result.reason=$CommentIndex.reason;return $result}
    $nodes=@(Get-BcAttributeUuidNodes -Attribute $Attribute)
    if($nodes.Count -ne 1 -or @($nodes[0].SelectNodes('./*')).Count -gt 0){$result.reason='AttributeUuidUnknown';return $result}
    $id=ConvertTo-BcCommentUuid $nodes[0].InnerText
    if(-not $id){$result.reason='AttributeUuidUnknown';return $result}
    if(-not $CommentIndex.owners.ContainsKey($id) -or $CommentIndex.owners[$id] -ne 1){$result.reason='AttributeUuidAmbiguous';return $result}
    if($CommentIndex.records.ContainsKey($id)){
        $record=$CommentIndex.records[$id]
        $result.state=$record.state;$result.original=$record.original;$result.reason=$record.reason
    }elseif($CommentIndex.complete){
        $result.state='Missing';$result.reason='NoMatchingComment'
    }else{$result.reason='CommentSchemaPartial'}
    return $result
}
