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
        $right=Get-BcXmlStructure $B -MaxNodes $MaxNodes
        $paths=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $paths.UnionWith($left.Keys);$paths.UnionWith($right.Keys)
        [string[]]$keys=@($paths)
        [Array]::Sort($keys,[StringComparer]::Ordinal)
        $differences=@(foreach($key in $keys){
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
        })
        [pscustomobject]@{status=$(if($differences.Count){'Different'}else{'Equal'});alignment='OrdinalChildPosition';differences=$differences;diagnostic=$null}
    }catch{
        [pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=$_.Exception.Message}
    }
}
