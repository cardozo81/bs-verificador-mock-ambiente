# Regression oracle: previous PowerShell projection, with explicit scalar nulls.
# Windows PowerShell 5.1 serializes AutomationNull.Value (an empty pipeline)
# as {} in nested PSCustomObjects. That is not an XML value. Explicit $null
# makes the absent-field contract identical on both hosts, without changing
# any XPath, attribute selection, array, ordering or classification.
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File|Sort-Object Name).FullName)
. (Join-Path $runtime 'xml-structure.ps1')
. (Join-Path $runtime 'history-evidence.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
# Code-confirmed XML history fields from the existing usage consumer.
# No DefaultValue filter, latest-record selection or assumed proprietary schema.
# Read only the bytes already verified by the package engine.
function Get-LegacyHistoryLiteralAttributes {
    param([Xml.XmlElement]$Element)
    foreach($attr in $Element.PSBase.Attributes){
        [pscustomobject]@{name=$attr.PSBase.Name;namespaceUri=$attr.PSBase.NamespaceURI;value=$attr.PSBase.Value}
    }
}
function Get-LegacyCapturedHistory {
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
            $recordStatus=if($entry.HasAttribute('Prop') -and $node.Count -eq 1 -and $parent.Count -le 1){'RecognizedFields'}else{'UnrecognizedShape'}
            if($recordStatus -eq 'UnrecognizedShape'){$unrecognized++}
            [pscustomobject]@{
                index=$index;status=$recordStatus
                property=$(if($entry.HasAttribute('Prop')){$entry.GetAttribute('Prop')}else{$null})
                user=$(if($entry.HasAttribute('User')){$entry.GetAttribute('User')}else{$null})
                timestampLiteral=$(if($entry.HasAttribute('Timestamp')){$entry.GetAttribute('Timestamp')}else{$null})
                newValue=$(if($entry.HasAttribute('NewStr')){$entry.GetAttribute('NewStr')}else{$null})
                nodeName=$(if($node.Count -eq 1 -and $node[0].HasAttribute('Name')){$node[0].GetAttribute('Name')}else{$null})
                nodeType=$(if($node.Count -eq 1 -and $node[0].HasAttribute('Type')){$node[0].GetAttribute('Type')}else{$null})
                parentName=$(if($parent.Count -eq 1 -and $parent[0].HasAttribute('Name')){$parent[0].GetAttribute('Name')}else{$null})
                attributes=@(Get-LegacyHistoryLiteralAttributes $entry)
                nodeAttributes=@(if($node.Count -eq 1){Get-LegacyHistoryLiteralAttributes $node[0]})
                parentAttributes=@(if($parent.Count -eq 1){Get-LegacyHistoryLiteralAttributes $parent[0]})
            }
        })
        [pscustomobject]@{status=$(if($unrecognized){'PartialKnownFields'}else{'ObservedKnownFields'});records=$records;diagnostic='Literal attributes only; complete proprietary semantics and variants not certified.'}
    }catch{
        [pscustomobject]@{status='Inconclusive';records=@();diagnostic=$_.Exception.Message}
    }
}

