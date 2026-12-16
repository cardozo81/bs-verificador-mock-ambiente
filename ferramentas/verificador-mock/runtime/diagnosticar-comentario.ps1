# Local diagnostic only: compare a deliberately inserted marker in two controlled exports.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Before,
    [Parameter(Mandatory)][string]$After,
    [Parameter(Mandatory)][ValidatePattern('\ABC_D22_[A-Za-z0-9_-]{12,64}\z')][string]$Marker
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot '..\..\..\compartilhado\definitions\leitor-definition.ps1')

function Get-StructuralPath([Xml.XmlElement]$Element){
    $parts=New-Object 'System.Collections.Generic.List[string]'
    $cursor=$Element
    while($null -ne $cursor -and $cursor.NodeType -eq [Xml.XmlNodeType]::Element){
        $index=1
        $previous=$cursor.PreviousSibling
        while($null -ne $previous){
            if($previous.NodeType -eq [Xml.XmlNodeType]::Element -and $previous.LocalName -ceq $cursor.LocalName){$index++}
            $previous=$previous.PreviousSibling
        }
        $parts.Insert(0,("*[local-name()='"+$cursor.LocalName+"']["+$index+"]"))
        $cursor=$cursor.ParentNode
    }
    '/'+($parts -join '/')
}
function Get-DirectAttributeOwner([Xml.XmlElement]$Element){
    $cursor=$Element
    while($null -ne $cursor -and $cursor.NodeType -eq [Xml.XmlNodeType]::Element){
        if($cursor.LocalName -eq 'ProductPolicyAttribute'){
            if($cursor.GetAttribute('type') -ieq 'RESTEndpoint'){return (Get-StructuralPath $cursor)}
            if($cursor.GetAttribute('type') -ine 'ServiceDelegate'){return ''}
            $delegates=@($cursor.SelectNodes("./*[local-name()='ProductBackendInfo']") | Where-Object {$_.GetAttribute('name') -ieq 'Skye.ServiceDelegate'})
            if($delegates.Count -eq 1){
                $infos=@($delegates[0].SelectNodes("./*[local-name()='Info']"))
                if($infos.Count -eq 1 -and $infos[0].InnerText -ieq 'HTTPInvokerServiceDelegate'){return (Get-StructuralPath $cursor)}
            }
            return ''
        }
        $cursor=$cursor.ParentNode
    }
    ''
}
function Get-MarkerOccurrences([string]$Value){
    if([string]::IsNullOrEmpty($Value)){return 0}
    $count=0;$position=0
    while($position -lt $Value.Length){
        $index=$Value.IndexOf($Marker,$position,[StringComparison]::Ordinal)
        if($index -lt 0){break}
        $count++;$position=$index+$Marker.Length
    }
    $count
}
function Find-MarkerInDocument([Xml.XmlDocument]$Document,[string]$Entry,[bool]$History){
    foreach($node in $Document.SelectNodes('//text()|//@*|//comment()')){
        $count=Get-MarkerOccurrences $node.Value
        if($count -eq 0){continue}
        $element=if($node -is [Xml.XmlAttribute]){$node.OwnerElement}else{$node.ParentNode}
        if($element -isnot [Xml.XmlElement]){continue}
        $field=if($node -is [Xml.XmlAttribute]){$node.LocalName}else{''}
        $owner=Get-DirectAttributeOwner $element
        $ownerType=''
        if($owner){$ownerNode=$Document.SelectSingleNode($owner);if($ownerNode){$ownerType=if($ownerNode.GetAttribute('type') -ieq 'RESTEndpoint'){'RESTEndpoint'}else{'HTTPInvoker'}}}
        $backendProperty=''
        $cursor=$element
        while($null -ne $cursor -and $cursor.NodeType -eq [Xml.XmlNodeType]::Element){
            if($cursor.LocalName -eq 'ProductBackendInfo'){
                $name=$cursor.GetAttribute('name')
                if($name -cmatch '\ASkye\.[A-Za-z0-9_.-]+\z'){$backendProperty=$name}
                break
            }
            if($cursor.LocalName -eq 'ProductPolicyAttribute'){break}
            $cursor=$cursor.ParentNode
        }
        [pscustomobject]@{entry=$Entry;kind=[string]$node.NodeType;path=(Get-StructuralPath $element);field=$field;ownerPath=$owner;ownerType=$ownerType;backendProperty=$backendProperty;history=$History;occurrences=$count}
    }
}
function Read-ControlledExport([string]$Path){
    $item=Get-Item -LiteralPath $Path -ErrorAction Stop
    if($item.PSIsContainer -or $item.Extension -ine '.zip' -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Use an explicit, ordinary ZIP file.'}
    $archive=[IO.Compression.ZipFile]::OpenRead($item.FullName)
    try{
        $package=Read-BcDefinitionPackage -Path $item.FullName -Archive $archive -AllowQualifiedProduct
        if($package.diagnostics.status -ne 'Read'){throw 'Main Definition XML could not be read safely.'}
        $findings=New-Object 'System.Collections.Generic.List[object]'
        $skipped=New-Object 'System.Collections.Generic.List[object]'
        $main=$package.package.definitionEntry
        foreach($finding in @(Find-MarkerInDocument $package.document $main $false)){$findings.Add($finding)}
        $scanned=1;$other=0
        $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        $null=$seen.Add($main)
        foreach($entry in $archive.Entries){
            if($entry.FullName -ceq $main -or $entry.FullName.EndsWith('/')){continue}
            if(-not $seen.Add($entry.FullName) -or -not (Test-BcInternalPath $entry.FullName)){
                $skipped.Add([pscustomobject]@{entry=$entry.FullName;reason='Ambiguous or anomalous internal path'})
                continue
            }
            $extension=[IO.Path]::GetExtension($entry.FullName)
            if($extension -notin @('.xml','.log','.txt','.json','.jsonc','.skye','.md','.html','.csv','.yaml','.yml','.properties')){$other++;continue}
            $history=$entry.FullName -ieq 'Editor/History.log'
            try{
                # Resolve exact identity through the shared reader; no extraction to disk.
                $verified=Get-BcPackageEntry -Archive $archive -InternalPath $entry.FullName
                if($null -eq $verified){throw 'Entry identity could not be confirmed.'}
                if($extension -eq '.xml' -or $history){
                    $doc=Read-BcDefinitionXmlEntry -Entry $verified
                    foreach($finding in @(Find-MarkerInDocument $doc $entry.FullName $history)){$findings.Add($finding)}
                }else{
                    $buffer=Copy-BcEntryToMemory -Entry $verified -MaxBytes 33554432
                    try{
                        $reader=New-Object IO.StreamReader($buffer,(New-Object Text.UTF8Encoding($false,$true)),$true)
                        try{$count=Get-MarkerOccurrences $reader.ReadToEnd()}finally{$reader.Dispose()}
                        if($count -gt 0){$findings.Add([pscustomobject]@{entry=$entry.FullName;kind='Text';path='';field='';ownerPath='';ownerType='';backendProperty='';history=$history;occurrences=$count})}
                    }finally{$buffer.Dispose()}
                }
                $scanned++
            }catch{
                $skipped.Add([pscustomobject]@{entry=$entry.FullName;reason='Unreadable, unsupported encoding, ambiguous or over the 32 MiB limit'})
            }
        }
        [pscustomobject]@{definitionName=$package.definition.name;modelType=$package.definition.modelType;findings=$findings.ToArray();scannedEntries=$scanned;otherEntries=$other;skipped=$skipped.ToArray()}
    }finally{$archive.Dispose()}
}
$old=Read-ControlledExport $Before
$new=Read-ControlledExport $After
$oldCount=0;foreach($f in $old.findings){$oldCount+=$f.occurrences}
$source=@($new.findings | Where-Object {-not $_.history})
$direct=@($source | Where-Object {$_.ownerPath -and $_.occurrences -eq 1 -and $_.kind -ne 'Comment'})
$identityKnown=-not [string]::IsNullOrWhiteSpace($old.definitionName) -and -not [string]::IsNullOrWhiteSpace($new.definitionName)
$sameIdentity=$identityKnown -and [string]::Equals($old.definitionName,$new.definitionName,[StringComparison]::Ordinal) -and [string]::Equals($old.modelType,$new.modelType,[StringComparison]::Ordinal)
$status=if(-not $sameIdentity){'IdentityNotConfirmed'}elseif($oldCount -gt 0){'MarkerAlreadyPresent'}elseif($source.Count -eq 0){'NoSourceCandidate'}elseif($source.Count -eq 1 -and $direct.Count -eq 1){'DirectStructuralCandidate'}else{'AssociationUnresolved'}
# Candidate only. Never install a storage mapping or classify any real comment automatically.
[pscustomobject]@{
    status=$status
    sameDefinitionIdentity=$sameIdentity
    beforeMarkerOccurrences=$oldCount
    beforeScannedEntries=$old.scannedEntries
    afterScannedEntries=$new.scannedEntries
    beforeOtherEntries=$old.otherEntries
    afterOtherEntries=$new.otherEntries
    beforeSkipped=$old.skipped
    afterSkipped=$new.skipped
    afterCandidates=$new.findings
    note='Local evidence only. A candidate is not confirmation of the comment schema; no comment content or marker is included.'
}
