# Package engine operates on original captured bytes only. No extraction or writes.
# Existing reader retains its original contracts and remains the only Definition parser.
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
    $records=[CentralBC.Comparator.ZipIntegrity]::Inspect($Bytes,$entryLimit,$MaxEntryBytes,$byteLimit)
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
            for($j=0;$j -lt $segments.Length;$j++){
                $segment=$segments[$j]
                if($segment -match '[<>|?*"]' -or $segment.EndsWith('.') -or $segment.EndsWith(' ') -or
                   $segment -match '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(?:\.|$)'){throw 'Unsafe ZIP path segment.'}
                $prefix=($segments[0..$j] -join '/')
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
    param($Entry,[int]$MaxEntryBytes,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    $stream=$Entry.entry.Open()
    try{[CentralBC.Comparator.ZipIntegrity]::ReadEntry($stream,$Entry.record,$MaxEntryBytes,$CancellationToken)}
    finally{$stream.Dispose()}
}
function Get-BcComparisonDefinition {
    param($Package,[string]$PhysicalName,[int]$MaxEntryBytes,[int]$MaxXmlBytes=33554432,[int]$MaxXmlCharacters=33554432,[byte[]]$VerifiedMainBytes,[string]$VerifiedMainPath)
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
    }
    $read=Read-BcDefinitionPackage -Path $PhysicalName -Archive $Package.archive -MaxBytes ([Math]::Min($MaxEntryBytes,$MaxXmlBytes)) -MaxCharacters $MaxXmlCharacters -AllowQualifiedProduct @verified
    if($read.diagnostics.status -ne 'Read'){
        return [pscustomobject]@{status='Inconclusive';metadata=$null;document=$null;entry=$read.package.definitionEntry;diagnostic=(('XML reader (MaxXmlCharacters={0}; MaxXmlBytes={1}): ' -f $MaxXmlCharacters,$MaxXmlBytes)+($read.diagnostics.errors -join '; '))}
    }
    [pscustomobject]@{status='Recognized';metadata=$read.definition;document=$read.document;entry=$read.package.definitionEntry;diagnostic=($read.diagnostics.warnings -join '; ')}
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
            elseif($entry.path -ceq 'Editor/Comments.xml' -or $entry.path -match '^Editor/Comment(?:\.(?:txt|xml|log))?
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
        [ValidateRange(1,134217728)][int]$MaxCaptureBytes=33554432,
        [ValidateRange(1,134217728)][int]$MaxXmlBytes=33554432,
        [ValidateRange(1,67108864)][int]$MaxXmlCharacters=33554432,
        [ValidateRange(1,500000)][int]$MaxXmlNodes=100000,
        [ValidateRange(1,100000)][int]$MaxHistoryRecords=20000,
        [ValidateRange(1,134217728)][int]$MaxEntryBytes=33554432,
        [ValidateRange(1,536870912)][long]$MaxTotalBytes=134217728,
        [ValidateRange(1,1000000)][int]$MaxLines=100000,
        [ValidateRange(1,16000000)][long]$MaxCells=4000000,
        [ValidateRange(1,1000000)][int]$MaxResultRows=200000,
        [ValidateRange(1,6)][int]$MaxNestedZipDepth=3,
        [ValidateRange(0,6)][int]$Depth=0,
        [System.Collections.IDictionary]$Budget,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [System.Collections.IDictionary]$StageTimings
    )
    $ErrorActionPreference='Stop'
    if($null -eq $StageTimings){$StageTimings=@{}}
    if($null -eq $Budget){$Budget=@{entriesA=$MaxEntries;entriesB=$MaxEntries;bytesA=$MaxTotalBytes;bytesB=$MaxTotalBytes;remainingRows=$MaxResultRows}}
    $stageClock=[Diagnostics.Stopwatch]::StartNew()
    $left=$null;$right=$null
    $result=[ordered]@{contractVersion=1;status='Inconclusive';packageCondition='NotEstablished';diagnostic=$null;memberCoverage='NotEstablished';packageKindA='NotEstablished';packageKindB='NotEstablished';diffCoverage='NotEstablished';entries=@();definitionA=$null;definitionB=$null;xmlStructure=$null;nodeInventoryPolicy=$null;pathConflicts=@();definitionReview=$null}
    try{
        $CancellationToken.ThrowIfCancellationRequested()
        if($Depth -gt $MaxNestedZipDepth){throw 'MaxNestedZipDepth: nested ZIP depth limit exceeded.'}
        if($Captured.Evidence.BinaryStatus -ne 'Different' -or -not [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($Captured.Evidence.RelativePath)){
            throw 'A divergent, observed ZIP pair is required.'
        }
        if($null -eq $Captured.Left.Bytes -or $null -eq $Captured.Right.Bytes){
            throw ('MaxCaptureBytes: original ZIP capture unavailable. A={0} bytes ({1}); B={2} bytes ({3}); configured capture={4} bytes.' -f $Captured.Evidence.SizeA,$Captured.Left.CaptureStatus,$Captured.Evidence.SizeB,$Captured.Right.CaptureStatus,$MaxCaptureBytes)
        }
        $mark=$stageClock.Elapsed.TotalMilliseconds
        try{
            $left=Open-BcComparisonPackage $Captured.Left.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes $Budget 'A' $CancellationToken
            $right=Open-BcComparisonPackage $Captured.Right.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes $Budget 'B' $CancellationToken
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
            $x=$null;$y=$null;$text=$null;$historyA=$null;$historyB=$null;$entryXml=$null;$workbook=$null;$nested=$null
            $mark=$stageClock.Elapsed.TotalMilliseconds
            try{
                if($left.index.ContainsKey($key)){$x=Read-BcVerifiedPackageEntry $left.index[$key] $MaxEntryBytes $CancellationToken}
                if($right.index.ContainsKey($key)){$y=Read-BcVerifiedPackageEntry $right.index[$key] $MaxEntryBytes $CancellationToken}
            }finally{$StageTimings['zipMemberReadCrcShaMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
            foreach($verified in @($x,$y)){
                if($null -eq $verified){continue}
                $StageTimings['zipReadAndDecompressMs']+=$verified.readAndDecompressMs
                $StageTimings['zipCrcMs']+=$verified.crcMs
                $StageTimings['zipShaMs']+=$verified.shaMs
                $StageTimings['zipVerifiedMemberBytes']+=$verified.size
            }
            $condition=if($null -eq $x){'OnlyB'}elseif($null -eq $y){'OnlyA'}elseif($x.size -eq $y.size -and $x.sha256 -ceq $y.sha256){'Equal'}else{'Different'}
            if($condition -ne 'Equal'){$different=$true}
            $contentKind=if($key.EndsWith('/')){'Directory'}else{[CentralBC.Comparator.ContentPolicy]::Kind($key)}
            $textStatus=if($contentKind -ceq 'BinaryImage'){'NotApplicableBinaryImage'}elseif($contentKind -ceq 'BinaryDocument'){'NotApplicableBinaryDocument'}elseif($contentKind -ceq 'Zip'){'NotApplicableNestedZip'}else{'NotApplicable'}
            if($condition -eq 'Different' -and ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate($key) -or [CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($key))){
                $textPolicy=if([CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($key)){'ExtensionlessStrictDecodeCandidate'}else{'DeclaredTextExtension'}
                $mark=$stageClock.Elapsed.TotalMilliseconds
                try{$comparison=[CentralBC.Comparator.TextComparison]::Compare($x.bytes,$y.bytes,$MaxEntryBytes,$MaxLines,$MaxCells,$CancellationToken)}
                finally{$StageTimings['zipTextDiffMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
                $textStatus=$comparison.Status
                if($textStatus -eq 'Inconclusive' -or ($null -ne $comparison.Diff -and $comparison.Diff.InlineStatus -ceq 'Inconclusive')){$analysisIncomplete=$true}
                if($null -ne $comparison.Diff -and $comparison.Diff.Rows.Length -gt $Budget.remainingRows){
                    $textStatus='Inconclusive';$analysisIncomplete=$true
                    $text=[pscustomobject]@{status='Inconclusive';diagnostic='MaxPackageRows: package result row budget exceeded.';rows=@()}
                }else{
                    if($null -ne $comparison.Diff){$Budget.remainingRows-=$comparison.Diff.Rows.Length}
                    $text=[pscustomobject]@{
                        status=$comparison.Status;diagnostic=$comparison.Diagnostic;textPolicy=$textPolicy
                        inlineStatus=$(if($comparison.Diff){$comparison.Diff.InlineStatus});inlineDiagnostic=$(if($comparison.Diff){$comparison.Diff.InlineDiagnostic})
                        encodingA=$(if($comparison.A){$comparison.A.EncodingName});encodingB=$(if($comparison.B){$comparison.B.EncodingName})
                        bomA=$(if($comparison.A){$comparison.A.HasBom});bomB=$(if($comparison.B){$comparison.B.HasBom})
                        rows=@(if($comparison.Diff){$comparison.Diff.Rows})
                    }
                }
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
                try{$entryXml=Compare-BcCapturedXml -A $x.bytes -B $y.bytes -MaxBytes $MaxXmlBytes -MaxCharacters $MaxXmlCharacters -MaxNodes $MaxXmlNodes -CancellationToken $CancellationToken}
                finally{$StageTimings['zipOtherXmlParseAndDiffMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
                if($entryXml.status -ceq 'Inconclusive'){$analysisIncomplete=$true}
                elseif($entryXml.differences.Count -gt $Budget.remainingRows){
                    $entryXml=[pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic='MaxPackageRows: package result row budget exceeded.'}
                    $analysisIncomplete=$true
                }else{$Budget.remainingRows-=$entryXml.differences.Count}
            }
            if($role -ceq 'HistoryRaw'){
                $mark=$stageClock.Elapsed.TotalMilliseconds
                try{
                    $historyA=Get-BcCapturedHistory -Bytes $(if($null -ne $x){,$x.bytes}) -MaxRecords $MaxHistoryRecords -MaxBytes $MaxXmlBytes -MaxCharacters $MaxXmlCharacters -CancellationToken $CancellationToken
                    $historyB=if($condition -ceq 'Equal'){$historyA}else{Get-BcCapturedHistory -Bytes $(if($null -ne $y){,$y.bytes}) -MaxRecords $MaxHistoryRecords -MaxBytes $MaxXmlBytes -MaxCharacters $MaxXmlCharacters -CancellationToken $CancellationToken}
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
                    $nested=Compare-BcCapturedPackage -Captured $child -MaxEntries $MaxEntries -MaxCaptureBytes $MaxCaptureBytes -MaxXmlBytes $MaxXmlBytes -MaxXmlCharacters $MaxXmlCharacters -MaxXmlNodes $MaxXmlNodes -MaxHistoryRecords $MaxHistoryRecords -MaxEntryBytes $MaxEntryBytes -MaxTotalBytes $MaxTotalBytes -MaxLines $MaxLines -MaxCells $MaxCells -MaxResultRows $MaxResultRows -MaxNestedZipDepth $MaxNestedZipDepth -Depth ($Depth+1) -Budget $Budget -CancellationToken $CancellationToken -StageTimings $StageTimings
                }
                $child=$null
                $CancellationToken.ThrowIfCancellationRequested()
                if($nested.status -ceq 'ObservedInternalBytes'){$textStatus='NestedZipInspected'}
                else{$analysisIncomplete=$true;$textStatus='NestedZipIncomplete'}
            }
            if($condition -ceq 'Different' -and [IO.Path]::GetExtension($key) -iin @('.xls','.xlsx')){
                $workbookLimits=@{MaxZipEntries=$MaxEntries;MaxZipEntryBytes=$MaxEntryBytes;MaxZipTotalBytes=$MaxTotalBytes;MaxXmlBytes=$MaxXmlBytes;MaxXmlCharacters=$MaxXmlCharacters;MaxPackageRows=[Math]::Max(1,$Budget.remainingRows);ZipBudget=$Budget}
                $workbook=Compare-BcCapturedWorkbook -Path $key -A $x.bytes -B $y.bytes -Limits $workbookLimits -CancellationToken $CancellationToken
                if($workbook.status -ceq 'Inconclusive' -or ($workbook.rows.Count+$workbook.contentRows.Count) -gt $Budget.remainingRows){$analysisIncomplete=$true;if(($workbook.rows.Count+$workbook.contentRows.Count) -gt $Budget.remainingRows){$workbook.status='Inconclusive';$workbook.rows=@();$workbook.contentRows=@();$workbook.contentStatus='NotEstablished';$workbook.diagnostic='MaxPackageRows: aggregate workbook row budget exceeded.'}}
                else{$Budget.remainingRows-=($workbook.rows.Count+$workbook.contentRows.Count)}
            }
            $rows.Add([pscustomobject]@{path=$key;role=$role;contentKind=$contentKind;condition=$condition;sizeA=$(if($x){$x.size});sizeB=$(if($y){$y.size});sha256A=$(if($x){$x.sha256});sha256B=$(if($y){$y.sha256});crc32A=$(if($x){$left.index[$key].record.Crc32.ToString('X8')});crc32B=$(if($y){$right.index[$key].record.Crc32.ToString('X8')});textStatus=$textStatus;diff=$text;xmlStructure=$entryXml;historyA=$historyA;historyB=$historyB;workbook=$workbook;nestedPackage=$nested})
        }
        $CancellationToken.ThrowIfCancellationRequested()
        $result.entries=$rows.ToArray();$result.pathConflicts=$conflicts.ToArray();$result.memberCoverage='VerifiedAllMembers'
        $result.packageCondition=if($different){'InternalContentDifferent'}else{'PackagingOnly'}
        $mark=$stageClock.Elapsed.TotalMilliseconds
        try{
            $da=Get-BcComparisonDefinition $left $Captured.Evidence.RelativePath $MaxEntryBytes $MaxXmlBytes $MaxXmlCharacters $mainBytesA $mainPathA
            $db=Get-BcComparisonDefinition $right $Captured.Evidence.RelativePath $MaxEntryBytes $MaxXmlBytes $MaxXmlCharacters $mainBytesB $mainPathB
            $mainBytesA=$null;$mainBytesB=$null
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
            if($d.status -ceq 'Recognized'){
                try{
                    $tree=if($side -ceq 'B' -and $null -ne $treeA -and $null -ne $mainRow -and $mainRow.condition -ceq 'Equal'){$treeA}else{Get-BcDefinitionInventory $d.document -MaxNodes $MaxXmlNodes -CancellationToken $CancellationToken}
                    $inventory=$tree.Inventory
                    # Independently inspect unpaired XML paths without fabricating a cross-file diff.
                    if($null -eq $mainRow -or $side -ceq 'A'){$nodes=[CentralBC.Comparator.XmlStructuralObservation]::InventoryNodes($tree,$CancellationToken)}
                    if($side -ceq 'A'){$treeA=$tree}else{$treeB=$tree}
                }catch{
                    $CancellationToken.ThrowIfCancellationRequested()
                    $inventory=[pscustomobject]@{status='Inconclusive';diagnostic=$_.Exception.Message}
                    $analysisIncomplete=$true
                }
            }
            $result['definition'+$side]=[pscustomobject]@{status=$d.status;entry=$d.entry;metadata=$d.metadata;inventory=$inventory;independentNodes=$nodes;diagnostic=$d.diagnostic}
            if($d.status -eq 'Inconclusive'){$analysisIncomplete=$true}
        }
        $StageTimings['definitionInventoryAndUuidMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark
        if($null -ne $mainRow -and $null -ne $treeA -and $null -ne $treeB){
            $mark=$stageClock.Elapsed.TotalMilliseconds
            try{
                $result.xmlStructure=Compare-BcObservedXmlTrees $treeA $treeB -CancellationToken $CancellationToken
                if($result.xmlStructure.differences.Count -gt $Budget.remainingRows){
                    # Full independent node inventories remain available; no truncated delta
                    # may be represented as a reconstructible B inventory.
                    $result.xmlStructure=[pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();xmlComments=$result.xmlStructure.xmlComments;diagnostic=('MaxPackageRows: main XML structural difference budget exceeded. Remaining={0}.' -f $Budget.remainingRows)}
                    $analysisIncomplete=$true
                }else{
                    $Budget.remainingRows-=$result.xmlStructure.differences.Count
                    $result.nodeInventoryPolicy='AWithOrdinalDeltaB'
                }
            }
            finally{$StageTimings['definitionStructuralDiffMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
        }
        if($null -eq $result.nodeInventoryPolicy){
            # If A failed independently, B still needs its own full inventory.
            if($null -ne $treeB -and $null -eq $result.definitionB.independentNodes){$result.definitionB.independentNodes=[CentralBC.Comparator.XmlStructuralObservation]::InventoryNodes($treeB,$CancellationToken)}
            $result.nodeInventoryPolicy='IndependentObservedSides'
        }
        $result.status=if($analysisIncomplete){'Partial'}else{'ObservedInternalBytes'}
        foreach($side in @('A','B')){
            $definition=$result['definition'+$side]
            $result['packageKind'+$side]=switch -CaseSensitive ($definition.status){'Recognized'{'DefinitionZip'} 'NotRecognized'{'GenericZip'} default{'DefinitionCandidate'}}
        }
        $result.definitionReview=Get-BcDefinitionReview $result
        if($analysisIncomplete){$result.diffCoverage='Partial'}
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
                if($entry.textStatus -ceq 'Inconclusive' -or $entry.diff.inlineStatus -ceq 'Inconclusive'){
                    $reason=@($entry.diff.diagnostic,$entry.diff.inlineDiagnostic | Where-Object {$_}) -join '; '
                    $reasons.Add($entry.path+': '+$(if($reason){$reason}else{'Text analysis incomplete.'}))
                }
                if($entry.nestedPackage -and $entry.nestedPackage.status -cne 'ObservedInternalBytes'){$reasons.Add($entry.path+': '+$entry.nestedPackage.diagnostic)}
                if($entry.workbook.status -ceq 'Inconclusive'){$reasons.Add($entry.path+': '+$entry.workbook.diagnostic)}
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
        $result.status=if($CancellationToken.IsCancellationRequested){'Cancelled'}else{'Inconclusive'};$result.packageCondition='NotEstablished';$result.diagnostic=$_.Exception.Message
        $result.memberCoverage='NotEstablished';$result.packageKindA='NotEstablished';$result.packageKindB='NotEstablished';$result.diffCoverage='NotEstablished';$result.entries=@();$result.pathConflicts=@();$result.definitionA=$null;$result.definitionB=$null;$result.xmlStructure=$null;$result.nodeInventoryPolicy=$null;$result.definitionReview=$null
    }finally{
        if($null -ne $left){$left.archive.Dispose()}
        if($null -ne $right){$right.archive.Dispose()}
    }
    if($Depth -eq 0){
        $result['nestedBudget']=[pscustomobject]@{
            maxDepth=$MaxNestedZipDepth;maxEntriesPerSide=$MaxEntries;maxExpandedBytesPerSide=$MaxTotalBytes;maxDiffRows=$MaxResultRows
            reservedEntriesA=$MaxEntries-$Budget.entriesA;reservedEntriesB=$MaxEntries-$Budget.entriesB
            reservedBytesA=$MaxTotalBytes-$Budget.bytesA;reservedBytesB=$MaxTotalBytes-$Budget.bytesB
            retainedDiffRows=$MaxResultRows-$Budget.remainingRows
        }
    }
    [pscustomobject]$result
}
){1}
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
        [ValidateRange(1,134217728)][int]$MaxCaptureBytes=33554432,
        [ValidateRange(1,134217728)][int]$MaxXmlBytes=33554432,
        [ValidateRange(1,67108864)][int]$MaxXmlCharacters=33554432,
        [ValidateRange(1,500000)][int]$MaxXmlNodes=100000,
        [ValidateRange(1,100000)][int]$MaxHistoryRecords=20000,
        [ValidateRange(1,134217728)][int]$MaxEntryBytes=33554432,
        [ValidateRange(1,536870912)][long]$MaxTotalBytes=134217728,
        [ValidateRange(1,1000000)][int]$MaxLines=100000,
        [ValidateRange(1,16000000)][long]$MaxCells=4000000,
        [ValidateRange(1,1000000)][int]$MaxResultRows=200000,
        [ValidateRange(1,6)][int]$MaxNestedZipDepth=3,
        [ValidateRange(0,6)][int]$Depth=0,
        [System.Collections.IDictionary]$Budget,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [System.Collections.IDictionary]$StageTimings
    )
    $ErrorActionPreference='Stop'
    if($null -eq $StageTimings){$StageTimings=@{}}
    if($null -eq $Budget){$Budget=@{entriesA=$MaxEntries;entriesB=$MaxEntries;bytesA=$MaxTotalBytes;bytesB=$MaxTotalBytes;remainingRows=$MaxResultRows}}
    $stageClock=[Diagnostics.Stopwatch]::StartNew()
    $left=$null;$right=$null
    $result=[ordered]@{contractVersion=1;status='Inconclusive';packageCondition='NotEstablished';diagnostic=$null;memberCoverage='NotEstablished';packageKindA='NotEstablished';packageKindB='NotEstablished';diffCoverage='NotEstablished';entries=@();definitionA=$null;definitionB=$null;xmlStructure=$null;nodeInventoryPolicy=$null;pathConflicts=@();definitionReview=$null}
    try{
        $CancellationToken.ThrowIfCancellationRequested()
        if($Depth -gt $MaxNestedZipDepth){throw 'MaxNestedZipDepth: nested ZIP depth limit exceeded.'}
        if($Captured.Evidence.BinaryStatus -ne 'Different' -or -not [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($Captured.Evidence.RelativePath)){
            throw 'A divergent, observed ZIP pair is required.'
        }
        if($null -eq $Captured.Left.Bytes -or $null -eq $Captured.Right.Bytes){
            throw ('MaxCaptureBytes: original ZIP capture unavailable. A={0} bytes ({1}); B={2} bytes ({3}); configured capture={4} bytes.' -f $Captured.Evidence.SizeA,$Captured.Left.CaptureStatus,$Captured.Evidence.SizeB,$Captured.Right.CaptureStatus,$MaxCaptureBytes)
        }
        $mark=$stageClock.Elapsed.TotalMilliseconds
        try{
            $left=Open-BcComparisonPackage $Captured.Left.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes $Budget 'A' $CancellationToken
            $right=Open-BcComparisonPackage $Captured.Right.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes $Budget 'B' $CancellationToken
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
            $x=$null;$y=$null;$text=$null;$historyA=$null;$historyB=$null;$entryXml=$null;$workbook=$null;$nested=$null
            $mark=$stageClock.Elapsed.TotalMilliseconds
            try{
                if($left.index.ContainsKey($key)){$x=Read-BcVerifiedPackageEntry $left.index[$key] $MaxEntryBytes $CancellationToken}
                if($right.index.ContainsKey($key)){$y=Read-BcVerifiedPackageEntry $right.index[$key] $MaxEntryBytes $CancellationToken}
            }finally{$StageTimings['zipMemberReadCrcShaMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
            foreach($verified in @($x,$y)){
                if($null -eq $verified){continue}
                $StageTimings['zipReadAndDecompressMs']+=$verified.readAndDecompressMs
                $StageTimings['zipCrcMs']+=$verified.crcMs
                $StageTimings['zipShaMs']+=$verified.shaMs
                $StageTimings['zipVerifiedMemberBytes']+=$verified.size
            }
            $condition=if($null -eq $x){'OnlyB'}elseif($null -eq $y){'OnlyA'}elseif($x.size -eq $y.size -and $x.sha256 -ceq $y.sha256){'Equal'}else{'Different'}
            if($condition -ne 'Equal'){$different=$true}
            $contentKind=if($key.EndsWith('/')){'Directory'}else{[CentralBC.Comparator.ContentPolicy]::Kind($key)}
            $textStatus=if($contentKind -ceq 'BinaryImage'){'NotApplicableBinaryImage'}elseif($contentKind -ceq 'BinaryDocument'){'NotApplicableBinaryDocument'}elseif($contentKind -ceq 'Zip'){'NotApplicableNestedZip'}else{'NotApplicable'}
            if($condition -eq 'Different' -and ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate($key) -or [CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($key))){
                $textPolicy=if([CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($key)){'ExtensionlessStrictDecodeCandidate'}else{'DeclaredTextExtension'}
                $mark=$stageClock.Elapsed.TotalMilliseconds
                try{$comparison=[CentralBC.Comparator.TextComparison]::Compare($x.bytes,$y.bytes,$MaxEntryBytes,$MaxLines,$MaxCells,$CancellationToken)}
                finally{$StageTimings['zipTextDiffMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
                $textStatus=$comparison.Status
                if($textStatus -eq 'Inconclusive' -or ($null -ne $comparison.Diff -and $comparison.Diff.InlineStatus -ceq 'Inconclusive')){$analysisIncomplete=$true}
                if($null -ne $comparison.Diff -and $comparison.Diff.Rows.Length -gt $Budget.remainingRows){
                    $textStatus='Inconclusive';$analysisIncomplete=$true
                    $text=[pscustomobject]@{status='Inconclusive';diagnostic='MaxPackageRows: package result row budget exceeded.';rows=@()}
                }else{
                    if($null -ne $comparison.Diff){$Budget.remainingRows-=$comparison.Diff.Rows.Length}
                    $text=[pscustomobject]@{
                        status=$comparison.Status;diagnostic=$comparison.Diagnostic;textPolicy=$textPolicy
                        inlineStatus=$(if($comparison.Diff){$comparison.Diff.InlineStatus});inlineDiagnostic=$(if($comparison.Diff){$comparison.Diff.InlineDiagnostic})
                        encodingA=$(if($comparison.A){$comparison.A.EncodingName});encodingB=$(if($comparison.B){$comparison.B.EncodingName})
                        bomA=$(if($comparison.A){$comparison.A.HasBom});bomB=$(if($comparison.B){$comparison.B.HasBom})
                        rows=@(if($comparison.Diff){$comparison.Diff.Rows})
                    }
                }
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
                try{$entryXml=Compare-BcCapturedXml -A $x.bytes -B $y.bytes -MaxBytes $MaxXmlBytes -MaxCharacters $MaxXmlCharacters -MaxNodes $MaxXmlNodes -CancellationToken $CancellationToken}
                finally{$StageTimings['zipOtherXmlParseAndDiffMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
                if($entryXml.status -ceq 'Inconclusive'){$analysisIncomplete=$true}
                elseif($entryXml.differences.Count -gt $Budget.remainingRows){
                    $entryXml=[pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic='MaxPackageRows: package result row budget exceeded.'}
                    $analysisIncomplete=$true
                }else{$Budget.remainingRows-=$entryXml.differences.Count}
            }
            if($role -ceq 'HistoryRaw'){
                $mark=$stageClock.Elapsed.TotalMilliseconds
                try{
                    $historyA=Get-BcCapturedHistory -Bytes $(if($null -ne $x){,$x.bytes}) -MaxRecords $MaxHistoryRecords -MaxBytes $MaxXmlBytes -MaxCharacters $MaxXmlCharacters -CancellationToken $CancellationToken
                    $historyB=if($condition -ceq 'Equal'){$historyA}else{Get-BcCapturedHistory -Bytes $(if($null -ne $y){,$y.bytes}) -MaxRecords $MaxHistoryRecords -MaxBytes $MaxXmlBytes -MaxCharacters $MaxXmlCharacters -CancellationToken $CancellationToken}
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
                    $nested=Compare-BcCapturedPackage -Captured $child -MaxEntries $MaxEntries -MaxCaptureBytes $MaxCaptureBytes -MaxXmlBytes $MaxXmlBytes -MaxXmlCharacters $MaxXmlCharacters -MaxXmlNodes $MaxXmlNodes -MaxHistoryRecords $MaxHistoryRecords -MaxEntryBytes $MaxEntryBytes -MaxTotalBytes $MaxTotalBytes -MaxLines $MaxLines -MaxCells $MaxCells -MaxResultRows $MaxResultRows -MaxNestedZipDepth $MaxNestedZipDepth -Depth ($Depth+1) -Budget $Budget -CancellationToken $CancellationToken -StageTimings $StageTimings
                }
                $child=$null
                $CancellationToken.ThrowIfCancellationRequested()
                if($nested.status -ceq 'ObservedInternalBytes'){$textStatus='NestedZipInspected'}
                else{$analysisIncomplete=$true;$textStatus='NestedZipIncomplete'}
            }
            if($condition -ceq 'Different' -and [IO.Path]::GetExtension($key) -iin @('.xls','.xlsx')){
                $workbookLimits=@{MaxZipEntries=$MaxEntries;MaxZipEntryBytes=$MaxEntryBytes;MaxZipTotalBytes=$MaxTotalBytes;MaxXmlBytes=$MaxXmlBytes;MaxXmlCharacters=$MaxXmlCharacters;MaxPackageRows=[Math]::Max(1,$Budget.remainingRows);ZipBudget=$Budget}
                $workbook=Compare-BcCapturedWorkbook -Path $key -A $x.bytes -B $y.bytes -Limits $workbookLimits -CancellationToken $CancellationToken
                if($workbook.status -ceq 'Inconclusive' -or ($workbook.rows.Count+$workbook.contentRows.Count) -gt $Budget.remainingRows){$analysisIncomplete=$true;if(($workbook.rows.Count+$workbook.contentRows.Count) -gt $Budget.remainingRows){$workbook.status='Inconclusive';$workbook.rows=@();$workbook.contentRows=@();$workbook.contentStatus='NotEstablished';$workbook.diagnostic='MaxPackageRows: aggregate workbook row budget exceeded.'}}
                else{$Budget.remainingRows-=($workbook.rows.Count+$workbook.contentRows.Count)}
            }
            $rows.Add([pscustomobject]@{path=$key;role=$role;contentKind=$contentKind;condition=$condition;sizeA=$(if($x){$x.size});sizeB=$(if($y){$y.size});sha256A=$(if($x){$x.sha256});sha256B=$(if($y){$y.sha256});crc32A=$(if($x){$left.index[$key].record.Crc32.ToString('X8')});crc32B=$(if($y){$right.index[$key].record.Crc32.ToString('X8')});textStatus=$textStatus;diff=$text;xmlStructure=$entryXml;historyA=$historyA;historyB=$historyB;workbook=$workbook;nestedPackage=$nested})
        }
        $CancellationToken.ThrowIfCancellationRequested()
        $result.entries=$rows.ToArray();$result.pathConflicts=$conflicts.ToArray();$result.memberCoverage='VerifiedAllMembers'
        $result.packageCondition=if($different){'InternalContentDifferent'}else{'PackagingOnly'}
        $mark=$stageClock.Elapsed.TotalMilliseconds
        try{
            $da=Get-BcComparisonDefinition $left $Captured.Evidence.RelativePath $MaxEntryBytes $MaxXmlBytes $MaxXmlCharacters $mainBytesA $mainPathA
            $db=Get-BcComparisonDefinition $right $Captured.Evidence.RelativePath $MaxEntryBytes $MaxXmlBytes $MaxXmlCharacters $mainBytesB $mainPathB
            $mainBytesA=$null;$mainBytesB=$null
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
            if($d.status -ceq 'Recognized'){
                try{
                    $tree=if($side -ceq 'B' -and $null -ne $treeA -and $null -ne $mainRow -and $mainRow.condition -ceq 'Equal'){$treeA}else{Get-BcDefinitionInventory $d.document -MaxNodes $MaxXmlNodes -CancellationToken $CancellationToken}
                    $inventory=$tree.Inventory
                    # Independently inspect unpaired XML paths without fabricating a cross-file diff.
                    if($null -eq $mainRow -or $side -ceq 'A'){$nodes=[CentralBC.Comparator.XmlStructuralObservation]::InventoryNodes($tree,$CancellationToken)}
                    if($side -ceq 'A'){$treeA=$tree}else{$treeB=$tree}
                }catch{
                    $CancellationToken.ThrowIfCancellationRequested()
                    $inventory=[pscustomobject]@{status='Inconclusive';diagnostic=$_.Exception.Message}
                    $analysisIncomplete=$true
                }
            }
            $result['definition'+$side]=[pscustomobject]@{status=$d.status;entry=$d.entry;metadata=$d.metadata;inventory=$inventory;independentNodes=$nodes;diagnostic=$d.diagnostic}
            if($d.status -eq 'Inconclusive'){$analysisIncomplete=$true}
        }
        $StageTimings['definitionInventoryAndUuidMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark
        if($null -ne $mainRow -and $null -ne $treeA -and $null -ne $treeB){
            $mark=$stageClock.Elapsed.TotalMilliseconds
            try{
                $result.xmlStructure=Compare-BcObservedXmlTrees $treeA $treeB -CancellationToken $CancellationToken
                if($result.xmlStructure.differences.Count -gt $Budget.remainingRows){
                    # Full independent node inventories remain available; no truncated delta
                    # may be represented as a reconstructible B inventory.
                    $result.xmlStructure=[pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();xmlComments=$result.xmlStructure.xmlComments;diagnostic=('MaxPackageRows: main XML structural difference budget exceeded. Remaining={0}.' -f $Budget.remainingRows)}
                    $analysisIncomplete=$true
                }else{
                    $Budget.remainingRows-=$result.xmlStructure.differences.Count
                    $result.nodeInventoryPolicy='AWithOrdinalDeltaB'
                }
            }
            finally{$StageTimings['definitionStructuralDiffMs']+=$stageClock.Elapsed.TotalMilliseconds-$mark}
        }
        if($null -eq $result.nodeInventoryPolicy){
            # If A failed independently, B still needs its own full inventory.
            if($null -ne $treeB -and $null -eq $result.definitionB.independentNodes){$result.definitionB.independentNodes=[CentralBC.Comparator.XmlStructuralObservation]::InventoryNodes($treeB,$CancellationToken)}
            $result.nodeInventoryPolicy='IndependentObservedSides'
        }
        $result.status=if($analysisIncomplete){'Partial'}else{'ObservedInternalBytes'}
        foreach($side in @('A','B')){
            $definition=$result['definition'+$side]
            $result['packageKind'+$side]=switch -CaseSensitive ($definition.status){'Recognized'{'DefinitionZip'} 'NotRecognized'{'GenericZip'} default{'DefinitionCandidate'}}
        }
        $result.definitionReview=Get-BcDefinitionReview $result
        if($analysisIncomplete){$result.diffCoverage='Partial'}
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
                if($entry.textStatus -ceq 'Inconclusive' -or $entry.diff.inlineStatus -ceq 'Inconclusive'){
                    $reason=@($entry.diff.diagnostic,$entry.diff.inlineDiagnostic | Where-Object {$_}) -join '; '
                    $reasons.Add($entry.path+': '+$(if($reason){$reason}else{'Text analysis incomplete.'}))
                }
                if($entry.nestedPackage -and $entry.nestedPackage.status -cne 'ObservedInternalBytes'){$reasons.Add($entry.path+': '+$entry.nestedPackage.diagnostic)}
                if($entry.workbook.status -ceq 'Inconclusive'){$reasons.Add($entry.path+': '+$entry.workbook.diagnostic)}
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
        $result.status=if($CancellationToken.IsCancellationRequested){'Cancelled'}else{'Inconclusive'};$result.packageCondition='NotEstablished';$result.diagnostic=$_.Exception.Message
        $result.memberCoverage='NotEstablished';$result.packageKindA='NotEstablished';$result.packageKindB='NotEstablished';$result.diffCoverage='NotEstablished';$result.entries=@();$result.pathConflicts=@();$result.definitionA=$null;$result.definitionB=$null;$result.xmlStructure=$null;$result.nodeInventoryPolicy=$null;$result.definitionReview=$null
    }finally{
        if($null -ne $left){$left.archive.Dispose()}
        if($null -ne $right){$right.archive.Dispose()}
    }
    if($Depth -eq 0){
        $result['nestedBudget']=[pscustomobject]@{
            maxDepth=$MaxNestedZipDepth;maxEntriesPerSide=$MaxEntries;maxExpandedBytesPerSide=$MaxTotalBytes;maxDiffRows=$MaxResultRows
            reservedEntriesA=$MaxEntries-$Budget.entriesA;reservedEntriesB=$MaxEntries-$Budget.entriesB
            reservedBytesA=$MaxTotalBytes-$Budget.bytesA;reservedBytesB=$MaxTotalBytes-$Budget.bytesB
            retainedDiffRows=$MaxResultRows-$Budget.remainingRows
        }
    }
    [pscustomobject]$result
}
