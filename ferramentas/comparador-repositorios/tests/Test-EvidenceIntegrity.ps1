$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
Add-Type -Path @((Join-Path $runtime 'ExactText.cs'),(Join-Path $runtime 'IndexedEvidenceStore.cs'),(Join-Path $runtime 'ZipIntegrity.cs'))
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$memory=[IO.MemoryStream]::new()
$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,1024,3)
try{
    $store.Append('a.txt',$null,'Different',$false,'{"text":"original"}')
    $store.Seal(1)
    Assert-True ($store.Read(1) -ceq '{"text":"original"}') 'Exact stored payload'
    # Synthetic adversarial mutation of the private backing stream, same size.
    $memory.Position=9;$memory.WriteByte(88)
    $rejected=$false
    try{[void]$store.Read(1)}catch{$rejected=$true}
    Assert-True ($rejected -and -not $store.IsSealed) 'Corruption faults the store'
    $rejected=$false
    try{[void]$store.Read(1)}catch{$rejected=$true}
    Assert-True $rejected 'Faulted store cannot serve further evidence'
}finally{$store.Dispose()}
Write-Host 'PASS per-record evidence integrity and fail-closed read'

# Verify equivalent literal Unicode round-trip and fail-closed behavior in both operational backings.
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('bc-evidence-integrity-'+[guid]::NewGuid().ToString('N'))
foreach($mode in @('RAM','SegmentFile')){
    foreach($fault in @('Truncate','Extend','Closed','BeforeSeal','BeforeAppend','InvalidId','None')){
        $backing=$null;$candidate=$null
        try{
            $backing=if($mode -ceq 'RAM'){[IO.MemoryStream]::new()}else{[IO.File]::Open($fixture,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
            $candidate=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,4096,3)
            $literal='{"text":"'+[char]0x00E9+'e'+[char]0x0301+[char]::ConvertFromUtf32(0x1F600)+'"}'
            $candidate.Append('a.skye',$null,'Different',$false,$literal)
            if($fault -cin @('BeforeSeal','BeforeAppend')){
                $backing.SetLength($backing.Length+1)
                $rejected=$false
                try{
                    if($fault -ceq 'BeforeSeal'){$candidate.Seal(1)}
                    else{$candidate.Append('b.skye',$null,'Equal',$false,'{}')}
                }catch{$rejected=$true}
                Assert-True ($rejected -and -not $candidate.IsSealed) "$mode $fault must reject changed length"
                $rejected=$false
                try{$candidate.Seal(1)}catch{$rejected=$true}
                Assert-True $rejected "$mode $fault must remain faulted"
                continue
            }
            $candidate.Seal(1)
            Assert-True ($candidate.Read(1) -ceq $literal) "$mode literal Unicode round trip"
            if($fault -ceq 'None'){continue}
            if($fault -ceq 'InvalidId'){
                $rejected=$false
                try{[void]$candidate.Read(2)}catch{$rejected=$true}
                Assert-True ($rejected -and $candidate.IsSealed -and $candidate.Read(1) -ceq $literal) "$mode invalid query must not fault valid evidence"
                continue
            }
            switch -CaseSensitive ($fault){
                'Truncate' {$backing.SetLength($backing.Length-1)}
                'Extend' {$backing.SetLength($backing.Length+1)}
                'Closed' {$backing.Dispose()}
            }
            $rejected=$false
            try{[void]$candidate.Read(1)}catch{$rejected=$true}
            Assert-True ($rejected -and -not $candidate.IsSealed) "$mode $fault must invalidate evidence"
            $rejected=$false
            try{[void]$candidate.Counts()}catch{$rejected=$true}
            Assert-True $rejected "$mode $fault must reject subsequent index queries"
        }finally{
            if($null -ne $candidate){$candidate.Dispose()}elseif($null -ne $backing){$backing.Dispose()}
            if($mode -ceq 'SegmentFile' -and [IO.File]::Exists($fixture)){[IO.File]::Delete($fixture)}
        }
    }
}
Write-Host 'PASS RAM/SegmentFile Unicode and backing stream fault isolation'

# Compressed run-scoped store: exact literal bytes, physical capacity, independent
# logical hash, corruption rejection, and plain small records.
$backing=[IO.MemoryStream]::new()
$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,8192,3,$true)
try{
    $literal='{"text":"'+(('synthetic-'+[char]0x00E9+[char]::ConvertFromUtf32(0x1F600)+' ')*10000)+'"}'
    $logical=[Text.Encoding]::UTF8.GetByteCount($literal)
    $store.Append('dense.skye',$null,'Different',$false,$literal)
    $store.Append('small.txt',$null,'Equal',$false,'{}')
    Assert-True ($store.PayloadBytes -lt 8192 -and $store.LogicalPayloadBytes -eq ($logical+2) -and $logical -gt 8192) 'Lossless record compression fits physical quota'
    $store.Seal(2)
    Assert-True ($store.Read(1) -ceq $literal -and $store.Read(2) -ceq '{}') 'Compressed and plain records round trip exactly'
    $backing.Position=0
    $old=$backing.ReadByte();$backing.Position=0;$backing.WriteByte([byte]($old -bxor 1))
    $rejected=$false
    try{[void]$store.Read(1)}catch{$rejected=$true}
    Assert-True ($rejected -and -not $store.IsSealed) 'Tampered compressed bytes fault the store'
}finally{$store.Dispose()}
$backing=[IO.MemoryStream]::new()
$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,1,2,$true)
try{
    $message=''
    try{$store.Append('x.txt',$null,'Equal',$false,'{}')}catch{$message=$_.Exception.Message}
    Assert-True ($message -like '*Used=0; Next=2; Limit=1; Remaining=1 bytes*' -and $store.PayloadBytes -eq 0) 'Precise physical quota failure'
}finally{$store.Dispose()}
$memory=[IO.MemoryStream]::new()
$direct=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,1MB,2,$false)
try{
    $literal='{"text":"'+('x'*16374)+[char]::ConvertFromUtf32(0x1F600)+('z'*70000)+'"}'
    $expected=[Text.Encoding]::UTF8.GetBytes($literal)
    $direct.Append('large.txt',$null,'Different',$false,$literal)
    Assert-True ([Convert]::ToBase64String($memory.ToArray()) -ceq [Convert]::ToBase64String($expected)) 'Direct bounded UTF-8 write exact bytes at scalar boundary'
    $direct.Seal(1)
    Assert-True ($direct.Read(1) -ceq $literal) 'Direct large record round trip'
}finally{$direct.Dispose()}
$memory=[IO.MemoryStream]::new();$cancelledStore=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,1MB,2,$true)
$cts=[Threading.CancellationTokenSource]::new()
try{
    $cts.Cancel();$rejected=$false
    try{$cancelledStore.Append('cancel.txt',$null,'Different','DeclaredText',$false,$literal,$null,$null,$false,$null,$null,$cts.Token)}catch{$rejected=$true}
    Assert-True ($rejected -and $cancelledStore.Count -eq 0 -and -not $cancelledStore.IsSealed) 'Cancelled append never registers evidence'
}finally{$cts.Dispose();$cancelledStore.Dispose()}
Write-Host 'PASS lossless bounded compressed evidence and capacity diagnostics'

