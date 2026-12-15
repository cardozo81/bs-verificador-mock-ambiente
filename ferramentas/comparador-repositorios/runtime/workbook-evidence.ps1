# Literal OOXML projection using verified ZIP members and shared secure XML parser.
# Never executes Excel, macros, formulas or external relationships.
function Read-BcWorkbookXml($Package,[string]$Part,$Limits,[Threading.CancellationToken]$Token){
    if(-not $Package.index.ContainsKey($Part)){throw ('Missing workbook part: '+$Part)}
    $entry=Read-BcVerifiedPackageEntry $Package.index[$Part] $Limits.MaxZipEntryBytes $Token
    return ,(Read-BcCapturedXml -Bytes $entry.bytes -MaxBytes $Limits.MaxXmlBytes -MaxCharacters $Limits.MaxXmlCharacters)
}
function Resolve-BcWorkbookPart([string]$Base,[string]$Target){
    if(-not $Target -or $Target -match '[\\:%?#]' -or $Target.StartsWith('//')){throw 'Unsupported workbook relationship target.'}
    $parts=New-Object 'System.Collections.Generic.List[string]'
    if(-not $Target.StartsWith('/') -and $Base.Contains('/')){
        foreach($part in $Base.Substring(0,$Base.LastIndexOf('/')).Split('/')){$parts.Add($part)}
    }
    foreach($part in $Target.TrimStart('/').Split('/')){
        if($part -ceq '..'){if($parts.Count -eq 0){throw 'Relationship escapes package.'};$parts.RemoveAt($parts.Count-1)}
        elseif($part -ceq '.' -or -not $part){throw 'Invalid relationship segment.'}
        else{$parts.Add($part)}
    }
    $name=$parts -join '/'
    if(-not (Test-BcInternalPath $name)){throw 'Invalid workbook part.'}
    $name
}
function Get-BcWorkbookRels($Doc,[string]$Base){
    if($Doc.DocumentElement.LocalName -cne 'Relationships' -or $Doc.DocumentElement.NamespaceURI -cne 'http://schemas.openxmlformats.org/package/2006/relationships'){throw 'Invalid OPC relationships.'}
    $map=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach($rel in $Doc.DocumentElement.ChildNodes){
        if($rel -isnot [Xml.XmlElement]){continue}
        $id=$rel.GetAttribute('Id')
        if($rel.LocalName -cne 'Relationship' -or $rel.NamespaceURI -cne $Doc.DocumentElement.NamespaceURI -or -not $id -or $map.ContainsKey($id)){throw 'Invalid or duplicate relationship.'}
        $map.Add($id,[pscustomobject]@{type=$rel.GetAttribute('Type');mode=$rel.GetAttribute('TargetMode');target=$rel.GetAttribute('Target');base=$Base})
    }
    return ,$map
}
function Get-BcWorkbookRelatedPart($Rel,[string]$Type){
    if($null -eq $Rel -or $Rel.type -cne ('http://schemas.openxmlformats.org/officeDocument/2006/relationships/'+$Type) -or ($Rel.mode -and $Rel.mode -cne 'Internal')){throw ('Unsupported or external relationship: '+$Type)}
    Resolve-BcWorkbookPart $Rel.base $Rel.target
}
function Add-BcWorkbookField($Map,[string]$Sheet,[string]$Cell,[string]$Property,[AllowEmptyString()][string]$Value,[int]$Limit){
    if($Map.Count -ge $Limit){throw 'MaxPackageRows: workbook field budget exceeded.'}
    $key=$Sheet+[char]0+$Cell+[char]0+$Property
    if($Map.ContainsKey($key)){throw 'Duplicate workbook field.'}
    $Map.Add($key,[pscustomobject]@{sheet=$Sheet;cell=$Cell;property=$Property;value=$Value})
}
function Get-BcWorkbookText($Node,[string]$Namespace){
    $sb=New-Object Text.StringBuilder
    foreach($t in $Node.SelectNodes("./*[local-name()='t']|./*[local-name()='r']/*[local-name()='t']")){
        if($t.NamespaceURI -cne $Namespace){throw 'Unsupported string namespace.'}
        [void]$sb.Append($t.InnerText)
    }
    $sb.ToString()
}
function Read-BcWorkbookInventory([byte[]]$Bytes,$Limits,[Threading.CancellationToken]$Token){
    $package=Open-BcComparisonPackage $Bytes $Limits.MaxZipEntries $Limits.MaxZipEntryBytes $Limits.MaxZipTotalBytes
    try{
        $ns='http://schemas.openxmlformats.org/spreadsheetml/2006/main'
        $relNs='http://schemas.openxmlformats.org/officeDocument/2006/relationships'
        $map=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        $parts=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        foreach($part in $package.index.Keys){
            $Token.ThrowIfCancellationRequested()
            $entry=Read-BcVerifiedPackageEntry $package.index[$part] $Limits.MaxZipEntryBytes $Token
            $parts.Add($part,$entry.sha256)
        }
        $entry=$null
        $types=Read-BcWorkbookXml $package '[Content_Types].xml' $Limits $Token
        if($types.DocumentElement.LocalName -cne 'Types' -or $types.DocumentElement.NamespaceURI -cne 'http://schemas.openxmlformats.org/package/2006/content-types'){throw 'Invalid OPC content types.'}
        $rels=Get-BcWorkbookRels (Read-BcWorkbookXml $package '_rels/.rels' $Limits $Token) ''
        $office=@($rels.Values|Where-Object {$_.type -ceq ($relNs+'/officeDocument')})
        if($office.Count -ne 1){throw 'Workbook root relationship must be unique.'}
        $bookPart=Get-BcWorkbookRelatedPart $office[0] 'officeDocument'
        $book=Read-BcWorkbookXml $package $bookPart $Limits $Token
        if($book.DocumentElement.LocalName -cne 'workbook' -or $book.DocumentElement.NamespaceURI -cne $ns){throw 'Unsupported SpreadsheetML workbook.'}
        $slash=$bookPart.LastIndexOf('/')
        $bookRels=if($slash -ge 0){$bookPart.Substring(0,$slash+1)+'_rels/'+$bookPart.Substring($slash+1)+'.rels'}else{'_rels/'+$bookPart+'.rels'}
        $rels=Get-BcWorkbookRels (Read-BcWorkbookXml $package $bookRels $Limits $Token) $bookPart
        $strings=New-Object 'System.Collections.Generic.List[string]'
        $stringRels=@($rels.Values|Where-Object {$_.type -ceq ($relNs+'/sharedStrings')})
        if($stringRels.Count -gt 1){throw 'Ambiguous shared string table.'}
        if($stringRels.Count -eq 1){
            $doc=Read-BcWorkbookXml $package (Get-BcWorkbookRelatedPart $stringRels[0] 'sharedStrings') $Limits $Token
            if($doc.DocumentElement.LocalName -cne 'sst' -or $doc.DocumentElement.NamespaceURI -cne $ns){throw 'Invalid shared string table.'}
            foreach($si in $doc.DocumentElement.ChildNodes){
                $Token.ThrowIfCancellationRequested()
                if($si -isnot [Xml.XmlElement]){continue}
                if($si.LocalName -cne 'si' -or $si.NamespaceURI -cne $ns){throw 'Unsupported shared string entry.'}
                if($strings.Count -ge $Limits.MaxPackageRows){throw 'MaxPackageRows: shared string budget exceeded.'}
                $strings.Add((Get-BcWorkbookText $si $ns))
            }
        }
        $styleRels=@($rels.Values|Where-Object {$_.type -ceq ($relNs+'/styles')})
        if($styleRels.Count -gt 1){throw 'Ambiguous style table.'}
        if($styleRels.Count){
            $styles=Read-BcWorkbookXml $package (Get-BcWorkbookRelatedPart $styleRels[0] 'styles') $Limits $Token
            if($styles.DocumentElement.LocalName -cne 'styleSheet' -or $styles.DocumentElement.NamespaceURI -cne $ns){throw 'Invalid style table.'}
            foreach($group in $styles.DocumentElement.ChildNodes){
                if($group -isnot [Xml.XmlElement]){continue}
                $i=0
                foreach($style in $group.ChildNodes){
                    $Token.ThrowIfCancellationRequested()
                    if($style -isnot [Xml.XmlElement]){continue}
                    Add-BcWorkbookField $map '' ($group.LocalName+'['+$i+']') 'StyleXml' $style.OuterXml $Limits.MaxPackageRows
                    $i++
                }
            }
        }
        foreach($metaPart in @('docProps/core.xml','docProps/app.xml','docProps/custom.xml')){
            if($package.index.ContainsKey($metaPart)){
                $meta=Read-BcWorkbookXml $package $metaPart $Limits $Token
                Add-BcWorkbookField $map '' $metaPart 'MetadataXml' $meta.OuterXml $Limits.MaxPackageRows
            }
        }
        $sheets=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $sheetList=@($book.DocumentElement.SelectNodes("./*[local-name()='sheets']/*[local-name()='sheet']"))
        if($sheetList.Count -eq 0){throw 'Workbook has no recognized sheets.'}
        $ordinal=0
        foreach($sheet in $sheetList){
            $Token.ThrowIfCancellationRequested();$ordinal++
            $name=$sheet.GetAttribute('name');$rid=$sheet.GetAttribute('id',$relNs)
            if($sheet.NamespaceURI -cne $ns -or -not $name -or -not $sheets.Add($name) -or -not $rels.ContainsKey($rid)){throw 'Invalid or ambiguous sheet identity.'}
            $sheetPart=Get-BcWorkbookRelatedPart $rels[$rid] 'worksheet'
            $doc=Read-BcWorkbookXml $package $sheetPart $Limits $Token
            if($doc.DocumentElement.LocalName -cne 'worksheet' -or $doc.DocumentElement.NamespaceURI -cne $ns){throw 'Unsupported worksheet root.'}
            Add-BcWorkbookField $map $name '' 'Sheet' $name $Limits.MaxPackageRows
            Add-BcWorkbookField $map $name '' 'Order' ([string]$ordinal) $Limits.MaxPackageRows
            $state=$sheet.GetAttribute('state');if(-not $state){$state='visible'}
            Add-BcWorkbookField $map $name '' 'Visibility' $state $Limits.MaxPackageRows
            $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach($cell in $doc.DocumentElement.SelectNodes("./*[local-name()='sheetData']/*[local-name()='row']/*[local-name()='c']")){
                $Token.ThrowIfCancellationRequested()
                $address=$cell.GetAttribute('r')
                if($cell.NamespaceURI -cne $ns -or $address -cnotmatch '^[A-Z]{1,3}[1-9][0-9]{0,6}$' -or -not $seen.Add($address)){throw 'Invalid or duplicate cell address.'}
                $type=$cell.GetAttribute('t');if(-not $type){$type='n'}
                $values=@($cell.SelectNodes("./*[local-name()='v']"));$formulas=@($cell.SelectNodes("./*[local-name()='f']"));$inline=@($cell.SelectNodes("./*[local-name()='is']"))
                if($values.Count -gt 1 -or $formulas.Count -gt 1 -or $inline.Count -gt 1){throw 'Ambiguous cell content.'}
                Add-BcWorkbookField $map $name $address 'Cell' 'present' $Limits.MaxPackageRows
                Add-BcWorkbookField $map $name $address 'Type' $type $Limits.MaxPackageRows
                if($values.Count){
                    $value=$values[0].InnerText
                    if($type -ceq 's'){
                        $index=0
                        if(-not [int]::TryParse($value,[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$index) -or $index -lt 0 -or $index -ge $strings.Count){throw 'Invalid shared string index.'}
                        $value=$strings[$index]
                    }
                    Add-BcWorkbookField $map $name $address 'Value' $value $Limits.MaxPackageRows
                }
                if($inline.Count){
                    if($type -cne 'inlineStr' -or $values.Count){throw 'Ambiguous inline cell.'}
                    Add-BcWorkbookField $map $name $address 'Value' (Get-BcWorkbookText $inline[0] $ns) $Limits.MaxPackageRows
                }
                if($formulas.Count){
                    Add-BcWorkbookField $map $name $address 'Formula' $formulas[0].InnerText $Limits.MaxPackageRows
                    foreach($attr in $formulas[0].Attributes){Add-BcWorkbookField $map $name $address ('Formula/@'+$attr.Name) $attr.Value $Limits.MaxPackageRows}
                }
                if($cell.HasAttribute('s')){Add-BcWorkbookField $map $name $address 'StyleIndex' $cell.GetAttribute('s') $Limits.MaxPackageRows}
            }
            # Comments are related from this worksheet, not guessed by part filename.
            $slash=$sheetPart.LastIndexOf('/')
            $sheetRels=if($slash -ge 0){$sheetPart.Substring(0,$slash+1)+'_rels/'+$sheetPart.Substring($slash+1)+'.rels'}else{'_rels/'+$sheetPart+'.rels'}
            if($package.index.ContainsKey($sheetRels)){
                $related=Get-BcWorkbookRels (Read-BcWorkbookXml $package $sheetRels $Limits $Token) $sheetPart
                $commentRels=@($related.Values|Where-Object {$_.type -ceq ($relNs+'/comments')})
                if($commentRels.Count -gt 1){throw 'Ambiguous worksheet comments.'}
                if($commentRels.Count){
                    $comments=Read-BcWorkbookXml $package (Get-BcWorkbookRelatedPart $commentRels[0] 'comments') $Limits $Token
                    if($comments.DocumentElement.LocalName -cne 'comments' -or $comments.DocumentElement.NamespaceURI -cne $ns){throw 'Invalid comments XML.'}
                    $authors=@($comments.DocumentElement.SelectNodes("./*[local-name()='authors']/*[local-name()='author']"))
                    foreach($comment in $comments.DocumentElement.SelectNodes("./*[local-name()='commentList']/*[local-name()='comment']")){
                        $Token.ThrowIfCancellationRequested()
                        $addr=$comment.GetAttribute('ref');$author=0
                        if($addr -cnotmatch '^[A-Z]{1,3}[1-9][0-9]{0,6}("./*[local-name()='mergeCells']/*[local-name()='mergeCell']")){
                $Token.ThrowIfCancellationRequested();$range=$merge.GetAttribute('ref')
                if(-not $range){throw 'Invalid merged-cell range.'}
                Add-BcWorkbookField $map $name $range 'Merge' $range $Limits.MaxPackageRows
            }
        }
        [pscustomobject]@{fields=$map;parts=$parts}
    }finally{$package.archive.Dispose()}
}
function Compare-BcCapturedWorkbook {
    param([string]$Path,[byte[]]$A,[byte[]]$B,$Limits,[Threading.CancellationToken]$CancellationToken)
    $ErrorActionPreference='Stop'
    $format=[IO.Path]::GetExtension($Path)
    $result=[ordered]@{status='NotEstablished';format=$format;rows=@();diagnostic=$null;coverage='Literal sheet/cell fields and SHA-256 of all OPC parts; no recalculation or semantic style equivalence.'}
    $legacy=$format -ieq '.xls'
    if($null -eq $A -or $null -eq $B){$result.status='Inconclusive';$result.diagnostic='MaxCaptureBytes: workbook capture unavailable.';return [pscustomobject]$result}
    $zipA=$A.Length -ge 4 -and $A[0] -eq 80 -and $A[1] -eq 75
    $zipB=$B.Length -ge 4 -and $B[0] -eq 80 -and $B[1] -eq 75
    if($legacy){$zipA=[CentralBC.Comparator.LegacyWorkbook]::HasSignature($A);$zipB=[CentralBC.Comparator.LegacyWorkbook]::HasSignature($B)}
    if(-not $zipA -and -not $zipB){$result.diagnostic='Assinatura Excel não reconhecida em ambos os lados; apenas evidência binária.';return [pscustomobject]$result}
    try{
        if($legacy){
            $left=Read-BcLegacyWorkbookInventory $A $Limits $CancellationToken
            $right=Read-BcLegacyWorkbookInventory $B $Limits $CancellationToken
            $result.coverage='BIFF8: campos reconhecidos e hash do stream Workbook; tokens de fórmula literais, sem reconstrução de fórmula.'
        }else{
            $left=Read-BcWorkbookInventory $A $Limits $CancellationToken
            $right=Read-BcWorkbookInventory $B $Limits $CancellationToken
        }
        $keys=[Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
        $keys.UnionWith($left.fields.Keys);$keys.UnionWith($right.fields.Keys)
        $rows=New-Object 'System.Collections.Generic.List[object]'
        foreach($key in $keys){
            $CancellationToken.ThrowIfCancellationRequested()
            $aField=$null;$bField=$null
            $hasA=$left.fields.TryGetValue($key,[ref]$aField);$hasB=$right.fields.TryGetValue($key,[ref]$bField)
            if($hasA -and $hasB -and [string]::Equals($aField.value,$bField.value,[StringComparison]::Ordinal)){continue}
            if($rows.Count -ge $Limits.MaxPackageRows){throw 'MaxPackageRows: workbook difference budget exceeded.'}
            $field=if($hasA){$aField}else{$bField}
            $rows.Add([pscustomobject]@{sheet=$field.sheet;cell=$field.cell;property=$field.property;condition=$(if(-not $hasA){'OnlyB'}elseif(-not $hasB){'OnlyA'}else{'Different'});A=$(if($hasA){$aField.value});B=$(if($hasB){$bField.value})})
        }
        $keys.Clear();$keys.UnionWith($left.parts.Keys);$keys.UnionWith($right.parts.Keys)
        foreach($key in $keys){
            $CancellationToken.ThrowIfCancellationRequested()
            $ha=$null;$hb=$null;$hasA=$left.parts.TryGetValue($key,[ref]$ha);$hasB=$right.parts.TryGetValue($key,[ref]$hb)
            if($hasA -and $hasB -and $ha -ceq $hb){continue}
            if($rows.Count -ge $Limits.MaxPackageRows){throw 'MaxPackageRows: workbook difference budget exceeded.'}
            $rows.Add([pscustomobject]@{sheet='';cell=$key;property='Part SHA-256';condition=$(if(-not $hasA){'OnlyB'}elseif(-not $hasB){'OnlyA'}else{'Different'});A=$ha;B=$hb})
        }
        $result.rows=$rows.ToArray();$result.status='ObservedWorkbookFields'
        $result.diagnostic=if($legacy){'BIFF8: valores e registros suportados, tokens de fórmulas em hexadecimal; outros registros e streams não interpretados. Sem equivalência semântica.'}else{'Campos literais selecionados; estilos, comentários e metadados observados como XML literal, sem interpretação completa de formatação ou layout. Hashes de partes separados.'}
    }catch{
        $CancellationToken.ThrowIfCancellationRequested()
        $result.status='Inconclusive';$result.diagnostic=$_.Exception.Message
    }
    [pscustomobject]$result
}

function Read-BcLegacyWorkbookInventory([byte[]]$Bytes,$Limits,[Threading.CancellationToken]$Token){
    $observed=[CentralBC.Comparator.LegacyWorkbook]::Observe($Bytes,$Limits.MaxZipEntryBytes,$Limits.MaxPackageRows,$Token)
    $map=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $parts=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach($field in $observed.Fields){$Token.ThrowIfCancellationRequested();Add-BcWorkbookField $map $field.Sheet $field.Cell $field.Property $field.Value $Limits.MaxPackageRows}
    $parts.Add('Workbook (BIFF8)',$observed.StreamHash)
    [pscustomobject]@{fields=$map;parts=$parts}
}
 -or -not [int]::TryParse($comment.GetAttribute('authorId'),[ref]$author) -or $author -lt 0 -or $author -ge $authors.Count){throw 'Invalid comment reference.'}
                        $textNodes=@($comment.SelectNodes("./*[local-name()='text']"))
                        if($textNodes.Count -ne 1){throw 'Ambiguous comment text.'}
                        Add-BcWorkbookField $map $name $addr 'Comment' (Get-BcWorkbookText $textNodes[0] $ns) $Limits.MaxPackageRows
                        Add-BcWorkbookField $map $name $addr 'CommentAuthor' $authors[$author].InnerText $Limits.MaxPackageRows
                    }
                }
            }
            foreach($merge in $doc.DocumentElement.SelectNodes("./*[local-name()='mergeCells']/*[local-name()='mergeCell']")){
                $Token.ThrowIfCancellationRequested();$range=$merge.GetAttribute('ref')
                if(-not $range){throw 'Invalid merged-cell range.'}
                Add-BcWorkbookField $map $name $range 'Merge' $range $Limits.MaxPackageRows
            }
        }
        [pscustomobject]@{fields=$map;parts=$parts}
    }finally{$package.archive.Dispose()}
}
function Compare-BcCapturedWorkbook {
    param([string]$Path,[byte[]]$A,[byte[]]$B,$Limits,[Threading.CancellationToken]$CancellationToken)
    $ErrorActionPreference='Stop'
    $format=[IO.Path]::GetExtension($Path)
    $result=[ordered]@{status='NotEstablished';format=$format;rows=@();diagnostic=$null;coverage='Literal sheet/cell fields and SHA-256 of all OPC parts; no recalculation or semantic style equivalence.'}
    $legacy=$format -ieq '.xls'
    if($null -eq $A -or $null -eq $B){$result.status='Inconclusive';$result.diagnostic='MaxCaptureBytes: workbook capture unavailable.';return [pscustomobject]$result}
    $zipA=$A.Length -ge 4 -and $A[0] -eq 80 -and $A[1] -eq 75
    $zipB=$B.Length -ge 4 -and $B[0] -eq 80 -and $B[1] -eq 75
    if($legacy){$zipA=[CentralBC.Comparator.LegacyWorkbook]::HasSignature($A);$zipB=[CentralBC.Comparator.LegacyWorkbook]::HasSignature($B)}
    if(-not $zipA -and -not $zipB){$result.diagnostic='Assinatura Excel não reconhecida em ambos os lados; apenas evidência binária.';return [pscustomobject]$result}
    try{
        if($legacy){
            $left=Read-BcLegacyWorkbookInventory $A $Limits $CancellationToken
            $right=Read-BcLegacyWorkbookInventory $B $Limits $CancellationToken
            $result.coverage='BIFF8: campos reconhecidos e hash do stream Workbook; tokens de fórmula literais, sem reconstrução de fórmula.'
        }else{
            $left=Read-BcWorkbookInventory $A $Limits $CancellationToken
            $right=Read-BcWorkbookInventory $B $Limits $CancellationToken
        }
        $keys=[Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
        $keys.UnionWith($left.fields.Keys);$keys.UnionWith($right.fields.Keys)
        $rows=New-Object 'System.Collections.Generic.List[object]'
        foreach($key in $keys){
            $CancellationToken.ThrowIfCancellationRequested()
            $aField=$null;$bField=$null
            $hasA=$left.fields.TryGetValue($key,[ref]$aField);$hasB=$right.fields.TryGetValue($key,[ref]$bField)
            if($hasA -and $hasB -and [string]::Equals($aField.value,$bField.value,[StringComparison]::Ordinal)){continue}
            if($rows.Count -ge $Limits.MaxPackageRows){throw 'MaxPackageRows: workbook difference budget exceeded.'}
            $field=if($hasA){$aField}else{$bField}
            $rows.Add([pscustomobject]@{sheet=$field.sheet;cell=$field.cell;property=$field.property;condition=$(if(-not $hasA){'OnlyB'}elseif(-not $hasB){'OnlyA'}else{'Different'});A=$(if($hasA){$aField.value});B=$(if($hasB){$bField.value})})
        }
        $keys.Clear();$keys.UnionWith($left.parts.Keys);$keys.UnionWith($right.parts.Keys)
        foreach($key in $keys){
            $CancellationToken.ThrowIfCancellationRequested()
            $ha=$null;$hb=$null;$hasA=$left.parts.TryGetValue($key,[ref]$ha);$hasB=$right.parts.TryGetValue($key,[ref]$hb)
            if($hasA -and $hasB -and $ha -ceq $hb){continue}
            if($rows.Count -ge $Limits.MaxPackageRows){throw 'MaxPackageRows: workbook difference budget exceeded.'}
            $rows.Add([pscustomobject]@{sheet='';cell=$key;property='Part SHA-256';condition=$(if(-not $hasA){'OnlyB'}elseif(-not $hasB){'OnlyA'}else{'Different'});A=$ha;B=$hb})
        }
        $result.rows=$rows.ToArray();$result.status='ObservedWorkbookFields'
        $result.diagnostic=if($legacy){'BIFF8: valores e registros suportados, tokens de fórmulas em hexadecimal; outros registros e streams não interpretados. Sem equivalência semântica.'}else{'Campos literais selecionados; estilos, comentários e metadados observados como XML literal, sem interpretação completa de formatação ou layout. Hashes de partes separados.'}
    }catch{
        $CancellationToken.ThrowIfCancellationRequested()
        $result.status='Inconclusive';$result.diagnostic=$_.Exception.Message
    }
    [pscustomobject]$result
}

function Read-BcLegacyWorkbookInventory([byte[]]$Bytes,$Limits,[Threading.CancellationToken]$Token){
    $observed=[CentralBC.Comparator.LegacyWorkbook]::Observe($Bytes,$Limits.MaxZipEntryBytes,$Limits.MaxPackageRows,$Token)
    $map=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $parts=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach($field in $observed.Fields){$Token.ThrowIfCancellationRequested();Add-BcWorkbookField $map $field.Sheet $field.Cell $field.Property $field.Value $Limits.MaxPackageRows}
    $parts.Add('Workbook (BIFF8)',$observed.StreamHash)
    [pscustomobject]@{fields=$map;parts=$parts}
}
