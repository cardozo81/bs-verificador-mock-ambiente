# Package engine operates on original captured bytes only. No extraction or writes.
# Existing reader retains its original contracts and remains the only Definition parser.
. (Join-Path $PSScriptRoot '../../../compartilhado/definitions/leitor-definition.ps1')
. (Join-Path $PSScriptRoot 'xml-structure.ps1')
. (Join-Path $PSScriptRoot 'history-evidence.ps1')

function Open-BcComparisonPackage {
    param([byte[]]$Bytes,[int]$MaxEntries,[int]$MaxEntryBytes,[long]$MaxTotalBytes)
    if($null -eq $Bytes){throw 'Original ZIP capture unavailable.'}
    $records=[CentralBC.Comparator.ZipIntegrity]::Inspect($Bytes,$MaxEntries,$MaxEntryBytes,$MaxTotalBytes)
    $stream=[IO.MemoryStream]::new($Bytes,$false)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read,$false)
        if($archive.Entries.Count -ne $records.Length){throw 'Native ZIP inventory disagrees with verified directory.'}
        $index=New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
        $paths=New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::OrdinalIgnoreCase)
        for($i=0;$i -lt $records.Length;$i++){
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
        [pscustomobject]@{archive=$archive;index=$index;paths=$paths}
    }catch{
        if($null -ne $archive){$archive.Dispose()}else{$stream.Dispose()}
        throw
    }
}
function Read-BcVerifiedPackageEntry {
    param($Entry,[int]$MaxEntryBytes)
    # Limit by the declared length as well as the configured per-entry cap.
    $memory=Copy-BcEntryToMemory -Entry $Entry.entry -MaxBytes ([Math]::Max(1,[Math]::Min([long]$MaxEntryBytes,$Entry.record.Length)))
    try{
        [byte[]]$bytes=$memory.ToArray()
        if($bytes.LongLength -ne $Entry.record.Length -or [CentralBC.Comparator.ZipIntegrity]::Crc($bytes) -ne $Entry.record.Crc32){
            throw 'ZIP entry length or CRC-32 mismatch.'
        }
        [pscustomobject]@{bytes=$bytes;size=$bytes.LongLength;sha256=[CentralBC.Comparator.ZipIntegrity]::Sha256($bytes)}
    }finally{$memory.Dispose()}
}
function Get-BcComparisonDefinition {
    param($Package,[string]$PhysicalName,[int]$MaxEntryBytes)
    $matches=@($Package.index.Keys | Where-Object {$_ -match '^Definition_[^/\\]+\.xml$'})
    if($matches.Count -eq 0){return [pscustomobject]@{status='NotRecognized';metadata=$null;document=$null;entry=$null;diagnostic=$null}}
    $read=Read-BcDefinitionPackage -Path $PhysicalName -Archive $Package.archive -MaxBytes ([Math]::Min($MaxEntryBytes,33554432)) -MaxCharacters 33554432
    if($read.diagnostics.status -ne 'Read'){
        return [pscustomobject]@{status='Inconclusive';metadata=$null;document=$null;entry=$read.package.definitionEntry;diagnostic=($read.diagnostics.errors -join '; ')}
    }
    [pscustomobject]@{status='Recognized';metadata=$read.definition;document=$read.document;entry=$read.package.definitionEntry;diagnostic=($read.diagnostics.warnings -join '; ')}
}
function Compare-BcCapturedPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Captured,
        [ValidateRange(1,10000)][int]$MaxEntries=2000,
        [ValidateRange(1,134217728)][int]$MaxEntryBytes=33554432,
        [ValidateRange(1,536870912)][long]$MaxTotalBytes=134217728,
        [ValidateRange(1,1000000)][int]$MaxLines=100000,
        [ValidateRange(1,16000000)][long]$MaxCells=4000000,
        [ValidateRange(1,1000000)][int]$MaxResultRows=200000,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None
    )
    $ErrorActionPreference='Stop'
    $left=$null;$right=$null
    $result=[ordered]@{contractVersion=1;status='Inconclusive';packageCondition='NotEstablished';diagnostic=$null;entries=@();definitionA=$null;definitionB=$null;xmlStructure=$null;pathConflicts=@()}
    try{
        $CancellationToken.ThrowIfCancellationRequested()
        if($Captured.Evidence.BinaryStatus -ne 'Different' -or -not [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($Captured.Evidence.RelativePath)){
            throw 'A divergent, observed ZIP pair is required.'
        }
        $left=Open-BcComparisonPackage $Captured.Left.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes
        $right=Open-BcComparisonPackage $Captured.Right.Bytes $MaxEntries $MaxEntryBytes $MaxTotalBytes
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
        $remaining=$MaxResultRows
        $different=$false;$analysisIncomplete=$false
        foreach($key in $ordered){
            $CancellationToken.ThrowIfCancellationRequested()
            $x=$null;$y=$null;$text=$null;$historyA=$null;$historyB=$null;$entryXml=$null
            if($left.index.ContainsKey($key)){$x=Read-BcVerifiedPackageEntry $left.index[$key] $MaxEntryBytes}
            if($right.index.ContainsKey($key)){$y=Read-BcVerifiedPackageEntry $right.index[$key] $MaxEntryBytes}
            $condition=if($null -eq $x){'OnlyB'}elseif($null -eq $y){'OnlyA'}elseif($x.size -eq $y.size -and $x.sha256 -ceq $y.sha256){'Equal'}else{'Different'}
            if($condition -ne 'Equal'){$different=$true}
            $contentKind=if($key.EndsWith('/')){'Directory'}else{[CentralBC.Comparator.ContentPolicy]::Kind($key)}
            $textStatus=if($contentKind -ceq 'BinaryImage'){'NotApplicableBinaryImage'}elseif($contentKind -ceq 'BinaryDocument'){'NotApplicableBinaryDocument'}else{'NotApplicable'}
            if($condition -eq 'Different' -and ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate($key) -or [CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($key))){
                $textPolicy=if([CentralBC.Comparator.ContentPolicy]::IsExtensionlessCandidate($key)){'ExtensionlessStrictDecodeCandidate'}else{'DeclaredTextExtension'}
                $comparison=[CentralBC.Comparator.TextComparison]::Compare($x.bytes,$y.bytes,$MaxEntryBytes,$MaxLines,$MaxCells,$CancellationToken)
                $textStatus=$comparison.Status
                if($textStatus -eq 'Inconclusive' -or ($null -ne $comparison.Diff -and $comparison.Diff.InlineStatus -ceq 'Inconclusive')){$analysisIncomplete=$true}
                if($null -ne $comparison.Diff -and $comparison.Diff.Rows.Length -gt $remaining){
                    $textStatus='Inconclusive';$analysisIncomplete=$true
                    $text=[pscustomobject]@{status='Inconclusive';diagnostic='Package result row budget exceeded.';rows=@()}
                }else{
                    if($null -ne $comparison.Diff){$remaining-=$comparison.Diff.Rows.Length}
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
            # Main Definition structure remains the shared reader's responsibility.
            if($condition -ceq 'Different' -and $role -cne 'MainXmlCandidate' -and [CentralBC.Comparator.ContentPolicy]::IsXmlCandidate($key)){
                $entryXml=Compare-BcCapturedXml -A $x.bytes -B $y.bytes
                if($entryXml.status -ceq 'Inconclusive'){$analysisIncomplete=$true}
                elseif($entryXml.differences.Count -gt $remaining){
                    $entryXml=[pscustomobject]@{status='Inconclusive';alignment='OrdinalChildPosition';differences=@();diagnostic='Package result row budget exceeded.'}
                    $analysisIncomplete=$true
                }else{$remaining-=$entryXml.differences.Count}
            }
            if($role -ceq 'HistoryRaw'){
                $historyA=Get-BcCapturedHistory -Bytes $(if($null -ne $x){,$x.bytes})
                $historyB=if($condition -ceq 'Equal'){$historyA}else{Get-BcCapturedHistory -Bytes $(if($null -ne $y){,$y.bytes})}
                if($historyA.status -cin @('PartialKnownFields','Inconclusive') -or $historyB.status -cin @('PartialKnownFields','Inconclusive')){$analysisIncomplete=$true}
            }
            $rows.Add([pscustomobject]@{path=$key;role=$role;contentKind=$contentKind;condition=$condition;sizeA=$(if($x){$x.size});sizeB=$(if($y){$y.size});sha256A=$(if($x){$x.sha256});sha256B=$(if($y){$y.sha256});textStatus=$textStatus;diff=$text;xmlStructure=$entryXml;historyA=$historyA;historyB=$historyB})
        }
        $CancellationToken.ThrowIfCancellationRequested()
        $result.entries=$rows.ToArray();$result.pathConflicts=$conflicts.ToArray()
        $result.packageCondition=if($different){'InternalContentDifferent'}else{'PackagingOnly'}
        $da=Get-BcComparisonDefinition $left $Captured.Evidence.RelativePath $MaxEntryBytes
        $db=Get-BcComparisonDefinition $right $Captured.Evidence.RelativePath $MaxEntryBytes
        foreach($side in @('A','B')){
            $d=if($side -eq 'A'){$da}else{$db}
            $result['definition'+$side]=[pscustomobject]@{status=$d.status;entry=$d.entry;metadata=$d.metadata;diagnostic=$d.diagnostic}
            if($d.status -eq 'Inconclusive'){$analysisIncomplete=$true}
        }
        if($da.status -eq 'Recognized' -and $db.status -eq 'Recognized' -and $da.entry -ceq $db.entry){
            # Both archives have independently verified identical bytes for this exact entry.
            # Reuse only the structural walk within this pair, never across source files or executions.
            $mainRow=$null
            foreach($entry in $result.entries){if($entry.path -ceq $da.entry){$mainRow=$entry;break}}
            if($null -ne $mainRow -and $mainRow.condition -ceq 'Equal'){
                $result.xmlStructure=Compare-BcXmlStructure $da.document $da.document
            }else{$result.xmlStructure=Compare-BcXmlStructure $da.document $db.document}
            if($result.xmlStructure.status -eq 'Inconclusive'){$analysisIncomplete=$true}
        }
        $result.status=if($analysisIncomplete){'Partial'}else{'ObservedInternalBytes'}
        if($analysisIncomplete){
            $reasons=New-Object 'System.Collections.Generic.List[string]'
            foreach($entry in $result.entries){
                if($reasons.Count -ge 8){break}
                if($entry.textStatus -ceq 'Inconclusive' -or $entry.diff.inlineStatus -ceq 'Inconclusive'){
                    $reason=@($entry.diff.diagnostic,$entry.diff.inlineDiagnostic | Where-Object {$_}) -join '; '
                    $reasons.Add($entry.path+': '+$(if($reason){$reason}else{'Text analysis incomplete.'}))
                }
                if($entry.xmlStructure.status -ceq 'Inconclusive'){$reasons.Add($entry.path+': '+$entry.xmlStructure.diagnostic)}
                foreach($side in @('A','B')){
                    $history=$entry.('history'+$side)
                    if($history.status -cin @('PartialKnownFields','Inconclusive')){$reasons.Add($entry.path+' ['+$side+']: '+$history.status+' — '+$history.diagnostic)}
                }
            }
            foreach($side in @('A','B')){
                $definition=$result['definition'+$side]
                if($definition.status -ceq 'Inconclusive'){$reasons.Add('Definition '+$side+': '+$definition.diagnostic)}
            }
            if($result.xmlStructure.status -ceq 'Inconclusive'){$reasons.Add('XML principal: '+$result.xmlStructure.diagnostic)}
            $result.diagnostic=if($reasons.Count){(@($reasons | Select-Object -First 8) -join '; ')}else{'Package analysis incomplete; inspect internal evidence.'}
        }
    }catch{
        $result.status=if($CancellationToken.IsCancellationRequested){'Cancelled'}else{'Inconclusive'};$result.packageCondition='NotEstablished';$result.diagnostic=$_.Exception.Message
        $result.entries=@();$result.pathConflicts=@();$result.definitionA=$null;$result.definitionB=$null;$result.xmlStructure=$null
    }finally{
        if($null -ne $left){$left.archive.Dispose()}
        if($null -ne $right){$right.archive.Dispose()}
    }
    [pscustomobject]$result
}