# Cancellation during a read must not invalidate a previously sealed store.
foreach($compressed in @($false,$true)){
    $memory=[IO.MemoryStream]::new()
    $store=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,1MB,2,$compressed)
    $cts=[Threading.CancellationTokenSource]::new()
    try{
        $literal='{"text":"'+('x'*65525)+[char]::ConvertFromUtf32(0x1F600)+('y'*80000)+'"}'
        $store.Append('read.txt',$null,'Different',$false,$literal);$store.Seal(1)
        $cts.Cancel();$rejected=$false
        try{[void]$store.Read(1,$cts.Token)}catch{$rejected=$true}
        Assert-True ($rejected -and $store.IsSealed -and $store.Read(1) -ceq $literal) 'Cancelled read preserves valid seal; bounded hash verifies full Unicode payload'
    }finally{$cts.Dispose();$store.Dispose()}
}

# Speculative compression may count discarded bytes but must never retain
# beyond quota, including after a successful earlier record.
$memory=[IO.MemoryStream]::new();$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,32,3,$true)
try{
    $store.Append('first.txt',$null,'Equal',$false,'{}')
    $rejected=$false
    try{$store.Append('large.txt',$null,'Different',$false,('{"text":"'+('q'*100000)+'"}'))}catch{$rejected=$_.Exception.Message -like '*Evidence byte limit exceeded*'}
    Assert-True ($rejected -and $store.Count -eq 1 -and $memory.Length -eq 2 -and -not $store.IsSealed) 'Compression quota rolls back speculative bytes without registering a record'
}finally{$store.Dispose()}
# Random valid Unicode is intentionally hard to compress; accepted result
# remains exact whether the compressor chooses compressed or literal bytes.
$rng=[Random]::new(142);$sb=[Text.StringBuilder]::new()
for($i=0;$i -lt 30000;$i++){[void]$sb.Append([char]$rng.Next(33,127))}
$randomJson=ConvertTo-Json -InputObject ($sb.ToString()) -Compress
$memory=[IO.MemoryStream]::new();$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,1MB,2,$true)
try{$store.Append('random.txt',$null,'Different',$false,$randomJson);$store.Seal(1);Assert-True ($store.Read(1) -ceq $randomJson) 'Speculative compression roundtrip preserves exact string'}finally{$store.Dispose()}

