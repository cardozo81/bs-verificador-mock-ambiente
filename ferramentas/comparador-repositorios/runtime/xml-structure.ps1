# Structural positional evidence from secure DOMs supplied by the shared reader.
# No UUID matching, XPath guesses, DOM reserialization as original, or semantic claims.
function Get-BcXmlStructure {
    param([Parameter(Mandatory)][Xml.XmlDocument]$Document,[int]$MaxNodes=100000,[int]$MaxDepth=128)
    $records=New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    $pending=New-Object 'System.Collections.Generic.Stack[object]'
    $pending.Push([pscustomobject]@{node=$Document;path='/';depth=0})
    while($pending.Count -gt 0){
        $item=$pending.Pop()
        if($item.depth -gt $MaxDepth -or $records.Count -ge $MaxNodes){throw 'XML structure limit exceeded.'}
        $node=$item.node
        $records.Add($item.path,[pscustomobject]@{
            nodeType=[string]$node.PSBase.NodeType;name=$node.PSBase.Name;namespaceUri=$node.PSBase.NamespaceURI;value=$node.PSBase.Value
        })
        if($node -is [Xml.XmlElement]){
            foreach($attr in $node.PSBase.Attributes){
                if($records.Count -ge $MaxNodes){throw 'XML structure limit exceeded.'}
                $key=$item.path+'@'+$attr.PSBase.NamespaceURI.Length+':'+$attr.PSBase.NamespaceURI+':'+$attr.PSBase.LocalName
                $records.Add($key,[pscustomobject]@{nodeType='Attribute';name=$attr.PSBase.Name;namespaceUri=$attr.PSBase.NamespaceURI;value=$attr.PSBase.Value})
            }
        }
        for($i=$node.PSBase.ChildNodes.Count-1;$i -ge 0;$i--){
            if($records.Count+$pending.Count -ge $MaxNodes){throw 'XML structure limit exceeded.'}
            $pending.Push([pscustomobject]@{node=$node.PSBase.ChildNodes[$i];path=$item.path+($i+1)+'/';depth=$item.depth+1})
        }
    }
    return ,$records
}
function Compare-BcXmlStructure {
    param([Parameter(Mandatory)][Xml.XmlDocument]$A,[Parameter(Mandatory)][Xml.XmlDocument]$B,[int]$MaxNodes=100000)
    try{
        $left=Get-BcXmlStructure $A -MaxNodes $MaxNodes
        $same=[object]::ReferenceEquals($A,$B)
        if($same){$right=$left}else{$right=Get-BcXmlStructure $B -MaxNodes $MaxNodes}
        $paths=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $paths.UnionWith($left.Keys);$paths.UnionWith($right.Keys)
        [string[]]$keys=@($paths)
        [Array]::Sort($keys,[StringComparer]::Ordinal)
        $differences=@(if(-not $same){foreach($key in $keys){
            $x=$null;$y=$null
            if($left.ContainsKey($key)){$x=$left[$key]}
            if($right.ContainsKey($key)){$y=$right[$key]}
            if($null -eq $x){$condition='OnlyB'}
            elseif($null -eq $y){$condition='OnlyA'}
            else{
                $condition='Equal'
                foreach($prop in @('nodeType','name','namespaceUri','value')){
                    if(-not [string]::Equals($x.$prop,$y.$prop,[StringComparison]::Ordinal)){$condition='Different';break}
                }
            }
            if($condition -ne 'Equal'){[pscustomobject]@{position=$key;condition=$condition;A=$x;B=$y}}
        }})
        # XML comment nodes, not inferred proprietary comment file semantics.
        $commentsA=@(foreach($key in $keys){if($left.ContainsKey($key) -and $left[$key].nodeType -ceq 'Comment'){[pscustomobject]@{position=$key;value=$left[$key].value}}})
        if($same){$commentsB=$commentsA}else{$commentsB=@(foreach($key in $keys){if($right.ContainsKey($key) -and $right[$key].nodeType -ceq 'Comment'){[pscustomobject]@{position=$key;value=$right[$key].value}}})}
        [pscustomobject]@{status=$(if($differences.Count){'Different'}else{'Equal'});alignment='OrdinalChildPosition';differences=$differences;xmlComments=[pscustomobject]@{status='ObservedXmlNodes';A=$commentsA;B=$commentsB;limitation='XML comment nodes only; no proprietary comment file semantics inferred.'};diagnostic=$null}
    }catch{
        [pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=$_.Exception.Message}
    }
}

# External XML has no archive entry; use the same native reader policy as
# Read-BcDefinitionXmlEntry, without changing its legacy contract.
function Read-BcCapturedXml {
    param([byte[]]$Bytes,[long]$MaxCharacters=33554432)
    if($null -eq $Bytes){throw 'Original XML capture unavailable.'}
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
    param([byte[]]$A,[byte[]]$B,[long]$MaxCharacters=33554432)
    try{
        $left=Read-BcCapturedXml -Bytes $A -MaxCharacters $MaxCharacters
        $right=Read-BcCapturedXml -Bytes $B -MaxCharacters $MaxCharacters
        Compare-BcXmlStructure -A $left -B $right
    }catch{
        [pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=$_.Exception.Message}
    }
}
