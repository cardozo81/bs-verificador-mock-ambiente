# Package engine operates on original captured bytes only. No extraction or writes.
# The existing reader retains its original contract; dense verified Definitions
# may use the comparator's strict streaming equivalent.
. (Join-Path $PSScriptRoot '../../../compartilhado/definitions/leitor-definition.ps1')
. (Join-Path $PSScriptRoot 'xml-structure.ps1')
. (Join-Path $PSScriptRoot 'history-evidence.ps1')
. (Join-Path $PSScriptRoot 'workbook-evidence.ps1')

function Open-BcComparisonPackage {

    param([byte[]]$Bytes,[int]$MaxEntries,[int]$MaxEntryBytes,[long]$MaxTotalBytes,$Budget,[string]$Side,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    $CancellationToken.ThrowIfCancellationRequested()
    if($null -eq $Bytes){throw 'Original ZIP capture unavailable.'}
    # Reserve the full declared expansion before reading any entry, including siblings
    # that have not yet been visited. A failed child never refunds attempted work.
    $entryKey='entries'+$Side;$byteKey='bytes'+$Side
    $entryLimit=$MaxEntries;$byteLimit=$MaxTotalBytes
    if($null -ne $Budget){
        $entryLimit=[int][Math]::Max(1,[Math]::Min($MaxEntries,$Budget[$entryKey]))
        $byteLimit=[long][Math]::Max(1,[Math]::Min($MaxTotalBytes,$Budget[$byteKey]))
    }
    $records=[CentralBC.Comparator.ZipIntegrity]::Inspect($Bytes,$entryLimit,$MaxEntryBytes,$byteLimit,$CancellationToken)
    if($null -ne $Budget){
        [long]$reserved=0
        foreach($record in $records){$reserved+=$record.Length}
        if($records.Length -gt $Budget[$entryKey]){throw 'MaxZipEntries: cumulative nested ZIP entry budget exceeded.'}
        if($reserved -gt $Budget[$byteKey]){throw 'MaxZipTotalBytes: cumulative nested ZIP expansion budget exceeded.'}
        $Budget[$entryKey]-=$records.Length;$Budget[$byteKey]-=$reserved
    }
    $stream=[IO.MemoryStream]::new($Bytes,$false)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read,$false)
        if($archive.Entries.Count -ne $records.Length){throw 'Native ZIP inventory disagrees with verified directory.'}
        $index=New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
        $paths=New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::OrdinalIgnoreCase)
        for($i=0;$i -lt $records.Length;$i++){
            $CancellationToken.ThrowIfCancellationRequested()
            $r=$records[$i];$e=$archive.Entries[$i]
            if(-not (Test-BcInternalPath $r.Name) -or -not [string]::Equals($r.Name,$e.FullName,[StringComparison]::Ordinal) -or
                $r.Length -ne $e.Length -or $r.CompressedLength -ne $e.CompressedLength){throw 'Invalid or inconsistent internal ZIP path/size.'}
            $name=$r.Name.TrimEnd('/')
            $segments=$name.Split('/')
            $prefix=''
            for($j=0;$j -lt $segments.Length;$j++){
                $CancellationToken.ThrowIfCancellationRequested()
                $segment=$segments[$j]
                if($segment -match '[<>|?*"]' -or $segment.EndsWith('.') -or $segment.EndsWith(' ') -or
                   $segment -match '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(?:\.|$)'){throw 'Unsafe ZIP path segment.'}
                $prefix=if($j -eq 0){$segment}else{$prefix+'/'+$segment}
                $kind=if($j -lt $segments.Length-1 -or $r.Name.EndsWith('/')){'Directory'}else{'File'}
                if($paths.ContainsKey($prefix)){
                    $known=$paths[$prefix]
                    if($known.name -cne $prefix -or $known.kind -cne $kind){throw 'Ambiguous ZIP path or file/directory conflict.'}
                }else{$paths.Add($prefix,[pscustomobject]@{name=$prefix;kind=$kind})}
            }
            if($index.ContainsKey($r.Name)){throw 'Duplicate ZIP entry.'}
            $index.Add($r.Name,[pscustomobject]@{record=$r;entry=$e})
        }
        [pscustomobject]@{archive=$archive;index=$index;paths=$paths;budget=$Budget;side=$Side}
    }catch{
        if($null -ne $archive){$archive.Dispose()}else{$stream.Dispose()}
        throw
    }
}
function Read-BcVerifiedPackageEntry {
    param($Entry,[int]$MaxEntryBytes,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None,[bool]$Capture=$true)
    $stream=$Entry.entry.Open()
    try{[CentralBC.Comparator.ZipIntegrity]::ReadEntry($stream,$Entry.record,$MaxEntryBytes,$CancellationToken,$Capture)}
    finally{$stream.Dispose()}
}
# Optional compact literal evidence. An absent side is never a synthetic file.
function New-BcExclusiveTextPreview {
    param([byte[]]$Bytes,[long]$Size,[string]$Side,[int]$MaxBytes,[int]$MaxLines,[Threading.CancellationToken]$Token)
    $preview=[ordered]@{status='Unavailable';side=$Side;maxBytes=$MaxBytes;maxLines=$MaxLines;diagnostic=$null}
    if($null -eq $Bytes -or $Size -gt $MaxBytes -or $MaxBytes -lt 1 -or $MaxLines -lt 1){
        $preview.diagnostic=('Preview byte/line budget unavailable. Observed={0}; Byte limit={1}; Line limit={2}.' -f $Size,$MaxBytes,$MaxLines)
    }else{
        try{
            $decoded=[CentralBC.Comparator.ExactText]::Decode($Bytes,$MaxBytes,$Token)
            $count=[CentralBC.Comparator.ExactText]::CountLines($decoded.Text,$MaxLines,$Token)
            $preview.status='Complete';$preview['text']=$decoded.Text;$preview['encoding']=$decoded.EncodingName;$preview['bom']=$decoded.HasBom;$preview['lineCount']=$count
        }catch{$Token.ThrowIfCancellationRequested();$preview.diagnostic=$_.Exception.Message}
    }
    [pscustomobject]$preview
}
function Get-BcComparisonDefinition {
    param($Package,[string]$PhysicalName,[int]$MaxEntryBytes,[int]$MaxXmlBytes=67108864,[int]$MaxXmlCharacters=67108864,[byte[]]$VerifiedMainBytes,[string]$VerifiedMainPath,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    $matches=@($Package.index.Keys | Where-Object {$_ -match '^Definition_[^/\\]+\.xml$'})
    if($matches.Count -eq 0){return [pscustomobject]@{status='NotRecognized';metadata=$null;document=$null;entry=$null;diagnostic=$null}}
    if($matches.Count -eq 1 -and $Package.index[$matches[0]].record.Length -gt $MaxXmlBytes){
        return [pscustomobject]@{status='Inconclusive';metadata=$null;document=$null;entry=$matches[0];diagnostic=('MaxXmlBytes: XML byte limit exceeded. Observed={0}; Limit={1}.' -f $Package.index[$matches[0]].record.Length,$MaxXmlBytes)}
    }
    $verified=@{}
    if($matches.Count -eq 1){
        if($null -eq $VerifiedMainBytes -or -not [string]::Equals($VerifiedMainPath,$matches[0],[StringComparison]::Ordinal)){
            return [pscustomobject]@{status='Inconclusive';metadata=$null;document=$null;entry=$matches[0];diagnostic='Verified main XML capture unavailable.'}
        }
        $verified.VerifiedMainBytes=$VerifiedMainBytes;$verified.VerifiedMainPath=$VerifiedMainPath
        # Use only the verified unique entry. Large strict XML can establish
        # metadata and full cardinality without constructing the DOM.
        if($VerifiedMainBytes.LongLength -ge 1048576 -and $VerifiedMainBytes.LongLength -eq $Package.index[$matches[0]].record.Length -and $VerifiedMainBytes.LongLength -le [Math]::Min($MaxEntryBytes,$MaxXmlBytes)){
            try{
                $header=[CentralBC.Comparator.StreamingXmlComparison]::ReadDefinitionHeader($VerifiedMainBytes,$MaxXmlCharacters,128,$CancellationToken)
                if($header.RootLocalName -ne 'Product'){throw 'Unrecognized root element.'}
                $metadata=[ordered]@{name=$null;modelType=$null;subModelType=$null;skyeEditorVersion=$null;lastChanged=$null;metadata=@()}
                $metadata.metadata=@(foreach($attr in $header.Attributes){
                    if($attr.name -cin @('name','modelType','subModelType','skyeEditorVersion','lastChanged') -and $attr.namespaceUri -ceq ''){$metadata[$attr.name]=$attr.value}
                    [pscustomobject]@{name=$attr.name;namespaceUri=$attr.namespaceUri;value=$attr.value}
                })
                $warnings=@(foreach($key in @('name','modelType')){if([string]::IsNullOrWhiteSpace($metadata[$key])){"Missing or empty Product/@$key"}})
                return [pscustomobject]@{status='Recognized';metadata=$metadata;document=$null;entry=$VerifiedMainPath;diagnostic=($warnings -join '; ');streamed=$true;bytes=$VerifiedMainBytes;profile=$header.Profile}
            }catch{
                $CancellationToken.ThrowIfCancellationRequested()
                $cause=$_.Exception;while($cause.InnerException){$cause=$cause.InnerException}
                if($cause -is [OutOfMemoryException]){throw}
                # Strict parser failures retain the existing shared reader and
                # restricted external-DOCTYPE policy. No relaxed parsing.
            }
        }
    }
    $read=Read-BcDefinitionPackage -Path $PhysicalName -Archive $Package.archive -MaxBytes ([Math]::Min($MaxEntryBytes,$MaxXmlBytes)) -MaxCharacters $MaxXmlCharacters -AllowQualifiedProduct @verified
    if($read.diagnostics.status -ne 'Read' -and $matches.Count -eq 1){
        # Comparator-only fallback: never change the reader used by mock tools.
        # A successful strict parse without an ignored DTD is not a fallback.
        try{
            $ignored=$false
            $doc=Read-BcCapturedXml -Bytes $VerifiedMainBytes -MaxBytes ([Math]::Min($MaxEntryBytes,$MaxXmlBytes)) -MaxCharacters $MaxXmlCharacters -RelativePath $VerifiedMainPath -DtdIgnored ([ref]$ignored)
            if($ignored -and $doc.DocumentElement.LocalName -ieq 'Product'){
                $root=$doc.DocumentElement
                $metadata=[ordered]@{name=$null;modelType=$null;subModelType=$null;skyeEditorVersion=$null;lastChanged=$null;metadata=@()}
                foreach($key in @('name','modelType','subModelType','skyeEditorVersion','lastChanged')){if($root.HasAttribute($key)){$metadata[$key]=$root.GetAttribute($key)}}
                $metadata.metadata=@(foreach($attr in $root.Attributes){[pscustomobject]@{name=$attr.Name;namespaceUri=$attr.NamespaceURI;value=$attr.Value}})
                $warnings=@('External DOCTYPE not resolved; original text retained; no DTD validation.')
                foreach($key in @('name','modelType')){if([string]::IsNullOrWhiteSpace($metadata[$key])){$warnings+="Missing or empty Product/@$key"}}
                return [pscustomobject]@{status='Recognized';metadata=$metadata;document=$doc;entry=$VerifiedMainPath;diagnostic=($warnings -join '; ');doctypeIgnored=$true}
            }
        }catch{} # Preserve the original strict diagnostic on unsupported input.
    }
    if($read.diagnostics.status -ne 'Read'){
        return [pscustomobject]@{status='Inconclusive';metadata=$null;document=$null;entry=$read.package.definitionEntry;diagnostic=(('XML reader (MaxXmlCharacters={0}; MaxXmlBytes={1}): ' -f $MaxXmlCharacters,$MaxXmlBytes)+($read.diagnostics.errors -join '; '))}
    }
    [pscustomobject]@{status='Recognized';metadata=$read.definition;document=$read.document;entry=$read.package.definitionEntry;diagnostic=($read.diagnostics.warnings -join '; ')}
}
# Select the same literal inventory contract irrespective of the parser.
function Get-BcComparisonDefinitionInventory {
    param($Definition,[int]$MaxNodes,[long]$MaxCharacters,[bool]$RetainRecords,[Threading.CancellationToken]$Token,[bool]$CompactSpool=$false,$Budget=$null)
    if($Definition.streamed){
        $effectiveNodes=$MaxNodes
        $paged=$CompactSpool -and $null -ne $Budget -and $Definition.profile.Nodes -ge 16384
        if($paged -and $MaxNodes -eq 1000000){$effectiveNodes=2000000}
        if($Definition.profile.Nodes -gt $effectiveNodes){
            $p=$Definition.profile
            throw ('MaxXmlNodes: XML structure limit exceeded. Observed={0}; Limit={1}; Nodes={0}; Elements={2}; Attributes={3}; Comments={4}; TextUnits={5}; Depth={6}.' -f $p.Nodes,$effectiveNodes,$p.Elements,$p.Attributes,$p.Comments,$p.TextUnits,$p.MaxDepth)
        }
        try{
            if($paged){
                if($Budget.remainingCompactXmlBytes -le 0){throw 'MaxCompactXmlEvidenceBytes: retained XML evidence budget exceeded. Observed at least=1; Limit=0.'}
                $tree=[CentralBC.Comparator.StreamingXmlComparison]::ObserveInventoryPagedCaptured($Definition.bytes,$MaxCharacters,$effectiveNodes,128,$RetainRecords,[long][Math]::Min(268435456,$Budget.remainingCompactXmlBytes),$Token)
                $Budget.remainingCompactXmlBytes-=$tree.RetainedEstimateBytes
                return $tree
            }
            return [CentralBC.Comparator.StreamingXmlComparison]::ObserveInventoryCaptured($Definition.bytes,$MaxCharacters,$MaxNodes,128,$RetainRecords,$Token)
        }catch{
            $Token.ThrowIfCancellationRequested()
            $cause=$_.Exception;while($cause.InnerException){$cause=$cause.InnerException}
            # Compatibility fallback only for explicitly unsupported node
            # types, never for limits, invariants or process memory exhaustion.
            if($cause -isnot [NotSupportedException] -or $Definition.profile.Nodes -gt $MaxNodes){throw}
            $document=Read-BcCapturedXml -Bytes $Definition.bytes -MaxBytes $Definition.bytes.Length -MaxCharacters $MaxCharacters -RelativePath $Definition.entry
            if($RetainRecords){return [CentralBC.Comparator.XmlStructuralObservation]::ObserveRecords($document,$MaxNodes,128,$Token)}
            return [CentralBC.Comparator.XmlStructuralObservation]::ObserveSummary($document,$MaxNodes,128,$Token)
        }
    }
    if($RetainRecords){return [CentralBC.Comparator.XmlStructuralObservation]::ObserveRecords($Definition.document,$MaxNodes,128,$Token)}
    [CentralBC.Comparator.XmlStructuralObservation]::ObserveSummary($Definition.document,$MaxNodes,128,$Token)
}
# Compact pages are never expanded into the legacy inventory graph.
function Get-BcInventoryWireValue($Tree,[Threading.CancellationToken]$Token){
    if($null -ne $Tree.Pages){return ,$Tree.Pages}
    return ,([CentralBC.Comparator.XmlStructuralObservation]::InventoryNodes($Tree,$Token))
}
# Classify only verified root-level member evidence. No additional reads or parsing.
function Get-BcDefinitionReview($Package){
    if($Package.memberCoverage -cne 'VerifiedAllMembers'){return $null}
    if($Package.packageKindA -ceq 'GenericZip' -and $Package.packageKindB -ceq 'GenericZip'){return $null}
    if($Package.packageKindA -cne 'DefinitionZip' -or $Package.packageKindB -cne 'DefinitionZip'){
        return [pscustomobject]@{priority='ReviewUndetermined';triggers=@();diagnostic='Reconhecimento de Definition não confirmado nos dois lados.'}
    }
    $mainA=$Package.definitionA.entry;$mainB=$Package.definitionB.entry
    if(-not [string]::Equals($mainA,$mainB,[StringComparison]::Ordinal)){
        return [pscustomobject]@{priority='ReviewUndetermined';triggers=@();diagnostic='XMLs principais com caminhos distintos; não há pareamento nominal.'}
    }
    $main=@($Package.entries|Where-Object {$_.path -ceq $mainA})
    if($main.Count -ne 1 -or $main[0].condition -cnotin @('Equal','Different')){
        return [pscustomobject]@{priority='ReviewUndetermined';triggers=@();diagnostic='Evidência comparável do XML principal indisponível.'}
    }
    $priority='NoReviewTrigger'
    $triggers=@(foreach($entry in $Package.entries){
        if($entry.condition -cnotin @('Different','OnlyA','OnlyB')){continue}
        $rank=if($entry.path -ceq $mainA){3}
            elseif($entry.path -ceq 'Editor/History.log'){2}
            elseif($entry.path -ceq 'Editor/Comments.xml' -or $entry.path -match '^Editor/Comment(?:\.(?:txt|xml|log))?$'){1}
            else{0}
        if($rank -gt 0){[pscustomobject]@{path=$entry.path;condition=$entry.condition;rank=$rank}}
    })
    if(@($triggers|Where-Object {$_.rank -eq 3}).Count){$priority='ReviewHigh'}
    elseif(@($triggers|Where-Object {$_.rank -eq 2}).Count){$priority='ReviewIdeal'}
    elseif(@($triggers|Where-Object {$_.rank -eq 1}).Count){$priority='ReviewPoint'}
    [pscustomobject]@{priority=$priority;triggers=@($triggers|Sort-Object rank -Descending);diagnostic=$null}
}
function Compare-BcCapturedPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Captured,
        [ValidateRange(1,10000)][int]$MaxEntries=2000,
        [ValidateRange(1,268435456)][int]$MaxCaptureBytes=67108864,
        [ValidateRange(1,268435456)][int]$MaxXmlBytes=67108864,
        [ValidateRange(1,134217728)][int]$MaxXmlCharacters=67108864,
        [ValidateRange(1,1000000)][int]$MaxXmlNodes=250000,
        [ValidateRange(1,100000)][int]$MaxHistoryRecords=50000,
        [ValidateRange(1,268435456)][int]$MaxEntryBytes=67108864,
        [ValidateRange(1,1073741824)][long]$MaxTotalBytes=268435456,
        [ValidateRange(1,1000000)][int]$MaxLines=250000,
        [ValidateRange(1,32000000)][long]$MaxCells=8000000,
        [ValidateRange(1,1000000)][int]$MaxResultRows=400000,
        [ValidateRange(1,6)][int]$MaxNestedZipDepth=3,
        [ValidateRange(0,6)][int]$Depth=0,
        [System.Collections.IDictionary]$Budget,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [System.Collections.IDictionary]$StageTimings,
        [ValidateSet('','A','B')][string]$ExclusiveSide='',
        [ValidateRange(0,268435456)][int]$MaxHistoryXmlCharacters=0,
        [switch]$CompactSpool,[Collections.IDictionary]$ScanScope
    )
    $ErrorActionPreference='Stop'
    if($MaxHistoryXmlCharacters -eq 0){$MaxHistoryXmlCharacters=$MaxXmlCharacters}
    if($null -eq $StageTimings){$StageTimings=@{}}
    if($null -eq $Budget){$Budget=@{entriesA=$MaxEntries;entriesB=$MaxEntries;bytesA=$MaxTotalBytes;bytesB=$MaxTotalBytes;remainingRows=$MaxResultRows}}
    # Only the maximum configured legacy cardinalities enable the independent
    # equal-context reserve. Smaller operator limits and RAM contracts remain
    # unchanged. All nested paired packages share the same reserve.
    if(-not $Budget.Contains('remainingCompactContextRows')){
        $Budget['remainingCompactContextRows']=if($CompactSpool -and -not $ExclusiveSide -and $Depth -eq 0 -and $MaxLines -eq 1000000 -and $MaxResultRows -eq 1000000){1000000}else{0}
        $Budget['maxCompactContextRows']=$Budget.remainingCompactContextRows
    }
    # Dedicated aggregate reserve for recognized main structural differences.
    # Only disk-backed maximum-cardinality sessions qualify; nested packages
    # share this reserve, and history/text cannot consume it.
    if(-not $Budget.Contains('remainingMainXmlRows')){
        $Budget['remainingMainXmlRows']=if($CompactSpool -and -not $ExclusiveSide -and $Depth -eq 0 -and $MaxResultRows -eq 1000000){1000000}else{0}
        $Budget['maxMainXmlRows']=$Budget.remainingMainXmlRows
    }
    if(-not $Budget.Contains('remainingCompactXmlBytes')){
        $Budget['remainingCompactXmlBytes']=if($CompactSpool -and -not $ExclusiveSide -and $Depth -eq 0){536870912L}else{0L}
        $Budget['maxCompactXmlBytes']=$Budget.remainingCompactXmlBytes
    }
    if(-not $Budget.Contains('previewBytes')){$Budget['previewBytes']=[long][Math]::Min($MaxCaptureBytes,8388608);$Budget['previewLines']=[int][Math]::Min($MaxLines,50000)}
    # Optional exclusive children of paired ZIPs never consume mandatory
    # comparison quotas. Share a single bounded budget over the paired tree.
    if(-not $ExclusiveSide -and -not $Budget.Contains('exclusiveChildBudget')){
        $Budget['exclusiveChildBudget']=@{
            entriesA=[Math]::Min($MaxEntries,2000);entriesB=[Math]::Min($MaxEntries,2000)
            bytesA=[long][Math]::Min($MaxTotalBytes,67108864);bytesB=[long][Math]::Min($MaxTotalBytes,67108864)
            remainingRows=[Math]::Min($MaxResultRows,50000)
            previewBytes=[long][Math]::Min($MaxCaptureBytes,8388608);previewLines=[int][Math]::Min($MaxLines,50000)
        }
    }
    $stageClock=[Diagnostics.Stopwatch]::StartNew()
    $left=$null;$right=$null
    $structuralSelection=$null;$scopeComponents=$false;$mainDetailSelected=$true;$excludedDetailMembers=0;$commentActive=$false;$historyActive=$false;$commentEvidence=$null;$historySummary=$null
    if($null -ne $ScanScope){. (Join-Path $PSScriptRoot 'scan-investigation.ps1')}
    $result=[ordered]@{contractVersion=1;status='Inconclusive';packageCondition='NotEstablished';diagnostic=$null;memberCoverage='NotEstablished';packageKindA='NotEstablished';packageKindB='NotEstablished';diffCoverage='NotEstablished';entries=@();definitionA=$null;definitionB=$null;xmlStructure=$null;nodeInventoryPolicy=$null;pathConflicts=@();definitionReview=$null}
    try{
        $CancellationToken.ThrowIfCancellationRequested()
        if($Depth -gt $MaxNestedZipDepth){throw 'MaxNestedZipDepth: nested ZIP depth limit exceeded.'}
        if((-not $ExclusiveSide -and $Captured.Evidence.BinaryStatus -ne 'Different' -and -not ($null -ne $ScanScope -and $Captured.Evidence.BinaryStatus -ceq 'Equal')) -or -not [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($Captured.Evidence.RelativePath)){
            throw 'An observed divergent ZIP pair or explicit exclusive ZIP side is required.'
        }
        if(($ExclusiveSide -cne 'B' -and $null -eq $Captured.Left.Bytes) -or ($ExclusiveSide -cne 'A' -and $null -eq $Captured.Right.Bytes)){
            throw ('MaxCaptureBytes: original ZIP capture unavailable. A={0} bytes ({1}); B={2} bytes ({3}); configured capture={4} bytes.' -f $Captured.Evidence.SizeA,$Captured.Left.CaptureStatus,$Captured.Evidence.SizeB,$Captured.Right.CaptureStatus,$MaxCaptureBytes)
        }
        $mark=$stageClock.Elapsed.TotalMilliseconds
        try{
            # Absent side has no archive, no hash and no Definition.
            $missing=[pscustomobject]@{archive=$null;index=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal);paths=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::OrdinalIgnoreCase)}
            $left=if($ExclusiveSide -ceq 'B'){$missing}else{Open-BcComparisonPackage $Captured.Left.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes $Budget 'A' $CancellationToken}
            $right=if($ExclusiveSide -ceq 'A'){$missing}else{Open-BcComparisonPackage $Captured.Right.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes $Budget 'B' $CancellationToken}
        }finally{$StageTimings['zipOpenAndValidateMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
        $conflicts=New-Object 'System.Collections.Generic.List[object]'
        [string[]]$pathKeys=@($left.paths.Keys);[Array]::Sort($pathKeys,[StringComparer]::Ordinal)
        foreach($key in $pathKeys){
            if($right.paths.ContainsKey($key)){
                if($left.paths[$key].name -cne $right.paths[$key].name){throw 'Case-only internal ZIP path ambiguity.'}
                if($left.paths[$key].kind -cne $right.paths[$key].kind){
                    $conflicts.Add([pscustomobject]@{path=$key;condition='TypeConflict';kindA=$left.paths[$key].kind;kindB=$right.paths[$key].kind})
                }
            }
        }
        if($null -ne $ScanScope){
            $structuralSelection=Get-BcScanZipPairSelection $ScanScope $Captured.Evidence.RelativePath $left $right $ExclusiveSide $CancellationToken
            $result['scanZipClassA']=$structuralSelection.classA;$result['scanZipClassB']=$structuralSelection.classB
            # Provisional exclusion until all members pass length/CRC/SHA.
            if($structuralSelection.decision -ceq 'Excluded' -and $conflicts.Count -eq 0){
                $mark=$stageClock.Elapsed.TotalMilliseconds
                try{
                    foreach($package in @($left,$right)){
                        foreach($member in $package.index.Values){
                            $CancellationToken.ThrowIfCancellationRequested()
                            $verified=Read-BcVerifiedPackageEntry $member $MaxEntryBytes $CancellationToken $false
                            $StageTimings['zipReadAndDecompressMs']+=$verified.readAndDecompressMs
                            $StageTimings['zipCrcMs']+=$verified.crcMs
                            $StageTimings['zipShaMs']+=$verified.shaMs
                            $StageTimings['zipVerifiedMemberBytes']+=$verified.size
                            $StageTimings['zipStreamOnlyBytes']+=$verified.size
                        }
                    }
                }finally{$StageTimings['zipMemberReadCrcShaMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
                $result.status='ObservedInternalBytes';$result.memberCoverage='VerifiedAllMembers'
                $result['scanSelection']='Excluded';$result['scanDetailCoverage']='NotRequested'
                return [pscustomobject]$result
            }
            $result['scanSelection']=if($structuralSelection.decision -ceq 'Excluded'){'IncludedForConflict'}else{$structuralSelection.decision}
            $definitionCandidate=$structuralSelection.classA -ceq 'Definition' -or $structuralSelection.classB -ceq 'Definition' -or [IO.Path]::GetExtension($Captured.Evidence.RelativePath) -ieq '.skye'
            $scopeComponents=$ScanScope.ComponentOperator -ne 'All' -and $definitionCandidate
            if($scopeComponents){$mainDetailSelected=Test-BcScanOperatorMatch $ScanScope.ComponentOperator ($ScanScope.ComponentKeys -contains 'Main')}
            if($definitionCandidate){
                $commentActive=$ScanScope.CommentOperator -ne 'All'
                $historyActive=Test-BcScanHistoryActive $ScanScope
                if($commentActive){$commentEvidence=[Collections.Generic.List[object]]::new()}
            }
            $result['scanDetailCoverage']=if($scopeComponents){'SelectedComponents'}else{'AllMembers'}
        }
        $keys=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $keys.UnionWith($left.index.Keys);$keys.UnionWith($right.index.Keys)
        [string[]]$ordered=@($keys)
        [Array]::Sort($ordered,[StringComparer]::Ordinal)
        $rows=New-Object 'System.Collections.Generic.List[object]'
        $different=$false;$analysisIncomplete=$false
        $mainBytesA=$null;$mainBytesB=$null;$mainPathA=$null;$mainPathB=$null
        $mainCandidatesA=@($left.index.Keys|Where-Object {$_ -match '^Definition_[^/\\]+\.xml$'})
        $mainCandidatesB=@($right.index.Keys|Where-Object {$_ -match '^Definition_[^/\\]+\.xml$'})
        foreach($key in $ordered){
            $CancellationToken.ThrowIfCancellationRequested()
            $x=$null;$y=$null;$text=$null;$historyA=$null;$historyB=$null;$entryXml=$null;$workbook=$null;$nested=$null;$preview=$null;$literalPreview=$null;$imagePreview=$null
            $detailSelected=-not $scopeComponents -or (Test-BcScanSelectedComponent $ScanScope $key)
            $commentMember=$commentActive -and (Get-BcScanComponentKey $key) -eq 'Comments'
            $textCandidate=$detailSelected -and -not $key.EndsWith('/') -and ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate($key) -or [CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($key))
            $both=$left.index.ContainsKey($key) -and $right.index.ContainsKey($key)
            $needsStructure=($detailSelected -and $key -ceq 'Editor/History.log') -or $key -match '^Definition_[^/\\]+\.xml$'
            # Exclusive external ZIP trees share the same expansion/entry/row
            # budgets; bound optional nested capture before reading the member.
            $previewTreeBudget=if($ExclusiveSide){$Budget}else{$Budget.exclusiveChildBudget}
            $needsExclusiveZipCapture=$detailSelected -and -not $both -and $Depth -lt $MaxNestedZipDepth -and [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($key)
            $exclusiveWorkbookCandidate=$detailSelected -and -not $both -and [IO.Path]::GetExtension($key) -iin @('.xls','.xlsx')
            $imageCandidate=$detailSelected -and -not $both -and [CentralBC.Comparator.RasterPreview]::IsCandidate($key)
            $imageLimit=[int][Math]::Min(4194304,[Math]::Min($MaxCaptureBytes,$Budget.previewBytes))
            $needsPairCapture=$detailSelected -and $both -and ($textCandidate -or [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($key) -or [IO.Path]::GetExtension($key) -iin @('.xls','.xlsx'))
            # CRC and declared size are only a hint to defer large allocations.
            # Both streams still undergo independent length/CRC/SHA verification.
            $deferCapture=$false
            if($needsPairCapture -and -not $needsStructure -and -not $commentMember){
                $lr=$left.index[$key].record;$rr=$right.index[$key].record
                $deferCapture=$lr.Length -ge 1048576 -and $lr.Length -eq $rr.Length -and $lr.Crc32 -eq $rr.Crc32
            }
            $mark=$stageClock.Elapsed.TotalMilliseconds
            try{
                if($left.index.ContainsKey($key)){
                    $capture=$needsStructure -or $needsPairCapture -or ($textCandidate -and $left.index[$key].record.Length -le $Budget.previewBytes -and $Budget.previewLines -gt 0) -or ($needsExclusiveZipCapture -and $left.index[$key].record.Length -le [Math]::Min($MaxCaptureBytes,$previewTreeBudget.previewBytes)) -or ($imageCandidate -and $imageLimit -gt 0 -and $left.index[$key].record.Length -le $imageLimit)
                    if($commentMember -and $detailSelected -and $left.index[$key].record.Length -le $MaxXmlBytes){$capture=$true}
                    if($exclusiveWorkbookCandidate -and $left.index[$key].record.Length -le [Math]::Min([Math]::Min(8388608,$MaxCaptureBytes),$previewTreeBudget.previewBytes) -and $previewTreeBudget.remainingRows -gt 0){$capture=$true}
                    $x=Read-BcVerifiedPackageEntry $left.index[$key] $MaxEntryBytes $CancellationToken ($capture -and -not $deferCapture)
                }
                if($right.index.ContainsKey($key)){
                    $capture=$needsStructure -or $needsPairCapture -or ($textCandidate -and $right.index[$key].record.Length -le $Budget.previewBytes -and $Budget.previewLines -gt 0) -or ($needsExclusiveZipCapture -and $right.index[$key].record.Length -le [Math]::Min($MaxCaptureBytes,$previewTreeBudget.previewBytes)) -or ($imageCandidate -and $imageLimit -gt 0 -and $right.index[$key].record.Length -le $imageLimit)
                    if($commentMember -and $detailSelected -and $right.index[$key].record.Length -le $MaxXmlBytes){$capture=$true}
                    if($exclusiveWorkbookCandidate -and $right.index[$key].record.Length -le [Math]::Min([Math]::Min(8388608,$MaxCaptureBytes),$previewTreeBudget.previewBytes) -and $previewTreeBudget.remainingRows -gt 0){$capture=$true}
                    $y=Read-BcVerifiedPackageEntry $right.index[$key] $MaxEntryBytes $CancellationToken ($capture -and -not $deferCapture)
                }
            }finally{$StageTimings['zipMemberReadCrcShaMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
            foreach($verified in @($x,$y)){
                if($null -eq $verified){continue}
                $StageTimings['zipReadAndDecompressMs']+=$verified.readAndDecompressMs
                $StageTimings['zipCrcMs']+=$verified.crcMs
                $StageTimings['zipShaMs']+=$verified.shaMs
                $StageTimings['zipVerifiedMemberBytes']+=$verified.size
                if($null -eq $verified.bytes){$StageTimings['zipStreamOnlyBytes']+=$verified.size}
            }
            $condition=if($null -eq $x){'OnlyB'}elseif($null -eq $y){'OnlyA'}elseif($x.size -eq $y.size -and $x.sha256 -ceq $y.sha256){'Equal'}else{'Different'}
            if($deferCapture){
                $StageTimings['zipEqualCandidateBytes']+=($x.size+$y.size)
                if($condition -ceq 'Different'){
                    # CRC collision: recapture both immutable archive members.
                    # Reject any discrepancy with the first independent hashes.
                    $mark=$stageClock.Elapsed.TotalMilliseconds
                    try{
                        $oldA=$x.sha256;$oldB=$y.sha256
                        $x=Read-BcVerifiedPackageEntry $left.index[$key] $MaxEntryBytes $CancellationToken $true
                        $y=Read-BcVerifiedPackageEntry $right.index[$key] $MaxEntryBytes $CancellationToken $true
                        if($x.sha256 -cne $oldA -or $y.sha256 -cne $oldB){throw 'ZIP member hash changed between verified reads.'}
                        foreach($verified in @($x,$y)){
                            $StageTimings['zipReadAndDecompressMs']+=$verified.readAndDecompressMs
                            $StageTimings['zipCrcMs']+=$verified.crcMs
                            $StageTimings['zipShaMs']+=$verified.shaMs
                            $StageTimings['zipCollisionRecaptureBytes']+=$verified.size
                        }
                    }finally{$StageTimings['zipMemberReadCrcShaMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
                }
            }
            if($condition -ne 'Equal'){$different=$true}
            $contentKind=if($key.EndsWith('/')){'Directory'}else{[CentralBC.Comparator.ContentPolicy]::Kind($key)}
            if($commentMember){
                $commentEvidence.Add((Get-BcScanCommentEvidence $ScanScope $key 'A' $x $detailSelected $MaxXmlBytes $CancellationToken))
                $commentEvidence.Add((Get-BcScanCommentEvidence $ScanScope $key 'B' $y $detailSelected $MaxXmlBytes $CancellationToken))
            }
            if(-not $detailSelected){
                # All members retain independently verified bytes, CRC and SHA;
                # only expensive detailed engines are omitted. Keep main XML
                # capture for existing Definition recognition and priority.
                $role=if($key -ceq 'Editor/History.log'){'HistoryRaw'}elseif($key -match '^Definition_[^/\\]+\.xml$'){'MainXmlCandidate'}else{'Entry'}
                if($role -ceq 'MainXmlCandidate'){
                    if($null -ne $x -and $mainCandidatesA.Count -eq 1 -and $key -ceq $mainCandidatesA[0] -and $x.size -le $MaxXmlBytes){$mainBytesA=$x.bytes;$mainPathA=$key}
                    if($null -ne $y -and $mainCandidatesB.Count -eq 1 -and $key -ceq $mainCandidatesB[0] -and $y.size -le $MaxXmlBytes){$mainBytesB=if($condition -ceq 'Equal'){,$x.bytes}else{,$y.bytes};$mainPathB=$key}
                }
                $excludedDetailMembers++
                $rows.Add([pscustomobject]@{path=$key;role=$role;contentKind=$contentKind;condition=$condition;sizeA=$(if($x){$x.size});sizeB=$(if($y){$y.size});sha256A=$(if($x){$x.sha256});sha256B=$(if($y){$y.sha256});crc32A=$(if($x){$left.index[$key].record.Crc32.ToString('X8')});crc32B=$(if($y){$right.index[$key].record.Crc32.ToString('X8')});textStatus='NotRequested';scanDetailCoverage='OutsideScope';diff=$null;xmlStructure=$null;historyA=$null;historyB=$null;workbook=$null;nestedPackage=$null;preview=$null;literalPreview=$null;imagePreview=$null})
                continue
            }
            $scanEolOnly=$false
            $textStatus=if($contentKind -ceq 'BinaryImage'){'NotApplicableBinaryImage'}elseif($contentKind -ceq 'BinaryDocument'){'NotApplicableBinaryDocument'}elseif($contentKind -ceq 'Zip'){'NotApplicableNestedZip'}else{'NotApplicable'}
            if($condition -eq 'Different' -and ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate($key) -or [CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($key))){
                $textPolicy=if([CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($key)){'ExtensionlessStrictDecodeCandidate'}else{'DeclaredTextExtension'}
                $mark=$stageClock.Elapsed.TotalMilliseconds
                try{
                    if($CompactSpool -and $Budget.maxCompactContextRows -gt 0){
                        $comparison=[CentralBC.Comparator.TextComparison]::CompareForPackageSpool($x.bytes,$y.bytes,$MaxEntryBytes,$MaxCells,[int]$Budget.remainingRows,[int]$Budget.remainingCompactContextRows,$CancellationToken)
                    }elseif($CompactSpool -and ($Budget.remainingRows+$Budget.remainingCompactContextRows) -ge 16384){
                        $comparison=[CentralBC.Comparator.TextComparison]::CompareForSpool($x.bytes,$y.bytes,$MaxEntryBytes,$MaxLines,$MaxCells,[int]$Budget.remainingRows,[int]$Budget.remainingCompactContextRows,$CancellationToken)
                    }else{$comparison=[CentralBC.Comparator.TextComparison]::Compare($x.bytes,$y.bytes,$MaxEntryBytes,$MaxLines,$MaxCells,$CancellationToken)}
                }
                finally{$StageTimings['zipTextDiffMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
                $textStatus=$comparison.Status
                if($textStatus -eq 'Inconclusive'){$analysisIncomplete=$true}
                # Both exact representations have one accounting and one wire
                # projection path. The engine alone determines eligible context.
                $aligned=if($null -ne $comparison.Compact){$comparison.Compact}else{$comparison.Diff}
                $rowCount=0;$contextRows=0
                if($null -ne $comparison.Compact){
                    if(-not $comparison.Compact.EvidenceReady){throw 'Compact evidence admission invariant failed.'}
                    $rowCount=$comparison.Compact.Count;$contextRows=$comparison.Compact.ContextOverflowRows
                }elseif($null -ne $comparison.Diff){
                    $rowCount=$comparison.Diff.Rows.Length;$contextRows=$comparison.MaterializedContextRows
                }
                $regularRows=$rowCount-$contextRows
                if($contextRows -lt 0 -or $regularRows -lt 0 -or $contextRows -gt $Budget.remainingCompactContextRows){throw 'Text evidence admission invariant failed.'}
                if($regularRows -gt $Budget.remainingRows){
                    if($null -ne $comparison.Compact -or $Budget.maxCompactContextRows -gt 0){throw 'Text evidence admission invariant failed.'}
                    $textStatus='Inconclusive';$analysisIncomplete=$true
                    $text=[pscustomobject]@{status='Inconclusive';diagnostic=('MaxPackageRows: package result row budget exceeded. Observed={0}; Limit={1}; RequiredRows={0}; RemainingRows={1}.' -f $rowCount,$Budget.remainingRows);rows=@()}
                }else{
                    $Budget.remainingRows-=$regularRows;$Budget.remainingCompactContextRows-=$contextRows
                    $text=[pscustomobject]@{
                        status=$comparison.Status;diagnostic=$comparison.Diagnostic;textPolicy=$textPolicy
                        inlineStatus=$(if($aligned){$aligned.InlineStatus});inlineDiagnostic=$(if($aligned){$aligned.InlineDiagnostic})
                        encodingA=$(if($comparison.A){$comparison.A.EncodingName});encodingB=$(if($comparison.B){$comparison.B.EncodingName})
                        bomA=$(if($comparison.A){$comparison.A.HasBom});bomB=$(if($comparison.B){$comparison.B.HasBom})
                        rows=$(if($comparison.Compact){$comparison.Compact}elseif($comparison.Diff){,$comparison.Diff.Rows}else{,[CentralBC.Comparator.DiffRow[]]@()})
                    }
                }
                $aligned=$null
                if($textStatus -ceq 'Inconclusive' -and $null -ne $x.bytes -and $null -ne $y.bytes){
                    $literalPreview=[CentralBC.Comparator.TextComparison]::Preview($comparison,$x.size,$y.size,$Budget.previewBytes,$Budget.previewLines,$CancellationToken)
                    if($literalPreview){$Budget.previewBytes-=$literalPreview.CapturedBytes;$Budget.previewLines-=($literalPreview.LineCountA+$literalPreview.LineCountB)}
                }
                if($ScanScope.ReviewEol -ceq 'Disregard' -and $textStatus -cne 'Inconclusive' -and $null -ne $comparison.A -and $null -ne $comparison.B -and $comparison.A.EncodingName -ceq $comparison.B.EncodingName -and $comparison.A.HasBom -eq $comparison.B.HasBom){
                    $scanEolOnly=[CentralBC.Comparator.ExactText]::OnlyEolConventionDiffers($comparison.A.Text,$comparison.B.Text,$CancellationToken)
                }
                $comparison=$null
            }
            if($condition -cin @('OnlyA','OnlyB') -and $textCandidate){
                $single=if($x){$x}else{$y};$side=if($x){'A'}else{'B'}
                $preview=New-BcExclusiveTextPreview $single.bytes $single.size $side ([int]$Budget.previewBytes) $Budget.previewLines $CancellationToken
                if($preview.status -ceq 'Complete'){$Budget.previewBytes-=$single.size;$Budget.previewLines-=$preview.lineCount}
            }
            if($imageCandidate -and $condition -cin @('OnlyA','OnlyB')){
                $single=if($x){$x}else{$y};$side=if($x){'A'}else{'B'}
                $imagePreview=[CentralBC.Comparator.RasterPreview]::Capture($single.bytes,$side,$imageLimit,$CancellationToken)
                if($imagePreview.status -ceq 'Captured'){$Budget.previewBytes-=$single.size}
            }
            $role=if($key -ceq 'Editor/History.log'){'HistoryRaw'}elseif($key -match '^Definition_[^/\\]+\.xml$'){'MainXmlCandidate'}else{'Entry'}
            # Keep only the unique main XML verified bytes per side, no redundant decompression.
            if($role -ceq 'MainXmlCandidate'){
                if($null -ne $x -and $mainCandidatesA.Count -eq 1 -and [string]::Equals($key,$mainCandidatesA[0],[StringComparison]::Ordinal) -and $x.size -le $MaxXmlBytes){$mainBytesA=$x.bytes;$mainPathA=$key}
                if($null -ne $y -and $mainCandidatesB.Count -eq 1 -and [string]::Equals($key,$mainCandidatesB[0],[StringComparison]::Ordinal) -and $y.size -le $MaxXmlBytes){$mainBytesB=if($condition -ceq 'Equal'){,$x.bytes}else{,$y.bytes};$mainPathB=$key}
            }
            # Main Definition structure remains the shared reader's responsibility.
            if($condition -ceq 'Different' -and $role -cne 'MainXmlCandidate' -and [CentralBC.Comparator.ContentPolicy]::IsXmlCandidate($key)){
                $mark=$stageClock.Elapsed.TotalMilliseconds
                try{
                    $entryXml=Compare-BcCapturedXml -A $x.bytes -B $y.bytes -RelativePath $key -MaxBytes $MaxXmlBytes -MaxCharacters $MaxXmlCharacters -MaxNodes $MaxXmlNodes -CancellationToken $CancellationToken -BoundedSpool:$CompactSpool -MaxDifferences ([int]$Budget.remainingRows) -RemainingRetainedBytes ([long]$Budget.remainingCompactXmlBytes)
                    if($entryXml.PSObject.Properties['bcRetainedEstimateBytes']){
                        $Budget.remainingCompactXmlBytes-=$entryXml.bcRetainedEstimateBytes
                        $entryXml.PSObject.Properties.Remove('bcRetainedEstimateBytes')
                    }
                }
                finally{$StageTimings['zipOtherXmlParseAndDiffMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
                if($entryXml.status -ceq 'Inconclusive'){$analysisIncomplete=$true}
                elseif($entryXml.differences.Count -gt $Budget.remainingRows){
                    $entryXml=[pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=('MaxPackageRows: package result row budget exceeded. Observed={0}; Limit={1}; RequiredRows={0}; RemainingRows={1}.' -f $entryXml.differences.Count,$Budget.remainingRows)}
                    $analysisIncomplete=$true
                }else{$Budget.remainingRows-=$entryXml.differences.Count}
            }
            if($role -ceq 'HistoryRaw'){
                $mark=$stageClock.Elapsed.TotalMilliseconds
                try{
                    $historyA=Get-BcCapturedHistory -Bytes $(if($null -ne $x){,$x.bytes}) -MaxRecords $MaxHistoryRecords -MaxBytes $MaxXmlBytes -MaxCharacters $MaxHistoryXmlCharacters -MaxDomCharacters $MaxXmlCharacters -CancellationToken $CancellationToken
                    $historyB=if($condition -ceq 'Equal'){$historyA}else{Get-BcCapturedHistory -Bytes $(if($null -ne $y){,$y.bytes}) -MaxRecords $MaxHistoryRecords -MaxBytes $MaxXmlBytes -MaxCharacters $MaxHistoryXmlCharacters -MaxDomCharacters $MaxXmlCharacters -CancellationToken $CancellationToken}
                    # A verified member with unavailable capture is not an absent history.
                    if($null -ne $x -and $null -eq $x.bytes){$historyA=[pscustomobject]@{status='Inconclusive';records=@();diagnostic='Verified history member bytes were not captured.'}}
                    if($null -ne $y -and $null -eq $y.bytes){$historyB=[pscustomobject]@{status='Inconclusive';records=@();diagnostic='Verified history member bytes were not captured.'}}
                }finally{$StageTimings['zipHistoryMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
                # PartialKnownFields is a limitation of semantic projection, not of verified bytes.
                # Preserve the complete literal XML on unknown shapes; a decoding failure
                # or a genuinely incomplete parse/limit still blocks full evidence.
                foreach($side in @('A','B')){
                    $history=if($side -ceq 'A'){$historyA}else{$historyB}
                    $verified=if($side -ceq 'A'){$x}else{$y}
                    if($history.status -ceq 'PartialKnownFields' -and -not $history.Contains('literalText')){
                        try{
                            $literal=[CentralBC.Comparator.ExactText]::Decode($verified.bytes,$MaxXmlBytes,$CancellationToken)
                            $history.Add('literalText',$literal.Text)
                            $history.Add('literalEncoding',$literal.EncodingName)
                            $history.Add('literalBom',$literal.HasBom)
                        }catch{
                            $CancellationToken.ThrowIfCancellationRequested()
                            $history['status']='Inconclusive'
                            $history['diagnostic']=$_.Exception.Message
                        }
                    }
                }
                if($historyA.status -ceq 'Inconclusive' -or $historyB.status -ceq 'Inconclusive'){$analysisIncomplete=$true}
            }

            # Reuse the same investigation result at final projection. Equal
            # negative histories must not consume the optional literal budget.
            if($historyActive -and $role -ceq 'HistoryRaw' -and $condition -ceq 'Equal'){
                $historySummary=Get-BcScanHistorySummary $ScanScope ([pscustomobject]@{condition=$condition;historyA=$historyA;historyB=$historyB}) $CancellationToken
            }
            # Equal investigated members have no diff rows. Retain a bounded
            # literal view from the verified capture, not a fabricated addition.
            # No extra decoding or preview retention for ordinary comparisons.
            if($condition -ceq 'Equal' -and $textCandidate -and
               (($historyActive -and $role -ceq 'HistoryRaw' -and $historySummary.decision -ceq 'Match' -and $ScanScope.HistoryRecords -eq 'All' -and
                 ($ScanScope.UserOperator -eq 'Only' -or $ScanScope.AttributeOperator -eq 'Only' -or $ScanScope.HistoryTextOperator -eq 'Only' -or $ScanScope.PeriodOperator -eq 'Only')) -or
                ($commentMember -and $ScanScope.CommentOperator -eq 'Only' -and
                 @($commentEvidence|Where-Object {$_.path -ceq $key -and $_.found -and ($ScanScope.CommentSide -eq 'Both' -or $_.side -eq $ScanScope.CommentSide)}).Count -gt 0))){
                $literalPreview=[CentralBC.Comparator.TextComparison]::PreviewIdentical($x.bytes,$MaxEntryBytes,$Budget.previewBytes,$Budget.previewLines,$CancellationToken)
                if($literalPreview){$Budget.previewBytes-=$literalPreview.CapturedBytes;$Budget.previewLines-=($literalPreview.LineCountA+$literalPreview.LineCountB)}
            }

            if($condition -ceq 'Different' -and $contentKind -ceq 'Zip'){
                # Bytes already CRC/SHA-verified by the parent, never reopen source files.
                $child=[pscustomobject]@{
                    Evidence=[pscustomobject]@{BinaryStatus='Different';RelativePath=$key;SizeA=$x.size;SizeB=$y.size}
                    Left=[pscustomobject]@{Bytes=$x.bytes;CaptureStatus='Captured'}
                    Right=[pscustomobject]@{Bytes=$y.bytes;CaptureStatus='Captured'}
                }
                if($Depth -ge $MaxNestedZipDepth -or $x.size -gt $MaxCaptureBytes -or $y.size -gt $MaxCaptureBytes){
                    $reason=if($Depth -ge $MaxNestedZipDepth){'MaxNestedZipDepth: nested ZIP depth limit exceeded.'}else{'MaxCaptureBytes: nested ZIP capture budget exceeded.'}
                    $nested=[pscustomobject]@{contractVersion=1;status='Inconclusive';packageCondition='NotEstablished';memberCoverage='NotEstablished';diffCoverage='NotEstablished';diagnostic=$reason;entries=@()}
                }else{
                    $nestedReviewScope=$null
                    if($ScanScope.ReviewVersion -ceq 'Disregard' -or $ScanScope.ReviewEol -ceq 'Disregard'){
                        $nestedReviewScope=New-BcScanScopeDraft
                        $nestedReviewScope.ReviewVersion=$ScanScope.ReviewVersion
                        $nestedReviewScope.ReviewEol=$ScanScope.ReviewEol
                    }
                    $nested=Compare-BcCapturedPackage -Captured $child -MaxEntries $MaxEntries -MaxCaptureBytes $MaxCaptureBytes -MaxXmlBytes $MaxXmlBytes -MaxXmlCharacters $MaxXmlCharacters -MaxXmlNodes $MaxXmlNodes -MaxHistoryRecords $MaxHistoryRecords -MaxHistoryXmlCharacters $MaxHistoryXmlCharacters -MaxEntryBytes $MaxEntryBytes -MaxTotalBytes $MaxTotalBytes -MaxLines $MaxLines -MaxCells $MaxCells -MaxResultRows $MaxResultRows -MaxNestedZipDepth $MaxNestedZipDepth -Depth ($Depth+1) -Budget $Budget -CancellationToken $CancellationToken -StageTimings $StageTimings -CompactSpool:$CompactSpool -ScanScope $nestedReviewScope
                }
                $child=$null
                $CancellationToken.ThrowIfCancellationRequested()
                if($nested.status -ceq 'ObservedInternalBytes'){$textStatus='NestedZipInspected'}
                else{$analysisIncomplete=$true;$textStatus='NestedZipIncomplete'}
            }
            if($condition -cin @('OnlyA','OnlyB') -and $contentKind -ceq 'Zip'){
                $single=if($x){$x}else{$y}
                $reason=if($Depth -ge $MaxNestedZipDepth){'MaxNestedZipDepth: nested ZIP depth limit exceeded.'}elseif($null -eq $single.bytes){'MaxCaptureBytes: nested ZIP capture budget exceeded.'}
                if($reason){
                    $nested=[pscustomobject]@{contractVersion=1;status='Inconclusive';packageCondition='NotEstablished';memberCoverage='NotEstablished';diffCoverage='NotEstablished';diagnostic=$reason;entries=@()}
                }else{
                    $previewTreeBudget.previewBytes-=$single.size
                    $child=[pscustomobject]@{
                        Evidence=[pscustomobject]@{BinaryStatus=$condition;RelativePath=$key;SizeA=$(if($x){$x.size});SizeB=$(if($y){$y.size})}
                        Left=[pscustomobject]@{Bytes=$x.bytes;CaptureStatus=$(if($x){'Captured'}else{'Absent'})}
                        Right=[pscustomobject]@{Bytes=$y.bytes;CaptureStatus=$(if($y){'Captured'}else{'Absent'})}
                    }
                    $childSide=if($x){'A'}else{'B'}
                    $nested=Compare-BcCapturedPackage -Captured $child -ExclusiveSide $childSide -MaxEntries ([Math]::Min($MaxEntries,2000)) -MaxCaptureBytes ([Math]::Min($MaxCaptureBytes,8388608)) -MaxXmlBytes ([Math]::Min($MaxXmlBytes,8388608)) -MaxXmlCharacters ([Math]::Min($MaxXmlCharacters,8388608)) -MaxXmlNodes ([Math]::Min($MaxXmlNodes,100000)) -MaxHistoryRecords ([Math]::Min($MaxHistoryRecords,20000)) -MaxEntryBytes ([Math]::Min($MaxEntryBytes,33554432)) -MaxTotalBytes ([Math]::Min($MaxTotalBytes,67108864)) -MaxLines ([Math]::Min($MaxLines,50000)) -MaxCells $MaxCells -MaxResultRows ([Math]::Min($MaxResultRows,50000)) -MaxNestedZipDepth $MaxNestedZipDepth -Depth ($Depth+1) -Budget $previewTreeBudget -CancellationToken $CancellationToken -StageTimings $StageTimings
                    $child=$null
                }
                $CancellationToken.ThrowIfCancellationRequested()
                if($nested.status -ceq 'ObservedInternalBytes'){$textStatus='NestedZipInspected'}
                else{if($ExclusiveSide){$analysisIncomplete=$true};$textStatus='NestedZipIncomplete'}
            }
            if($condition -ceq 'Different' -and [IO.Path]::GetExtension($key) -iin @('.xls','.xlsx')){
                $workbookLimits=@{MaxZipEntries=$MaxEntries;MaxZipEntryBytes=$MaxEntryBytes;MaxZipTotalBytes=$MaxTotalBytes;MaxXmlBytes=$MaxXmlBytes;MaxXmlCharacters=$MaxXmlCharacters;MaxPackageRows=[Math]::Max(1,$Budget.remainingRows);ZipBudget=$Budget}
                $workbook=Compare-BcCapturedWorkbook -Path $key -A $x.bytes -B $y.bytes -Limits $workbookLimits -CancellationToken $CancellationToken
                if($workbook.status -ceq 'Inconclusive' -or ($workbook.rows.Count+$workbook.contentRows.Count) -gt $Budget.remainingRows){$analysisIncomplete=$true;if(($workbook.rows.Count+$workbook.contentRows.Count) -gt $Budget.remainingRows){$requiredRows=$workbook.rows.Count+$workbook.contentRows.Count;$workbook.status='Inconclusive';$workbook.rows=@();$workbook.contentRows=@();$workbook.contentStatus='NotEstablished';$workbook.diagnostic=('MaxPackageRows: aggregate workbook row budget exceeded. Observed={0}; Limit={1}; RequiredRows={0}; RemainingRows={1}.' -f $requiredRows,$Budget.remainingRows)}}
                else{$Budget.remainingRows-=($workbook.rows.Count+$workbook.contentRows.Count)}
            }
            if($exclusiveWorkbookCandidate -and $condition -cin @('OnlyA','OnlyB')){
                $single=if($x){$x}else{$y};$side=if($x){'A'}else{'B'}
                if($null -ne $single.bytes -and $previewTreeBudget.remainingRows -gt 0){
                    $previewTreeBudget.previewBytes-=$single.size
                    $workbookLimits=@{MaxZipEntries=[Math]::Min($MaxEntries,2000);MaxZipEntryBytes=[Math]::Min($MaxEntryBytes,33554432);MaxZipTotalBytes=[Math]::Min($MaxTotalBytes,67108864);MaxXmlBytes=[Math]::Min($MaxXmlBytes,8388608);MaxXmlCharacters=[Math]::Min($MaxXmlCharacters,8388608);MaxPackageRows=[Math]::Min(50000,$previewTreeBudget.remainingRows);ZipBudget=$previewTreeBudget}
                    $workbook=Compare-BcCapturedWorkbook -Path $key -A $(if($x){,$x.bytes}) -B $(if($y){,$y.bytes}) -Limits $workbookLimits -CancellationToken $CancellationToken -ExclusiveSide $side
                    $previewTreeBudget.remainingRows-=($workbook.rows.Count+$workbook.contentRows.Count)
                }else{
                    $workbook=[pscustomobject]@{status='NotEstablished';format=[IO.Path]::GetExtension($key);rows=@();contentRows=@();contentStatus='NotEstablished';exclusiveSide=$side;diagnostic='Exclusive workbook preview budget unavailable.'}
                }
                # Optional member preview cannot invalidate verified presence.
            }
            $memberRow=[pscustomobject]@{path=$key;role=$role;contentKind=$contentKind;condition=$condition;sizeA=$(if($x){$x.size});sizeB=$(if($y){$y.size});sha256A=$(if($x){$x.sha256});sha256B=$(if($y){$y.sha256});crc32A=$(if($x){$left.index[$key].record.Crc32.ToString('X8')});crc32B=$(if($y){$right.index[$key].record.Crc32.ToString('X8')});textStatus=$textStatus;diff=$text;xmlStructure=$entryXml;historyA=$historyA;historyB=$historyB;workbook=$workbook;nestedPackage=$nested;preview=$preview;literalPreview=$literalPreview;imagePreview=$imagePreview}
            if($scanEolOnly){$memberRow|Add-Member -NotePropertyName scanEolOnly -NotePropertyValue $true}
            $rows.Add($memberRow)
        }
        $CancellationToken.ThrowIfCancellationRequested()
        # Do not keep the final member capture or temporary comparison graph
        # alive during Definition DOM/inventory construction.
        $x=$null;$y=$null;$verified=$null;$single=$null;$comparison=$null;$child=$null
        $result.entries=$rows.ToArray();$rows=$null
        $result.pathConflicts=$conflicts.ToArray();$result.memberCoverage='VerifiedAllMembers'
        $result.packageCondition=if($different){'InternalContentDifferent'}elseif($Captured.Evidence.BinaryStatus -ceq 'Equal'){'IdenticalBytes'}else{'PackagingOnly'}
        $mark=$stageClock.Elapsed.TotalMilliseconds
        try{
            $absentDefinition=[pscustomobject]@{status='Absent';metadata=$null;document=$null;entry=$null;diagnostic=$null}
            $da=if($ExclusiveSide -ceq 'B'){$absentDefinition}else{Get-BcComparisonDefinition $left $Captured.Evidence.RelativePath $MaxEntryBytes $MaxXmlBytes $MaxXmlCharacters $mainBytesA $mainPathA $CancellationToken}
            # Equal verified main bytes at the same path need only one parse.
            $db=if($ExclusiveSide -ceq 'A'){$absentDefinition}elseif($da.status -ceq 'Recognized' -and $mainPathA -and $mainPathA -ceq $mainPathB -and [object]::ReferenceEquals($mainBytesA,$mainBytesB)){$da}else{Get-BcComparisonDefinition $right $Captured.Evidence.RelativePath $MaxEntryBytes $MaxXmlBytes $MaxXmlCharacters $mainBytesB $mainPathB $CancellationToken}
            if($null -ne $ScanScope -and $ScanScope.VersionMode -ne 'All' -and $definitionCandidate){
                $version=Get-BcScanVersionEvidence $da $db $result.entries $result.pathConflicts $mainBytesA $mainBytesB $MaxXmlBytes $CancellationToken
                $version|Add-Member -NotePropertyName decision -NotePropertyValue (Get-BcScanVersionFilterDecision $ScanScope.VersionMode $version.change $version.exclusive)
                $result['scanVersion']=$version
            }
            if($ScanScope.ReviewVersion -ceq 'Disregard' -and $definitionCandidate -and $mainDetailSelected){
                $mainEntries=@($result.entries|Where-Object {$_.path -ceq $da.entry})
                $result['scanReviewVersion']=Get-BcScanVersionEvidence $da $db $mainEntries $result.pathConflicts $mainBytesA $mainBytesB $MaxXmlBytes $CancellationToken -AllowEol:($ScanScope.ReviewEol -ceq 'Disregard')
            }
            # Retain original verified captures only if a streaming structural
            # comparison will need them. Ordinary DOMs keep the former path.
            if(-not $da.streamed -and -not $db.streamed){$mainBytesA=$null;$mainBytesB=$null}
        }finally{$StageTimings['definitionReadAndParseMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
        # Inventory each recognized Definition independently, regardless of modelType/subModelType.
        # Cross-XML structural comparison still requires exactly the same internal path.
        $treeA=$null;$treeB=$null;$mainRow=$null
        if($da.status -ceq 'Recognized' -and $db.status -ceq 'Recognized' -and [string]::Equals($da.entry,$db.entry,[StringComparison]::Ordinal)){
            foreach($entry in $result.entries){if([string]::Equals($entry.path,$da.entry,[StringComparison]::Ordinal)){$mainRow=$entry;break}}
        }
        $mark=$stageClock.Elapsed.TotalMilliseconds
        foreach($side in @('A','B')){
            $d=if($side -eq 'A'){$da}else{$db}
            $inventory=$null;$nodes=$null
            if($d.status -ceq 'Recognized' -and $mainDetailSelected){
                try{
                    $tree=if($side -ceq 'B' -and $null -ne $treeA -and $null -ne $mainRow){
                        if($mainRow.condition -ceq 'Equal'){$treeA}
                        else{Get-BcComparisonDefinitionInventory $d $MaxXmlNodes $MaxXmlCharacters $false $CancellationToken ([bool]$CompactSpool) $Budget}
                    }else{Get-BcComparisonDefinitionInventory $d $MaxXmlNodes $MaxXmlCharacters $true $CancellationToken ([bool]$CompactSpool) $Budget}
                    $inventory=$tree.Inventory
                    # Independently inspect unpaired XML paths without fabricating a cross-file diff.
                    if($null -eq $mainRow -or $side -ceq 'A'){$nodes=Get-BcInventoryWireValue $tree $CancellationToken}
                    if($side -ceq 'A'){$treeA=$tree}else{$treeB=$tree}
                }catch{
                    $CancellationToken.ThrowIfCancellationRequested()
                    $cause=$_.Exception
                    while($null -ne $cause.InnerException){$cause=$cause.InnerException}
                    if($cause -is [OutOfMemoryException]){throw}
                    $inventory=[pscustomobject]@{status='Inconclusive';diagnostic=$cause.Message}
                    $analysisIncomplete=$true
                }
            }
            $result['definition'+$side]=[pscustomobject]@{status=$d.status;entry=$d.entry;metadata=$d.metadata;inventory=$inventory;independentNodes=$nodes;diagnostic=$d.diagnostic;doctypeIgnored=[bool]$d.doctypeIgnored}
            if($d.status -eq 'Inconclusive'){$analysisIncomplete=$true}
        }
        $StageTimings['definitionInventoryAndUuidMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark
        if($null -ne $mainRow -and $null -ne $treeA -and $null -ne $treeB){
            $mark=$stageClock.Elapsed.TotalMilliseconds
            try{
                # Dedicated reserve is used exclusively when admitted, rather
                # than competing with other members for the regular rows.
                $mainRowBudget=if($Budget.maxMainXmlRows -gt 0){[int]$Budget.remainingMainXmlRows}else{[int]$Budget.remainingRows}
                $result.xmlStructure=if([object]::ReferenceEquals($treeA,$treeB)){Compare-BcObservedXmlTrees $treeA $treeB -CancellationToken $CancellationToken}
                    elseif($CompactSpool -and $da.streamed -and $db.streamed -and [Math]::Max($da.profile.Nodes,$db.profile.Nodes) -ge 16384){
                        # Strict readers only; never fall back to an expanded DOM.
                        $effectiveNodes=if($MaxXmlNodes -eq 1000000){2000000}else{$MaxXmlNodes}
                        try{
                            if($Budget.remainingCompactXmlBytes -le 0){throw 'MaxCompactXmlEvidenceBytes: retained XML evidence budget exceeded. Observed at least=1; Limit=0.'}
                            $native=[CentralBC.Comparator.StreamingXmlComparison]::CompareBounded($mainBytesA,$mainBytesB,$MaxXmlCharacters,$effectiveNodes,128,$mainRowBudget,[long][Math]::Min(134217728,$Budget.remainingCompactXmlBytes),$CancellationToken)
                            $Budget.remainingCompactXmlBytes-=$native.RetainedEstimateBytes
                            [pscustomobject]@{status=$(if($native.Differences.Length){'Different'}else{'Equal'});alignment='OrdinalChildPosition';differences=$native.Differences;
                                xmlComments=[pscustomobject]@{status='ObservedXmlNodes';A=$native.CommentsA;B=$native.CommentsB;limitation='XML comment nodes only; no proprietary comment file semantics inferred.'};diagnostic=$null}
                        }catch{
                            $CancellationToken.ThrowIfCancellationRequested()
                            $cause=$_.Exception;while($cause.InnerException){$cause=$cause.InnerException}
                            if($cause -is [OutOfMemoryException]){throw}
                            [pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic=$cause.Message}
                        }
                    }
                    elseif($da.streamed -or $db.streamed){
                        $observed=Compare-BcCapturedXml -A $mainBytesA -B $mainBytesB -RelativePath $da.entry -MaxCharacters $MaxXmlCharacters -MaxBytes $MaxXmlBytes -MaxNodes $MaxXmlNodes -CancellationToken $CancellationToken
                        if($observed.PSObject.Properties['doctypeIgnored']){$observed.PSObject.Properties.Remove('doctypeIgnored')}
                        $observed
                    }else{Compare-BcXmlStructure -A $da.document -B $db.document -MaxNodes $MaxXmlNodes -CancellationToken $CancellationToken}
                $CancellationToken.ThrowIfCancellationRequested()
                if($result.xmlStructure.status -ceq 'Inconclusive'){$analysisIncomplete=$true}
                elseif($result.xmlStructure.differences.Count -gt $mainRowBudget){
                    # Full independent node inventories remain available; no truncated delta
                    # may be represented as a reconstructible B inventory.
                    $result.xmlStructure=[pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();xmlComments=$result.xmlStructure.xmlComments;diagnostic=('MaxPackageRows: main XML structural difference budget exceeded. Observed={0}; Limit={1}; RequiredRows={0}; RemainingRows={1}.' -f $result.xmlStructure.differences.Count,$mainRowBudget)}
                    $analysisIncomplete=$true
                }else{
                    if($Budget.maxMainXmlRows -gt 0){$Budget.remainingMainXmlRows-=$result.xmlStructure.differences.Count}
                    else{$Budget.remainingRows-=$result.xmlStructure.differences.Count}
                    $result.nodeInventoryPolicy='AWithOrdinalDeltaB'
                }
            }
            finally{$StageTimings['definitionStructuralDiffMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
        }
        if($null -eq $result.nodeInventoryPolicy){
            # If A failed independently, B still needs its own full inventory.
            if($null -ne $treeB -and $null -eq $result.definitionB.independentNodes){
                try{
                    if($null -eq $treeB.Nodes -and $null -eq $treeB.Records -and $null -eq $treeB.Pages){$treeB=Get-BcComparisonDefinitionInventory $db $MaxXmlNodes $MaxXmlCharacters $true $CancellationToken ([bool]$CompactSpool) $Budget}
                    $result.definitionB.independentNodes=Get-BcInventoryWireValue $treeB $CancellationToken
                }catch{
                    $CancellationToken.ThrowIfCancellationRequested()
                    $cause=$_.Exception
                    while($null -ne $cause.InnerException){$cause=$cause.InnerException}
                    if($cause -is [OutOfMemoryException]){throw}
                    $result.definitionB.inventory=[pscustomobject]@{status='Inconclusive';diagnostic=$cause.Message}
                    $analysisIncomplete=$true
                }
            }
            $result.nodeInventoryPolicy=if($mainDetailSelected){'IndependentObservedSides'}else{'NotRequested'}
        }
        # The result now owns all evidence needed for the wire. Drop DOMs and
        # traversal wrappers before coverage and diagnostic projection.
        $da=$null;$db=$null;$d=$null;$tree=$null;$treeA=$null;$treeB=$null
        $nodes=$null;$inventory=$null;$mainBytesA=$null;$mainBytesB=$null
        $result.status=if($analysisIncomplete){'Partial'}else{'ObservedInternalBytes'}
        foreach($side in @('A','B')){
            $definition=$result['definition'+$side]
            $result['packageKind'+$side]=switch -CaseSensitive ($definition.status){'Recognized'{'DefinitionZip'} 'NotRecognized'{'GenericZip'} 'Absent'{'Absent'} default{'DefinitionCandidate'}}
        }
        if($ExclusiveSide){$result.packageCondition='PresenceOnly';$result['exclusiveSide']=$ExclusiveSide}else{$result.definitionReview=Get-BcDefinitionReview $result}
        if(-not $ExclusiveSide -and $null -ne $ScanScope){
            $review=Get-BcScanCosmeticPackageReview $result $ScanScope
            if($review){$result['scanReview']=$review}
        }
        if($commentActive){$result['scanComment']=Get-BcScanCommentSummary $ScanScope $commentEvidence.ToArray()}
        if($historyActive){
            if($null -eq $historySummary){
                $historyMember=$null
                foreach($member in $result.entries){if($member.path -ceq 'Editor/History.log'){$historyMember=$member;break}}
                $historySummary=Get-BcScanHistorySummary $ScanScope $historyMember $CancellationToken
            }
            $result['scanHistory']=$historySummary
        }
        $criteria=@(foreach($name in @('scanVersion','scanComment','scanHistory')){if($result.Contains($name)){$result[$name].decision}})
        if($criteria.Count -gt 0){
            $result['scanInvestigationDecision']=if('NoMatch' -in $criteria){'NoMatch'}elseif('Indeterminate' -in $criteria){'Indeterminate'}else{'Match'}
        }elseif($null -ne $ScanScope -and (Test-BcScanInvestigationActive $ScanScope) -and
                 'Indeterminate' -cin @($result.scanZipClassA,$result.scanZipClassB)){
            # A structurally unresolved candidate is not a proven generic ZIP,
            # even when the extension policy itself does not require classification.
            $result['scanInvestigationDecision']='Indeterminate'
        }
        if($result['scanInvestigationDecision'] -ceq 'NoMatch' -and -not $analysisIncomplete -and $result.scanSelection -cne 'IncludedForConflict' -and @($result.pathConflicts).Count -eq 0){
            $result['scanSelection']='ExcludedByInvestigation'
        }
        if($scopeComponents){$result['scanExcludedDetailMembers']=$excludedDetailMembers;$result['scanSelectedDetailMembers']=$result.entries.Count-$excludedDetailMembers}
        if($analysisIncomplete){$result.diffCoverage='Partial'}
        elseif($scopeComponents){$result.diffCoverage='SelectedComponents'}
        elseif(-not $different){$result.diffCoverage='NoContentDifference'}
        else{
            $detailed=0;$binary=0;$exclusive=0
            foreach($entry in $result.entries){
                if($entry.condition -cin @('OnlyA','OnlyB')){$exclusive++;continue}
                if($entry.condition -cne 'Different'){continue}
                if($entry.nestedPackage -and $entry.nestedPackage.diffCoverage -cin @('TextOrStructured','MixedCoverage')){
                    $detailed++
                    if($entry.nestedPackage.diffCoverage -ceq 'MixedCoverage'){$binary++}
                    continue
                }
                if($entry.nestedPackage -and $entry.nestedPackage.diffCoverage -ceq 'PresenceOnly'){$exclusive++;continue}
                if(($entry.textStatus -ceq 'Different' -and $null -ne $entry.diff -and $entry.diff.rows.Count -gt 0) -or ($null -ne $entry.xmlStructure -and $entry.xmlStructure.differences.Count -gt 0) -or ($null -ne $entry.workbook -and $entry.workbook.rows.Count -gt 0) -or ($result.xmlStructure.differences.Count -gt 0 -and $entry.role -ceq 'MainXmlCandidate' -and $entry.path -ceq $result.definitionA.entry -and $entry.path -ceq $result.definitionB.entry)){$detailed++}
                else{$binary++}
            }
            $result.diffCoverage=if($detailed -gt 0){if($binary -gt 0 -or $exclusive -gt 0){'MixedCoverage'}else{'TextOrStructured'}}elseif($binary -gt 0){'BinaryOnly'}else{'PresenceOnly'}
        }
        if($analysisIncomplete){
            $reasons=New-Object 'System.Collections.Generic.List[string]'
            foreach($entry in $result.entries){
                if($reasons.Count -ge 8){break}
                if($entry.textStatus -ceq 'Inconclusive'){
                    $reason=@($entry.diff.diagnostic | Where-Object {$_}) -join '; '
                    $reasons.Add($entry.path+': '+$(if($reason){$reason}else{'Text analysis incomplete.'}))
                }
                if($entry.nestedPackage -and $entry.nestedPackage.status -cne 'ObservedInternalBytes' -and ($ExclusiveSide -or $entry.condition -ceq 'Different')){$reasons.Add($entry.path+': '+$entry.nestedPackage.diagnostic)}
                if($entry.workbook.status -ceq 'Inconclusive' -and $entry.condition -ceq 'Different'){$reasons.Add($entry.path+': '+$entry.workbook.diagnostic)}
                if($entry.xmlStructure.status -ceq 'Inconclusive'){$reasons.Add($entry.path+': '+$entry.xmlStructure.diagnostic)}
                foreach($side in @('A','B')){
                    $history=$entry.('history'+$side)
                    if($history.status -ceq 'Inconclusive'){$reasons.Add($entry.path+' ['+$side+']: '+$history.status+' - '+$history.diagnostic)}
                }
            }
            foreach($side in @('A','B')){
                $definition=$result['definition'+$side]
                if($definition.status -ceq 'Inconclusive'){$reasons.Add('Definition '+$side+': '+$definition.diagnostic)}
                if($definition.inventory.status -ceq 'Inconclusive'){$reasons.Add('Inventario XML '+$side+': '+$definition.inventory.diagnostic)}
            }
            if($result.xmlStructure.status -ceq 'Inconclusive'){$reasons.Add('XML principal: '+$result.xmlStructure.diagnostic)}
            $result.diagnostic=if($reasons.Count){(@($reasons | Select-Object -First 8) -join '; ')}else{'Package analysis incomplete; inspect internal evidence.'}
        }
    }catch{
        $cause=$_.Exception
        while($null -ne $cause){
            if($cause -is [OutOfMemoryException]){throw}
            $cause=$cause.InnerException
        }
        $result.status=if($CancellationToken.IsCancellationRequested){'Cancelled'}else{'Inconclusive'};$result.packageCondition='NotEstablished';$result.diagnostic=$_.Exception.Message
        if($null -ne $ScanScope){$result['scanSelection']='Indeterminate';$result['scanDetailCoverage']='NotEstablished';$result['scanZipClassA']=if($ExclusiveSide -ceq 'B'){'Absent'}else{'Indeterminate'};$result['scanZipClassB']=if($ExclusiveSide -ceq 'A'){'Absent'}else{'Indeterminate'}}
        $result.memberCoverage='NotEstablished';$result.packageKindA='NotEstablished';$result.packageKindB='NotEstablished';$result.diffCoverage='NotEstablished';$result.entries=@();$result.pathConflicts=@();$result.definitionA=$null;$result.definitionB=$null;$result.xmlStructure=$null;$result.nodeInventoryPolicy=$null;$result.definitionReview=$null
    }finally{
        if($null -ne $left.archive){$left.archive.Dispose()}
        if($null -ne $right.archive){$right.archive.Dispose()}
    }
    if($Depth -eq 0){
        $result['nestedBudget']=[pscustomobject]@{
            maxDepth=$MaxNestedZipDepth;maxEntriesPerSide=$MaxEntries;maxExpandedBytesPerSide=$MaxTotalBytes;maxDiffRows=$MaxResultRows
            reservedEntriesA=$MaxEntries-$Budget.entriesA;reservedEntriesB=$MaxEntries-$Budget.entriesB
            reservedBytesA=$MaxTotalBytes-$Budget.bytesA;reservedBytesB=$MaxTotalBytes-$Budget.bytesB
            retainedDiffRows=$MaxResultRows-$Budget.remainingRows+$Budget.maxCompactContextRows-$Budget.remainingCompactContextRows+$Budget.maxMainXmlRows-$Budget.remainingMainXmlRows
            retainedRegularRows=$MaxResultRows-$Budget.remainingRows
            remainingRegularRows=$Budget.remainingRows
        }
        if($Budget.maxMainXmlRows -gt 0){
            $result.nestedBudget|Add-Member -NotePropertyName maxMainXmlRows -NotePropertyValue $Budget.maxMainXmlRows
            $result.nestedBudget|Add-Member -NotePropertyName retainedMainXmlRows -NotePropertyValue ($Budget.maxMainXmlRows-$Budget.remainingMainXmlRows)
        }
        if($Budget.maxCompactContextRows -gt $Budget.remainingCompactContextRows){
            $result.nestedBudget|Add-Member -NotePropertyName maxCompactContextRows -NotePropertyValue $Budget.maxCompactContextRows
            $result.nestedBudget|Add-Member -NotePropertyName retainedCompactContextRows -NotePropertyValue ($Budget.maxCompactContextRows-$Budget.remainingCompactContextRows)
        }
    }
    [pscustomobject]$result
}