# Stream transport must preserve exact UTF-8 and per-record compressed hashes.
foreach($compress in @($false,$true)){
    $backing=[IO.MemoryStream]::new();$streamStore=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,1048576,2,$compress)
    $spool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),[Threading.CancellationToken]::None)
    try{
        $payload='{"text":"'+('a'*10000)+[char]0x00e9+[char]::ConvertFromUtf32(0x1f600)+'"}'
        $spool.Write($payload.Substring(0,10));$spool.Write($payload.Substring(10));$spool.Complete()
        Assert-True ($spool.Characters -eq $payload.Length) 'Spool counts UTF-16 characters'
        $streamStore.AppendSpool('stream.txt',$null,'Different','Text',$false,$spool,$null,$null,$false,$null,$null,[Threading.CancellationToken]::None)
        $streamStore.Seal(1)
        Assert-True ($streamStore.Read(1) -ceq $payload) 'Stream evidence exact roundtrip'
        Assert-True ($streamStore.LogicalPayloadBytes -eq [Text.Encoding]::UTF8.GetByteCount($payload)) 'Stream logical bytes'
        if($compress){Assert-True ($streamStore.PayloadBytes -lt $streamStore.LogicalPayloadBytes) 'Stream evidence compressed'}
    }finally{$spool.Dispose();$streamStore.Dispose()}
}

# Strict decoder must preserve a split multibyte scalar and record boundaries.
foreach($compress in @($false,$true)){
    $memory=[IO.MemoryStream]::new();$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,1MB,2,$compress)
    try{
        $boundary=('a'*65535)+[char]::ConvertFromUtf32(0x1f600)+('b'*90000)+[char]0x00e9
        $store.Append('boundary.txt',$null,'Different',$false,$boundary)
        $store.Append('after.txt',$null,'Equal',$false,'{}');$store.Seal(2)
        Assert-True ($store.Read(1) -ceq $boundary -and $store.Read(2) -ceq '{}') 'Bounded decoding preserves split scalar and adjacent record'
    }finally{$store.Dispose()}
}

