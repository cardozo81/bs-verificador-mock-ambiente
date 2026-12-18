# Literal OOXML projection using verified ZIP members and shared secure XML parser.
# Never executes Excel, macros, formulas or external relationships.
function Read-BcWorkbookXml($Package,[string]$Part,$Limits,[Threading.CancellationToken]$Token){
    if(-not $Package.index.ContainsKey($Part)){throw ('Missing workbook part: '+$Part)}

    # The initial OPC member pass already reserves expansion. Charge every
    # subsequent XML reread to the same outer ZIP budget before opening it.
    if($null -ne $Package.budget){
        $byteKey='bytes'+$Package.side
        $length=$Package.index[$Part].record.Length
        if($length -gt $Package.budget[$byteKey]){throw 'MaxZipTotalBytes: cumulative OPC XML reread budget exceeded.'}
        $Package.budget[$byteKey]-=$length
    }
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
function Test-BcWorkbookCellAddress([string]$Address){
    $m=[regex]::Match($Address,'^([A-Z]{1,3})([1-9][0-9]{0,6})$')
    if(-not $m.Success){return $false}
    $col=0
    foreach($ch in $m.Groups[1].Value.ToCharArray()){$col=$col*26+([int]$ch-64)}
    return ($col -le 16384 -and [int]$m.Groups[2].Value -le 1048576)
}
# Coordinates and translation are intentionally limited to a fully recognized local A1 grammar.
# No names, strings, sheet prefixes, structured/external references or function calls are guessed.
function Get-BcWorkbookGridPoint([string]$Address){
    if(-not (Test-BcWorkbookCellAddress $Address)){return}
    $m=[regex]::Match($Address,'^([A-Z]+)([0-9]+)$')
    $col=0
    foreach($ch in $m.Groups[1].Value.ToCharArray()){$col=$col*26+([int]$ch-64)}
    [pscustomobject]@{col=$col;row=[int]$m.Groups[2].Value}
}
# Limited, fully consumed token grammar: no evaluation, names or external references.
# Quoted strings are indivisible, including escaped double quotes.
function Convert-BcWorkbookSharedExpression([string]$Expression,$Anchor,$Target){
    if([string]::IsNullOrEmpty($Expression) -or $Expression.Length -gt 512 -or $null -eq $Anchor -or $null -eq $Target){return}
    $pattern='\G(?:(?<str>"(?:[^"]|"")*")|(?<fn>(?:IF|COUNTIFS|COUNTIF|SUMIFS|SUMIF|SUM|AVERAGE|MIN|MAX|COUNT|AND|OR|NOT|IFERROR))(?=\()|(?<ref>\$?[A-Z]{1,3}\$?[1-9][0-9]{0,6})(?![A-Z0-9_.])|(?<num>[0-9]+(?:\.[0-9]+)?(?:[Ee][+-]?[0-9]+)?)|(?<op><=|>=|<>|[=<>+*/^&%-])|(?<pun>[(),:]))'
    $rx=[regex]::new($pattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant)
    $stack=[Collections.Generic.Stack[bool]]::new()
    $sb=[Text.StringBuilder]::new();$pos=0;$needOperand=$true;$functionPending=$false;$lastRef=$false;$rangePending=$false
    while($pos -lt $Expression.Length){
        $m=$rx.Match($Expression,$pos)
        if(-not $m.Success -or $m.Index -ne $pos -or $m.Length -eq 0){return}
        $t=$m.Value;$out=$t
        if($functionPending -and $t -cne '('){return}
        if($rangePending -and -not $m.Groups['ref'].Success){return}
        if($m.Groups['fn'].Success){
            if(-not $needOperand){return};$functionPending=$true;$lastRef=$false
        }elseif($t -ceq '('){
            if(-not $needOperand -or $stack.Count -ge 32){return}
            $stack.Push($functionPending);$functionPending=$false;$lastRef=$false
        }elseif($t -ceq ')'){
            if($needOperand -or $stack.Count -eq 0){return};[void]$stack.Pop();$lastRef=$false
        }elseif($t -ceq ','){
            if($needOperand -or $stack.Count -eq 0 -or -not $stack.Peek()){return}
            $needOperand=$true;$lastRef=$false
        }elseif($t -ceq ':'){
            if($needOperand -or -not $lastRef){return}
            $needOperand=$true;$rangePending=$true;$lastRef=$false
        }elseif($m.Groups['op'].Success){
            if($needOperand -and $t -cnotin @('+','-')){return}
            if($t -ceq '%'){if($needOperand){return}}else{$needOperand=$true}
            $lastRef=$false
        }else{
            if(-not $needOperand){return}
            $lastRef=$m.Groups['ref'].Success -and -not $rangePending
            if($m.Groups['ref'].Success){
                $ref=[regex]::Match($t,'\A(\$?)([A-Z]{1,3})(\$?)([1-9][0-9]{0,6})\z')
                $point=Get-BcWorkbookGridPoint ($ref.Groups[2].Value+$ref.Groups[4].Value)
                if($null -eq $point){return}
                $col=$point.col;$row=$point.row
                if(-not $ref.Groups[1].Value){$col+=$Target.col-$Anchor.col}
                if(-not $ref.Groups[3].Value){$row+=$Target.row-$Anchor.row}
                if($col -lt 1 -or $col -gt 16384 -or $row -lt 1 -or $row -gt 1048576){return}
                $letters=''
                for($x=$col;$x -gt 0;$x=[int][math]::Floor(($x-1)/26)){$letters=([char](65+(($x-1)%26))).ToString()+$letters}
                $out=$ref.Groups[1].Value+$letters+$ref.Groups[3].Value+$row.ToString([Globalization.CultureInfo]::InvariantCulture)
            }
            $needOperand=$false;$rangePending=$false
        }
        [void]$sb.Append($out);$pos+=$m.Length
    }
    if($needOperand -or $stack.Count -ne 0 -or $functionPending -or $rangePending){return}
    $sb.ToString()
}
function Add-BcWorkbookSharedGroupEvidence($Map,[string]$Sheet,$Groups,$Limits,[Threading.CancellationToken]$Token){
    foreach($members in $Groups.Values){
        $Token.ThrowIfCancellationRequested()
        $anchors=@($members|Where-Object {$_.formula.InnerText.Length -gt 0 -or $_.formula.HasAttribute('ref')})
        $valid=$anchors.Count -eq 1
        $anchor=$null;$first=$null;$last=$null;$origin=$null
        if($valid){
            $anchor=$anchors[0]
            $range=$anchor.formula.GetAttribute('ref').Split(':')
            if($range.Count -le 2 -and $anchor.formula.InnerText.Length -gt 0){
                $first=Get-BcWorkbookGridPoint $range[0];$last=Get-BcWorkbookGridPoint $range[$range.Count-1]
                $origin=Get-BcWorkbookGridPoint $anchor.address
            }
            $valid=$null -ne $first -and $null -ne $last -and $null -ne $origin -and $first.col -le $last.col -and $first.row -le $last.row
        }
        if($valid){
            foreach($member in $members){
                $Token.ThrowIfCancellationRequested()
                $point=Get-BcWorkbookGridPoint $member.address
                if($point.col -lt $first.col -or $point.col -gt $last.col -or $point.row -lt $first.row -or $point.row -gt $last.row){$valid=$false;break}
            }
        }
        foreach($member in $members){
            $Token.ThrowIfCancellationRequested()
            $state='AmbiguousOrIncomplete'
            if($valid){
                Add-BcWorkbookField $Map $Sheet $member.address 'FormulaGroupAnchor' $anchor.address $Limits.MaxPackageRows
                if($member.address -ceq $anchor.address){$state='ObservedAnchor'}
                else{
                    $derived=Convert-BcWorkbookSharedExpression $anchor.formula.InnerText $origin (Get-BcWorkbookGridPoint $member.address)
                    $state='UnsupportedExpressionOrBounds'
                    if($null -ne $derived){
                        Add-BcWorkbookField $Map $Sheet $member.address 'FormulaDerived' $derived $Limits.MaxPackageRows
                        $state='DerivedLocalA1'
                    }
                }
            }
            Add-BcWorkbookField $Map $Sheet $member.address 'FormulaGroupStatus' $state $Limits.MaxPackageRows
        }
    }
}
# Array membership is projected only for cells physically present in the declared
# rectangle. No formula is fabricated for a follower; its stored value stays literal.
function Add-BcWorkbookArrayGroupEvidence($Map,[string]$Sheet,$Groups,$Seen,$Limits,[Threading.CancellationToken]$Token){
    $owners=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    [long]$remaining=$Limits.MaxPackageRows
    foreach($group in $Groups){
        $Token.ThrowIfCancellationRequested()
        $group.state='AmbiguousOrIncomplete'
        $range=$group.formula.GetAttribute('ref').Split(':')
        if($range.Count -gt 2 -or -not $group.formula.InnerText){continue}
        $first=Get-BcWorkbookGridPoint $range[0];$last=Get-BcWorkbookGridPoint $range[$range.Count-1]
        if($null -eq $first -or $null -eq $last -or $first.col -gt $last.col -or $first.row -gt $last.row -or $range[0] -cne $group.address){continue}
        [long]$area=([long]$last.col-$first.col+1)*([long]$last.row-$first.row+1)
        if($area -gt $remaining){$group.state='ArrayRangeNotEnumerated';continue}
        $remaining-=$area
        $group.state='ObservedArrayAnchor'
        for($col=$first.col;$col -le $last.col;$col++){
            $Token.ThrowIfCancellationRequested()
            $letters=''
            for($x=$col;$x -gt 0;$x=[int][math]::Floor(($x-1)/26)){$letters=([char](65+(($x-1)%26))).ToString()+$letters}
            for($row=$first.row;$row -le $last.row;$row++){
                $Token.ThrowIfCancellationRequested()
                $address=$letters+$row.ToString([Globalization.CultureInfo]::InvariantCulture)
                if(-not $Seen.Contains($address)){continue}
                if($owners.ContainsKey($address)){
                    $owners[$address].state='AmbiguousOrIncomplete';$group.state='AmbiguousOrIncomplete'
                }else{$owners.Add($address,$group)}
                if($address -cne $group.address -and $Map.ContainsKey($Sheet+[char]0+$address+[char]0+'Formula')){$group.state='AmbiguousOrIncomplete'}
            }
        }
    }
    # A group with an unenumerated range prevents claiming unambiguous ownership
    # of other arrays on the same sheet.
    if(@($Groups|Where-Object {$_.state -ceq 'ArrayRangeNotEnumerated'}).Count){
        foreach($group in $Groups){if($group.state -ceq 'ObservedArrayAnchor'){$group.state='AmbiguousOrIncomplete'}}
    }
    foreach($group in $Groups){
        Add-BcWorkbookField $Map $Sheet $group.address 'ArrayGroupStatus' $group.state $Limits.MaxPackageRows
    }
    foreach($address in $owners.Keys){
        $Token.ThrowIfCancellationRequested()
        $group=$owners[$address]
        if($group.state -cne 'ObservedArrayAnchor'){continue}
        Add-BcWorkbookField $Map $Sheet $address 'ArrayGroupAnchor' $group.address $Limits.MaxPackageRows
        Add-BcWorkbookField $Map $Sheet $address 'ArrayGroupRange' $group.formula.GetAttribute('ref') $Limits.MaxPackageRows
        if($address -cne $group.address){Add-BcWorkbookField $Map $Sheet $address 'ArrayGroupStatus' 'ObservedArrayMember' $Limits.MaxPackageRows}
    }
}
function Get-BcWorkbookXfReferences($Xf,$Tables,$Formats,[bool]$IncludeBase){
    # Explicit references only. Hashes identify literal referenced records, not rendered styles.
    $items=New-Object 'System.Collections.Generic.List[string]'
    foreach($spec in @(@{attr='fontId';table='fonts'},@{attr='fillId';table='fills'},@{attr='borderId';table='borders'},@{attr='xfId';table='cellStyleXfs'})){
        if($spec.attr -ceq 'xfId' -and -not $IncludeBase){continue}
        if(-not $Xf.HasAttribute($spec.attr)){continue}
        $idx=0
        if(-not [int]::TryParse($Xf.GetAttribute($spec.attr),[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$idx) -or $idx -lt 0 -or -not $Tables.ContainsKey($spec.table) -or $idx -ge $Tables[$spec.table].Count){throw ('Invalid style reference: '+$spec.attr)}
        $node=$Tables[$spec.table][$idx]
        $hash=[CentralBC.Comparator.ZipIntegrity]::Sha256([Text.Encoding]::UTF8.GetBytes($node.OuterXml))
        $items.Add($spec.attr+'='+$idx+':'+$hash)
        if($spec.attr -ceq 'xfId'){
            $base=Get-BcWorkbookXfReferences $node $Tables $Formats $false
            if($base){$items.Add('base('+ $base +')')}
        }
    }
    if($Xf.HasAttribute('numFmtId')){
        $id=0
        if(-not [int]::TryParse($Xf.GetAttribute('numFmtId'),[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$id) -or $id -lt 0){throw 'Invalid number format ID.'}
        if($Formats.ContainsKey($id)){$items.Add('numFmtId='+$id+':'+$Formats[$id])}
        elseif($id -lt 164){$items.Add('numFmtId='+$id+':built-in-id')}
        else{throw 'Missing custom number format.'}
    }
    return ($items -join '; ')
}
function Read-BcWorkbookInventory([byte[]]$Bytes,$Limits,[Threading.CancellationToken]$Token,[string]$Side){
    $package=Open-BcComparisonPackage $Bytes $Limits.MaxZipEntries $Limits.MaxZipEntryBytes $Limits.MaxZipTotalBytes $Limits.ZipBudget $Side $Token
    try{
        $ns='http://schemas.openxmlformats.org/spreadsheetml/2006/main'
        $relNs='http://schemas.openxmlformats.org/officeDocument/2006/relationships'
        $map=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        $parts=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        foreach($part in $package.index.Keys){
            $Token.ThrowIfCancellationRequested()
            $entry=Read-BcVerifiedPackageEntry $package.index[$part] $Limits.MaxZipEntryBytes $Token $false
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
        $cellStyles=New-Object 'System.Collections.Generic.List[string]'
        $styleTables=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        $numberFormats=[Collections.Generic.Dictionary[int,string]]::new()
        $styleRefs=[Collections.Generic.Dictionary[int,string]]::new()
        $styleRels=@($rels.Values|Where-Object {$_.type -ceq ($relNs+'/styles')})
        if($styleRels.Count -gt 1){throw 'Ambiguous style table.'}
        if($styleRels.Count){
            $styles=Read-BcWorkbookXml $package (Get-BcWorkbookRelatedPart $styleRels[0] 'styles') $Limits $Token
            if($styles.DocumentElement.LocalName -cne 'styleSheet' -or $styles.DocumentElement.NamespaceURI -cne $ns){throw 'Invalid style table.'}
            foreach($group in $styles.DocumentElement.ChildNodes){
                if($group -isnot [Xml.XmlElement]){continue}
                $i=0
                $isReferenceTable=$group.NamespaceURI -ceq $ns -and $group.LocalName -cin @('fonts','fills','borders','cellStyleXfs','cellXfs')
                if($isReferenceTable){
                    if($styleTables.ContainsKey($group.LocalName)){throw 'Duplicate style reference table.'}
                    $styleTables.Add($group.LocalName,(New-Object 'System.Collections.Generic.List[object]'))
                }
                foreach($style in $group.ChildNodes){
                    $Token.ThrowIfCancellationRequested()
                    if($style -isnot [Xml.XmlElement]){continue}
                    Add-BcWorkbookField $map '' ($group.LocalName+'['+$i+']') 'StyleXml' $style.OuterXml $Limits.MaxPackageRows
                    if($isReferenceTable){
                        $expected=switch -CaseSensitive ($group.LocalName){'fonts'{'font'} 'fills'{'fill'} 'borders'{'border'} default{'xf'}}
                        if($style.NamespaceURI -cne $ns -or $style.LocalName -cne $expected){throw 'Invalid style reference record.'}
                        $styleTables[$group.LocalName].Add($style)
                    }
                    if($group.LocalName -ceq 'numFmts' -and $group.NamespaceURI -ceq $ns){
                        $id=0
                        if($style.NamespaceURI -cne $ns -or $style.LocalName -cne 'numFmt' -or -not [int]::TryParse($style.GetAttribute('numFmtId'),[ref]$id) -or $id -lt 0 -or $numberFormats.ContainsKey($id)){throw 'Invalid or duplicate number format.'}
                        $numberFormats.Add($id,[CentralBC.Comparator.ZipIntegrity]::Sha256([Text.Encoding]::UTF8.GetBytes($style.OuterXml)))
                    }
                    if($group.LocalName -ceq 'cellXfs' -and $group.NamespaceURI -ceq $ns){
                        if($style.LocalName -cne 'xf' -or $style.NamespaceURI -cne $ns){throw 'Invalid cell XF record.'}
                        $cellStyles.Add($style.OuterXml)
                    }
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
            # Row/column properties are literal attributes, not a rendered layout.
            $rowIds=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach($row in $doc.DocumentElement.SelectNodes("./*[local-name()='sheetData']/*[local-name()='row']")){
                $Token.ThrowIfCancellationRequested()
                $rowId=$row.GetAttribute('r')
                if($row.NamespaceURI -cne $ns){throw 'Invalid worksheet row namespace.'}
                if(-not $rowId){continue}
                if($rowId -cnotmatch '^[1-9][0-9]{0,6}$' -or [int]$rowId -gt 1048576 -or -not $rowIds.Add($rowId)){throw 'Invalid or duplicate worksheet row identity.'}
                foreach($attr in $row.Attributes){
                    if($attr.Name -ceq 'r' -or $attr.NamespaceURI -ceq 'http://www.w3.org/2000/xmlns/'){continue}
                    Add-BcWorkbookField $map $name ('row:'+$rowId) ('Row/@'+$attr.Name) $attr.Value $Limits.MaxPackageRows
                }
            }
            $colIds=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach($col in $doc.DocumentElement.SelectNodes("./*[local-name()='cols']/*[local-name()='col']")){
                $Token.ThrowIfCancellationRequested()
                $min=0;$max=0
                if($col.NamespaceURI -cne $ns -or -not [int]::TryParse($col.GetAttribute('min'),[ref]$min) -or -not [int]::TryParse($col.GetAttribute('max'),[ref]$max) -or $min -lt 1 -or $max -lt $min -or $max -gt 16384){throw 'Invalid worksheet column range.'}
                $id='columns:'+$min+'-'+$max
                if(-not $colIds.Add($id)){throw 'Duplicate worksheet column range.'}
                Add-BcWorkbookField $map $name $id 'ColumnRange' $id $Limits.MaxPackageRows
                foreach($attr in $col.Attributes){
                    if($attr.Name -cin @('min','max') -or $attr.NamespaceURI -ceq 'http://www.w3.org/2000/xmlns/'){continue}
                    Add-BcWorkbookField $map $name $id ('Column/@'+$attr.Name) $attr.Value $Limits.MaxPackageRows
                }
            }
            $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            $sharedGroups=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
            $arrayGroups=[Collections.Generic.List[object]]::new()
            foreach($cell in $doc.DocumentElement.SelectNodes("./*[local-name()='sheetData']/*[local-name()='row']/*[local-name()='c']")){
                $Token.ThrowIfCancellationRequested()
                $address=$cell.GetAttribute('r')
                if($cell.NamespaceURI -cne $ns -or -not (Test-BcWorkbookCellAddress $address) -or -not $seen.Add($address)){throw 'Invalid or duplicate cell address.'}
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
                    if($formulas[0].NamespaceURI -ceq $ns -and $formulas[0].GetAttribute('t') -ceq 'array'){
                        $arrayGroups.Add([pscustomobject]@{address=$address;formula=$formulas[0];state=''})
                    }
                    if($formulas[0].NamespaceURI -ceq $ns -and $formulas[0].GetAttribute('t') -ceq 'shared'){
                        $si=[uint32]0
                        if(-not [uint32]::TryParse($formulas[0].GetAttribute('si'),[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$si)){
                            Add-BcWorkbookField $map $name $address 'FormulaGroupStatus' 'InvalidSharedIndex' $Limits.MaxPackageRows
                        }else{
                            $key=$si.ToString([Globalization.CultureInfo]::InvariantCulture)
                            if(-not $sharedGroups.ContainsKey($key)){$sharedGroups.Add($key,[Collections.Generic.List[object]]::new())}
                            $sharedGroups[$key].Add([pscustomobject]@{address=$address;formula=$formulas[0]})
                        }
                    }
                }
                $styleIndex=0
                if($cell.HasAttribute('s')){
                    $raw=$cell.GetAttribute('s')
                    if(-not [int]::TryParse($raw,[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$styleIndex) -or $styleIndex -lt 0 -or $styleIndex -ge $cellStyles.Count){throw 'Invalid cell style index.'}
                    Add-BcWorkbookField $map $name $address 'StyleIndex' $raw $Limits.MaxPackageRows
                }
                if($cellStyles.Count){
                    Add-BcWorkbookField $map $name $address 'AppliedXfXml' $cellStyles[$styleIndex] $Limits.MaxPackageRows
                    if(-not $styleRefs.ContainsKey($styleIndex)){
                        $styleRefs.Add($styleIndex,(Get-BcWorkbookXfReferences $styleTables['cellXfs'][$styleIndex] $styleTables $numberFormats $true))
                    }
                    if($styleRefs[$styleIndex]){Add-BcWorkbookField $map $name $address 'AppliedStyleReferences' $styleRefs[$styleIndex] $Limits.MaxPackageRows}
                }
            }
            Add-BcWorkbookSharedGroupEvidence $map $name $sharedGroups $Limits $Token
            Add-BcWorkbookArrayGroupEvidence $map $name $arrayGroups $seen $Limits $Token
            # Comments are related from this worksheet, not guessed by part filename.
            $slash=$sheetPart.LastIndexOf('/')
            $sheetRels=if($slash -ge 0){$sheetPart.Substring(0,$slash+1)+'_rels/'+$sheetPart.Substring($slash+1)+'.rels'}else{'_rels/'+$sheetPart+'.rels'}
            if($package.index.ContainsKey($sheetRels)){
                $related=Get-BcWorkbookRels (Read-BcWorkbookXml $package $sheetRels $Limits $Token) $sheetPart
                # Modern comments: preserve the related XML as literal evidence, without resolving
                # authors/persons, threads or identities, or following external targets.
                $threaded=@($related.Values|Where-Object {$_.type -ceq 'http://schemas.microsoft.com/office/2017/10/relationships/threadedComment'})
                foreach($rel in $threaded){
                    $Token.ThrowIfCancellationRequested()
                    if($rel.mode -and $rel.mode -cne 'Internal'){throw 'External threaded comment relationship.'}
                    $part=Resolve-BcWorkbookPart $rel.base $rel.target
                    $modern=Read-BcWorkbookXml $package $part $Limits $Token
                    Add-BcWorkbookField $map $name $part 'ThreadedCommentsXml' $modern.OuterXml $Limits.MaxPackageRows
                }
                $commentRels=@($related.Values|Where-Object {$_.type -ceq ($relNs+'/comments')})
                if($commentRels.Count -gt 1){throw 'Ambiguous worksheet comments.'}
                if($commentRels.Count){
                    $comments=Read-BcWorkbookXml $package (Get-BcWorkbookRelatedPart $commentRels[0] 'comments') $Limits $Token
                    if($comments.DocumentElement.LocalName -cne 'comments' -or $comments.DocumentElement.NamespaceURI -cne $ns){throw 'Invalid comments XML.'}
                    $authors=@($comments.DocumentElement.SelectNodes("./*[local-name()='authors']/*[local-name()='author']"))
                    foreach($comment in $comments.DocumentElement.SelectNodes("./*[local-name()='commentList']/*[local-name()='comment']")){
                        $Token.ThrowIfCancellationRequested()
                        $addr=$comment.GetAttribute('ref');$author=0
                        if(-not (Test-BcWorkbookCellAddress $addr) -or -not [int]::TryParse($comment.GetAttribute('authorId'),[ref]$author) -or $author -lt 0 -or $author -ge $authors.Count){throw 'Invalid comment reference.'}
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
function Get-BcWorkbookFormulaContext($Map,$Field){
    if($null -eq $Field -or -not $Field.sheet -or -not $Field.cell){return}
    if($Field.property -cnotin @('Value','Type') -and -not $Field.property.StartsWith('Formula',[StringComparison]::Ordinal) -and -not $Field.property.StartsWith('ArrayGroup',[StringComparison]::Ordinal)){return}
    $prefix=$Field.sheet+[char]0+$Field.cell+[char]0
    $f=$null;$kind='OOXMLExpression'
    if(-not $Map.TryGetValue(($prefix+'Formula'),[ref]$f)){
        if(-not $Map.TryGetValue(($prefix+'FormulaTokensHex'),[ref]$f)){
            $arrayMember=$null
            if(-not $Map.TryGetValue(($prefix+'ArrayGroupAnchor'),[ref]$arrayMember)){return}
            $kind='OOXMLArrayMember'
        }else{$kind='BIFF8Tokens'}
    }
    $cache=$null;$hasCache=$Map.TryGetValue(($prefix+'Value'),[ref]$cache)
    $cacheKind=$null;$type=$null
    if(-not $Map.TryGetValue(($prefix+'FormulaCacheKind'),[ref]$cacheKind)){[void]$Map.TryGetValue(($prefix+'Type'),[ref]$type)}
    $formulaType=$null;$sharedIndex=$null;$range=$null;$decoded=$null;$length=$null;$flags=$null;$groupAnchor=$null;$groupStatus=$null
    if($kind -ceq 'OOXMLExpression' -or $kind -ceq 'OOXMLArrayMember'){
        [void]$Map.TryGetValue(($prefix+'Formula/@t'),[ref]$formulaType)
        [void]$Map.TryGetValue(($prefix+'Formula/@si'),[ref]$sharedIndex)
        [void]$Map.TryGetValue(($prefix+'Formula/@ref'),[ref]$range)
        [void]$Map.TryGetValue(($prefix+'FormulaGroupAnchor'),[ref]$groupAnchor)
        [void]$Map.TryGetValue(($prefix+'FormulaGroupStatus'),[ref]$groupStatus)
        $derived=$null
        if($Map.TryGetValue(($prefix+'FormulaDerived'),[ref]$derived)){$decoded=$derived.value}
        if($null -eq $groupStatus){[void]$Map.TryGetValue(($prefix+'ArrayGroupStatus'),[ref]$groupStatus)}
        if($null -eq $groupAnchor){[void]$Map.TryGetValue(($prefix+'ArrayGroupAnchor'),[ref]$groupAnchor)}
        if($null -eq $range){[void]$Map.TryGetValue(($prefix+'ArrayGroupRange'),[ref]$range)}
    }else{
        if($Map.TryGetValue(($prefix+'FormulaTokenLength'),[ref]$length) -and $Map.TryGetValue(($prefix+'FormulaFlags'),[ref]$flags)){
            $decoded=[CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens($f.value,[int]$length.value,[int]$flags.value)
        }
        [void]$Map.TryGetValue(($prefix+'FormulaGroupAnchor'),[ref]$groupAnchor)
        [void]$Map.TryGetValue(($prefix+'FormulaGroupStatus'),[ref]$groupStatus)
        [void]$Map.TryGetValue(($prefix+'FormulaGroupRange'),[ref]$range)
        [void]$Map.TryGetValue(($prefix+'FormulaGroupKind'),[ref]$formulaType)
        $derived=$null
        if($Map.TryGetValue(($prefix+'FormulaDerived'),[ref]$derived)){$decoded=$derived.value}
    }
    [pscustomobject]@{kind=$kind;expression=$(if($null -ne $f){$f.value});hasCache=$hasCache;cache=$(if($hasCache){$cache.value});cacheKind=$(if($cacheKind){$cacheKind.value}elseif($type){$type.value});formulaType=$(if($formulaType){$formulaType.value});sharedIndex=$(if($sharedIndex){$sharedIndex.value});range=$(if($range){$range.value});decodedExpression=$decoded;groupAnchor=$(if($groupAnchor){$groupAnchor.value});groupStatus=$(if($groupStatus){$groupStatus.value});tokenLength=$(if($length){[int]$length.value});formulaFlags=$(if($flags){[int]$flags.value})}
}
# Context only: preserve the compared field and its condition independently.
function Get-BcWorkbookLiteralContext($Map,$Field){
    $prefix=$Field.sheet+[char]0+$Field.cell+[char]0
    $present=$null
    if(-not $Map.TryGetValue(($prefix+'Cell'),[ref]$present)){return}
    $value=$null;$type=$null
    $hasValue=$Map.TryGetValue(($prefix+'Value'),[ref]$value)
    [void]$Map.TryGetValue(($prefix+'Type'),[ref]$type)
    [pscustomobject]@{hasValue=$hasValue;value=$(if($hasValue){$value.value});type=$(if($type){$type.value})}
}
# Additive view of the full captured inventory. Style-only cells are not values.
function Get-BcWorkbookContentSide($Map,$Field){
    $literal=Get-BcWorkbookLiteralContext $Map $Field
    $formula=Get-BcWorkbookFormulaContext $Map $Field
    if($null -eq $formula -and ($null -eq $literal -or -not $literal.hasValue)){return}
    $kind='Value';$known=$true;$expression=$null;$type=$null;$value=$null;$hasCache=$false;$cache=$null;$cacheType=$null
    if($formula){
        $kind='Formula';$hasCache=$formula.hasCache;$cache=$formula.cache;$cacheType=$formula.cacheKind
        if($formula.kind -ceq 'OOXMLArrayMember'){$known=$false}
        elseif($formula.kind -ceq 'BIFF8Tokens'){
            if($formula.decodedExpression){$expression=$formula.decodedExpression}else{$known=$false}
        }elseif($formula.expression){$expression=$formula.expression}
        elseif($formula.decodedExpression){$expression=$formula.decodedExpression}
        else{$known=$false}
        if($formula.formulaType -ceq 'shared' -and $formula.groupStatus -cnotin @('ObservedAnchor','DerivedLocalA1')){$known=$false}
        if($formula.kind -ceq 'OOXMLExpression' -and $formula.formulaType -and $formula.formulaType -cnotin @('normal','shared','array')){$known=$false}
        if($cacheType -cin @('s','str','inlineStr','string')){$cacheType='text'}
    }else{
        $type=$literal.type;$value=$literal.value
        if($type -cin @('s','str','inlineStr')){$type='text'}
    }
    [pscustomobject]@{kind=$kind;known=$known;expression=$expression;type=$type;value=$value;hasCache=$hasCache;cache=$cache;cacheType=$cacheType;formula=$formula;literal=$literal}
}
# Reuse the one official exact-text engine for confirmed expression and literal value changes.
# Work is bounded per row and per workbook; highlight failure never hides the expression.
function Get-BcWorkbookContentInline([string]$A,[string]$B,[ref]$Budget,[Threading.CancellationToken]$Token){
    $unavailable=[pscustomobject]@{status='Limited';A=@();B=@()}
    # ExactText charges both boundary scans (including unsuccessful comparisons)
    # and the exact matrix. Reserve a conservative bound for both; a 1x1
    # replacement needs six units, not only the four matrix cells.
    $cost=([long]$A.Length+1)*([long]$B.Length+1)+[Math]::Min($A.Length,$B.Length)+2
    if($A.Length -gt 2048 -or $B.Length -gt 2048 -or $cost -gt 65536 -or $cost -gt $Budget.Value -or $A.IndexOfAny([char[]]@([char]13,[char]10)) -ge 0 -or $B.IndexOfAny([char[]]@([char]13,[char]10)) -ge 0){return $unavailable}
    $Budget.Value-=$cost
    $diff=[CentralBC.Comparator.ExactText]::Compare($A,$B,2,[long]$cost,$Token)
    if($diff.Status -cne 'Complete' -or $diff.InlineStatus -cne 'Complete'){return $unavailable}
    $left=@($diff.Rows|Where-Object {$_.Kind -ceq 'Remove'});$right=@($diff.Rows|Where-Object {$_.Kind -ceq 'Add'})
    if($left.Count -ne 1 -or $right.Count -ne 1 -or $left[0].Text -cne $A -or $right[0].Text -cne $B -or $left[0].InlineStatus -cne 'Complete' -or $right[0].InlineStatus -cne 'Complete'){return $unavailable}
    [pscustomobject]@{status='Complete';A=@($left[0].ChangedSpans);B=@($right[0].ChangedSpans)}
}
function Get-BcWorkbookContentProjection($Left,$Right,[int]$Limit,[Threading.CancellationToken]$Token){
    $keys=[Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
    foreach($map in @($Left,$Right)){
        foreach($f in $map.Values){$Token.ThrowIfCancellationRequested();if($f.property -ceq 'Cell'){[void]$keys.Add($f.sheet+[char]0+$f.cell+[char]0+'Cell')}}
    }
    $rows=[Collections.Generic.List[object]]::new();$inlineBudget=[long]2000000
    foreach($key in $keys){
        $Token.ThrowIfCancellationRequested()
        $field=$null;if(-not $Left.TryGetValue($key,[ref]$field)){[void]$Right.TryGetValue($key,[ref]$field)}
        $context=[pscustomobject]@{sheet=$field.sheet;cell=$field.cell;property='Value'}
        $a=Get-BcWorkbookContentSide $Left $context;$b=Get-BcWorkbookContentSide $Right $context
        if($null -eq $a -and $null -eq $b){continue}
        $cats=[Collections.Generic.List[string]]::new();$property='Value';$label='Valor'
        $formula=$a.kind -ceq 'Formula' -or $b.kind -ceq 'Formula'
        $unknown=($a.kind -ceq 'Formula' -and -not $a.known) -or ($b.kind -ceq 'Formula' -and -not $b.known)
        $arrayChanged=$false
        if($a.kind -ceq 'Formula' -and $b.kind -ceq 'Formula' -and $a.formula.kind -ceq 'OOXMLExpression' -and $b.formula.kind -ceq 'OOXMLExpression' -and ($a.formula.formulaType -ceq 'array' -or $b.formula.formulaType -ceq 'array')){
            $arrayChanged=$a.formula.formulaType -cne $b.formula.formulaType -or $a.formula.range -cne $b.formula.range
        }
        if($unknown){$cats.Add('Pending')}
        if($formula){
            $property='Formula';$label='Fórmula'
            if($a.kind -cne $b.kind -or $arrayChanged -or (-not $unknown -and -not [string]::Equals($a.expression,$b.expression,[StringComparison]::Ordinal))){$cats.Add('Formulas');$cats.Add('Content')}
            if($a.kind -ceq 'Value' -or $b.kind -ceq 'Value'){$cats.Add('Values')}
            if($a.kind -ceq 'Formula' -and $b.kind -ceq 'Formula' -and ($a.hasCache -ne $b.hasCache -or ($a.hasCache -and ($a.cacheType -cne $b.cacheType -or -not [string]::Equals($a.cache,$b.cache,[StringComparison]::Ordinal))))){$cats.Add('Cache')}
            if(-not $cats.Contains('Content')){
                if($cats.Contains('Pending')){$label='Fórmula — interpretação pendente'}
                elseif($cats.Contains('Cache')){$label='Resultado em cache';$property='Value'}
            }elseif($a.kind -cne $b.kind){$label='Fórmula / conteúdo'}
            if($arrayChanged){$label='Fórmula / intervalo matricial'}
            if(($cats.Contains('Content') -or $cats.Contains('Pending')) -and $cats.Contains('Cache')){$label+=' + cache'}
        }elseif($null -eq $a -or $null -eq $b -or $a.type -cne $b.type -or -not [string]::Equals($a.value,$b.value,[StringComparison]::Ordinal)){
            $cats.Add('Values');$cats.Add('Content')
            if($a -and $b -and $a.type -cne $b.type){$label='Valor / tipo lógico'}
        }
        if($cats.Count -eq 0){continue}
        if($rows.Count -ge $Limit){throw 'MaxPackageRows: content projection budget exceeded.'}
        $rawA=if($a.kind -ceq 'Formula'){if($property -ceq 'Value'){$a.cache}else{$a.expression}}elseif($a){$a.value}
        $rawB=if($b.kind -ceq 'Formula'){if($property -ceq 'Value'){$b.cache}else{$b.expression}}elseif($b){$b.value}
        $inline=$null;$inlineKind=$null
        if($a.kind -ceq 'Formula' -and $b.kind -ceq 'Formula' -and -not $unknown -and $a.expression -cne $b.expression){
            $inlineKind='Formula';$inline=Get-BcWorkbookContentInline $a.expression $b.expression ([ref]$inlineBudget) $Token
        }elseif($a.kind -ceq 'Value' -and $b.kind -ceq 'Value' -and -not [string]::IsNullOrEmpty([string]$a.value) -and -not [string]::IsNullOrEmpty([string]$b.value) -and -not [string]::Equals($a.value,$b.value,[StringComparison]::Ordinal)){
            $inlineKind='Value';$inline=Get-BcWorkbookContentInline $a.value $b.value ([ref]$inlineBudget) $Token
        }
        $condition=if($null -eq $a){'OnlyB'}elseif($null -eq $b){'OnlyA'}elseif($cats.Contains('Content') -or $cats.Contains('Cache')){'Different'}else{'Inconclusive'}
        $rows.Add([pscustomobject]@{sheet=$field.sheet;cell=$field.cell;property=$property;contentLabel=$label;categories=$cats.ToArray();condition=$condition;A=$rawA;B=$rawB;formulaA=$a.formula;formulaB=$b.formula;literalA=$(if($b.kind -ceq 'Formula' -and $a.kind -ceq 'Value'){$a.literal});literalB=$(if($a.kind -ceq 'Formula' -and $b.kind -ceq 'Value'){$b.literal});contentTypeA=$a.type;contentTypeB=$b.type;inlineKind=$inlineKind;inline=$inline})
    }
    return ,$rows.ToArray()
}
function Compare-BcCapturedWorkbook {
    param([string]$Path,[byte[]]$A,[byte[]]$B,$Limits,[Threading.CancellationToken]$CancellationToken,[ValidateSet('','A','B')][string]$ExclusiveSide='')
    $ErrorActionPreference='Stop'
    $format=[IO.Path]::GetExtension($Path)
    $result=[ordered]@{status='NotEstablished';format=$format;rows=@();contentVersion=1;contentStatus='NotEstablished';contentRows=@();contentDiagnostic=$null;diagnostic=$null;coverage='Literal sheet/cell fields and SHA-256 of all OPC parts; no recalculation or semantic style equivalence.'}
    $legacy=$format -ieq '.xls'
    if(($ExclusiveSide -cne 'B' -and $null -eq $A) -or ($ExclusiveSide -cne 'A' -and $null -eq $B)){$result.status='Inconclusive';$result.diagnostic='MaxCaptureBytes: workbook capture unavailable.';return [pscustomobject]$result}
    $zipA=$A.Length -ge 4 -and $A[0] -eq 80 -and $A[1] -eq 75
    $zipB=$B.Length -ge 4 -and $B[0] -eq 80 -and $B[1] -eq 75
    if($legacy){$zipA=$null -ne $A -and [CentralBC.Comparator.LegacyWorkbook]::HasSignature($A);$zipB=$null -ne $B -and [CentralBC.Comparator.LegacyWorkbook]::HasSignature($B)}
    if(-not $zipA -and -not $zipB){$result.diagnostic='Assinatura Excel não reconhecida em ambos os lados; apenas evidência binária.';return [pscustomobject]$result}
    try{
        $absent=[pscustomobject]@{fields=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal);parts=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)}
        if($legacy){
            $left=if($ExclusiveSide -ceq 'B'){$absent}else{Read-BcLegacyWorkbookInventory $A $Limits $CancellationToken}
            $right=if($ExclusiveSide -ceq 'A'){$absent}else{Read-BcLegacyWorkbookInventory $B $Limits $CancellationToken}
            $result.coverage='BIFF8: campos reconhecidos e hash do stream Workbook; tokens de fórmula literais e expressão derivada somente para subconjunto BIFF8 reconhecido; sem execução.'
        }else{
            $left=if($ExclusiveSide -ceq 'B'){$absent}else{Read-BcWorkbookInventory $A $Limits $CancellationToken 'A'}
            $right=if($ExclusiveSide -ceq 'A'){$absent}else{Read-BcWorkbookInventory $B $Limits $CancellationToken 'B'}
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
            $fa=Get-BcWorkbookFormulaContext $left.fields $field
            $fb=Get-BcWorkbookFormulaContext $right.fields $field
            $rows.Add([pscustomobject]@{sheet=$field.sheet;cell=$field.cell;property=$field.property;condition=$(if(-not $hasA){'OnlyB'}elseif(-not $hasB){'OnlyA'}else{'Different'});A=$(if($hasA){$aField.value});B=$(if($hasB){$bField.value});formulaA=$fa;formulaB=$fb;literalA=$(if($fb -and -not $fa){Get-BcWorkbookLiteralContext $left.fields $field});literalB=$(if($fa -and -not $fb){Get-BcWorkbookLiteralContext $right.fields $field})})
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
        try{
            $result.contentRows=Get-BcWorkbookContentProjection $left.fields $right.fields ($Limits.MaxPackageRows-$rows.Count) $CancellationToken
            $result.contentStatus='Observed'
        }catch{
            $CancellationToken.ThrowIfCancellationRequested();$result.contentStatus='NotEstablished';$result.contentDiagnostic=$_.Exception.Message
        }
        $result.diagnostic=if($legacy){'BIFF8: valores/cache reconhecidos, tokens e grupos de fórmulas em hexadecimal; expressão derivada apenas para sequência simples reconhecida integralmente. Outros registros e streams não interpretados. Sem equivalência semântica.'}else{'Campos literais selecionados; XF aplicado e hashes de referências explícitas, linhas/colunas, comentários clássicos, XML de comentários modernos e metadados. Tema, rich text, autores modernos e layout não interpretados integralmente. Hashes de partes separados. Grupos compartilhados: associação e derivação local A1 limitada; matrizes: associação apenas de células armazenadas em intervalo verificável, sem fórmula individual inferida. Demais casos conservam evidência literal.'}
    }catch{
        $CancellationToken.ThrowIfCancellationRequested()
        $result.status='Inconclusive';$result.diagnostic=$_.Exception.Message
    }
    if($ExclusiveSide){$result['exclusiveSide']=$ExclusiveSide}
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
