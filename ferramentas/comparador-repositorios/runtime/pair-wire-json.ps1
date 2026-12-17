# Accelerate only explicit native wire fragments. PowerShell remains the
# serializer of the envelope and every unsupported shape. No new dependency.
function Get-BcNativeTypedSlot($Owner,[string]$Name,[string]$Kind,[type]$Type){
    if($null -eq $Owner){return}
    $value=$Owner.$Name
    if($null -ne $value -and $value -is [array] -and $value.Length -ge 256 -and $value.GetType().GetElementType() -eq $Type){
        [pscustomobject]@{owner=$Owner;name=$Name;kind=$Kind}
    }
}
function Get-BcNativeXmlDeltaSlot($Structure){
    if($null -ne $Structure -and $Structure.differences -is [CentralBC.Comparator.XmlObservedDifference[]] -and $Structure.differences.Length -ge 256){
        [pscustomobject]@{owner=$Structure;name='differences';kind='XmlDelta'}
    }
    if($Structure){
        Get-BcNativeTypedSlot $Structure.xmlComments 'A' 'XmlComments' ([CentralBC.Comparator.XmlObservedComment])
        Get-BcNativeTypedSlot $Structure.xmlComments 'B' 'XmlComments' ([CentralBC.Comparator.XmlObservedComment])
    }
}
function Get-BcNativeJsonSlots($Package,[bool]$LiteralOnly=$false){
    if($null -eq $Package){return}
    if(-not $LiteralOnly){
    Get-BcNativeXmlDeltaSlot $Package.xmlStructure
    foreach($side in @('A','B')){
        $d=$Package.('definition'+$side)
        if($null -ne $d -and $d.inventory -is [CentralBC.Comparator.DefinitionInventory] -and ($d.inventory.uuidDeclarations.Length+$d.inventory.uuidReferences.Length) -ge 256){
            [pscustomobject]@{owner=$d;name='inventory';kind='UuidInventory'}
        }
        if($null -ne $d -and $d.independentNodes -is [CentralBC.Comparator.XmlInventoryRecord[]] -and $d.independentNodes.Length -ge 256){
            [pscustomobject]@{owner=$d;name='independentNodes';kind='Inventory'}
        }
    }
    }
    foreach($e in $Package.entries){
        if($null -eq $e){continue}
        foreach($name in @('historyA','historyB')){
            $h=$e.$name
            if($h -is [Collections.Specialized.OrderedDictionary] -and $h.records -is [object[]] -and $h.records.Length -ge 256){
                [pscustomobject]@{owner=$e;name=$name;kind='History'}
            }
        }
        # Package text rows originate from the native exact text motor.
        if($e.diff -and $e.diff.rows.Count -ge 256){
            $typed=$true
            if($e.diff.rows -isnot [CentralBC.Comparator.DiffRow[]]){foreach($row in $e.diff.rows){if($row -isnot [CentralBC.Comparator.DiffRow]){$typed=$false;break}}}
            if($typed){[pscustomobject]@{owner=$e.diff;name='rows';kind='DiffRows'}}
        }
        if(-not $LiteralOnly){Get-BcNativeXmlDeltaSlot $e.xmlStructure}
        Get-BcNativeJsonSlots $e.nestedPackage $LiteralOnly
    }
}
function Test-BcNativeJsonHost {
    # A per-runspace qualification, including Json.NET's host-specific escapes.
    if($null -eq (Get-Variable -Name BcNativeJsonQualified -Scope Script -ErrorAction SilentlyContinue)){
        $script:BcNativeJsonQualified=$false;$script:BcNativeJsonHostReason='HostProbeFailed'
        try{
            $controls=-join @(0..31 | ForEach-Object {[char]$_})
            $literal=$controls+[char]0x85+[char]0x2028+[char]0x2029+[char]0x00E9+[char]::ConvertFromUtf32(0x1F600)+'"\/<>&'
            $map=[Collections.Specialized.OrderedDictionary]::new()
            $map.Add('null',$null);$map.Add('empty','');$map.Add('emptyArray',[object[]]@())
            $map.Add('one',[object[]]@($literal));$map.Add('bool',$true);$map.Add('number',[long]9223372036854775807)
            $reference=ConvertTo-Json -InputObject $map -Depth 100 -Compress -WarningAction Stop
            $t='Newtonsoft.Json.JsonConvert' -as [type]
            if($t){
                $script:BcNativeJsonQualified=($reference -ceq $t::SerializeObject($map))
                $script:BcNativeJsonHostReason=if($script:BcNativeJsonQualified){'HostQualified'}else{'HostWireMismatch'}
            }else{$script:BcNativeJsonHostReason='HostSerializerUnavailable'}
        }catch{$script:BcNativeJsonQualified=$false;$script:BcNativeJsonHostReason='HostProbeFailed'}
        $script:BcNativeJsonKinds=@{}
    }
    return $script:BcNativeJsonQualified
}
function Get-BcLiteralJsonProfile {
    if($null -eq (Get-Variable -Name BcLiteralJsonProbed -Scope Script -ErrorAction SilentlyContinue)){
        $script:BcLiteralJsonProbed=$true;$script:BcLiteralJsonProfile=$null
        try{
            $probe=[CentralBC.Comparator.LiteralJsonWire]::Probe()
            $reference=ConvertTo-Json -InputObject $probe -Depth 100 -Compress -WarningAction Stop
            $script:BcLiteralJsonProfile=[CentralBC.Comparator.LiteralJsonWire]::Qualify($reference)
            if($script:BcLiteralJsonProfile){
                # Validate escaping in actual maps, including markup, controls,
                # non-ASCII and integer/null/array distinctions, not just a string.
                $map=[Collections.Specialized.OrderedDictionary]::new()
                $map.Add('literal',('</script>"\&'+[char]0x00e9+[char]0x2028+[char]0))
                $map.Add('null',$null);$map.Add('array',[object[]]@('x',$null,1,$true));$map.Add('empty',[object[]]@())
                $writer=[CentralBC.Comparator.BoundedJsonTextWriter]::new(65536,[Threading.CancellationToken]::None)
                try{
                    if(-not $script:BcLiteralJsonProfile.TryWrite($writer,$map,[Threading.CancellationToken]::None) -or $writer.ToString() -cne (ConvertTo-Json -InputObject $map -Depth 100 -Compress -WarningAction Stop)){$script:BcLiteralJsonProfile=$null}
                }finally{$writer.Dispose()}
            }
        }catch{$script:BcLiteralJsonProfile=$null}
    }
    return $script:BcLiteralJsonProfile
}
function ConvertTo-BcPairWireJson {
    param($Pair,[Threading.CancellationToken]$Token,[switch]$ReferenceOnly)
    $Token.ThrowIfCancellationRequested()
    $slots=@()
    # Avoid traversing large payloads on a host known to require reference JSON.
    $nativeEnabled=(-not $ReferenceOnly -and (Test-BcNativeJsonHost))
    if($nativeEnabled){
        $slots=@(Get-BcNativeXmlDeltaSlot $Pair.xmlStructure)
        if($Pair.file -is [CentralBC.Comparator.PairEvidence] -and $Pair.file.Diff.Rows.Length -ge 256){
            $slots+=@([pscustomobject]@{owner=$Pair;name='file';kind='FileDiff'})
        }
        if($null -ne $Pair.package){$slots+=@(Get-BcNativeJsonSlots $Pair.package)}
    }
    if($nativeEnabled -and $null -ne $Pair.exclusiveFile.packagePreview){
        $slots+=@(Get-BcNativeJsonSlots $Pair.exclusiveFile.packagePreview)
    }
    $literalProfile=$null
    if(-not $ReferenceOnly -and -not $nativeEnabled){
        if($null -ne $Pair.package){$slots+=@(Get-BcNativeJsonSlots $Pair.package $true)}
        if($null -ne $Pair.exclusiveFile.packagePreview){$slots+=@(Get-BcNativeJsonSlots $Pair.exclusiveFile.packagePreview $true)}
        if($slots.Count -gt 0){
            $literalProfile=Get-BcLiteralJsonProfile
            if($null -eq $literalProfile){$slots=@()}
        }
    }
    if($slots.Count -eq 0){
        $outcome=if($ReferenceOnly){'ReferenceRequested'}elseif(-not $nativeEnabled){$script:BcNativeJsonHostReason}else{'NoEligibleFragments'}
        return [pscustomobject]@{json=(ConvertTo-Json -InputObject $Pair -Depth 100 -Compress -WarningAction Stop);nativeFragments=0;nativeChars=[long]0;nativeOutcome=$outcome}
    }
    $serializerType='Newtonsoft.Json.JsonSerializer' -as [type]
    if(-not $serializerType -and $null -eq $literalProfile){
        return [pscustomobject]@{json=(ConvertTo-Json -InputObject $Pair -Depth 100 -Compress -WarningAction Stop);nativeFragments=0;nativeChars=[long]0;nativeOutcome='HostSerializerUnavailable'}
    }
    $serializer=if($nativeEnabled){$serializerType::CreateDefault()}else{$null}
    $prefix='BCWIRE'+[guid]::NewGuid().ToString('N')+'_'
    $parts=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $restore=New-Object 'System.Collections.Generic.List[object]'
    # Reuse a fragment only within this Pair and only for the same reference.
    $cache=New-Object 'System.Collections.Generic.List[object]'
    $skipped=New-Object 'System.Collections.Generic.List[object]'
    [long]$chars=0;$candidate=$null;$fallback=$false
    try{
        foreach($slot in $slots){
            $Token.ThrowIfCancellationRequested()
            if($script:BcNativeJsonKinds.ContainsKey($slot.kind) -and -not $script:BcNativeJsonKinds[$slot.kind]){continue}
            $value=$slot.owner.($slot.name)
            if($chars -ge 16777216){break}
            $alreadySkipped=$false
            foreach($failed in $skipped){if($failed.kind -ceq $slot.kind -and [object]::ReferenceEquals($failed.value,$value)){$alreadySkipped=$true;break}}
            if($alreadySkipped){continue}
            $raw=$null
            foreach($cached in $cache){
                if($cached.kind -ceq $slot.kind -and [object]::ReferenceEquals($cached.value,$value)){$raw=$cached.json;break}
            }
            $fresh=$null -eq $raw
            if($fresh){
                $writer=[CentralBC.Comparator.BoundedJsonTextWriter]::new([int](16777216-$chars),$Token)
                try{
                    $nativeValue=$value.PSObject.BaseObject
                    if($slot.kind -ceq 'DiffRows'){$nativeValue=[CentralBC.Comparator.DiffRow[]]$value}
                    if($null -ne $literalProfile){
                        if(-not $literalProfile.TryWrite($writer,$nativeValue,$Token)){$skipped.Add([pscustomobject]@{kind=$slot.kind;value=$value});continue}
                    }else{$serializer.Serialize($writer,$nativeValue)}
                    $raw=$writer.ToString()
                }catch{
                    $Token.ThrowIfCancellationRequested()
                    if($writer.LimitExceeded){$skipped.Add([pscustomobject]@{kind=$slot.kind;value=$value});continue}
                    throw
                }finally{$writer.Dispose()}
            }
            # First actual fragment of each known native type must also match
            # its reference wire exactly before enabling that type in this runspace.
            if(-not $script:BcNativeJsonKinds.ContainsKey($slot.kind)){
                $reference=ConvertTo-Json -InputObject $value -Depth 100 -Compress -WarningAction Stop
                $script:BcNativeJsonKinds[$slot.kind]=($raw -ceq $reference)
                $reference=$null
            }
            if(-not $script:BcNativeJsonKinds[$slot.kind]){continue}
            # Bound retained fragment strings independently; never increase quotas.
            if($chars+$raw.Length -gt 16777216){continue}
            if($fresh){$cache.Add([pscustomobject]@{kind=$slot.kind;value=$value;json=$raw})}
            $marker=$prefix+$restore.Count
            $restore.Add([pscustomobject]@{owner=$slot.owner;name=$slot.name;value=$value})
            $parts.Add($marker,$raw);$chars+=$raw.Length
            $slot.owner.($slot.name)=$marker
        }
        if($restore.Count -gt 0){
            $Token.ThrowIfCancellationRequested()
            $envelope=ConvertTo-Json -InputObject $Pair -Depth 100 -Compress -WarningAction Stop
            $matches=[regex]::Matches($envelope,('"'+$prefix+'[0-9]+"'))
            if($matches.Count -ne $parts.Count){throw 'Native wire marker count mismatch.'}
            $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            $builder=[Text.StringBuilder]::new();$offset=0
            foreach($match in $matches){
                $Token.ThrowIfCancellationRequested()
                $key=$match.Value.Substring(1,$match.Length-2)
                if(-not $parts.ContainsKey($key) -or -not $seen.Add($key)){throw 'Native wire marker identity mismatch.'}
                [void]$builder.Append($envelope,$offset,$match.Index-$offset)
                [void]$builder.Append($parts[$key]);$offset=$match.Index+$match.Length
            }
            [void]$builder.Append($envelope,$offset,$envelope.Length-$offset)
            $candidate=$builder.ToString()
        }
    }catch{
        $Token.ThrowIfCancellationRequested()
        $cause=$_.Exception
        while($null -ne $cause){if($cause -is [OutOfMemoryException]){throw};$cause=$cause.InnerException}
        $fallback=$true
    }finally{
        foreach($item in $restore){$item.owner.($item.name)=$item.value}
    }
    $Token.ThrowIfCancellationRequested()
    if(-not $fallback -and $null -ne $candidate){
        return [pscustomobject]@{json=$candidate;nativeFragments=$parts.Count;nativeChars=$chars;nativeOutcome=$(if($literalProfile){'LiteralFragments'}else{'NativeFragments'})}
    }
    $parts.Clear();$cache.Clear();$candidate=$null;$builder=$null;$envelope=$null;$raw=$null
    $outcome=if($fallback){'ReferenceAfterFragmentError'}else{'NoQualifiedFragmentOrBudget'}
    [pscustomobject]@{json=(ConvertTo-Json -InputObject $Pair -Depth 100 -Compress -WarningAction Stop);nativeFragments=0;nativeChars=[long]0;nativeOutcome=$outcome}
}