# Selective member crosses frames; later unrelated corruption only fails full read.
$backing=[IO.MemoryStream]::new()
$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,8MB,2,$true)
$spool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),[Threading.CancellationToken]::None)
try{
    $prefix='{"before":"'+('p'*1048560)+'","member":'
    $member='{"text":"'+[char]::ConvertFromUtf32(0x1f600)+('m'*1100000)+'"}'
    $suffix=',"after":"'+('s'*2100000)+'"}'
    $spool.Write($prefix);$begin=$spool.BeginSegment();$spool.Write($member);$spool.EndSegment('/package/entries/0',$begin)
    $spool.Write($suffix);$spool.Complete()
    $store.AppendSpool('segmented.zip',$null,'Different','Zip',$false,$spool,$null,$null,$false,$null,$null,[Threading.CancellationToken]::None)
    $store.Seal(1)
    Assert-True ($store.HasSegment(1,'/package/entries/0') -and $store.SegmentKeys(1).Count -eq 1) 'Segment index retained'
    Assert-True ($store.ReadSegment(1,'/package/entries/0',[Threading.CancellationToken]::None) -ceq $member) 'Cross-frame selective exact JSON'
    Assert-True ($store.Read(1) -ceq ($prefix+$member+$suffix)) 'Framed full record exact reconstruction'
    $backing.Position=$backing.Length-1;$old=$backing.ReadByte();$backing.Position=$backing.Length-1;$backing.WriteByte([byte]($old -bxor 1))
    Assert-True ($store.ReadSegment(1,'/package/entries/0',[Threading.CancellationToken]::None) -ceq $member) 'Selective read ignores unrelated frame'
    $rejected=$false
    try{[void]$store.Read(1)}catch{$rejected=$true}
    Assert-True ($rejected -and -not $store.IsSealed) 'Framed full read detects unrelated frame corruption'
}finally{$spool.Dispose();$store.Dispose()}

# Projection omits only indexed diff arrays; canonical record remains exact.
$backing=[IO.MemoryStream]::new();$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,8MB,1,$true)
$spool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),[Threading.CancellationToken]::None)
try{
    $prefix='{"rows":';$rows='["'+('d'*2200000)+'"]';$suffix=',"keep":"'+[char]::ConvertFromUtf32(0x1f600)+'"}'
    $spool.Write($prefix);$start=$spool.BeginSegment();$spool.Write($rows);$spool.EndSegment('/package/entries/0/diff/rows',$start)
    $spool.SetDiffSegmentInfo('/package/entries/0/diff/rows',1,$true)
    $spool.Write($suffix);$spool.Complete()
    $store.AppendSpool('projection.zip',$null,'Different','Zip',$false,$spool,$null,$null,$false,$null,$null,[Threading.CancellationToken]::None)
    $store.Seal(1)
    Assert-True ($store.ReadMemberDiffProjection(1,[Threading.CancellationToken]::None) -ceq ($prefix+'[]'+$suffix)) 'Visible projection omits only diff rows'
    Assert-True ($store.GetDiffSegment(1,'/package/entries/0/diff/rows').Reviewable) 'Review metadata retained'
    Assert-True ($store.ReadSegment(1,'/package/entries/0/diff/rows',[Threading.CancellationToken]::None) -ceq $rows) 'Deferred rows exact'
    Assert-True ($store.Read(1) -ceq ($prefix+$rows+$suffix)) 'Projection never changes canonical evidence'
}finally{$spool.Dispose();$store.Dispose()}

# Block-level spool accounting: boundaries are exact UTF-8, including split
# supplementary scalars, and the final short frame never exposes buffer padding.
$memory=[IO.MemoryStream]::new();$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,8MB,1,$true)
$spool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),[Threading.CancellationToken]::None)
try{
    $prefix='{"payload":"'+('x'*1048567)
    $spool.Write($prefix)
    $scalar=[char]::ConvertFromUtf32(0x1f600)
    $spool.Write([char]$scalar[0]);$spool.Write([char]$scalar[1])
    $spool.Write(('y'*1000000)+'"}');$spool.Complete()
    $expected=$prefix+$scalar+('y'*1000000)+'"}'
    Assert-True ($spool.LogicalBytes -eq [Text.Encoding]::UTF8.GetByteCount($expected)) 'Block-level spool exact bytes'
    $store.AppendSpool('buffered.txt',$null,'Different','Text',$false,$spool,$null,$null,$false,$null,$null,[Threading.CancellationToken]::None)
    $store.Seal(1)
    Assert-True ($store.Read(1) -ceq $expected) 'Reusable frame buffers preserve exact final short frame'
}finally{$spool.Dispose();$store.Dispose()}