$fixtures=@(
    '<History><Entry Prop="DefaultValue" User="literal" Timestamp="" NewStr=""><Node Name="n" Type="t"><Parent Name="p"/></Node></Entry></History>',
    '<h:History xmlns:h="urn:h" xmlns:x="urn:x"><h:Entry Prop="X" x:other="literal" NewStr="A"><h:Node Name="N"><h:Parent Name="P" x:extra="v"/></h:Node></h:Entry><Entry Prop="Y"><Node Name="N1"/><Node Name="N2"/></Entry></h:History>',
    '<History><Entry/><Entry Prop="P"><Node Name="N"><Parent Name="A"/><Parent Name="B"/></Node></Entry><Entry Prop="Z"><Node><Entry Prop="nested"><Node Name="Inner"/></Entry></Node></Entry></History>',
    '<History><Entry Prop="p" User="  U  " NewStr="&#xA; &amp; "><Node Name="" Type=""><Parent Name=""/></Node><!--raw--></Entry></History>',
    '<History><Entry Prop="outer"><Node Name="N"><Parent Name="P"><Entry Prop="inner"><Node Name="I"/></Entry></Parent></Node></Entry><Entry Prop="x"><Node/><Node><Entry Prop="nested"><Node/></Entry></Node></Entry></History>'
)
foreach($xml in $fixtures){
    $bytes=[Text.Encoding]::UTF8.GetBytes($xml)
    $old=Get-LegacyCapturedHistory -Bytes $bytes
    $new=Get-BcCapturedHistory -Bytes $bytes
    Assert-True ($old.status -cin @('ObservedKnownFields','PartialKnownFields')) 'Oracle fixture coverage'
    $oldJson=ConvertTo-Json -InputObject $old -Depth 20 -Compress
    $newJson=ConvertTo-Json -InputObject $new -Depth 20 -Compress
    if($oldJson -cne $newJson){
        # Synthetic inputs only. Keep exact equality gate and log both representations.
        Write-Host ('HISTORY_ORACLE_JSON '+$oldJson)
        Write-Host ('HISTORY_NATIVE_JSON '+$newJson)
        $at=0
        while($at -lt [Math]::Min($oldJson.Length,$newJson.Length) -and $oldJson[$at] -ceq $newJson[$at]){$at++}
        throw ('Exact history evidence equivalence failed at JSON offset {0}; host {1}; fixture {2}' -f $at,$PSVersionTable.PSVersion,$xml)
    }
    # Independent wire assertions: no substitution or normalization of native output.
    $wire=ConvertFrom-Json -InputObject $newJson
    if($xml -like '*DefaultValue*'){
        $record=$wire.records[0]
        Assert-True ($record.timestampLiteral -is [string] -and $record.timestampLiteral.Length -eq 0 -and $record.newValue -is [string] -and $record.newValue.Length -eq 0) 'Present empty attributes are empty strings in JSON'
    }
    if($xml -like '*xmlns:h=*'){
        Assert-True ($null -eq $wire.records[0].user -and $null -eq $wire.records[0].timestampLiteral -and $null -eq $wire.records[0].nodeType -and $null -eq $wire.records[1].newValue) 'Missing scalars are JSON null, not objects'
        Assert-True ($wire.records[1].nodeAttributes -is [array] -and $wire.records[1].nodeAttributes.Count -eq 0 -and $wire.records[1].parentAttributes -is [array] -and $wire.records[1].parentAttributes.Count -eq 0) 'Missing child attribute collections remain empty arrays'
        Assert-True ($new.status -ceq 'PartialKnownFields' -and $new.records.Count -eq 2) 'Ambiguous Node not inferred'
        $first=$new.records[0];$second=$new.records[1]
        Assert-True (@($first.attributes|Where-Object {$_.name -ceq 'x:other' -and $_.namespaceUri -ceq 'urn:x' -and $_.value -ceq 'literal'}).Count -eq 1) 'Qualified attribute retained literally'
        Assert-True ($second.status -ceq 'UnrecognizedShape' -and $null -eq $second.nodeName -and $null -eq $second.nodeType -and $null -eq $second.parentName -and $second.nodeAttributes.Count -eq 0 -and $second.parentAttributes.Count -eq 0) 'Ambiguous child has absent scalars and empty attribute lists'
    }
}
# Long synthetic history, nested records, empty elements and exact limit accounting.
$large='<History>'+('<Entry Prop="p" User=""><Node Name="n"><Parent Name="p"/></Node></Entry>'*2000)+'</History>'
$largeBytes=[Text.Encoding]::UTF8.GetBytes($large)
$streamed=Get-BcCapturedHistory $largeBytes -MaxRecords 2000
$extended=Get-BcCapturedHistory $largeBytes -MaxRecords 2000 -MaxCharacters 1000000 -MaxDomCharacters 1024
Assert-True ($extended.status -ceq 'ObservedKnownFields' -and (ConvertTo-Json -InputObject $extended -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $streamed -Depth 20 -Compress)) 'Dedicated history character budget works without lifting DOM limit'
$shortHistory=Get-BcCapturedHistory $largeBytes -MaxRecords 2000 -MaxCharacters 1024 -MaxDomCharacters 512
Assert-True ($shortHistory.status -ceq 'Inconclusive' -and $shortHistory.records.Count -eq 0 -and $shortHistory.diagnostic -like '*MaxHistoryXmlCharacters*') 'Dedicated limit remains fail closed'
$dom=Read-BcCapturedXml -Bytes $largeBytes
$oracle=[CentralBC.Comparator.HistoryObservation]::Observe($dom,2000,[Threading.CancellationToken]::None)
Assert-True ((ConvertTo-Json -InputObject $streamed -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $oracle -Depth 20 -Compress)) 'Streaming history retains all ordered records'
$limit=Get-BcCapturedHistory $largeBytes -MaxRecords 1999
Assert-True ($limit.status -ceq 'Inconclusive' -and $limit.diagnostic -like '*Observed=2000; Limit=1999*' -and $limit.records.Count -eq 0) 'Streaming record limit counts entire valid document'
$external=Get-BcCapturedHistory ([Text.Encoding]::UTF8.GetBytes('<!DOCTYPE History SYSTEM "file:///C:/not-read"><History><Entry Prop="p"><Node/></Entry></History>'))
Assert-True ($external.status -ceq 'ObservedKnownFields' -and $external.doctypeIgnored) 'External DTD fallback still isolated'
$unknown=Get-BcCapturedHistory ([Text.Encoding]::UTF8.GetBytes('<History><Event id="1"/></History>'))
Assert-True ($unknown.status -ceq 'PartialKnownFields' -and $unknown.records.Count -eq 0) 'Valid XML without Entry is a projection limitation, not malformed XML'
$bytes=[Text.Encoding]::UTF8.GetBytes('<History><Entry Prop="p"><Node/></Entry><Entry Prop="q"><Node/></Entry></History>')
$limited=Get-BcCapturedHistory $bytes -MaxRecords 1
Assert-True ($limited.status -ceq 'Inconclusive' -and $limited.diagnostic -like '*MaxHistoryRecords*' -and $limited.records.Count -eq 0) 'Fail closed at record limit'
$bad=Get-BcCapturedHistory ([Text.Encoding]::UTF8.GetBytes('<!DOCTYPE History [<!ENTITY x "x">]><History>&x;</History>'))
Assert-True ($bad.status -ceq 'Inconclusive') 'Secure XML parser still rejects DTD'
$cts=[Threading.CancellationTokenSource]::new()
try{
    $cts.Cancel();$cancelled=$false
    try{Get-BcCapturedHistory $bytes -CancellationToken $cts.Token}catch{$cancelled=$true}
    Assert-True $cancelled 'Cancellation not converted into history data'
}finally{$cts.Dispose()}
Write-Host 'PASS native history observation equivalent to former PowerShell evidence; bounds and cancellation'