# Incremental wire for disk-backed sessions. Container traversal retains the
# existing host's scalar/leaf representation. Never concatenate the Pair JSON.
# Compound native shapes are explicitly enumerated; other native objects use
# the host reference serializer (inventory metadata, scalar rows, etc.).
# A leaf reference is bounded by its own value; large scalar strings can use
# the host-qualified escape table without allocating a second complete string.
function Test-BcStreamJsonChild($Value){
    if($null -eq $Value){return $false}
    if($Value -is [string]){return ($Value.Length -gt 65536)}
    if($Value -is [Collections.IDictionary] -or $Value -is [array] -or $Value -is [Collections.IList]){return $true}
    $base=$Value.PSObject.BaseObject
    return ($base -is [System.Management.Automation.PSCustomObject] -or
        $base -is [CentralBC.Comparator.PairEvidence] -or $base -is [CentralBC.Comparator.DiffResult] -or
        $base -is [CentralBC.Comparator.DefinitionInventory] -or $base -is [CentralBC.Comparator.LiteralPairPreview] -or
        $base -is [CentralBC.Comparator.TextEvidence] -or $base -is [CentralBC.Comparator.DiffRow] -or
        $base -is [CentralBC.Comparator.XmlObservedDifference] -or $base -is [CentralBC.Comparator.XmlInventoryRecord] -or
        $base -is [CentralBC.Comparator.XmlObservedNode] -or $base -is [CentralBC.Comparator.XmlObservedComment] -or
        $base -is [CentralBC.Comparator.UuidOccurrence] -or $base -is [CentralBC.Comparator.RasterPreview])
}
function Get-BcStreamJsonProfile {
    if($null -eq (Get-Variable -Name BcStreamJsonProbed -Scope Script -ErrorAction SilentlyContinue)){
        $script:BcStreamJsonProbed=$true
        $script:BcStreamJsonProfile=Get-BcLiteralJsonProfile
        $script:BcStreamJsonSupplementary=$false
        if($script:BcStreamJsonProfile){
            $sample=[char]::ConvertFromUtf32(0x1f600)
            $script:BcStreamJsonSupplementary=((ConvertTo-Json -InputObject $sample -Compress -WarningAction Stop) -ceq ('"'+$sample+'"'))
        }
    }
    return $script:BcStreamJsonProfile
}
# Qualify each explicit native row shape against a small real sample.
# No reference serialization of an entire dense array is attempted.
function TryWrite-BcNativeStreamArray {
    param([array]$Value,[IO.TextWriter]$Writer,[Threading.CancellationToken]$Token,[switch]$ElementsOnly)
    if($Value.Length -lt 64 -or $Value.Rank -ne 1){return $false}
    $kind=$Value.GetType().GetElementType().FullName
    if($kind -ceq 'System.Object'){
        if($Value[0] -isnot [Collections.Specialized.OrderedDictionary]){return $false}
        $kind='OrderedHistoryRecords'
    }elseif($kind -cnotin @('CentralBC.Comparator.DiffRow','CentralBC.Comparator.XmlObservedDifference','CentralBC.Comparator.XmlInventoryRecord','CentralBC.Comparator.XmlObservedComment','CentralBC.Comparator.UuidOccurrence')){return $false}
    $profile=Get-BcStreamJsonProfile
    if(-not $profile){return $false}
    if($null -eq (Get-Variable -Name BcStreamNativeKinds -Scope Script -ErrorAction SilentlyContinue)){$script:BcStreamNativeKinds=@{}}
    if(-not $script:BcStreamNativeKinds.ContainsKey($kind)){
        # A bounded writer rejects huge individual rows before host comparison.
        for($i=0;$i -lt [Math]::Min(4,$Value.Length);$i++){
            if($null -eq $Value[$i]){continue}
            $probe=[CentralBC.Comparator.BoundedJsonTextWriter]::new(65536,$Token)
            try{
                [object[]]$sample=@($Value[$i])
                if(-not $profile.TryWriteStreamingValue($probe,$sample,$script:BcStreamJsonSupplementary,$Token)){continue}
                $expected=ConvertTo-Json -InputObject $sample -Depth 100 -Compress -WarningAction Stop
                $script:BcStreamNativeKinds[$kind]=($expected -ceq $probe.ToString())
                break
            }catch{
                $Token.ThrowIfCancellationRequested()
                if(-not $probe.LimitExceeded){throw}
            }finally{$probe.Dispose()}
        }
    }
    if(-not $script:BcStreamNativeKinds[$kind]){return $false}
    $written=if($ElementsOnly){$profile.TryWriteStreamingArrayElements($Writer,$Value,$script:BcStreamJsonSupplementary,$Token)}else{$profile.TryWriteStreamingValue($Writer,$Value.PSObject.BaseObject,$script:BcStreamJsonSupplementary,$Token)}
    if($written -and $Writer -is [CentralBC.Comparator.EvidenceJsonSpool]){$Writer.RecordNativeArray($Value.Length)}
    return $written
}
# The shallow envelope goes through the host itself. In particular PS 5.1
# distinguishes AutomationNull in a nested note property from explicit null.
# Do not recreate scalar properties or coerce them in a recursive projection.
function Write-BcStreamJsonContainer {
    param($Value,[IO.TextWriter]$Writer,[Threading.CancellationToken]$Token,[int]$Depth,$SegmentPath)
    $map=$Value -is [Collections.IDictionary]
    $prefix='BCSTREAM'+[guid]::NewGuid().ToString('N')+'_'
    $slots=[Collections.Generic.List[object]]::new()
    try{
        $keys=if($map){@($Value.Keys)}else{@($Value.PSObject.Properties.Name)}
        foreach($key in $keys){
            $Token.ThrowIfCancellationRequested()
            if($map){$child=$Value[$key]}else{$child=$Value.PSObject.Properties[$key].Value}
            if(-not (Test-BcStreamJsonChild $child)){continue}
            $marker=$prefix+$slots.Count
            $slots.Add([pscustomobject]@{key=$key;value=$child;marker=$marker})
            if($map){$Value[$key]=$marker}else{$Value.PSObject.Properties[$key].Value=$marker}
        }
        $envelope=ConvertTo-Json -InputObject $Value -Depth ([Math]::Max(1,100-$Depth)) -Compress -WarningAction Stop
    }finally{
        foreach($slot in $slots){
            if($map){$Value[$slot.key]=$slot.value}else{$Value.PSObject.Properties[$slot.key].Value=$slot.value}
        }
    }
    if($slots.Count -eq 0){$Writer.Write([string]$envelope);return}
    $matches=[regex]::Matches($envelope,('"'+$prefix+'[0-9]+"'))
    if($matches.Count -ne $slots.Count){throw 'Incremental JSON marker count mismatch.'}
    $seen=[Collections.Generic.HashSet[int]]::new();$offset=0
    foreach($match in $matches){
        $Token.ThrowIfCancellationRequested()
        $index=[int]$match.Value.Substring($prefix.Length+1,$match.Length-$prefix.Length-2)
        if($index -lt 0 -or $index -ge $slots.Count -or -not $seen.Add($index)){throw 'Incremental JSON marker identity mismatch.'}
        if($match.Index -gt $offset){$Writer.Write($envelope.Substring($offset,$match.Index-$offset))}
        $childPath=Get-BcStreamSegmentPath $SegmentPath ([string]$slots[$index].key)
        Write-BcStreamJsonValue -Value $slots[$index].value -Writer $Writer -Token $Token -Depth ($Depth+1) -SegmentPath $childPath
        $offset=$match.Index+$match.Length
    }
    if($offset -lt $envelope.Length){$Writer.Write($envelope.Substring($offset))}
}
# On Windows PowerShell the native writer may not qualify. Batch the
# existing host serializer instead of invoking it per property/per row.
# The explicit native schema bounds the worst-case escaped size first.
function TryWrite-BcHostStreamArray {
    param([array]$Value,[IO.TextWriter]$Writer,[Threading.CancellationToken]$Token,[int]$Depth)
    if(-not [CentralBC.Comparator.LiteralJsonWire]::CanSerializeHostBatch($Value,2097152,$Token)){return $false}
    $json=ConvertTo-Json -InputObject $Value -Depth ([Math]::Max(1,100-$Depth)) -Compress -WarningAction Stop
    $Token.ThrowIfCancellationRequested()
    if($json.Length -gt 2097152 -or $json.Length -lt 2 -or $json[0] -ne '[' -or $json[$json.Length-1] -ne ']'){return $false}
    $Writer.Write($json.Substring(1,$json.Length-2))
    if($Writer -is [CentralBC.Comparator.EvidenceJsonSpool]){$Writer.RecordHostBatch($Value.Length,$json.Length-2)}
    return $true
}
function Write-BcBoundedHostArrayElements {
    param([array]$Value,[IO.TextWriter]$Writer,[Threading.CancellationToken]$Token,[int]$Depth)
    if($Value.Length -eq 0){return}
    if(TryWrite-BcHostStreamArray $Value $Writer $Token $Depth){return}
    if($Value.Length -eq 1){
        if($Writer -is [CentralBC.Comparator.EvidenceJsonSpool]){$Writer.RecordHostSingleFallback()}
        Write-BcStreamJsonValue -Value $Value[0] -Writer $Writer -Token $Token -Depth ($Depth+1)
        return
    }
    $left=[int][Math]::Floor($Value.Length/2)
    $right=$Value.Length-$left
    $type=$Value.GetType().GetElementType()
    $part=[Array]::CreateInstance($type,$left)
    [Array]::Copy($Value,0,$part,0,$left)
    Write-BcBoundedHostArrayElements $part $Writer $Token $Depth
    $Writer.Write(',')
    $part=[Array]::CreateInstance($type,$right)
    [Array]::Copy($Value,$left,$part,0,$right)
    Write-BcBoundedHostArrayElements $part $Writer $Token $Depth
}
# Chunk only arrays with a known evidence schema. No per-row index.
function Test-BcSupplementaryArrayPath($Path){
    return ($Path -and $Path -cmatch '/(?:independentNodes|inventory/uuidDeclarations|inventory/uuidReferences|xmlStructure/differences|xmlComments/[AB]|history[AB]/records)$')
}
function Test-BcTextDiffArrayPath($Path){
    return ($Path -and ($Path -ceq '/file/Diff/Rows' -or $Path -cmatch '/entries/[0-9]+/diff/rows
    return ((Test-BcSupplementaryArrayPath $Path) -or (Test-BcTextDiffArrayPath $Path))
}
function Write-BcPagedArray {
    param([array]$Value,[CentralBC.Comparator.EvidenceJsonSpool]$Writer,[Threading.CancellationToken]$Token,[int]$Depth,[string]$Path)
    $Writer.Write('[')
    for($offset=0;$offset -lt $Value.Length;$offset+=256){
        $Token.ThrowIfCancellationRequested()
        if($offset -gt 0){$Writer.Write(',')}
        $start=$Writer.BeginSegment()
        $count=[Math]::Min(256,$Value.Length-$offset)
        $chunk=[Array]::CreateInstance($Value.GetType().GetElementType(),$count)
        [Array]::Copy($Value,$offset,$chunk,0,$count)
        if(-not (TryWrite-BcNativeStreamArray $chunk $Writer $Token -ElementsOnly)){
            if([CentralBC.Comparator.LiteralJsonWire]::IsHostBatchShape($chunk)){
                Write-BcBoundedHostArrayElements $chunk $Writer $Token $Depth
            }else{
                for($i=0;$i -lt $count;$i++){
                    if($i -gt 0){$Writer.Write(',')}
                    Write-BcStreamJsonValue -Value $chunk[$i] -Writer $Writer -Token $Token -Depth ($Depth+1)
                }
            }
        }
        $key=$Path+'/@'+[string][int]($offset/256)
        $Writer.EndSegment($key,$start)
    }
    $Writer.Write(']')
}
function Write-BcStreamJsonCore {
    param($Value,[IO.TextWriter]$Writer,[Threading.CancellationToken]$Token,[int]$Depth=0,$SegmentPath)
    $Token.ThrowIfCancellationRequested()
    if($Depth -gt 100){throw 'Evidence JSON depth exceeds the supported contract.'}
    if($null -eq $Value){$Writer.Write('null');return}
    if($Value -is [string]){
        $profile=Get-BcStreamJsonProfile
        if($profile -and $profile.TryWriteStreamingString($Writer,$Value,$script:BcStreamJsonSupplementary,$Token)){return}
    }
    if($Value -is [Collections.IDictionary] -or $Value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]){
        Write-BcStreamJsonContainer $Value $Writer $Token $Depth $SegmentPath;return
    }
    if($Value -is [array] -or $Value -is [Collections.IList]){
        if($Value -is [array] -and $Writer -is [CentralBC.Comparator.EvidenceJsonSpool] -and (Test-BcPagedArrayPath $SegmentPath)){
            Write-BcPagedArray $Value $Writer $Token $Depth $SegmentPath;return
        }
        if($Value -is [array] -and (TryWrite-BcNativeStreamArray $Value $Writer $Token)){return}
        if($Value -is [array] -and [CentralBC.Comparator.LiteralJsonWire]::IsHostBatchShape($Value)){
            $Writer.Write('[')
            for($offset=0;$offset -lt $Value.Length;$offset+=256){
                $Token.ThrowIfCancellationRequested()
                if($offset -gt 0){$Writer.Write(',')}
                $count=[Math]::Min(256,$Value.Length-$offset)
                $chunk=[Array]::CreateInstance($Value.GetType().GetElementType(),$count)
                [Array]::Copy($Value,$offset,$chunk,0,$count)
                Write-BcBoundedHostArrayElements $chunk $Writer $Token $Depth
            }
            $Writer.Write(']');return
        }
        $Writer.Write('[');$first=$true;$ordinal=0
        $isMembers=$SegmentPath -and $SegmentPath.EndsWith('/entries',[StringComparison]::Ordinal)
        foreach($entry in $Value){
            if(-not $first){$Writer.Write(',')};$first=$false
            $childPath=if($isMembers){$SegmentPath+'/'+$ordinal}else{$null}
            Write-BcStreamJsonValue -Value $entry -Writer $Writer -Token $Token -Depth ($Depth+1) -SegmentPath $childPath
            $ordinal++
        }
        $Writer.Write(']');return
    }
    if(Test-BcStreamJsonChild $Value){
        if($Value -isnot [string]){
            $Writer.Write('{');$first=$true
            foreach($property in $Value.PSObject.Properties){
                if(-not $first){$Writer.Write(',')};$first=$false
                $Writer.Write([string](ConvertTo-Json -InputObject $property.Name -Compress -WarningAction Stop));$Writer.Write(':')
                $childPath=Get-BcStreamSegmentPath $SegmentPath $property.Name
                Write-BcStreamJsonValue -Value $property.Value -Writer $Writer -Token $Token -Depth ($Depth+1) -SegmentPath $childPath
            }
            $Writer.Write('}');return
        }
    }
    $Writer.Write([string](ConvertTo-Json -InputObject $Value -Depth ([Math]::Max(1,100-$Depth)) -Compress -WarningAction Stop))
}
# Index only known structures; dense arrays do not generate per-line metadata.
function Get-BcStreamSegmentPath($Parent,[string]$Key){
    if($null -eq $Parent){return $null}
    if($Parent -ceq '' -or $Parent -match '/entries/[0-9]+$' -or
       $Parent -match '/(?:package|packagePreview|nestedPackage|file|exclusiveFile|definitionA|definitionB|diff|Diff|xmlStructure|workbook|workbookPreview|inventory|historyA|historyB|xmlComments)$'){
        if($Key -cin @('A','B') -and $Parent -cnotmatch '/xmlComments$'){return $null}
        if($Key -cin @('package','packagePreview','nestedPackage','file','exclusiveFile','definitionA','definitionB','entries','diff','Diff','xmlStructure','historyA','historyB','workbook','workbookPreview','literalPreview','LiteralPreview','preview','imagePreview','inventory','independentNodes','differences','rows','Rows','contentRows','xmlComments','uuidDeclarations','uuidReferences','records','A','B')){
            return $Parent+'/'+$Key
        }
    }
    return $null
}
function Write-BcStreamJsonValue {
    param($Value,[IO.TextWriter]$Writer,[Threading.CancellationToken]$Token,[int]$Depth=0,$SegmentPath=$null)
    $indexed=$Writer -is [CentralBC.Comparator.EvidenceJsonSpool] -and -not [string]::IsNullOrEmpty($SegmentPath)
    if($indexed){$start=$Writer.BeginSegment()}
    Write-BcStreamJsonCore -Value $Value -Writer $Writer -Token $Token -Depth $Depth -SegmentPath $SegmentPath
    if($indexed){
        $Writer.EndSegment($SegmentPath,$start)
        if($Value -is [array] -and (Test-BcPagedArrayPath $SegmentPath)){
            $Writer.SetArraySegmentInfo($SegmentPath,$Value.Length,[int][Math]::Ceiling($Value.Length/256.0),[bool](Test-BcSupplementaryArrayPath $SegmentPath))
        }
        # Standalone and member text diffs are deferred; workbook/structural
        # views retain their existing contracts. Reviewability comes from the
        # actual rows, never inferred from the binary condition.
        if((Test-BcTextDiffArrayPath $SegmentPath) -and $Value -is [array]){
            $reviewable=$false
            foreach($line in $Value){if($null -ne $line -and $line.Kind -cne 'Equal'){$reviewable=$true;break}}
            $Writer.SetDiffSegmentInfo($SegmentPath,$Value.Length,$reviewable)
        }
    }
}
function New-BcPairWireSpool {
    param($Pair,[Threading.CancellationToken]$Token,$SpoolContext)
    $Token.ThrowIfCancellationRequested()
    $backing=$null;$spool=$null;$keep=$false
    try{
        $backing=[CentralBC.Comparator.TemporaryWorkspace]::Open($SpoolContext.A,$SpoolContext.B,$SpoolContext.Directory,$SpoolContext.IdentityA,$SpoolContext.IdentityB)
        $spool=[CentralBC.Comparator.EvidenceJsonSpool]::new($backing,$Token);$backing=$null
        Write-BcStreamJsonValue -Value $Pair -Writer $spool -Token $Token -SegmentPath ''
        $spool.Complete();$keep=$true
        return ,$spool
    }finally{
        if(-not $keep -and $null -ne $spool){$spool.Dispose()}
        if($null -ne $backing){$backing.Dispose()}
    }
}
))
}
function Test-BcPagedArrayPath($Path){
    return ((Test-BcSupplementaryArrayPath $Path) -or ($Path -and $Path -cmatch '/entries/[0-9]+/diff/rows$'))
}
function Write-BcPagedArray {
    param([array]$Value,[CentralBC.Comparator.EvidenceJsonSpool]$Writer,[Threading.CancellationToken]$Token,[int]$Depth,[string]$Path)
    $Writer.Write('[')
    for($offset=0;$offset -lt $Value.Length;$offset+=256){
        $Token.ThrowIfCancellationRequested()
        if($offset -gt 0){$Writer.Write(',')}
        $start=$Writer.BeginSegment()
        $count=[Math]::Min(256,$Value.Length-$offset)
        $chunk=[Array]::CreateInstance($Value.GetType().GetElementType(),$count)
        [Array]::Copy($Value,$offset,$chunk,0,$count)
        if(-not (TryWrite-BcNativeStreamArray $chunk $Writer $Token -ElementsOnly)){
            if([CentralBC.Comparator.LiteralJsonWire]::IsHostBatchShape($chunk)){
                Write-BcBoundedHostArrayElements $chunk $Writer $Token $Depth
            }else{
                for($i=0;$i -lt $count;$i++){
                    if($i -gt 0){$Writer.Write(',')}
                    Write-BcStreamJsonValue -Value $chunk[$i] -Writer $Writer -Token $Token -Depth ($Depth+1)
                }
            }
        }
        $key=$Path+'/@'+[string][int]($offset/256)
        $Writer.EndSegment($key,$start)
    }
    $Writer.Write(']')
}
function Write-BcStreamJsonCore {
    param($Value,[IO.TextWriter]$Writer,[Threading.CancellationToken]$Token,[int]$Depth=0,$SegmentPath)
    $Token.ThrowIfCancellationRequested()
    if($Depth -gt 100){throw 'Evidence JSON depth exceeds the supported contract.'}
    if($null -eq $Value){$Writer.Write('null');return}
    if($Value -is [string]){
        $profile=Get-BcStreamJsonProfile
        if($profile -and $profile.TryWriteStreamingString($Writer,$Value,$script:BcStreamJsonSupplementary,$Token)){return}
    }
    if($Value -is [Collections.IDictionary] -or $Value.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]){
        Write-BcStreamJsonContainer $Value $Writer $Token $Depth $SegmentPath;return
    }
    if($Value -is [array] -or $Value -is [Collections.IList]){
        if($Value -is [array] -and $Writer -is [CentralBC.Comparator.EvidenceJsonSpool] -and (Test-BcPagedArrayPath $SegmentPath)){
            Write-BcPagedArray $Value $Writer $Token $Depth $SegmentPath;return
        }
        if($Value -is [array] -and (TryWrite-BcNativeStreamArray $Value $Writer $Token)){return}
        if($Value -is [array] -and [CentralBC.Comparator.LiteralJsonWire]::IsHostBatchShape($Value)){
            $Writer.Write('[')
            for($offset=0;$offset -lt $Value.Length;$offset+=256){
                $Token.ThrowIfCancellationRequested()
                if($offset -gt 0){$Writer.Write(',')}
                $count=[Math]::Min(256,$Value.Length-$offset)
                $chunk=[Array]::CreateInstance($Value.GetType().GetElementType(),$count)
                [Array]::Copy($Value,$offset,$chunk,0,$count)
                Write-BcBoundedHostArrayElements $chunk $Writer $Token $Depth
            }
            $Writer.Write(']');return
        }
        $Writer.Write('[');$first=$true;$ordinal=0
        $isMembers=$SegmentPath -and $SegmentPath.EndsWith('/entries',[StringComparison]::Ordinal)
        foreach($entry in $Value){
            if(-not $first){$Writer.Write(',')};$first=$false
            $childPath=if($isMembers){$SegmentPath+'/'+$ordinal}else{$null}
            Write-BcStreamJsonValue -Value $entry -Writer $Writer -Token $Token -Depth ($Depth+1) -SegmentPath $childPath
            $ordinal++
        }
        $Writer.Write(']');return
    }
    if(Test-BcStreamJsonChild $Value){
        if($Value -isnot [string]){
            $Writer.Write('{');$first=$true
            foreach($property in $Value.PSObject.Properties){
                if(-not $first){$Writer.Write(',')};$first=$false
                $Writer.Write([string](ConvertTo-Json -InputObject $property.Name -Compress -WarningAction Stop));$Writer.Write(':')
                $childPath=Get-BcStreamSegmentPath $SegmentPath $property.Name
                Write-BcStreamJsonValue -Value $property.Value -Writer $Writer -Token $Token -Depth ($Depth+1) -SegmentPath $childPath
            }
            $Writer.Write('}');return
        }
    }
    $Writer.Write([string](ConvertTo-Json -InputObject $Value -Depth ([Math]::Max(1,100-$Depth)) -Compress -WarningAction Stop))
}
# Index only known structures; dense arrays do not generate per-line metadata.
function Get-BcStreamSegmentPath($Parent,[string]$Key){
    if($null -eq $Parent){return $null}
    if($Parent -ceq '' -or $Parent -match '/entries/[0-9]+$' -or
       $Parent -match '/(?:package|packagePreview|nestedPackage|file|exclusiveFile|definitionA|definitionB|diff|Diff|xmlStructure|workbook|workbookPreview|inventory|historyA|historyB|xmlComments)$'){
        if($Key -cin @('A','B') -and $Parent -cnotmatch '/xmlComments$'){return $null}
        if($Key -cin @('package','packagePreview','nestedPackage','file','exclusiveFile','definitionA','definitionB','entries','diff','Diff','xmlStructure','historyA','historyB','workbook','workbookPreview','literalPreview','LiteralPreview','preview','imagePreview','inventory','independentNodes','differences','rows','Rows','contentRows','xmlComments','uuidDeclarations','uuidReferences','records','A','B')){
            return $Parent+'/'+$Key
        }
    }
    return $null
}
function Write-BcStreamJsonValue {
    param($Value,[IO.TextWriter]$Writer,[Threading.CancellationToken]$Token,[int]$Depth=0,$SegmentPath=$null)
    $indexed=$Writer -is [CentralBC.Comparator.EvidenceJsonSpool] -and -not [string]::IsNullOrEmpty($SegmentPath)
    if($indexed){$start=$Writer.BeginSegment()}
    Write-BcStreamJsonCore -Value $Value -Writer $Writer -Token $Token -Depth $Depth -SegmentPath $SegmentPath
    if($indexed){
        $Writer.EndSegment($SegmentPath,$start)
        if($Value -is [array] -and (Test-BcPagedArrayPath $SegmentPath)){
            $Writer.SetArraySegmentInfo($SegmentPath,$Value.Length,[int][Math]::Ceiling($Value.Length/256.0),[bool](Test-BcSupplementaryArrayPath $SegmentPath))
        }
        # Only member text diffs are deferred; workbook/structural/standalone
        # views retain their existing contracts. Reviewability comes from the
        # actual rows, never inferred from the binary condition.
        if($SegmentPath -cmatch '/entries/[0-9]+/diff/rows$' -and $Value -is [array]){
            $reviewable=$false
            foreach($line in $Value){if($null -ne $line -and $line.Kind -cne 'Equal'){$reviewable=$true;break}}
            $Writer.SetDiffSegmentInfo($SegmentPath,$Value.Length,$reviewable)
        }
    }
}
function New-BcPairWireSpool {
    param($Pair,[Threading.CancellationToken]$Token,$SpoolContext)
    $Token.ThrowIfCancellationRequested()
    $backing=$null;$spool=$null;$keep=$false
    try{
        $backing=[CentralBC.Comparator.TemporaryWorkspace]::Open($SpoolContext.A,$SpoolContext.B,$SpoolContext.Directory,$SpoolContext.IdentityA,$SpoolContext.IdentityB)
        $spool=[CentralBC.Comparator.EvidenceJsonSpool]::new($backing,$Token);$backing=$null
        Write-BcStreamJsonValue -Value $Pair -Writer $spool -Token $Token -SegmentPath ''
        $spool.Complete();$keep=$true
        return ,$spool
    }finally{
        if(-not $keep -and $null -ne $spool){$spool.Dispose()}
        if($null -ne $backing){$backing.Dispose()}
    }
}