# Supplementary projection and chunk reads keep exact canonical bytes.
$memory=[IO.MemoryStream]::new();$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,8MB,1,$true)
$spool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),[Threading.CancellationToken]::None)
try{
    $key='/package/definitionA/independentNodes'
    $spool.Write('{"nodes":');$arrayStart=$spool.BeginSegment();$spool.Write('[')
    $chunkStart=$spool.BeginSegment();$first=(@(1..256)-join ',');$spool.Write($first);$spool.EndSegment($key+'/@0',$chunkStart)
    $spool.Write(',');$chunkStart=$spool.BeginSegment();$spool.Write('257');$spool.EndSegment($key+'/@1',$chunkStart)
    $spool.Write(']');$spool.EndSegment($key,$arrayStart);$spool.SetArraySegmentInfo($key,257,2,$true)
    $spool.Write('}');$spool.Complete()
    $store.AppendSpool('supplementary.zip',$null,'Different','Zip',$false,$spool,$null,$null,$false,$null,$null,[Threading.CancellationToken]::None);$store.Seal(1)
    Assert-True ($store.GetArraySegment(1,$key).RowCount -eq 257 -and $store.GetArraySegment(1,$key).ChunkCount -eq 2) 'Indexed array cardinality'
    Assert-True ($store.ReadArrayChunk(1,$key,0,[Threading.CancellationToken]::None) -ceq ('['+$first+']') -and $store.ReadArrayChunk(1,$key,1,[Threading.CancellationToken]::None) -ceq '[257]') 'Exact chunk JSON'
    Assert-True ($store.ReadDetailProjection(1,$true,[Threading.CancellationToken]::None) -ceq '{"nodes":[]}') 'Supplementary projection'
    Assert-True ($store.Read(1) -ceq ('{"nodes":['+$first+',257]}')) 'Canonical array remains intact'
}finally{$spool.Dispose();$store.Dispose()}

# Canonical export bytes are exact for legacy and framed records; destination
# rejection must not invalidate a previously verified session.
foreach($framed in @($false,$true)){
    $memory=[IO.MemoryStream]::new();$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,8MB,1,$true)
    $spool=$null;$output=[IO.MemoryStream]::new()
    try{
        $payload='{"literal":"'+('x'*1100000)+[char]::ConvertFromUtf32(0x1f600)+'"}'
        if($framed){
            $spool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),[Threading.CancellationToken]::None)
            $spool.Write($payload);$spool.Complete()
            $store.AppendSpool('export.txt',$null,'Different','Text',$false,$spool,$null,$null,$false,$null,$null,[Threading.CancellationToken]::None)
        }else{$store.Append('export.txt',$null,'Different',$false,$payload)}
        $store.Seal(1)
        $hash=$store.CopyRecordTo(1,$output,[Threading.CancellationToken]::None)
        $expected=[Text.Encoding]::UTF8.GetBytes($payload)
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$expectedHash=[BitConverter]::ToString($sha.ComputeHash($expected)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        Assert-True ($hash -ceq $expectedHash -and $store.RecordLogicalBytes(1) -eq $expected.Length -and [Text.Encoding]::UTF8.GetString($output.ToArray()) -ceq $payload) 'Canonical streamed export exact bytes and digest'
        $closed=[IO.MemoryStream]::new();$closed.Dispose();$rejected=$false
        try{[void]$store.CopyRecordTo(1,$closed,[Threading.CancellationToken]::None)}catch{$rejected=$true}
        Assert-True ($rejected -and $store.IsSealed) 'Rejected export destination preserves session'
    }finally{if($spool){$spool.Dispose()};$output.Dispose();$store.Dispose()}
}

