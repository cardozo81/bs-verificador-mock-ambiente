$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
. (Join-Path $runtime 'compare-package.ps1')
. (Join-Path $runtime 'presentation.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
function New-FixtureZip([string]$Path,[object[]]$Entries,[int]$Day=1){
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        foreach($spec in $Entries){
            $entry=$archive.CreateEntry($spec.name,[IO.Compression.CompressionLevel]::NoCompression)
            $entry.LastWriteTime=[DateTimeOffset]::new(2024,1,$Day,0,0,0,[TimeSpan]::Zero)
            $entryStream=$entry.Open()
            try{
                if($null -ne $spec.bytes){[byte[]]$bytes=$spec.bytes}else{[byte[]]$bytes=[Text.Encoding]::UTF8.GetBytes($spec.text)}
                $entryStream.Write($bytes,0,$bytes.Length)
            }finally{$entryStream.Dispose()}
        }
    }finally{if($null -ne $archive){$archive.Dispose()}else{$stream.Dispose()}}
}
function Entry([string]$name,[string]$text){[pscustomobject]@{name=$name;text=$text}}
function Compare-Fixture([string]$name,[int]$limit=1000000,[int]$captureLimit=1000000,[hashtable]$Extra=@{}){
    $ia=[CentralBC.Comparator.Discovery]::Inventory($a,100)
    $ib=[CentralBC.Comparator.Discovery]::Inventory($b,100)
    $pair=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)|Where-Object {$_.Condition -ceq 'PairedFile' -and $_.A[0].RelativePath -ceq $name}
    $captured=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$pair,$captureLimit)
    Assert-True ($captured.Evidence.BinaryStatus -ceq 'Different') "Fixture must differ externally: $name"
    $result=Compare-BcCapturedPackage -Captured $captured -MaxEntryBytes $limit -MaxCaptureBytes $captureLimit @Extra
    return $result
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-packages-'+[guid]::NewGuid().ToString('N'))
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B'
    foreach($dir in @($a,$b)){[void][IO.Directory]::CreateDirectory($dir)}
    Assert-True ([CentralBC.Comparator.ZipIntegrity]::Crc([Text.Encoding]::ASCII.GetBytes('123456789')) -eq [uint32]3421780262) 'CRC reference vector'
    # Real package producer, canonical spool, authenticated index and page reader.
    . (Join-Path $runtime 'pair-wire-json.ps1')
    $compactLeft=("same`n"*16384)+"one`r`ntwo`r`n"+"tail`n"
    $compactRight=("same`n"*16384)+"one`ntwo`n"+"tail`n"
    New-FixtureZip (Join-Path $a 'compact.zip') @((Entry 'member.txt' $compactLeft))
    New-FixtureZip (Join-Path $b 'compact.zip') @((Entry 'member.txt' $compactRight))
    $compactPackage=Compare-Fixture 'compact.zip' 1000000 1000000 @{CompactSpool=$true}
    $referencePackage=Compare-Fixture 'compact.zip'
    $rows=$compactPackage.entries[0].diff.rows
    Assert-True ($compactPackage.status -ceq 'ObservedInternalBytes' -and $rows -is [CentralBC.Comparator.CompactTextAlignment] -and $rows.EvidenceReady -and $compactPackage.nestedBudget.retainedDiffRows -eq $referencePackage.nestedBudget.retainedDiffRows) 'Package compact producer and logical quota parity'
    $token=[Threading.CancellationToken]::None
    $spool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),$token)
    $store=[CentralBC.Comparator.IndexedEvidenceStore]::new([IO.MemoryStream]::new(),33554432,1)
    try{
        Write-BcStreamJsonValue -Value ([pscustomobject]@{package=$compactPackage}) -Writer $spool -Token $token -SegmentPath ''
        $spool.Complete()
        $store.AppendSpool('compact.zip',$null,'Different','Zip',$false,$spool,$null,$null,$false,$null,$null,$token)
        $store.Seal(1)
        $key='/package/entries/0/diff/rows'
        $segment=$store.GetDiffSegment(1,$key)
        Assert-True ($segment -and $store.GetArraySegment(1,$key).RowCount -eq $rows.Count) 'Compact canonical diff segment indexed'
        $expected=ConvertTo-Json -InputObject $referencePackage.entries[0].diff.rows -Depth 100 -Compress
        Assert-True ($store.ReadSegment(1,$key,$token) -ceq $expected) 'Entire compact spool row wire matches reference'
        # PS 5.1 returns a JSON array as one pipeline object; PS 7 may enumerate it.
        # Direct assignment normalizes both without adding a nested array.
        $last=ConvertFrom-Json -InputObject ($store.ReadArrayChunk(1,$key,64,$token))
        Assert-True ($last.Count -eq 5 -and $last[0].Kind -ceq 'Remove' -and $last[1].Kind -ceq 'Add' -and $last[0].EolOnly -and $last[1].EolOnly -and $last[0].AlignedLine -eq 16385 -and $last[1].AlignedLine -eq 16385) 'Authenticated page retains reciprocal EOL alignment'
    }finally{$spool.Dispose();$store.Dispose();[IO.File]::Delete((Join-Path $a 'compact.zip'));[IO.File]::Delete((Join-Path $b 'compact.zip'))}
    $compactPackage=$null;$referencePackage=$null;$rows=$null
    # The production package path can exceed the historical line ceiling
    # without building a million-row graph; small operator limits still apply.
    $compactLeft=("same`n"*1000001)+"old`n"
    $compactRight=("same`n"*1000001)+"new`n"
    New-FixtureZip (Join-Path $a 'overflow.zip') @((Entry 'member.txt' $compactLeft))
    New-FixtureZip (Join-Path $b 'overflow.zip') @((Entry 'member.txt' $compactRight))
    try{
        $overflow=Compare-Fixture 'overflow.zip' 8000000 8000000 @{CompactSpool=$true;MaxLines=1000000;MaxResultRows=1000000}
        $plan=$overflow.entries[0].diff.rows
        Assert-True ($overflow.status -ceq 'ObservedInternalBytes' -and $plan.EvidenceReady -and $plan.Count -eq 1000003 -and $overflow.nestedBudget.retainedCompactContextRows -eq 1000000 -and $overflow.nestedBudget.retainedRegularRows -eq 3 -and $overflow.nestedBudget.retainedDiffRows -eq 1000003) 'Production package context reserve covers legacy overflow'
        $restricted=Compare-Fixture 'overflow.zip' 8000000 8000000 @{CompactSpool=$true;MaxLines=999999;MaxResultRows=1000000}
        Assert-True ($restricted.status -ceq 'Partial' -and $restricted.entries[0].diff.diagnostic -like '*Line limit exceeded*') 'Smaller explicit line limit remains enforced'
    }finally{[IO.File]::Delete((Join-Path $a 'overflow.zip'));[IO.File]::Delete((Join-Path $b 'overflow.zip'))}
    $overflow=$null;$restricted=$null;$plan=$null;$compactLeft=$null;$compactRight=$null
    # MaxCells is per member. Two identical work profiles can both complete
    # with the same limit even though their combined matrix cost exceeds it.
    # The row limit, by contrast, is shared by members in the same ZIP.
    foreach($side in @($a,$b)){
        $value=if($side -ceq $a){"old`ncommon`n"}else{"new`ncommon`n"}
        New-FixtureZip (Join-Path $side 'scope-one.zip') @((Entry 'a.txt' $value))
        New-FixtureZip (Join-Path $side 'scope-two.zip') @((Entry 'b.txt' $value))
        New-FixtureZip (Join-Path $side 'scope-combined.zip') @((Entry 'a.txt' $value),(Entry 'b.txt' $value))
    }
    try{
        foreach($name in @('scope-one.zip','scope-two.zip')){
            $single=Compare-Fixture $name 1000000 1000000 @{MaxCells=4;MaxResultRows=3}
            Assert-True ($single.status -ceq 'ObservedInternalBytes' -and $single.nestedBudget.retainedDiffRows -eq 3) 'Independent ZIP pair row and work quotas'
        }
        $both=Compare-Fixture 'scope-combined.zip' 1000000 1000000 @{MaxCells=4;MaxResultRows=6}
        Assert-True ($both.status -ceq 'ObservedInternalBytes' -and $both.nestedBudget.retainedDiffRows -eq 6) 'MaxCells renewed for each member'
        $limited=Compare-Fixture 'scope-combined.zip' 1000000 1000000 @{MaxCells=4;MaxResultRows=3}
        Assert-True ($limited.status -ceq 'Partial' -and $limited.entries[0].textStatus -ceq 'Different' -and $limited.entries[1].diff.diagnostic -like '*MaxPackageRows*') 'Aggregate rows exhaust within ZIP only'
    }finally{
        foreach($side in @($a,$b)){foreach($name in @('scope-one.zip','scope-two.zip','scope-combined.zip')){[IO.File]::Delete((Join-Path $side $name))}}
    }
    # A large interior exceeds the compact middle admission at 8M work.
    # The materialized exact fallback must use the very same context rule.
    $left="old`n"+("repeat`n"*70000)+"end-a"
    $right="new`n"+("repeat`n"*70000)+"end-b"
    New-FixtureZip (Join-Path $a 'scope-fallback.zip') @((Entry 'member.txt' $left))
    New-FixtureZip (Join-Path $b 'scope-fallback.zip') @((Entry 'member.txt' $right))
    try{
        $fallback=Compare-Fixture 'scope-fallback.zip' 1000000 1000000 @{CompactSpool=$true;MaxLines=1000000;MaxResultRows=1000000;MaxCells=8000000}
        Assert-True ($fallback.status -ceq 'ObservedInternalBytes' -and $fallback.nestedBudget.retainedRegularRows -eq 4 -and $fallback.nestedBudget.retainedCompactContextRows -eq 70000 -and $fallback.entries[0].diff.rows.Count -eq 70004) 'Materialized fallback uses shared context accounting'
    }finally{foreach($side in @($a,$b)){[IO.File]::Delete((Join-Path $side 'scope-fallback.zip'))}}
    $fallback=$null;$left=$null;$right=$null
    $common=@((Entry 'nested/' ''),(Entry 'nested/value.skye' 'same'),(Entry 'resource.txt' 'raw'))
    New-FixtureZip (Join-Path $a 'generic.zip') $common 1
    New-FixtureZip (Join-Path $b 'generic.zip') $common 2
    $r=Compare-Fixture 'generic.zip'
    Assert-True ($r.status -ceq 'ObservedInternalBytes' -and $r.packageCondition -ceq 'PackagingOnly' -and $r.entries.Count -eq 3) "Packaging-only: $($r.diagnostic)"
    Assert-True ($r.definitionA.status -ceq 'NotRecognized' -and $r.packageKindA -ceq 'GenericZip' -and $r.diffCoverage -ceq 'NoContentDifference') 'Generic ZIP is not an invalid Definition'
    $limitedCapture=Compare-Fixture 'generic.zip' 1000000 1
    Assert-True ($limitedCapture.status -ceq 'Inconclusive' -and $limitedCapture.packageCondition -ceq 'NotEstablished' -and $limitedCapture.diagnostic -like '*MaxCaptureBytes*') 'Same-size ZIP hash divergence survives capture limit; no false packaging classification'
    $limitedEntries=Compare-Fixture 'generic.zip' 1000000 1000000 @{MaxEntries=1}
    Assert-True ($limitedEntries.status -ceq 'Inconclusive' -and $limitedEntries.diagnostic -like '*MaxZipEntries*') 'ZIP count limit diagnostic'
    $limitedMember=Compare-Fixture 'generic.zip' 1
    Assert-True ($limitedMember.status -ceq 'Inconclusive' -and $limitedMember.diagnostic -like '*MaxZipEntryBytes*') 'ZIP member size diagnostic'
    $limitedTotal=Compare-Fixture 'generic.zip' 1000000 1000000 @{MaxTotalBytes=5}
    Assert-True ($limitedTotal.status -ceq 'Inconclusive' -and $limitedTotal.diagnostic -like '*MaxZipTotalBytes*') 'ZIP cumulative expansion diagnostic'
    Assert-True ((Get-BcNoTextDiffMessage ([pscustomobject]@{package=$limitedCapture})) -like '*MaxCaptureBytes*') 'No-diff diagnostic carries actual limit'

    # Real compressed oversized binary member; only opt-in capacity is enlarged.
    foreach($side in @($a,$b)){
        $stream=[IO.File]::Open((Join-Path $side 'large-member.zip'),[IO.FileMode]::CreateNew)
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        try{
            $entry=$archive.CreateEntry('large.bin',[IO.Compression.CompressionLevel]::Optimal)
            $entry.LastWriteTime=[DateTimeOffset]::new(2024,1,$(if($side -ceq $a){1}else{2}),0,0,0,[TimeSpan]::Zero)
            $data=$entry.Open()
            try{
                $chunk=New-Object byte[] 1048576
                for($i=0;$i -lt 224;$i++){$data.Write($chunk,0,$chunk.Length)}
            }finally{$data.Dispose()}
        }finally{$archive.Dispose()}
    }
    $oldLimit=Compare-Fixture 'large-member.zip' 134217728
    Assert-True ($oldLimit.status -ceq 'Inconclusive' -and $oldLimit.diagnostic -like '*MaxZipEntryBytes*') 'Former member ceiling diagnosed'
    $raisedLimit=Compare-Fixture 'large-member.zip' 268435456 1000000 @{MaxTotalBytes=536870912}
    Assert-True ($raisedLimit.status -ceq 'ObservedInternalBytes' -and $raisedLimit.packageCondition -ceq 'PackagingOnly' -and $raisedLimit.entries[0].sizeA -eq 234881024) '224 MiB verified member above former ceiling'
    foreach($side in @($a,$b)){[IO.File]::Delete((Join-Path $side 'large-member.zip'))}
    # Nested ZIPs reuse the same verified readers and cumulative quotas.
    $innerA=Join-Path $root 'inner-a.zip';$innerB=Join-Path $root 'inner-b.zip'
    New-FixtureZip $innerA @((Entry 'item.txt' 'left'))
    New-FixtureZip $innerB @((Entry 'item.txt' 'rght'))
    $nestedA=[pscustomobject]@{name='nested.zip';bytes=[IO.File]::ReadAllBytes($innerA)}
    $nestedB=[pscustomobject]@{name='nested.zip';bytes=[IO.File]::ReadAllBytes($innerB)}
    New-FixtureZip (Join-Path $a 'outer-binary.zip') @($nestedA)
    New-FixtureZip (Join-Path $b 'outer-binary.zip') @($nestedB)
    $nested=Compare-Fixture 'outer-binary.zip'
    $member=$nested.entries[0]
    Assert-True ($nested.status -ceq 'ObservedInternalBytes' -and $nested.memberCoverage -ceq 'VerifiedAllMembers' -and $nested.packageKindA -ceq 'GenericZip' -and $nested.diffCoverage -ceq 'TextOrStructured' -and $member.condition -ceq 'Different' -and $member.sizeA -eq $member.sizeB -and $member.sha256A -cne $member.sha256B -and $member.textStatus -ceq 'NestedZipInspected' -and $null -eq $member.diff) 'Nested ZIP binary evidence and independent recursive projection'
    Assert-True ($member.nestedPackage.entries[0].path -ceq 'item.txt' -and $member.nestedPackage.entries[0].textStatus -ceq 'Different' -and $member.crc32A -ne $member.crc32B) 'Nested textual difference and verified CRC retained'
    $projection=@(Get-BcPackageDisplayEntries $nested)
    Assert-True ($projection.Count -eq 2 -and $projection[1].path -ceq 'nested.zip > item.txt' -and $nested.entries[0].nestedPackage.entries[0].path -ceq 'item.txt') 'Hierarchy projection does not mutate original path'
    $roundtrip=ConvertFrom-Json (ConvertTo-Json $nested -Depth 100 -WarningAction Stop)
    Assert-True (@(Get-BcPackageDisplayEntries $roundtrip)[1].path -ceq 'nested.zip > item.txt') 'JSON hierarchy roundtrip'
    $entryLimit=Compare-Fixture 'outer-binary.zip' 1000000 1000000 @{MaxEntries=1}
    Assert-True ($entryLimit.status -ceq 'Partial' -and $entryLimit.entries[0].sha256A -ceq $member.sha256A -and $entryLimit.entries[0].nestedPackage.diagnostic -like '*MaxZipEntries*') 'Cumulative count retains parent integrity'
    $byteLimit=Compare-Fixture 'outer-binary.zip' 1000000 1000000 @{MaxTotalBytes=$member.sizeA}
    Assert-True ($byteLimit.status -ceq 'Partial' -and $byteLimit.entries[0].nestedPackage.diagnostic -like '*MaxZipTotalBytes*') 'Cumulative bytes cannot renew at each level'
    $rowLimit=Compare-Fixture 'outer-binary.zip' 1000000 1000000 @{MaxResultRows=1}
    Assert-True ($rowLimit.status -ceq 'Partial' -and $rowLimit.entries[0].nestedPackage.diagnostic -like '*MaxPackageRows*') 'Cumulative diff row quota'
    $deepA=[pscustomobject]@{name='mid.zip';bytes=[IO.File]::ReadAllBytes((Join-Path $a 'outer-binary.zip'))}
    $deepB=[pscustomobject]@{name='mid.zip';bytes=[IO.File]::ReadAllBytes((Join-Path $b 'outer-binary.zip'))}
    New-FixtureZip (Join-Path $a 'deep.zip') @($deepA)
    New-FixtureZip (Join-Path $b 'deep.zip') @($deepB)
    $deep=Compare-Fixture 'deep.zip'
    Assert-True ($deep.status -ceq 'ObservedInternalBytes' -and @(Get-BcPackageDisplayEntries $deep)[2].path -ceq 'mid.zip > nested.zip > item.txt') 'Two nested levels preserve hierarchy'
    $depthLimited=Compare-Fixture 'deep.zip' 1000000 1000000 @{MaxNestedZipDepth=1}
    Assert-True ($depthLimited.status -ceq 'Partial' -and $depthLimited.diagnostic -like '*MaxNestedZipDepth*' -and $depthLimited.entries[0].nestedPackage.entries[0].sha256A) 'Depth limit retains verified ancestor and child hash'
    # The absent side is never represented as an empty archive. Reuse the
    # same recursive verified reader, with one cumulative tree budget.
    foreach($side in @('A','B')){
        $bytes=[IO.File]::ReadAllBytes((Join-Path $(if($side -ceq 'A'){$a}else{$b}) 'deep.zip'))
        $exclusiveCapture=[pscustomobject]@{
            Evidence=[pscustomobject]@{BinaryStatus=('Only'+$side);RelativePath='deep.zip'}
            Left=[pscustomobject]@{Bytes=$(if($side -ceq 'A'){,$bytes});CaptureStatus='Captured'}
            Right=[pscustomobject]@{Bytes=$(if($side -ceq 'B'){,$bytes});CaptureStatus='Captured'}
        }
        $exclusive=Compare-BcCapturedPackage -Captured $exclusiveCapture -ExclusiveSide $side -MaxNestedZipDepth 2
        $flat=@(Get-BcPackageDisplayEntries $exclusive)
        Assert-True ($exclusive.status -ceq 'ObservedInternalBytes' -and $exclusive.packageCondition -ceq 'PresenceOnly' -and $flat.Count -eq 3 -and $flat[2].path -ceq 'mid.zip > nested.zip > item.txt') 'Exclusive recursive ZIP inventory'
        Assert-True ($flat[2].condition -ceq ('Only'+$side) -and $flat[2].preview.status -ceq 'Complete' -and $flat[2].preview.side -ceq $side) 'Exclusive recursive literal preview'
        $absent=if($side -ceq 'A'){'B'}else{'A'}
        Assert-True ($null -eq $flat[2].('sha256'+$absent) -and $null -eq $flat[2].('size'+$absent)) 'Absent side has no invented size/hash'
        $limited=Compare-BcCapturedPackage -Captured $exclusiveCapture -ExclusiveSide $side -MaxNestedZipDepth 1
        Assert-True ($limited.status -ceq 'Partial' -and $limited.memberCoverage -ceq 'VerifiedAllMembers' -and $limited.diagnostic -like '*MaxNestedZipDepth*') 'Exclusive depth limit preserves verified parent'
    }
    # An optional exclusive child must not consume mandatory pair budgets.
    New-FixtureZip (Join-Path $a 'exclusive-in-pair.zip') @($deepA,(Entry 'sibling.txt' 'left'))
    New-FixtureZip (Join-Path $b 'exclusive-in-pair.zip') @((Entry 'sibling.txt' 'right'))
    $optional=Compare-Fixture 'exclusive-in-pair.zip'
    $flat=@(Get-BcPackageDisplayEntries $optional)
    Assert-True ($optional.status -ceq 'ObservedInternalBytes' -and $flat[2].path -ceq 'mid.zip > nested.zip > item.txt' -and $flat[2].preview.status -ceq 'Complete' -and $flat[2].condition -ceq 'OnlyA') 'Exclusive child inside paired ZIP'
    Assert-True ($optional.nestedBudget.reservedEntriesA -eq 2 -and $optional.nestedBudget.reservedEntriesB -eq 1 -and $optional.entries[1].textStatus -ceq 'Different') 'Optional child does not consume required pair quotas'
    $optionalLimit=Compare-Fixture 'exclusive-in-pair.zip' 1000000 1000000 @{MaxNestedZipDepth=1}
    Assert-True ($optionalLimit.status -ceq 'ObservedInternalBytes' -and $optionalLimit.entries[0].nestedPackage.status -ceq 'Partial' -and $optionalLimit.entries[1].textStatus -ceq 'Different') 'Optional depth limitation never invalidates paired ZIP'
    $brokenNested=[pscustomobject]@{name='nested.zip';bytes=[byte[]]@(1,2,3)}
    New-FixtureZip (Join-Path $a 'bad-nested.zip') @($nestedA,(Entry 'sibling.txt' 'left'))
    New-FixtureZip (Join-Path $b 'bad-nested.zip') @($brokenNested,(Entry 'sibling.txt' 'right'))
    $badNested=Compare-Fixture 'bad-nested.zip'
    Assert-True ($badNested.status -ceq 'Partial' -and $badNested.memberCoverage -ceq 'VerifiedAllMembers' -and $badNested.entries[0].nestedPackage.status -ceq 'Inconclusive' -and $badNested.entries[1].textStatus -ceq 'Different') 'Corrupt nested ZIP does not discard verified siblings'
    $packA=[pscustomobject]@{name='nested.zip';bytes=[IO.File]::ReadAllBytes((Join-Path $a 'generic.zip'))}
    $packB=[pscustomobject]@{name='nested.zip';bytes=[IO.File]::ReadAllBytes((Join-Path $b 'generic.zip'))}
    New-FixtureZip (Join-Path $a 'outer-packaging.zip') @($packA)
    New-FixtureZip (Join-Path $b 'outer-packaging.zip') @($packB)
    $pack=Compare-Fixture 'outer-packaging.zip'
    Assert-True ($pack.status -ceq 'ObservedInternalBytes' -and $pack.packageCondition -ceq 'InternalContentDifferent' -and $pack.entries[0].nestedPackage.packageCondition -ceq 'PackagingOnly' -and $pack.diffCoverage -ceq 'BinaryOnly') 'Nested packaging-only does not erase parent binary divergence'
    New-FixtureZip (Join-Path $a 'outer-mixed.zip') @($nestedA,(Entry 'changed.txt' 'old'),(Entry 'only-a.txt' 'a'))
    New-FixtureZip (Join-Path $b 'outer-mixed.zip') @($nestedB,(Entry 'changed.txt' 'new'),(Entry 'only-b.txt' 'b'))
    $mixedZip=Compare-Fixture 'outer-mixed.zip'
    Assert-True ($mixedZip.status -ceq 'ObservedInternalBytes' -and $mixedZip.diffCoverage -ceq 'MixedCoverage' -and $mixedZip.packageCondition -ceq 'InternalContentDifferent' -and @($mixedZip.entries|Where-Object {$_.condition -ceq 'Different'}).Count -eq 2 -and @($mixedZip.entries|Where-Object {$_.condition -cin @('OnlyA','OnlyB')}).Count -eq 2) 'Generic ZIP distinguishes mixed coverage from partial analysis'
    New-FixtureZip (Join-Path $a 'outer-presence.zip') @((Entry 'only-a.txt' 'a'))
    New-FixtureZip (Join-Path $b 'outer-presence.zip') @((Entry 'only-b.txt' 'b'))
    $presence=Compare-Fixture 'outer-presence.zip'
    Assert-True ($presence.status -ceq 'ObservedInternalBytes' -and $presence.diffCoverage -ceq 'PresenceOnly' -and $presence.packageCondition -ceq 'InternalContentDifferent') 'Generic ZIP presence-only coverage'
    Assert-True ($presence.entries[0].preview.status -ceq 'Complete' -and $presence.entries[0].preview.side -ceq 'A' -and $presence.entries[0].preview.text -ceq 'a' -and $presence.entries[1].preview.side -ceq 'B') 'Presence-only member preview preserves condition and text'
    # Stream-only integrity must still verify length, CRC and SHA, without allocating a member-sized buffer.
    $bytes=[Text.Encoding]::UTF8.GetBytes('stream-only synthetic')
    $record=[CentralBC.Comparator.ZipIntegrity]::Inspect([IO.File]::ReadAllBytes((Join-Path $a 'outer-presence.zip')),10,1024,1024)[0]
    $inspectCts=[Threading.CancellationTokenSource]::new()
    try{
        $inspectCts.Cancel();$rejected=$false
        try{[void][CentralBC.Comparator.ZipIntegrity]::Inspect([IO.File]::ReadAllBytes((Join-Path $a 'outer-presence.zip')),10,1024,1024,$inspectCts.Token)}catch{$rejected=$true}
        Assert-True $rejected 'ZIP directory inspection observes cancellation before work'
    }finally{$inspectCts.Dispose()}
    $mem=[IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes('a'))
    try{$verified=[CentralBC.Comparator.ZipIntegrity]::ReadEntry($mem,$record,1024,[Threading.CancellationToken]::None,$false)
        Assert-True ($null -eq $verified.bytes -and $verified.size -eq 1 -and $verified.sha256 -ceq [CentralBC.Comparator.ZipIntegrity]::Sha256([Text.Encoding]::UTF8.GetBytes('a'))) 'Stream-only verified same bytes and hash'
    }finally{$mem.Dispose()}
    # Equal large text members avoid capture only after independently verified hashes.
    $largeEqual=('q'*1100000)
    New-FixtureZip (Join-Path $a 'equal-large-member.zip') @((Entry 'large.txt' $largeEqual),(Entry 'marker.txt' 'A'))
    New-FixtureZip (Join-Path $b 'equal-large-member.zip') @((Entry 'large.txt' $largeEqual),(Entry 'marker.txt' 'B'))
    $largeResult=Compare-Fixture 'equal-large-member.zip' 4000000 4000000
    $largeRow=@($largeResult.entries|Where-Object {$_.path -ceq 'large.txt'})[0]
    Assert-True ($largeResult.status -ceq 'ObservedInternalBytes' -and $largeRow.condition -ceq 'Equal' -and $largeRow.sha256A -ceq $largeRow.sha256B -and $largeRow.sizeA -eq 1100000) 'Large equal member verified without requiring text capture'
    # Deterministic equal-length CRC-32 collision; a SHA-256 mismatch must
    # trigger capture and retain the literal diff, never become equality.
    $collisionA=$largeEqual+'ijYYt8rEvwEN';$collisionB=$largeEqual+'cTw3Bsai6VE3'
    $collisionBytesA=[Text.Encoding]::UTF8.GetBytes($collisionA);$collisionBytesB=[Text.Encoding]::UTF8.GetBytes($collisionB)
    Assert-True ([CentralBC.Comparator.ZipIntegrity]::Crc($collisionBytesA) -eq [CentralBC.Comparator.ZipIntegrity]::Crc($collisionBytesB)) 'Synthetic CRC collision fixture'
    New-FixtureZip (Join-Path $a 'collision-large-member.zip') @((Entry 'large.txt' $collisionA))
    New-FixtureZip (Join-Path $b 'collision-large-member.zip') @((Entry 'large.txt' $collisionB))
    $collisionResult=Compare-Fixture 'collision-large-member.zip' 4000000 4000000
    $collisionRow=$collisionResult.entries[0]
    Assert-True ($collisionResult.status -ceq 'ObservedInternalBytes' -and $collisionRow.condition -ceq 'Different' -and $collisionRow.sha256A -cne $collisionRow.sha256B -and $collisionRow.textStatus -ceq 'Different' -and $collisionRow.diff.rows.Count -eq 2) 'CRC collision recaptured and compared as literal text'
    # A BOM difference is real binary evidence, not a textual or XML structural edit.
    $sameXml='<Product name="EncodingFixture" modelType="api"><Item>same</Item></Product>'
    $plainBytes=[Text.Encoding]::UTF8.GetBytes($sameXml)
    [byte[]]$bomBytes=[byte[]]@(239,187,191)+$plainBytes
    New-FixtureZip (Join-Path $a 'encoding.zip') @([pscustomobject]@{name='Definition_Encoding.xml';bytes=$plainBytes})
    New-FixtureZip (Join-Path $b 'encoding.zip') @([pscustomobject]@{name='Definition_Encoding.xml';bytes=$bomBytes})
    $encodingZip=Compare-Fixture 'encoding.zip'
    Assert-True ($encodingZip.status -ceq 'ObservedInternalBytes' -and $encodingZip.packageCondition -ceq 'InternalContentDifferent' -and $encodingZip.diffCoverage -ceq 'BinaryOnly' -and $encodingZip.entries[0].condition -ceq 'Different' -and $encodingZip.entries[0].textStatus -ceq 'Equal' -and $encodingZip.xmlStructure.status -ceq 'Equal') 'Encoding-only XML difference must not claim detailed changed rows'
    $xmlA='<Product name="Synthetic" modelType="api"><n xmlns="urn:a" id="one"> a </n><!--old--><![CDATA[value]]></Product>'
    $xmlB='<Product name="Synthetic" modelType="api"><n xmlns="urn:b" id="one"> b </n><!--new--><![CDATA[other]]></Product>'
    New-FixtureZip (Join-Path $a 'definition.zip') @((Entry 'Definition_Synthetic.xml' $xmlA),(Entry 'Editor/History.log' ('record 1'+[char]10+'record 2')),(Entry 'nested/inside.skye' 'one'),(Entry 'only-a.txt' 'left'))
    New-FixtureZip (Join-Path $b 'definition.zip') @((Entry 'Definition_Synthetic.xml' $xmlB),(Entry 'Editor/History.log' ('record 1'+[char]10+'record 3')),(Entry 'nested/inside.skye' 'two'),(Entry 'only-b.txt' 'right'))
    $r=Compare-Fixture 'definition.zip'
    Assert-True ($r.status -ceq 'Partial' -and $r.memberCoverage -ceq 'VerifiedAllMembers' -and $r.packageCondition -ceq 'InternalContentDifferent') "Definition comparison: $($r.diagnostic)"
    Assert-True ($r.definitionA.status -ceq 'Recognized' -and $r.definitionA.metadata.name -ceq 'Synthetic') 'Shared reader metadata'
    Assert-True ($r.xmlStructure.status -ceq 'Different') 'Structural difference'
    Assert-True ($r.xmlStructure.xmlComments.status -ceq 'ObservedXmlNodes' -and $r.xmlStructure.xmlComments.A.Count -eq 1 -and $r.xmlStructure.xmlComments.A[0].value -ceq 'old' -and $r.xmlStructure.xmlComments.B[0].value -ceq 'new') 'Literal DOM XML comment evidence'
    Assert-True (@($r.entries|Where-Object {$_.path -ceq 'Editor/History.log' -and $_.role -ceq 'HistoryRaw' -and $_.textStatus -ceq 'Different'}).Count -eq 1) 'Full raw history diff'
    Assert-True (@($r.entries|Where-Object {$_.path -ceq 'nested/inside.skye' -and $_.textStatus -ceq 'Different'}).Count -eq 1) 'Internal skye diff'
    Assert-True (@($r.entries|Where-Object {$_.condition -ceq 'OnlyA'}).Count -eq 1 -and @($r.entries|Where-Object {$_.condition -ceq 'OnlyB'}).Count -eq 1) 'Complete internal coverage'
    $raw=@($r.entries|Where-Object {$_.role -ceq 'HistoryRaw'})[0]
    Assert-True ($raw.historyA.status -ceq 'Inconclusive' -and $raw.historyB.status -ceq 'Inconclusive') 'Unknown history remains raw, not invented'
    Assert-True ($r.diagnostic -like '*Editor/History.log*' -and $r.diagnostic.Contains([string]$raw.historyA.diagnostic)) 'Actual internal partial reason surfaced'
    $histA='<History><Entry Prop="DefaultValue" User="u" Timestamp="2024-01-01T10:00:00Z" NewStr=""><Node Name="Control" Type="Attribute"><Parent Name="Synthetic"/></Node></Entry><Entry Prop="Other" User="v" NewStr="A" Unknown="literal"><Node Name="Other" Type="Attribute"/></Entry></History>'
    $histB=$histA.Replace('NewStr="A"','NewStr="B"')
    New-FixtureZip (Join-Path $a 'history.zip') @((Entry 'Definition_Synthetic.xml' $xmlA),(Entry 'Editor/History.log' $histA))
    New-FixtureZip (Join-Path $b 'history.zip') @((Entry 'Definition_Synthetic.xml' $xmlA),(Entry 'Editor/History.log' $histB))
    $h=Compare-Fixture 'history.zip'
    Assert-True ($r.definitionReview.priority -ceq 'ReviewHigh' -and $r.definitionReview.triggers.Count -eq 2) 'XML precedes history even with incomplete history interpretation'
    Assert-True ($h.definitionReview.priority -ceq 'ReviewIdeal') 'History-only review'
    Assert-True ($encodingZip.definitionReview.priority -ceq 'ReviewHigh') 'Verified root XML byte difference, including BOM'
    Assert-True ($null -eq $limitedCapture.definitionReview -and $null -eq $nested.definitionReview) 'No review classification without coverage or recognized Definition'
    $reviewCases=@(
        @{name='review-all.zip';xml=$xmlB;history=$histB;comment='new';expected='ReviewHigh';count=3},
        @{name='review-history-comment.zip';xml=$xmlA;history=$histB;comment='new';expected='ReviewIdeal';count=2},
        @{name='review-comment.zip';xml=$xmlA;history=$histA;comment='new';expected='ReviewPoint';count=1},
        @{name='review-comment-removed.zip';xml=$xmlA;history=$histA;comment=$null;expected='ReviewPoint';count=1},
        @{name='review-unrelated.zip';xml=$xmlA;history=$histA;comment='old';expected='NoReviewTrigger';count=0}
    )
    foreach($case in $reviewCases){
        $leftMembers=@((Entry 'Definition_Synthetic.xml' $xmlA),(Entry 'Editor/History.log' $histA),(Entry 'Editor/Comment.txt' 'old'),(Entry 'other/Comment.txt' 'old'))
        $rightMembers=@((Entry 'Definition_Synthetic.xml' $case.xml),(Entry 'Editor/History.log' $case.history),(Entry 'other/Comment.txt' 'new'))
        if($null -ne $case.comment){$rightMembers+=Entry 'Editor/Comment.txt' $case.comment}
        New-FixtureZip (Join-Path $a $case.name) $leftMembers
        New-FixtureZip (Join-Path $b $case.name) $rightMembers
        $review=Compare-Fixture $case.name
        Assert-True ($review.definitionReview.priority -ceq $case.expected -and $review.definitionReview.triggers.Count -eq $case.count) "Review priority: $($case.name)"
        Assert-True (@($review.entries|Where-Object {$_.path -ceq 'other/Comment.txt' -and $_.condition -ceq 'Different'}).Count -eq 1) 'Unrelated difference retained'
    }
    # Proven editor comment storage: preserve byte evidence and the existing priority hierarchy.
    $commentsA='<Comments><Comment Uuid="11111111-1111-4111-8111-111111111111"><Content>old</Content></Comment></Comments>'
    $commentsB=$commentsA.Replace('old','new')
    $pluralCases=@(
        @{name='review-comments.xml-diff.zip';path='Editor/Comments.xml';left=$commentsA;right=$commentsB;xml=$xmlA;history=$histA;priority='ReviewPoint';count=1;condition='Different'},
        @{name='review-comments.xml-added.zip';path='Editor/Comments.xml';left=$null;right=$commentsB;xml=$xmlA;history=$histA;priority='ReviewPoint';count=1;condition='OnlyB'},
        @{name='review-comments.xml-removed.zip';path='Editor/Comments.xml';left=$commentsA;right=$null;xml=$xmlA;history=$histA;priority='ReviewPoint';count=1;condition='OnlyA'},
        @{name='review-comments.xml-history.zip';path='Editor/Comments.xml';left=$commentsA;right=$commentsB;xml=$xmlA;history=$histB;priority='ReviewIdeal';count=2;condition='Different'},
        @{name='review-comments.xml-all.zip';path='Editor/Comments.xml';left=$commentsA;right=$commentsB;xml=$xmlB;history=$histB;priority='ReviewHigh';count=3;condition='Different'},
        @{name='review-comments.xml-nested.zip';path='Editor/nested/Comments.xml';left=$commentsA;right=$commentsB;xml=$xmlA;history=$histA;priority='NoReviewTrigger';count=0;condition='Different'},
        @{name='review-comments.xml-other.zip';path='other/Comments.xml';left=$commentsA;right=$commentsB;xml=$xmlA;history=$histA;priority='NoReviewTrigger';count=0;condition='Different'},
        @{name='review-comments.xml-backup.zip';path='Editor/Comments.xml.bak';left=$commentsA;right=$commentsB;xml=$xmlA;history=$histA;priority='NoReviewTrigger';count=0;condition='Different'}
    )
    foreach($case in $pluralCases){
        $leftMembers=@((Entry 'Definition_Synthetic.xml' $xmlA),(Entry 'Editor/History.log' $histA))
        $rightMembers=@((Entry 'Definition_Synthetic.xml' $case.xml),(Entry 'Editor/History.log' $case.history))
        if($null -ne $case.left){$leftMembers+=Entry $case.path $case.left}
        if($null -ne $case.right){$rightMembers+=Entry $case.path $case.right}
        New-FixtureZip (Join-Path $a $case.name) $leftMembers
        New-FixtureZip (Join-Path $b $case.name) $rightMembers
        $review=Compare-Fixture $case.name
        Assert-True ($review.memberCoverage -ceq 'VerifiedAllMembers' -and $review.definitionReview.priority -ceq $case.priority -and $review.definitionReview.triggers.Count -eq $case.count) "Plural comment review priority: $($case.name)"
        Assert-True (@($review.entries|Where-Object {$_.path -ceq $case.path -and $_.condition -ceq $case.condition}).Count -eq 1) "Plural comment member evidence: $($case.name)"
        if($case.count -gt 0){
            Assert-True (@($review.definitionReview.triggers|Where-Object {$_.path -ceq $case.path -and $_.rank -eq 1 -and $_.condition -ceq $case.condition}).Count -eq 1) "Plural comment trigger retained: $($case.name)"
        }
    }
    $limitedComments=Compare-Fixture 'review-comments.xml-diff.zip' 1000000 1000000 @{MaxEntries=1}
    Assert-True ($null -eq $limitedComments.definitionReview) 'No plural comment priority with unverified coverage'
    New-FixtureZip (Join-Path $a 'generic-comments.xml.zip') @((Entry 'Editor/Comments.xml' $commentsA))
    New-FixtureZip (Join-Path $b 'generic-comments.xml.zip') @((Entry 'Editor/Comments.xml' $commentsB))
    $genericComments=Compare-Fixture 'generic-comments.xml.zip'
    Assert-True ($genericComments.packageKindA -ceq 'GenericZip' -and $genericComments.packageKindB -ceq 'GenericZip' -and $null -eq $genericComments.definitionReview) 'Plural comment path alone does not identify Definition'
    New-FixtureZip (Join-Path $a 'review-rename.zip') @((Entry 'Definition_A.xml' $xmlA))
    New-FixtureZip (Join-Path $b 'review-rename.zip') @((Entry 'Definition_B.xml' $xmlB))
    $renamedReview=Compare-Fixture 'review-rename.zip'
    Assert-True ($renamedReview.definitionReview.priority -ceq 'ReviewUndetermined') 'Distinct root paths do not fabricate paired evidence'
    $hist=@($h.entries|Where-Object {$_.role -ceq 'HistoryRaw'})[0]
    Assert-True ($h.xmlStructure.status -ceq 'Equal' -and $h.xmlStructure.differences.Count -eq 0 -and $h.xmlStructure.xmlComments.A.Count -eq 1 -and $h.xmlStructure.xmlComments.B.Count -eq 1 -and $h.xmlStructure.xmlComments.B[0].value -ceq 'old') 'Identical verified main XML retains structural and comment evidence'
    Assert-True ($hist.historyA.status -ceq 'ObservedKnownFields' -and $hist.historyA.records.Count -eq 2) 'All known Entry records, no mock filter'
    Assert-True ($hist.historyA.records[0].newValue -ceq '' -and $hist.historyA.records[1].property -ceq 'Other' -and $hist.historyB.records[1].newValue -ceq 'B') 'Empty literal and independent properties'
    Assert-True (@($hist.historyA.records[1].attributes|Where-Object {$_.name -ceq 'Unknown' -and $_.value -ceq 'literal'}).Count -eq 1) 'Unknown attributes retained without invented semantics'
    $shapeA='<History><Entry><Unknown custom="old"/></Entry></History>'
    $shapeB=$shapeA.Replace('old','new')
    New-FixtureZip (Join-Path $a 'unknown-shape.zip') @((Entry 'Editor/History.log' $shapeA))
    New-FixtureZip (Join-Path $b 'unknown-shape.zip') @((Entry 'Editor/History.log' $shapeB))
    $shape=Compare-Fixture 'unknown-shape.zip'
    Assert-True ($shape.status -ceq 'ObservedInternalBytes' -and $shape.entries[0].historyA.status -ceq 'PartialKnownFields' -and $shape.entries[0].historyA.literalText -ceq $shapeA -and $shape.entries[0].historyB.literalText -ceq $shapeB) 'Unknown semantic shape preserves entire literal XML without invalidating verified diff'
    $noEntryA='<History><Event value="old"/></History>'
    $noEntryB='<History><Event value="new"/></History>'
    New-FixtureZip (Join-Path $a 'unknown-vocabulary.zip') @((Entry 'Editor/History.log' $noEntryA))
    New-FixtureZip (Join-Path $b 'unknown-vocabulary.zip') @((Entry 'Editor/History.log' $noEntryB))
    $unknown=Compare-Fixture 'unknown-vocabulary.zip'
    Assert-True ($unknown.status -ceq 'ObservedInternalBytes' -and $unknown.memberCoverage -ceq 'VerifiedAllMembers' -and $unknown.entries[0].historyA.status -ceq 'PartialKnownFields' -and $unknown.entries[0].historyA.records.Count -eq 0 -and $unknown.entries[0].historyA.literalText -ceq $noEntryA -and $unknown.entries[0].historyB.literalText -ceq $noEntryB -and $unknown.entries[0].textStatus -ceq 'Different') 'Unknown history vocabulary preserves exact A/B without inventing records'
    # Same physical ZIP may contain distinct Definition types and subtypes.
    $uuid='11111111-2222-3333-4444-555555555555'
    $mixedA='<Product name="SyntheticA" modelType="api"><Item><UUID>'+$uuid+'</UUID></Item><Reference TargetUUID="'+$uuid+'"/><TargetUUID>external-id</TargetUUID><!--A--></Product>'
    $mixedB='<Product name="SyntheticB" modelType="process" subModelType="other"><Item><UUID>'+$uuid+'</UUID></Item><Other><UUID>'+$uuid+'</UUID></Other><Reference TargetUUID="'+$uuid+'"/><!--B--></Product>'
    New-FixtureZip (Join-Path $a 'mixed-type.zip') @((Entry 'Definition_Synthetic.xml' $mixedA))
    New-FixtureZip (Join-Path $b 'mixed-type.zip') @((Entry 'Definition_Synthetic.xml' $mixedB))
    $mixed=Compare-Fixture 'mixed-type.zip'
    Assert-True ($mixed.status -ceq 'ObservedInternalBytes' -and $mixed.xmlStructure.status -ceq 'Different' -and $mixed.definitionA.metadata.modelType -ceq 'api' -and $mixed.definitionB.metadata.modelType -ceq 'process') 'Different model types are valid, not errors'
    $roundtrip=ConvertFrom-Json (ConvertTo-Json -InputObject $mixed -Depth 100 -Compress)
    $nodesA=@(Get-BcDefinitionNodesFromEvidence $roundtrip A)
    $nodesB=@(Get-BcDefinitionNodesFromEvidence $roundtrip B)
    $attributes=-join @(for($i=0;$i -lt 100;$i++){' a'+$i+'="v'+$i+'"'})
    $denseA=Read-BcCapturedXml -Bytes ([Text.Encoding]::UTF8.GetBytes('<r'+$attributes+'/>'))
    $denseB=Read-BcCapturedXml -Bytes ([Text.Encoding]::UTF8.GetBytes(('<r'+$attributes+'/>').Replace('a50="v50"','a50="changed"')))
    $denseDirect=Compare-BcXmlStructure -A $denseA -B $denseB -MaxNodes 1000
    $denseOracle=Compare-BcObservedXmlTrees ([CentralBC.Comparator.XmlStructuralObservation]::Observe($denseA,1000,128,$false,[Threading.CancellationToken]::None)) ([CentralBC.Comparator.XmlStructuralObservation]::Observe($denseB,1000,128,$false,[Threading.CancellationToken]::None))
    Assert-True ((ConvertTo-Json -InputObject $denseDirect -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $denseOracle -Depth 20 -Compress)) 'Dense attribute index equivalent to positional oracle'
    $summaryDoc=Read-BcCapturedXml -Bytes ([Text.Encoding]::UTF8.GetBytes('<Product xmlns:q="urn:q"><UUID>id</UUID><q:RefUUID>id</q:RefUUID><!--c--></Product>'))
    $full=[CentralBC.Comparator.XmlStructuralObservation]::Observe($summaryDoc,1000,128,$true,[Threading.CancellationToken]::None)
    $compact=[CentralBC.Comparator.XmlStructuralObservation]::ObserveSummary($summaryDoc,1000,128,[Threading.CancellationToken]::None)
    Assert-True ($null -eq $compact.Nodes -and (ConvertTo-Json -InputObject $compact.Inventory -Depth 30 -Compress) -ceq (ConvertTo-Json -InputObject $full.Inventory -Depth 30 -Compress) -and (ConvertTo-Json -InputObject $compact.Comments -Depth 10 -Compress) -ceq (ConvertTo-Json -InputObject $full.Comments -Depth 10 -Compress)) 'Compact inventory summary equivalent to full observation'
    Assert-True ($mixed.nodeInventoryPolicy -ceq 'AWithOrdinalDeltaB' -and $nodesA.Count -eq $mixed.definitionA.inventory.nodeCount -and $nodesB.Count -eq $mixed.definitionB.inventory.nodeCount) 'Full inventories with compact B delta'
    $direct=Get-BcDefinitionInventory (Read-BcCapturedXml ([Text.Encoding]::UTF8.GetBytes($mixedB)))
    $expectedNodes=[CentralBC.Comparator.XmlStructuralObservation]::InventoryNodes($direct,[Threading.CancellationToken]::None)
    Assert-True ((ConvertTo-Json -InputObject $nodesB -Depth 10 -Compress) -ceq (ConvertTo-Json -InputObject $expectedNodes -Depth 10 -Compress)) 'B reconstruction exact, no source reread'
    $uuidPage=Get-BcUuidEvidencePage -Package $roundtrip -Query $uuid -Side B -Resolution Ambiguous -Limit 1
    Assert-True ($uuidPage.total -eq 3 -and $uuidPage.rows.Count -eq 1 -and $uuidPage.rows[0].side -ceq 'B') 'UUID literal filter and page'
    $invA=$mixed.definitionA.inventory;$invB=$mixed.definitionB.inventory
    Assert-True ($invA.uuidDeclarations.Count -eq 1 -and $invA.uuidReferences.Count -eq 2 -and $invB.uuidDeclarations.Count -eq 2 -and $invB.uuidReferences.Count -eq 1) 'Independent literal UUID inventories'
    Assert-True (@($invA.uuidReferences|Where-Object {$_.resolution -ceq 'Unique' -and $_.value -ceq $uuid}).Count -eq 1 -and @($invA.uuidReferences|Where-Object {$_.resolution -ceq 'Missing'}).Count -eq 1 -and $invB.uuidReferences[0].resolution -ceq 'Ambiguous') 'Reference resolution does not guess or invalidate mixed types'
    New-FixtureZip (Join-Path $a 'different-entry.zip') @((Entry 'Definition_A.xml' $mixedA))
    New-FixtureZip (Join-Path $b 'different-entry.zip') @((Entry 'Definition_B.xml' $mixedB))
    $mixed=Compare-Fixture 'different-entry.zip'
    Assert-True ($mixed.status -ceq 'ObservedInternalBytes' -and $null -eq $mixed.xmlStructure -and $mixed.definitionA.inventory.uuidDeclarations.Count -eq 1 -and $mixed.definitionB.inventory.uuidDeclarations.Count -eq 2) 'Different internal paths inventoried independently, never cross-paired'
    Assert-True ($mixed.definitionA.independentNodes.Count -eq $mixed.definitionA.inventory.nodeCount -and $mixed.definitionB.independentNodes.Count -eq $mixed.definitionB.inventory.nodeCount) 'All observed nodes for independent Definition XML paths'
    Assert-True (@($mixed.definitionA.independentNodes|Where-Object {$_.node.nodeType -ceq 'Comment' -and $_.node.value -ceq 'A'}).Count -eq 1) 'Independent literal comments'
    Assert-True (@($mixed.definitionA.inventory.uuidReferences|Where-Object {$_.resolution -ceq 'Unique' -and $_.uniqueDeclarationPosition -ceq $mixed.definitionA.inventory.uuidDeclarations[0].position}).Count -eq 1) 'Unique literal declaration position'
    # Compare the allocation-reduced traversal with the full-map oracle.
    $token=[Threading.CancellationToken]::None
    foreach($fixture in @(
        @{a='<r xmlns:p="urn:p" a="1" p:a="2"><!--A--><![CDATA[x]]><p:q/> t </r>';b='<r xmlns:p="urn:p" p:a="3" b="4"><!--B--><![CDATA[y]]><p:q/> t </r>'},
        @{a='<?xml version="1.0"?><r><x/><y a="1"><z/></y></r>';b='<r><x>value</x></r>'},
        @{a='<r xmlns:p="urn:p"><p:q p:a="1"/></r>';b='<r xmlns:q="urn:p"><q:q q:a="1"/></r>'},
        @{a='<r a="1" b="2"><!--same--></r>';b='<r b="2" a="1"><!--same--></r>'},
        @{a='<r xmlns:p="urn:p" p:a="1" a="2"><x a="v"/><!--same--><![CDATA[raw]]></r>';b='<r xmlns:p="urn:p" p:a="1" a="2"><x a="v"/><!--same--><![CDATA[raw]]></r>'},
        @{a='<r><x a="1" b="2"/><x a="1" b="3"/><x/></r>';b='<r><x a="1" b="2"/><x a="1" c="3"/><x a=""/></r>'},
        @{a='<r><x a="v"/></r>';b='<r>text<x a="v"/></r>'},
        @{a="<?xml version='1.0' encoding='UTF-8' standalone='yes'?>`n<?test raw?><r xml:space='preserve'> &amp; &#x41; <![CDATA[x]]> </r>";b="<?xml version='1.0' encoding='UTF-8' standalone='no'?>`n<?test other?><r xml:space='preserve'> &amp; &#x42; <![CDATA[y]]> </r>"},
        @{a='<r><x><a><b/></a></x><z/></r>';b='<r><x/><z><b/></z></r>'},
        @{a=('<r>'+('<x a="v"/> '*3000)+'</r>');b=('<r>'+('<x a="v"/> '*2999)+'<x a="changed"/> </r>')}
    )){
        $docA=[Xml.XmlDocument]::new();$docB=[Xml.XmlDocument]::new()
        $docA.XmlResolver=$null;$docB.XmlResolver=$null;$docA.PreserveWhitespace=$true;$docB.PreserveWhitespace=$true
        $docA.LoadXml($fixture.a);$docB.LoadXml($fixture.b)
        $left=[CentralBC.Comparator.XmlStructuralObservation]::Observe($docA,20000,128,$false,$token)
        $right=[CentralBC.Comparator.XmlStructuralObservation]::Observe($docB,20000,128,$false,$token)
        $expected=[CentralBC.Comparator.XmlStructuralObservation]::Compare($left,$right,$token)
        $actual=[CentralBC.Comparator.XmlStructuralObservation]::CompareDocuments($docA,$docB,20000,128,$token)
        Assert-True ((ConvertTo-Json -InputObject $expected -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $actual.Differences -Depth 20 -Compress)) 'Direct XML positional differences match full-map oracle'
        Assert-True ((ConvertTo-Json -InputObject $left.Comments -Depth 10 -Compress) -ceq (ConvertTo-Json -InputObject $actual.CommentsA -Depth 10 -Compress)) 'Direct XML comments A'
        Assert-True ((ConvertTo-Json -InputObject $right.Comments -Depth 10 -Compress) -ceq (ConvertTo-Json -InputObject $actual.CommentsB -Depth 10 -Compress)) 'Direct XML comments B'
        $streamed=[CentralBC.Comparator.StreamingXmlComparison]::Compare([Text.Encoding]::UTF8.GetBytes($fixture.a),[Text.Encoding]::UTF8.GetBytes($fixture.b),33554432,20000,128,$token)
        Assert-True ((ConvertTo-Json -InputObject $actual -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $streamed -Depth 20 -Compress)) 'Incremental XML differences and comments equal DOM oracle'
        $limited=Compare-BcXmlStructure -A $docA -B $docB -MaxNodes 1
        Assert-True ($limited.status -ceq 'Inconclusive' -and $limited.differences.Count -eq 0 -and $limited.diagnostic -like '*MaxXmlNodes*') 'Direct XML limit never emits partial structural diff'
    }
    # Exact node budget includes the document and equal attributes.
    $equalBytes=[Text.Encoding]::UTF8.GetBytes('<r a="1" b="2"><x/></r>')
    $equalAtLimit=[CentralBC.Comparator.StreamingXmlComparison]::Compare($equalBytes,$equalBytes,1024,5,128,$token)
    Assert-True ($equalAtLimit.Differences.Length -eq 0) 'Equal nodes and attributes exactly at node limit'
    $equalLimit=Compare-BcCapturedXml -A $equalBytes -B $equalBytes -RelativePath 'equal.xml' -MaxNodes 4
    Assert-True ($equalLimit.status -ceq 'Inconclusive' -and $equalLimit.diagnostic -like '*MaxXmlNodes*') 'Equal fast path still counts every attribute and node'
    $recordDoc=[Xml.XmlDocument]::new();$recordDoc.PreserveWhitespace=$true
    $recordDoc.LoadXml('<Root xmlns:t="urn:t" t:TargetUUID="u"><UUID>u</UUID><!--literal--><Item a="1" b="2"/><Item><![CDATA[raw]]></Item></Root>')
    $recordToken=[Threading.CancellationToken]::None
    $recordTree=[CentralBC.Comparator.XmlStructuralObservation]::ObserveRecords($recordDoc,100,128,$recordToken)
    $mapTree=[CentralBC.Comparator.XmlStructuralObservation]::Observe($recordDoc,100,128,$true,$recordToken)
    $directRecords=[CentralBC.Comparator.XmlStructuralObservation]::InventoryNodes($recordTree,$recordToken)
    $mapRecords=[CentralBC.Comparator.XmlStructuralObservation]::InventoryNodes($mapTree,$recordToken)
    Assert-True ($null -eq $recordTree.Nodes -and $directRecords.Count -eq $mapRecords.Count -and (ConvertTo-Json -InputObject $directRecords -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $mapRecords -Depth 20 -Compress)) 'Compact direct records preserve complete sorted positional inventory'
    Assert-True ((ConvertTo-Json -InputObject $recordTree.Inventory -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $mapTree.Inventory -Depth 20 -Compress) -and (ConvertTo-Json -InputObject $recordTree.Comments -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $mapTree.Comments -Depth 20 -Compress)) 'Compact inventory UUID and comment evidence identical'
    $profile=[CentralBC.Comparator.XmlStructuralObservation]::Profile($recordDoc,128,$recordToken)
    Assert-True ($profile.Nodes -eq $mapTree.Inventory.nodeCount -and $profile.Elements -eq $mapTree.Inventory.elementCount -and $profile.Attributes -eq $mapTree.Inventory.attributeCount -and $profile.Comments -eq $mapTree.Inventory.commentCount) 'Preflight counts exactly the inventory contract'
    $message=''
    try{[void][CentralBC.Comparator.XmlStructuralObservation]::ObserveRecords($recordDoc,2,128,$recordToken)}catch{$cause=$_.Exception;while($cause.InnerException){$cause=$cause.InnerException};$message=$cause.Message}
    Assert-True ($message -like ('*Observed='+$profile.Nodes+'; Limit=2;*') -and $message -like '*Attributes=*') 'Inventory rejection has exact total rather than limit+1'
    $streamProfile=[CentralBC.Comparator.StreamingXmlComparison]::ProfileCaptured([Text.Encoding]::UTF8.GetBytes($recordDoc.OuterXml),1048576,128,$recordToken)
    Assert-True ($streamProfile.Nodes -eq $profile.Nodes -and $streamProfile.Elements -eq $profile.Elements -and $streamProfile.Attributes -eq $profile.Attributes -and $streamProfile.Comments -eq $profile.Comments) 'Diagnostic streaming counts match secured DOM'
    # Independent streaming inventory must equal the original positional DOM
    # oracle including namespace attributes, UUID resolution and comments.
    foreach($xml in @($recordDoc.OuterXml,'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Product xmlns:p="urn:p" p:UUID="u"><UUID>u</UUID><TargetUUID><![CDATA[u]]></TargetUUID><OtherUUID/><NestedUUID>x<Child/>y</NestedUUID><TargetUUID><!--not scalar-->u</TargetUUID><?note data?></Product>','<Product xml:space="preserve"><UUID> u </UUID><TargetUUID> u </TargetUUID><TargetUUID>missing</TargetUUID></Product>')){
        $doc=[Xml.XmlDocument]::new();$doc.PreserveWhitespace=$true;$doc.XmlResolver=$null;$doc.LoadXml($xml)
        $bytes=[Text.Encoding]::UTF8.GetBytes($xml)
        $oracle=[CentralBC.Comparator.XmlStructuralObservation]::ObserveRecords($doc,100,128,$recordToken)
        foreach($retain in @($false,$true)){
            $actual=[CentralBC.Comparator.StreamingXmlComparison]::ObserveInventoryCaptured($bytes,1048576,100,128,$retain,$recordToken)
            Assert-True ((ConvertTo-Json -InputObject $actual.Inventory -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $oracle.Inventory -Depth 20 -Compress)) 'Streaming UUID inventory equals DOM oracle'
            Assert-True ((ConvertTo-Json -InputObject $actual.Comments -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $oracle.Comments -Depth 20 -Compress)) 'Streaming inventory comment parity'
            if($retain){Assert-True ((ConvertTo-Json -InputObject $actual.Records -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $oracle.Records -Depth 20 -Compress)) 'Streaming ordinal records parity'}
            else{Assert-True ($null -eq $actual.Records) 'Streaming summary avoids retained nodes'}
        }
    }
    # Compare paged inventory against the independent DOM contract including
    # lexical position order, comments, UUIDs and namespace attributes.
    $pagedXml='<Product name="Paged" modelType="api" xmlns:p="urn:p"><UUID>u</UUID><p:Child p:TargetUUID="u"/><!--c-->'+('<x a="1"/>'*10000)+'</Product>'
    $pagedBytes=[Text.Encoding]::UTF8.GetBytes($pagedXml)
    $paged=[CentralBC.Comparator.StreamingXmlComparison]::ObserveInventoryPagedCaptured($pagedBytes,1048576,100000,128,$true,32MB,$recordToken)
    $pagedDoc=[Xml.XmlDocument]::new();$pagedDoc.PreserveWhitespace=$true;$pagedDoc.LoadXml($pagedXml)
    $pagedOracle=[CentralBC.Comparator.XmlStructuralObservation]::ObserveRecords($pagedDoc,100000,128,$recordToken)
    Assert-True ($null -eq $paged.Records -and $paged.Pages.Count -eq $pagedOracle.Records.Length -and $paged.RetainedEstimateBytes -gt 0) 'Paged XML avoids retained object graph'
    foreach($offset in @(0,255,($paged.Pages.Count-3))){
        $count=[Math]::Min(5,$paged.Pages.Count-$offset)
        $actual=$paged.Pages.ReadPage($offset,$count,$recordToken)
        $expected=[CentralBC.Comparator.XmlInventoryRecord[]]$pagedOracle.Records[$offset..($offset+$count-1)]
        Assert-True ((ConvertTo-Json -InputObject $actual -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $expected -Depth 20 -Compress)) 'Paged XML canonical position and node parity'
    }
    Assert-True ((ConvertTo-Json -InputObject $paged.Inventory -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $pagedOracle.Inventory -Depth 20 -Compress)) 'Paged UUID resolution parity'
    $spool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),$recordToken)
    $store=[CentralBC.Comparator.IndexedEvidenceStore]::new([IO.MemoryStream]::new(),32MB,1)
    try{
        Write-BcStreamJsonValue -Value ([pscustomobject]@{package=[pscustomobject]@{definitionA=[pscustomobject]@{independentNodes=$paged.Pages}}}) -Writer $spool -Token $recordToken -SegmentPath ''
        $spool.Complete()
        $store.AppendSpool('paged.zip',$null,'Different','Zip',$false,$spool,$null,$null,$false,$null,$null,$recordToken);$store.Seal(1)
        $key='/package/definitionA/independentNodes'
        Assert-True ($store.GetArraySegment(1,$key).RowCount -eq $paged.Pages.Count) 'Paged XML canonical authenticated index'
        Assert-True ($store.ReadSegment(1,$key,$recordToken) -ceq (ConvertTo-Json -InputObject $pagedOracle.Records -Depth 20 -Compress)) 'Paged XML complete canonical wire parity'
        $projection=ConvertFrom-Json -InputObject ($store.ReadDetailProjection(1,$true,$recordToken))
        Assert-True ($projection.package.definitionA.independentNodes.Count -eq 0) 'Large XML inventory omitted from eager presentation'
    }finally{$spool.Dispose();$store.Dispose()}
    $denied=$false
    try{[void][CentralBC.Comparator.StreamingXmlComparison]::ObserveInventoryPagedCaptured($pagedBytes,1048576,100000,128,$true,1024,$recordToken)}catch{$denied=$_.Exception.Message -like '*MaxCompactXmlEvidenceBytes*'}
    Assert-True $denied 'Paged inventory budget fails closed'
    # Repeated short names/values share storage; the retained estimate must
    # include the index and positions, not charge identical atoms per row.
    $repeatedBytes=[Text.Encoding]::UTF8.GetBytes(('<r>'+('<x a="same"/>'*20000)+'</r>'))
    $repeated=[CentralBC.Comparator.StreamingXmlComparison]::ObserveInventoryPagedCaptured($repeatedBytes,1048576,100000,128,$true,5MB,$recordToken)
    Assert-True ($repeated.Pages.Count -eq 40002 -and $repeated.RetainedEstimateBytes -le 5MB) 'Bounded atom pooling retains repetitive XML under the measured estimate budget'
    $repeated=$null;$repeatedBytes=$null
    $paged=$null;$pagedOracle=$null;$pagedDoc=$null
    # Large, strictly parsed main Definitions use the streaming production
    # path. Compare records and metadata to independent small-memory oracle.
    $largeXmlA='<Product name="LargeA" modelType="api"><UUID>id</UUID><Payload>'+('z'*1050000)+'</Payload></Product>'
    $largeXmlB=$largeXmlA.Replace('LargeA','LargeB')
    New-FixtureZip (Join-Path $a 'stream-main.zip') @((Entry 'Definition_Large.xml' $largeXmlA))
    New-FixtureZip (Join-Path $b 'stream-main.zip') @((Entry 'Definition_Large.xml' $largeXmlB))
    $largeResult=Compare-Fixture 'stream-main.zip' 4000000 4000000 @{MaxXmlNodes=100}
    Assert-True ($largeResult.status -ceq 'ObservedInternalBytes' -and $largeResult.definitionA.metadata.name -ceq 'LargeA' -and $largeResult.definitionB.metadata.name -ceq 'LargeB' -and $largeResult.nodeInventoryPolicy -ceq 'AWithOrdinalDeltaB') 'Dense main XML retains complete streaming evidence'
    $largeDoc=[Xml.XmlDocument]::new();$largeDoc.PreserveWhitespace=$true;$largeDoc.LoadXml($largeXmlA)
    $largeOracle=[CentralBC.Comparator.XmlStructuralObservation]::ObserveRecords($largeDoc,100,128,$recordToken)
    Assert-True ((ConvertTo-Json -InputObject $largeResult.definitionA.independentNodes -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $largeOracle.Records -Depth 20 -Compress)) 'Dense main XML canonical records'
    $limitedMain=Compare-Fixture 'stream-main.zip' 4000000 4000000 @{MaxXmlNodes=2}
    Assert-True ($limitedMain.status -ceq 'Partial' -and $limitedMain.definitionA.status -ceq 'Recognized' -and $limitedMain.definitionA.inventory.diagnostic -like '*Observed=*; Limit=2; Nodes=*') 'Dense main XML preflight reports actual cardinality without full inventory'
    # Both sides exceed the historical node ceiling. Text is one literal line,
    # and one root attribute differs structurally. No million-node DOM.
    $denseXmlA='<Product name="LargeA" modelType="api">'+('<x/>'*1000001)+'</Product>'
    $denseXmlB=$denseXmlA.Replace('LargeA','LargeB')
    New-FixtureZip (Join-Path $a 'xml-overflow.zip') @((Entry 'Definition_Dense.xml' $denseXmlA))
    New-FixtureZip (Join-Path $b 'xml-overflow.zip') @((Entry 'Definition_Dense.xml' $denseXmlB))
    try{
        $dense=Compare-Fixture 'xml-overflow.zip' 8000000 8000000 @{CompactSpool=$true;MaxXmlNodes=1000000;MaxXmlCharacters=8000000;MaxXmlBytes=8000000}
        Assert-True ($dense.status -ceq 'ObservedInternalBytes' -and $dense.definitionA.inventory.nodeCount -eq 1000005 -and $dense.definitionB.inventory.nodeCount -eq 1000005 -and $dense.definitionA.independentNodes -is [CentralBC.Comparator.XmlInventoryPages] -and $dense.nodeInventoryPolicy -ceq 'AWithOrdinalDeltaB' -and $dense.xmlStructure.differences.Count -eq 1) ('Production XML node overflow: '+$dense.diagnostic)
        $first=$dense.definitionA.independentNodes.ReadPage(0,3,$recordToken)
        Assert-True ($first[0].position -ceq '/' -and $first[1].position -ceq '/1/' -and $first[2].position -ceq '/1/1/') 'Million-node inventory preserves canonical positions'
        $dense=$null
        $limited=Compare-Fixture 'xml-overflow.zip' 8000000 8000000 @{CompactSpool=$true;MaxXmlNodes=999999;MaxXmlCharacters=8000000;MaxXmlBytes=8000000}
        Assert-True ($limited.status -ceq 'Partial' -and $limited.definitionA.inventory.diagnostic -like '*MaxXmlNodes*Limit=999999*') 'Smaller explicit XML limit remains enforced'
    }finally{[IO.File]::Delete((Join-Path $a 'xml-overflow.zip'));[IO.File]::Delete((Join-Path $b 'xml-overflow.zip'))}
    # The same strict structural path is available outside a main Definition.
    $ordinary=Compare-BcCapturedXml -A ([Text.Encoding]::UTF8.GetBytes($denseXmlA)) -B ([Text.Encoding]::UTF8.GetBytes($denseXmlB)) -RelativePath 'ordinary.xml' -MaxCharacters 8000000 -MaxBytes 8000000 -MaxNodes 1000000 -BoundedSpool
    Assert-True ($ordinary.status -ceq 'Different' -and $ordinary.differences.Count -eq 1 -and $ordinary.bcRetainedEstimateBytes -gt 0) 'Ordinary XML bounded route extends cardinality'
    $ordinaryLimited=Compare-BcCapturedXml -A ([Text.Encoding]::UTF8.GetBytes($denseXmlA)) -B ([Text.Encoding]::UTF8.GetBytes($denseXmlB)) -RelativePath 'ordinary.xml' -MaxCharacters 8000000 -MaxBytes 8000000 -MaxNodes 999999 -BoundedSpool
    Assert-True ($ordinaryLimited.status -ceq 'Inconclusive' -and $ordinaryLimited.diagnostic -like '*MaxXmlNodes*Limit=999999*') 'Ordinary XML retains smaller operator limit'
    $denseXmlA=$null;$denseXmlB=$null;$limited=$null
    $denied=$false
    try{[void][CentralBC.Comparator.StreamingXmlComparison]::CompareBounded([Text.Encoding]::UTF8.GetBytes('<r><x/><y/></r>'),[Text.Encoding]::UTF8.GetBytes('<r><a/><b/></r>'),1024,100,128,1,1MB,$recordToken)}catch{$denied=$_.Exception.Message -like '*MaxPackageRows*'}
    Assert-True $denied 'Bounded XML differences stop before retaining excess rows'
    $recordSummary=[CentralBC.Comparator.XmlStructuralObservation]::ObserveSummary($recordDoc,100,128,$recordToken)
    Assert-True ((ConvertTo-Json -InputObject $recordSummary.Inventory -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $mapTree.Inventory -Depth 20 -Compress)) 'Summary avoids noncandidate attribute paths without losing counts or UUIDs'

    $utf16=[Text.Encoding]::Unicode
    [byte[]]$bomA=$utf16.GetPreamble()+$utf16.GetBytes('<?xml version="1.0" encoding="utf-16"?><r>&#x41;<!--same--></r>')
    [byte[]]$bomB=$utf16.GetPreamble()+$utf16.GetBytes('<?xml version="1.0" encoding="utf-16"?><r>&#x42;<!--same--></r>')
    $bomDom=Compare-BcXmlStructure -A (Read-BcCapturedXml -Bytes $bomA) -B (Read-BcCapturedXml -Bytes $bomB)
    $bomStream=Compare-BcCapturedXml -A $bomA -B $bomB -RelativePath 'bom.xml'
    Assert-True ((ConvertTo-Json -InputObject $bomDom -Depth 20 -Compress) -ceq (ConvertTo-Json -InputObject $bomStream -Depth 20 -Compress)) 'UTF-16 BOM and character reference evidence equivalent'
    $streamLimit=Compare-BcCapturedXml -A ([Text.Encoding]::UTF8.GetBytes('<r><x/></r>')) -B ([Text.Encoding]::UTF8.GetBytes('<r/>')) -RelativePath 'a.xml' -MaxNodes 1
    Assert-True ($streamLimit.status -ceq 'Inconclusive' -and $streamLimit.differences.Count -eq 0 -and $streamLimit.diagnostic -like '*MaxXmlNodes*') 'Streaming XML node limit fails closed'
    Assert-True ($streamLimit.diagnostic -like '*Observed=3; Limit=1; NodesA=3;*' -and $streamLimit.diagnostic -like '*NodesB=2;*' -and $streamLimit.diagnostic -like '*BlockingSide=A/B*') 'Streaming limit profiles both sides securely'
    $svgA='<svg xmlns="http://www.w3.org/2000/svg"><rect width="1"/></svg>'
    $svgA='<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 20010904//EN" "http://www.w3.org/TR/2001/REC-SVG-20010904/DTD/svg10.dtd">'+[char]10+$svgA
    $svgB=$svgA.Replace('width="1"','width="2"')
    New-FixtureZip (Join-Path $a 'inline-limit.zip') @((Entry 'long.txt' ('a'*5000)))
    New-FixtureZip (Join-Path $b 'inline-limit.zip') @((Entry 'long.txt' ('b'*5000)))
    $inline=Compare-Fixture 'inline-limit.zip' 1000000 1000000 @{MaxCells=1000}
    Assert-True ($inline.status -ceq 'ObservedInternalBytes' -and $inline.packageCondition -ceq 'InternalContentDifferent' -and $inline.entries[0].diff.inlineStatus -ceq 'Inconclusive' -and $inline.entries[0].diff.rows.Count -eq 2) 'ZIP complete literal line diff with unavailable intraline highlight'
    Assert-True (($inline.entries[0].diff.rows[0].Text -ceq ('a'*5000)) -and ($inline.entries[0].diff.rows[1].Text -ceq ('b'*5000))) 'ZIP full lines preserved'
    New-FixtureZip (Join-Path $a 'images.zip') @((Entry 'asset.webp' 'A'),(Entry 'icon.svg' $svgA),(Entry 'only.png' 'raw'))
    New-FixtureZip (Join-Path $b 'images.zip') @((Entry 'asset.webp' 'B'),(Entry 'icon.svg' $svgB))
    $im=Compare-Fixture 'images.zip'
    Assert-True ($im.status -ceq 'ObservedInternalBytes' -and $im.packageCondition -ceq 'InternalContentDifferent') 'Images inside ZIP compared'
    $raster=@($im.entries|Where-Object {$_.path -ceq 'asset.webp'})[0]
    Assert-True ($raster.contentKind -ceq 'BinaryImage' -and $raster.textStatus -ceq 'NotApplicableBinaryImage' -and $raster.sha256A -cne $raster.sha256B -and $null -eq $raster.diff) 'ZIP binary image evidence'
    $vector=@($im.entries|Where-Object {$_.path -ceq 'icon.svg'})[0]
    Assert-True ($vector.contentKind -ceq 'SvgXml' -and $vector.textStatus -ceq 'Different' -and $vector.xmlStructure.status -ceq 'Different') 'ZIP SVG literal and structure'
    Assert-True (@($im.entries|Where-Object {$_.path -ceq 'only.png' -and $_.condition -ceq 'OnlyA' -and $_.contentKind -ceq 'BinaryImage'}).Count -eq 1) 'ZIP exclusive image'
    New-FixtureZip (Join-Path $a 'cross-kind.zip') @((Entry 'folder' 'file'))
    New-FixtureZip (Join-Path $b 'cross-kind.zip') @((Entry 'folder/child.txt' 'descendant'))
    $cross=Compare-Fixture 'cross-kind.zip'
    Assert-True ($cross.status -ceq 'ObservedInternalBytes' -and $cross.pathConflicts.Count -eq 1 -and $cross.pathConflicts[0].path -ceq 'folder' -and $cross.pathConflicts[0].kindA -ceq 'File' -and $cross.pathConflicts[0].kindB -ceq 'Directory') 'Cross-archive implicit directory conflict'
    Assert-True (@($cross.entries|Where-Object {$_.condition -ceq 'OnlyA'}).Count -eq 1 -and @($cross.entries|Where-Object {$_.condition -ceq 'OnlyB'}).Count -eq 1) 'Exact member identities remain separate'
    $r=Compare-Fixture 'definition.zip' 5
    Assert-True ($r.status -ceq 'Inconclusive' -and $r.packageCondition -ceq 'NotEstablished') 'Expansion bound'
    foreach($case in @('duplicate','traversal','case','conflict')){
        $bad=switch($case){
            'duplicate' {@((Entry 'x.txt' 'one'),(Entry 'x.txt' 'two'))}
            'traversal' {@((Entry '../escape.txt' 'no'))}
            'case' {@((Entry 'Foo/a.txt' 'one'),(Entry 'foo/b.txt' 'two'))}
            'conflict' {@((Entry 'folder' 'one'),(Entry 'folder/b.txt' 'two'))}
        }
        New-FixtureZip (Join-Path $a ($case+'.zip')) $common
        New-FixtureZip (Join-Path $b ($case+'.zip')) $bad
        $r=Compare-Fixture ($case+'.zip')
        Assert-True ($r.status -ceq 'Inconclusive' -and $r.packageCondition -ceq 'NotEstablished' -and $r.entries.Count -eq 0) "Reject $case"
    }
    New-FixtureZip (Join-Path $a 'crc.zip') @((Entry 'x.txt' 'hello')) 1
    New-FixtureZip (Join-Path $b 'crc.zip') @((Entry 'x.txt' 'hello')) 2
    # Corrupt declared CRC in both directory headers; native decompression alone
    # must not certify the member. No need to know the compressed byte offset.
    $path=Join-Path $b 'crc.zip'
    $bytes=[IO.File]::ReadAllBytes($path)
    for($i=0;$i -le $bytes.Length-46;$i++){
        if($bytes[$i] -eq 80 -and $bytes[$i+1] -eq 75 -and $bytes[$i+2] -eq 1 -and $bytes[$i+3] -eq 2){
            $bytes[$i+16]=$bytes[$i+16] -bxor 1;break
        }
    }
    $bytes[14]=$bytes[14] -bxor 1
    [IO.File]::WriteAllBytes($path,$bytes)
    $r=Compare-Fixture 'crc.zip'
    Assert-True ($r.status -ceq 'Inconclusive' -and $r.packageCondition -ceq 'NotEstablished') 'Reject corrupted CRC'
    New-FixtureZip (Join-Path $a 'dtd.zip') @((Entry 'Definition_X.xml' '<Product name="A" modelType="api"/>'))
    New-FixtureZip (Join-Path $b 'dtd.zip') @((Entry 'Definition_X.xml' '<!DOCTYPE Product [<!ENTITY x "x">]><Product name="A" modelType="api">&x;</Product>'))
    $r=Compare-Fixture 'dtd.zip'
    Assert-True ($r.status -ceq 'Partial' -and $r.definitionB.status -ceq 'Inconclusive' -and $r.packageCondition -ceq 'InternalContentDifferent') 'DTD blocked, verified binary evidence retained'
    New-FixtureZip (Join-Path $a 'external-dtd.zip') @((Entry 'Definition_X.xml' '<Product name="A" modelType="api"/>'))
    New-FixtureZip (Join-Path $b 'external-dtd.zip') @((Entry 'Definition_X.xml' '<!DOCTYPE Product SYSTEM "file:///C:/not-read"><Product name="B" modelType="api"/>'))
    $external=Compare-Fixture 'external-dtd.zip'
    Assert-True ($external.status -ceq 'ObservedInternalBytes' -and $external.definitionB.status -ceq 'Recognized' -and $external.definitionB.doctypeIgnored -and $external.definitionB.metadata.name -ceq 'B' -and $external.xmlStructure.status -ceq 'Different') 'Comparator-only external DOCTYPE fallback preserves Definition metadata'
    $smallBudget=Compare-Fixture 'definition.zip' 1000000 1000000 @{MaxResultRows=1}
    Assert-True ($smallBudget.status -ceq 'Partial' -and $smallBudget.memberCoverage -ceq 'VerifiedAllMembers' -and $smallBudget.xmlStructure.status -ceq 'Inconclusive' -and $smallBudget.nodeInventoryPolicy -ceq 'IndependentObservedSides') 'Main structural budget fail-closed'
    Assert-True ($smallBudget.definitionB.independentNodes.Count -eq $smallBudget.definitionB.inventory.nodeCount) 'Full B inventory retained without incomplete delta'
    # Shared verified-byte entry point and legacy archive path produce equivalent DOM/metadata.
    $file=Join-Path $a 'definition.zip'
    $archive=[IO.Compression.ZipFile]::OpenRead($file)
    try{
        $legacy=Read-BcDefinitionPackage -Path $file -Archive $archive -AllowQualifiedProduct
        $raw=Read-BcComplementaryBytes -Path $file -InternalPath $legacy.package.definitionEntry
        $verified=Read-BcDefinitionPackage -Path $file -Archive $archive -AllowQualifiedProduct -VerifiedMainBytes $raw -VerifiedMainPath $legacy.package.definitionEntry
        Assert-True ($verified.diagnostics.status -ceq 'Read' -and $legacy.document.OuterXml -ceq $verified.document.OuterXml) 'Verified capture and legacy reader equivalent DOM'
        Assert-True ((ConvertTo-Json $legacy.definition -Depth 10 -Compress) -ceq (ConvertTo-Json $verified.definition -Depth 10 -Compress)) 'Verified capture metadata identical'
        $mismatch=Read-BcDefinitionPackage -Path $file -Archive $archive -VerifiedMainBytes $raw -VerifiedMainPath 'definition_synthetic.xml'
        Assert-True ($mismatch.diagnostics.status -ceq 'Failed') 'Verified capture rejects case mismatch'
        $mismatch=Read-BcDefinitionPackage -Path $file -Archive $archive -VerifiedMainBytes ([byte[]]@(1)) -VerifiedMainPath $legacy.package.definitionEntry
        Assert-True ($mismatch.diagnostics.status -ceq 'Failed') 'Verified capture rejects length mismatch'
        $bounded=Read-BcDefinitionPackage -Path $file -Archive $archive -VerifiedMainBytes $raw -VerifiedMainPath $legacy.package.definitionEntry -MaxBytes 1
        Assert-True ($bounded.diagnostics.status -ceq 'Failed') 'Verified capture respects byte limit'
    }finally{$archive.Dispose()}
    Write-Host 'PASS package evidence, shared Definition reader, original text and hostile fixtures'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