# Cross-process transport is exact, paged, bounded and fail-closed.
$token=[Threading.CancellationToken]::None
$source=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),$token)
$pipe=[IO.MemoryStream]::new()
$target=$null;$received=$null;$transportStore=$null
try{
    $source.Write('{"rows":')
    $start=$source.BeginSegment()
    $literal='["'+[char]::ConvertFromUtf32(0x1F600)+('x'*70000)+'"]'
    $source.Write($literal);$source.EndSegment('/rows',$start)
    $source.SetArraySegmentInfo('/rows',1,1,$true)
    $source.Write('}');$source.Complete()
    $source.WriteTransport($pipe,'{"ordinal":1}',$token)
    $wire=$pipe.ToArray()
    $pipe.Position=0
    $received=[CentralBC.Comparator.EvidenceJsonSpool]::ReadTransport($pipe,[IO.MemoryStream]::new(),1MB,$token)
    Assert-True ($received.Envelope -ceq '{"ordinal":1}' -and $received.Spool.LogicalBytes -eq $source.LogicalBytes -and $received.Spool.SegmentCount -eq 1) 'Authenticated process transfer preserves metadata and range'
    $transportStore=[CentralBC.Comparator.IndexedEvidenceStore]::new([IO.MemoryStream]::new(),1MB,1)
    $transportStore.AppendSpool('transfer.zip',$null,'Different','Zip',$false,$received.Spool,$null,$null,$false,$null,$null,$token)
    $transportStore.Seal(1)
    Assert-True ($transportStore.Read(1) -ceq ('{"rows":'+$literal+'}') -and $transportStore.ReadSegment(1,'/rows',$token) -ceq $literal) 'Imported payload and segment are byte exact'
    foreach($mode in @('Corrupt','Truncate','Trailing','Quota','Cancelled')){
        [byte[]]$bad=$wire.Clone()
        $limit=1MB;$cts=[Threading.CancellationTokenSource]::new()
        switch($mode){
            'Corrupt' {$bad[$bad.Length-33]=$bad[$bad.Length-33] -bxor 1}
            'Truncate' {$bad=[byte[]]$bad[0..($bad.Length-2)]}
            'Trailing' {$bad=[byte[]]($bad+0)}
            'Quota' {$limit=1}
            'Cancelled' {$cts.Cancel()}
        }
        $input=[IO.MemoryStream]::new($bad);$target=[IO.MemoryStream]::new();$rejected=$false
        try{
            try{$invalid=[CentralBC.Comparator.EvidenceJsonSpool]::ReadTransport($input,$target,$limit,$cts.Token);$invalid.Dispose()}catch{$rejected=$true}
            Assert-True ($rejected -and -not $target.CanRead) ('Invalid transfer rejected and target disposed: '+$mode)
        }finally{$input.Dispose();$target.Dispose();$cts.Dispose()}
    }
}finally{
    if($transportStore){$transportStore.Dispose()};if($received){$received.Dispose()}
    $source.Dispose();$pipe.Dispose()
}
Write-Host 'PASS isolated process evidence transport, integrity, bounds and cleanup'

# Verify 64-bit transport metadata on the ordinary, quick path. A declared
# oversized length with truncated payload must not become a readable spool.
$spool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),$token)
$pipe=[IO.MemoryStream]::new()
try{
    $spool.Write('{"x":1}');$spool.Complete();$spool.WriteTransport($pipe,'{}',$token)
    $wire=$pipe.ToArray()
    Assert-True ([BitConverter]::ToInt32($wire,4) -eq 0x33435042) '64-bit isolated protocol version with navigation'
    Assert-True ([BitConverter]::ToInt64($wire,8) -eq $spool.LogicalBytes) '64-bit logical length'
    [Array]::Copy([BitConverter]::GetBytes(2147483648L),0,$wire,8,8)
    $input=[IO.MemoryStream]::new($wire);$target=[IO.MemoryStream]::new();$rejected=$false
    try{try{$unexpected=[CentralBC.Comparator.EvidenceJsonSpool]::ReadTransport($input,$target,8GB,$token);$unexpected.Dispose()}catch{$rejected=$true}
        Assert-True ($rejected -and -not $target.CanRead) 'Truncated large logical transfer rejected'
    }finally{$input.Dispose();$target.Dispose()}
}finally{$pipe.Dispose();$spool.Dispose()}

# Navigation metadata crosses the authenticated process boundary without
# replacing the canonical JSON. Pair at a page boundary is tested elsewhere.
$navSource=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),$token)
$navPipe=[IO.MemoryStream]::new();$navStore=$null;$navReceived=$null
try{
    $literal=[CentralBC.Comparator.ExactText]::Compare("same`nold`n","same`nnew`n",100,10000,$token)
    $builder=[CentralBC.Comparator.DiffNavigationBuilder]::new($literal.Rows.Length)
    $builder.AddPage($literal.Rows,$token)
    $navSource.Write('{"rows":');$start=$navSource.BeginSegment()
    $json=ConvertTo-Json -InputObject $literal.Rows -Depth 20 -Compress
    $navSource.Write($json)
    $navSource.StageDiffNavigation('/rows',$builder.Finish())
    $navSource.EndSegment('/rows',$start);$navSource.SetDiffSegmentInfo('/rows',$literal.Rows.Length,$true)
    $navSource.Write('}');$navSource.Complete();$navSource.WriteTransport($navPipe,'{}',$token);$navPipe.Position=0
    $navReceived=[CentralBC.Comparator.EvidenceJsonSpool]::ReadTransport($navPipe,[IO.MemoryStream]::new(),1MB,$token)
    $navStore=[CentralBC.Comparator.IndexedEvidenceStore]::new([IO.MemoryStream]::new(),1MB,1)
    $navStore.AppendSpool('fixture.txt',$null,'Different','DeclaredText',$false,$navReceived.Spool,$null,$null,$false,$null,$null,$token);$navStore.Seal(1)
    $layout=$navStore.GetDiffNavigationLayout(1,'/rows',$false,$true,3,$token)
    Assert-True ($layout -and $layout.OriginalTotal -eq 3 -and $layout.Count -eq 2 -and $layout.Get(1).kind -ceq 'Aligned') 'Authenticated navigation transported with exact split alignment'
    Assert-True ($navStore.ReadSegment(1,'/rows',$token) -ceq $json) 'Navigation does not replace canonical literals'
}finally{if($navStore){$navStore.Dispose()};if($navReceived){$navReceived.Dispose()};$navPipe.Dispose();$navSource.Dispose()}

# Exact UTF-8 page boundaries (including a surrogate pair crossing 64 KiB).
$literalSpool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),$token)
$literalStore=$null
try{
    $prefix='{"package":{"entries":[{"historyA":{"status":"PartialKnownFields","literalText":'
    $literal='"'+('x'*(65535-$prefix.Length-1))+[char]::ConvertFromUtf32(0x1F600)+('y'*65536)+'"'
    $suffix='}}]}}'
    $literalSpool.Write($prefix);$start=$literalSpool.BeginSegment()
    $literalSpool.Write($literal);$literalSpool.EndSegment('/package/entries/0/historyA/literalText',$start)
    $literalSpool.Write($suffix);$literalSpool.Complete()
    $literalStore=[CentralBC.Comparator.IndexedEvidenceStore]::new([IO.MemoryStream]::new(),1MB,1)
    $literalStore.AppendSpool('literal.zip',$null,'Different','Zip',$false,$literalSpool,$null,$null,$false,$null,$null,$token);$literalStore.Seal(1)
    $expected=$prefix+'null'+$suffix
    Assert-True ($literalStore.ReadDetailProjection(1,$true,$token) -ceq $expected -and $literalStore.DetailProjectionLogicalBytes(1,$true) -eq $expected.Length) 'Deferred history scalar projection exact size'
    Assert-True ($literalStore.ReadDetailProjection(1,$false,$token) -ceq ($prefix+$literal+$suffix)) 'Member-only projection preserves history literal'
    foreach($key in @('','/package/entries/0/historyA/literalText')){
        $first=$literalStore.ReadEvidenceTextPage(1,$key,0,$token)
        $builder=[Text.StringBuilder]::new();[long]$previous=0
        for($i=0;$i -lt $first.PageCount;$i++){
            $page=$literalStore.ReadEvidenceTextPage(1,$key,$i,$token)
            Assert-True ($page.StartByte -eq $previous -and $page.EndByte -gt $page.StartByte) 'Paged literal byte continuity'
            [void]$builder.Append($page.Text);$previous=$page.EndByte
        }
        $reference=if($key){$literal}else{$prefix+$literal+$suffix}
        Assert-True ($builder.ToString() -ceq $reference -and $previous -eq [Text.Encoding]::UTF8.GetByteCount($reference)) 'Paged JSON reconstructs exact Unicode'
    }
}finally{if($literalStore){$literalStore.Dispose()};$literalSpool.Dispose()}
