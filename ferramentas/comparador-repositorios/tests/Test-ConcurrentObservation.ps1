# Synthetic fixtures; compare complete Pair JSON, not only counts.
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'bundle-export.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
function Write-FixtureZip($path,$xml){
    $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        $entry=$archive.CreateEntry('Definition_Synthetic.xml')
        $entry.LastWriteTime=[DateTimeOffset]::new(2024,1,1,0,0,0,[TimeSpan]::Zero)
        $data=$entry.Open()
        try{$bytes=[Text.Encoding]::UTF8.GetBytes($xml);$data.Write($bytes,0,$bytes.Length)}finally{$data.Dispose()}
        $history=$archive.CreateEntry('Editor/History.log')
        $history.LastWriteTime=$entry.LastWriteTime
        $data=$history.Open()
        try{
            $h='<History>'+('<Entry Prop="p" User="" NewStr="&#xA; &#x85; &#x2028; &#x2029; &#x1F600; &quot;"><Node Name="n"><Parent Name=""/></Node></Entry>'*300)+'</History>'
            $bytes=[Text.Encoding]::UTF8.GetBytes($h);$data.Write($bytes,0,$bytes.Length)
        }finally{$data.Dispose()}
    }finally{if($archive){$archive.Dispose()}else{$stream.Dispose()}}
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-concurrent-'+[guid]::NewGuid().ToString('N'))
$serial=$null;$parallel=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$workspace=Join-Path $root 'workspace'
    foreach($dir in @($a,$b,$workspace)){[void][IO.Directory]::CreateDirectory($dir)}
    $xmlA='<Product name="SyntheticA" modelType="api"><UUID>u</UUID><TargetUUID>u</TargetUUID>'+('<Item a="old">A</Item>'*300)+'</Product>'
    $xmlB='<Product name="SyntheticB" modelType="process"><UUID>v</UUID><TargetUUID>v</TargetUUID>'+('<Item a="new">B</Item>'*300)+'</Product>'
    for($i=0;$i -lt 6;$i++){
        Write-FixtureZip (Join-Path $a ('fixture-{0}.zip' -f $i)) $xmlA
        Write-FixtureZip (Join-Path $b ('fixture-{0}.zip' -f $i)) $xmlB
    }
    [IO.File]::WriteAllText((Join-Path $a 'same.txt'),'same');[IO.File]::WriteAllText((Join-Path $b 'same.txt'),'same')
    [IO.File]::WriteAllText((Join-Path $a 'only.skye'),'exclusive')
    [IO.File]::WriteAllText((Join-Path $a 'diff.skye'),'A');[IO.File]::WriteAllText((Join-Path $b 'diff.skye'),'B')
    $denseA=('old'+[char]10)*300;$denseB=('new'+[char]10)*300
    [IO.File]::WriteAllText((Join-Path $a 'dense.txt'),$denseA);[IO.File]::WriteAllText((Join-Path $b 'dense.txt'),$denseB)
    [IO.File]::WriteAllText((Join-Path $a 'small.xml'),$xmlA);[IO.File]::WriteAllText((Join-Path $b 'small.xml'),$xmlB)
    # The diagnostic initializes its own verified runtime. Exercise it exactly
    # as an independent invocation, not in the test's already loaded host.
    $hostPath=Join-Path $PSHOME $(if($PSVersionTable.PSEdition -eq 'Core'){'pwsh.exe'}else{'powershell.exe'})
    $targetProfile=& $hostPath -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'Measure-IncompletePair.ps1') -FileA (Join-Path $a 'fixture-0.zip') -FileB (Join-Path $b 'fixture-0.zip') -RunDiff -RunCompactAlignment
    if($LASTEXITCODE -ne 0){throw 'Explicit pair diagnostic child failed.'}
    $targetProfile=$targetProfile -join [Environment]::NewLine
    $targetProfile=$targetProfile|ConvertFrom-Json
    Assert-True ($targetProfile.status -ceq 'ObservedDiagnosticOnly' -and $targetProfile.members.Count -eq 2 -and @($targetProfile.members|Where-Object {$_.A.xmlStatus -ceq 'Observed' -and $_.B.xmlStatus -ceq 'Observed'}).Count -eq 2) 'Explicit pair diagnostic observes both XML members without repository traversal'
    Assert-True ($null -eq $targetProfile.members[0].PSObject.Properties['member'] -and @($targetProfile.members|Where-Object {$_.diffStatus -ceq 'Complete'}).Count -eq 2) 'Explicit pair diagnostic omits member names and provides diff status'
    Assert-True (@($targetProfile.members|Where-Object {$_.compactAlignment.status -ceq 'Aligned' -and $_.compactAlignment.indexBytes -gt 0 -and $_.compactAlignment.rows -gt 0}).Count -eq 2) 'Explicit pair diagnostic can establish compact alignment without disclosing content'
    # Production replay runs in its own supervised process. No raw source or
    # persistent spool survives; parent validates bounded JSON and exit status.
    $isolated=& (Join-Path $PSScriptRoot 'Invoke-IsolatedPairDiagnostic.ps1') -FileA (Join-Path $a 'fixture-0.zip') -FileB (Join-Path $b 'fixture-0.zip') -WorkspaceDirectory $workspace -TimeoutSeconds 180
    Assert-True ($isolated.status -ceq 'ObservedDiagnosticOnly' -and $isolated.childExitCode -eq 0 -and $isolated.profile.production.status -ceq 'ObservedInternalBytes' -and $isolated.profile.production.serialized -and $isolated.profile.production.segments -gt 0) ('Isolated production replay: '+$isolated.status+'; exit='+$isolated.childExitCode+'; type='+$isolated.failure.type+'; line='+$isolated.failure.line)
    Assert-True (@(Get-ChildItem -LiteralPath $workspace -Force).Count -eq 0) 'Isolated replay disposes temporary evidence'
    $missing=& (Join-Path $PSScriptRoot 'Invoke-IsolatedPairDiagnostic.ps1') -FileA (Join-Path $a 'missing.zip') -FileB (Join-Path $b 'fixture-0.zip') -WorkspaceDirectory $workspace -TimeoutSeconds 180
    Assert-True ($missing.status -ceq 'ChildFailed' -and $missing.childExitCode -eq 92 -and $null -eq $missing.profile) 'Isolated failure returns no raw child diagnostic'
    $plan=[CentralBC.Comparator.Pairing]::Plan([CentralBC.Comparator.Discovery]::Inventory($a,100),[CentralBC.Comparator.Discovery]::Inventory($b,100))
    $heavy=@($plan|Where-Object {$_.A.Count -and $_.A[0].RelativePath -ceq 'fixture-0.zip'})[0]
    $light=@($plan|Where-Object {$_.A.Count -and $_.A[0].RelativePath -ceq 'diff.skye'})[0]
    $heavyBytes=[CentralBC.Comparator.WorkerCapacity]::EstimatePairBytes($heavy,268435456,500000,16000000,1073741824)
    $prep=[CentralBC.Comparator.WorkerCapacity]::PackagePreparationBytes($heavy,268435456)
    $captured=[CentralBC.Comparator.PairCoordinator]::CaptureFile([CentralBC.Comparator.Discovery]::Inventory($a,100),[CentralBC.Comparator.Discovery]::Inventory($b,100),$heavy,268435456)
    $profile=[CentralBC.Comparator.WorkerCapacity]::ProfileCapturedPackage($captured,$heavyBytes,2000,67108864,268435456,16000000,[Threading.CancellationToken]::None)
    Assert-True ($prep -ge 768MB -and $profile -ge 768MB -and $profile -lt $heavyBytes) 'Bounded stable captures support a lower estimate only after directory validation'
    $rejected=$false;$profileCts=[Threading.CancellationTokenSource]::new()
    try{
        $profileCts.Cancel()
        try{[void][CentralBC.Comparator.WorkerCapacity]::ProfileCapturedPackage($captured,$heavyBytes,2000,67108864,268435456,16000000,$profileCts.Token)}catch{$rejected=$true}
        Assert-True $rejected 'Admission profile respects cancellation'
    }finally{$profileCts.Dispose()}
    $invalidProfile=[CentralBC.Comparator.WorkerCapacity]::ProfileCapturedPackage($captured,$heavyBytes,1,67108864,268435456,16000000,[Threading.CancellationToken]::None)
    Assert-True ($invalidProfile -eq $heavyBytes) 'Directory beyond configured limit retains full reservation'
    $captured=$null
    $capacitySpool=[CentralBC.Comparator.EvidenceJsonSpool]::new([IO.MemoryStream]::new(),[Threading.CancellationToken]::None)
    try{
        $capacitySpool.Write('{"x":');$start=$capacitySpool.BeginSegment();$capacitySpool.Write('1');$capacitySpool.EndSegment('/x',$start);$capacitySpool.Write('}');$capacitySpool.Complete()
        $completedReserve=[CentralBC.Comparator.WorkerCapacity]::CompletedSpoolReservation($heavyBytes,$capacitySpool)
        Assert-True ($completedReserve -ge 768MB -and $completedReserve -lt $heavyBytes -and $capacitySpool.EstimateIndexRetentionBytes() -gt 0) 'Completed spool reservation reflects retained index'
        Assert-True ([CentralBC.Comparator.WorkerCapacity]::CompletedSpoolReservation(768MB,$capacitySpool) -eq 768MB -and [CentralBC.Comparator.WorkerCapacity]::CompletedSpoolReservation($heavyBytes,$null) -eq $heavyBytes) 'Completed reservation never grows or releases an unknown graph'
    }finally{$capacitySpool.Dispose()}
    $lightBytes=[CentralBC.Comparator.WorkerCapacity]::EstimatePairBytes($light,268435456,500000,16000000,1073741824)
    Assert-True ($lightBytes -lt $heavyBytes -and [CentralBC.Comparator.WorkerCapacity]::CanAdmit($lightBytes,$lightBytes,4GB) -and -not [CentralBC.Comparator.WorkerCapacity]::CanAdmit($lightBytes,$heavyBytes,4GB) -and -not [CentralBC.Comparator.WorkerCapacity]::CanAdmit($lightBytes,$lightBytes,-1)) 'Weighted admission distinguishes light and complex tasks; fails conservative under pressure'
    $smallXml=@($plan|Where-Object {$_.A.Count -and $_.A[0].RelativePath -ceq 'small.xml'})[0]
    $xmlBytes=[CentralBC.Comparator.WorkerCapacity]::EstimatePairBytes($smallXml,268435456,500000,16000000,1073741824)
    Assert-True ($xmlBytes -ge 768MB -and $xmlBytes -lt $heavyBytes) 'Standalone XML reserve uses observed size rather than ZIP expansion budget'
    $uncapturedReserve=[CentralBC.Comparator.WorkerCapacity]::EstimatePairBytes($heavy,1,500000,16000000,1073741824)
    Assert-True ($uncapturedReserve -ge 768MB -and $uncapturedReserve -lt $heavyBytes) 'ZIP above capture limit does not reserve an impossible deep analysis'
    # Deterministic samples: 20 observed light tasks, then an untrained
    # category must suppress ETA until at least two samples of that category.
    $etaPlan=New-Object 'CentralBC.Comparator.PairItem[]' 24
    for($i=0;$i -lt 24;$i++){$etaPlan[$i]=if($i -lt 20){$light}else{$heavy}}
    $eta=[CentralBC.Comparator.PairProgressEstimate]::new($etaPlan)
    for($i=0;$i -lt 20;$i++){$eta.Record($i,100)}
    Assert-True ($eta.UntrainedRemaining -eq 4 -and $eta.EstimateRemainingMs(10000,4) -lt 0) 'ETA refuses untrained remaining category'
    $eta.Record(20,1000);$eta.Record(21,1000)
    Assert-True ($eta.UntrainedRemaining -eq 0 -and [Math]::Abs($eta.EstimateRemainingMs(12000,4)-6000) -lt 1) 'ETA learns remaining category and wall throughput'
    $eta.Record(22,1000);$eta.Record(23,1000)
    Assert-True ($eta.EstimateRemainingMs(14000,4) -eq 0) 'ETA complete'
    $sample=[CentralBC.Comparator.WorkerCapacity]::SampleMemory()
    Assert-True ($sample.privateBytes -gt 0 -and $sample.workingSetBytes -gt 0 -and $sample.managedBytes -ge 0) 'Process memory samples are available'
    Assert-True ([CentralBC.Comparator.WorkerCapacity]::AdmissionAvailableBytes() -ge 0) 'Windows physical/commit admission headroom'
    # Independent pre-serialization observation contract, no internal transport fields.
    $raw=@(Invoke-BcRepositoryObservation -A $a -B $b -MaxWorkers 1|Where-Object {$_.event -ceq 'Pair'}|ForEach-Object {ConvertTo-Json -InputObject $_ -Depth 100 -Compress -WarningAction Stop})
    $serial=New-BcComparisonSession -A $a -B $b -MaxWorkers 1
    $parallel=New-BcComparisonSession -A $a -B $b -MaxWorkers 4 -SerializationMode Workers -WorkspaceDirectory $workspace
    Assert-True ($serial.status -ceq 'ObservedStable' -and $parallel.status -ceq 'ObservedStable') "Stable sessions: $($serial.diagnostic) / $($parallel.diagnostic)"
    Assert-True ($serial.observedCount -eq $parallel.observedCount -and $serial.final.revalidatedFiles -eq $parallel.final.revalidatedFiles) 'Identical cardinality/revalidation'
    for($id=1;$id -le $serial.observedCount;$id++){
        Assert-True ($serial.store.Read($id) -ceq $raw[$id-1]) "Serialized transport changed raw evidence at record $id"
        Assert-True ($serial.store.Read($id) -ceq $parallel.store.Read($id)) "Exact ordinal evidence differs at record $id"
    }
    $diskCoordinator=New-BcComparisonSession -A $a -B $b -MaxWorkers 1 -WorkspaceDirectory $workspace -SerializationMode Coordinator
    try{
        Assert-True ($diskCoordinator.status -ceq 'ObservedStable') "Disk coordinator incremental session: $($diskCoordinator.diagnostic)"
        for($id=1;$id -le $serial.observedCount;$id++){
            Assert-True ($diskCoordinator.store.Read($id) -ceq $raw[$id-1]) "Disk coordinator changed raw evidence at record $id"
        }
        $denseCount=$diskCoordinator.final.timings.nativeSerializationOutcomes.IncrementalSpool
        Assert-True ($denseCount -gt 0 -and $denseCount -le $diskCoordinator.observedCount) 'Dense disk coordinator pairs use incremental spool'
        Assert-True ($parallel.final.timings.nativeSerializationOutcomes.IncrementalSpool -eq $denseCount) 'Same dense pairs use disk spool in worker mode'
    }finally{if($diskCoordinator.store){$diskCoordinator.store.Dispose()}}
    # Host-specific nested nulls, arrays, long strings and supplementary scalars.
    $wireFixture=[pscustomobject]@{empty=@();single=@('x');absent=$(if($false){'x'});explicit=$null;payload=('z'*70000)+[char]::ConvertFromUtf32(0x1f600);nested=[ordered]@{a=@(1,$null,2);b=''}}
    $spoolContext=[pscustomobject]@{A=$a;B=$b;Directory=$workspace;IdentityA=$diskCoordinator.initial.rootIdentityA;IdentityB=$diskCoordinator.initial.rootIdentityB}
    $referenceFixture=ConvertTo-Json -InputObject $wireFixture -Depth 100 -Compress -WarningAction Stop
    $fixtureSpool=New-BcPairWireSpool $wireFixture ([Threading.CancellationToken]::None) $spoolContext
    $fixtureStore=[CentralBC.Comparator.IndexedEvidenceStore]::new([IO.MemoryStream]::new(),1MB,1,$true)
    try{
        $fixtureStore.AppendSpool('synthetic.json',$null,'Different','Text',$false,$fixtureSpool,$null,$null,$false,$null,$null,[Threading.CancellationToken]::None)
        $fixtureStore.Seal(1)
        Assert-True ($fixtureStore.Read(1) -ceq $referenceFixture) 'Incremental wire matches nested host scalar and container semantics'
        Assert-True ((ConvertTo-Json -InputObject $wireFixture -Depth 100 -Compress -WarningAction Stop) -ceq $referenceFixture) 'Incremental wire restores original graph'
    }finally{$fixtureSpool.Dispose();$fixtureStore.Dispose()}
    # Direct fast path for large native row arrays must remain wire-equivalent.
    $diffFixture=[CentralBC.Comparator.ExactText]::Compare(("a`n"*200)+"x",("a`n"*200)+"y",1000,1000000)
    $nativeFixture=[pscustomobject]@{rows=$diffFixture.Rows}
    $nativeOracle=ConvertTo-Json -InputObject $nativeFixture -Depth 100 -Compress -WarningAction Stop
    $nativeSpool=New-BcPairWireSpool $nativeFixture ([Threading.CancellationToken]::None) $spoolContext
    $nativeStore=[CentralBC.Comparator.IndexedEvidenceStore]::new([IO.MemoryStream]::new(),1MB,1,$true)
    try{
        $nativeStore.AppendSpool('native.json',$null,'Different','Text',$false,$nativeSpool,$null,$null,$false,$null,$null,[Threading.CancellationToken]::None)
        $nativeStore.Seal(1)
        Assert-True ($nativeStore.Read(1) -ceq $nativeOracle) 'Native incremental array matches host wire'
    }finally{$nativeSpool.Dispose();$nativeStore.Dispose()}
    # Exercise the host fallback even when the native profile qualifies.
    $hostToken=[Threading.CancellationToken]::None
    $hostWriter=[IO.StringWriter]::new()
    try{
        Assert-True (TryWrite-BcHostStreamArray $diffFixture.Rows $hostWriter $hostToken 1) 'Known rows accepted by bounded host batching'
        Assert-True (('['+$hostWriter.ToString()+']') -ceq (ConvertTo-Json -InputObject $diffFixture.Rows -Depth 99 -Compress)) 'Host array element wire parity'
    }finally{$hostWriter.Dispose()}
    $historyChunk=[object[]]@([ordered]@{literal=[char]::ConvertFromUtf32(0x1f600);empty=@();nil=$null},[ordered]@{literal=('z'*400000);empty=@('x');nil=$null})
    Assert-True (-not [CentralBC.Comparator.LiteralJsonWire]::CanSerializeHostBatch($historyChunk,2097152,$hostToken)) 'Worst-case expansion rejects an oversized host batch before serialization'
    $hostWriter=[IO.StringWriter]::new()
    try{
        Write-BcBoundedHostArrayElements $historyChunk $hostWriter $hostToken 1
        Assert-True (('['+$hostWriter.ToString()+']') -ceq (ConvertTo-Json -InputObject $historyChunk -Depth 99 -Compress)) 'Split fallback preserves oversized, null and supplementary literals'
    }finally{$hostWriter.Dispose()}
    $hostWriter=[IO.StringWriter]::new()
    try{
        $single=[CentralBC.Comparator.DiffRow[]]@($diffFixture.Rows[0])
        Assert-True (TryWrite-BcHostStreamArray $single $hostWriter $hostToken 1) 'Singleton array retains host array envelope'
        Assert-True (('['+$hostWriter.ToString()+']') -ceq (ConvertTo-Json -InputObject $single -Depth 99 -Compress)) 'Singleton host batch parity'
    }finally{$hostWriter.Dispose()}
    $indexedMembers=0
    for($id=1;$id -le $parallel.observedCount;$id++){
        $keys=$parallel.store.SegmentKeys($id)
        if(-not ($keys -ccontains '/package/entries/0')){continue}
        $full=ConvertFrom-Json -InputObject $raw[$id-1]
        $selected=$parallel.store.ReadSegment($id,'/package/entries/0',[Threading.CancellationToken]::None)
        Assert-True ((ConvertTo-Json -InputObject (ConvertFrom-Json -InputObject $selected) -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $full.package.entries[0] -Depth 100 -Compress)) 'Indexed member matches canonical member'
        $indexedMembers++
    }
    Assert-True ($indexedMembers -gt 0) 'Production package members indexed'
    # Array JSON must be interpreted as the same nested shape as Pair evidence
    # on Windows PowerShell 5.1 and pwsh, even for nested nulls and singletons.
    foreach($fixture in @(
        @{json='[]';count=0},
        @{json='[{"Kind":"Add","LineA":null,"LineB":1,"ChangedSpans":[]}]';count=1},
        @{json='[{"Kind":"Remove","LineA":1,"LineB":null,"ChangedSpans":[{"Start":0,"Length":1}]},{"Kind":"Add","LineA":null,"LineB":1,"ChangedSpans":[]}]';count=2}
    )){
        $canonical=ConvertFrom-Json -InputObject ('{"items":'+$fixture.json+'}') -ErrorAction Stop
        $actual=ConvertFrom-BcEvidenceArrayJson -Json $fixture.json -ExpectedCount $fixture.count
        Assert-True ($actual -is [array] -and $actual.Length -eq $fixture.count) 'Deferred array shape'
        Assert-True ((ConvertTo-Json -InputObject $actual -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject @($canonical.items) -Depth 100 -Compress)) 'Deferred array nested host wire parity'
    }
    $deferredSections=0;$standaloneDeferred=0
    for($id=1;$id -le $parallel.observedCount;$id++){
        $lazy=Get-BcPresentationDetail $parallel $id -OmitRawJson -LazyMemberDiff
        $fullView=Get-BcPresentationDetail $parallel $id -OmitRawJson
        Assert-True ($lazy.diffSections.Count -eq $fullView.diffSections.Count -and $lazy.overview.summary -ceq $fullView.overview.summary) 'Selective detail preserves section inventory and overview'
        for($j=0;$j -lt $lazy.diffSections.Count;$j++){
            $section=$lazy.diffSections[$j];$expected=$fullView.diffSections[$j]
            if(-not $section.lazyKey){continue}
            Assert-True ($null -eq $section.rows -and $section.id -eq $expected.id -and $section.label -ceq $expected.label) 'Deferred section identity and initial memory'
            $loaded=Get-BcDeferredMemberDiffRows $parallel $id $section
            Assert-True ((ConvertTo-Json -InputObject $loaded -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $expected.rows -Depth 100 -Compress)) ('Deferred rows equal full projection: record={0}; section={1}; actualType={2}; expectedType={3}; count={4}/{5}' -f $id,$section.id,$loaded.GetType().FullName,$expected.rows.GetType().FullName,$loaded.Count,$expected.rows.Count)
            $info=Get-BcDeferredDiffIndexInfo $parallel $id $section
            if($null -ne $info){
                foreach($offset in @(0,250,$loaded.Count)){
                    $page=Get-BcDeferredDiffPage $parallel $id $section -Offset $offset -Limit 100
                    $oracle=Get-BcDiffPresentationPage -Rows $loaded -Offset $offset -Limit 100
                    Assert-True ((ConvertTo-Json -InputObject $page -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $oracle -Depth 100 -Compress)) 'Indexed diff page matches complete projection'
                }
                Assert-True ((Find-BcDeferredDiffMatch $parallel $id $section -Change) -eq (Get-BcNextDifference -Rows $loaded)) 'Indexed next difference'
                Assert-True ((Find-BcDeferredDiffMatch $parallel $id $section -Change -Previous -Index $loaded.Count) -eq (Get-BcNextDifference -Rows $loaded -Previous -Index $loaded.Count)) 'Indexed previous difference'
                $query=[string]$loaded[0].Text
                Assert-True ((Find-BcDeferredDiffMatch $parallel $id $section -Query $query) -eq (Find-BcDiffLine -Rows $loaded -Query $query)) 'Indexed literal search'
                foreach($fold in @($false,$true)){
                    foreach($split in @($false,$true)){
                        if(-not $fold -and -not $split){continue}
                        $layout=New-BcDeferredDiffLayout $parallel $id $section -Fold:$fold -Split:$split
                        $native=$parallel.store.GetDiffNavigationLayout($id,$info.Key,$fold,$split,3,[Threading.CancellationToken]::None)
                        if($native){
                            # Build the reference directly from the authenticated
                            # rows, not through the same acceleration.
                            $oracleBuilder=[CentralBC.Comparator.DiffLayoutBuilder]::new($loaded.Count,$fold,$split,3)
                            foreach($literal in $loaded){$oracleBuilder.Add([string]$literal.Kind,[int]$literal.LineA,[int]$literal.LineB,[int]$literal.AlignedLine,($literal.InlineStatus -ceq 'Complete'))}
                            $oracleLayout=$oracleBuilder.Finish()
                            Assert-True ($native.Count -eq $oracleLayout.Count -and $native.OriginalTotal -eq $oracleLayout.OriginalTotal) 'Producer navigation metadata cardinality'
                            for($k=0;$k -lt $native.Count;$k++){
                                $entry=$native.Get($k);$reference=$oracleLayout.Get($k)
                                Assert-True ($entry.kind -ceq $reference.kind -and $entry.start -eq $reference.start -and $entry.count -eq $reference.count) 'Native navigation metadata ordinal coverage'
                            }
                        }
                        $context=if($fold){,@(Get-BcDiffContextIndex -Rows $loaded)}else{$null}
                        $index=if($split){if($fold){,@(Get-BcSplitIndex -Rows $loaded -ContextIndex $context)}else{,@(Get-BcSplitIndex -Rows $loaded)}}else{,$context}
                        Assert-True ($layout.Count -eq $index.Count -and $layout.OriginalTotal -eq $loaded.Count) 'Compact layout totals'
                        foreach($offset in @(0,250,$layout.Count)){
                            $page=Get-BcDeferredProjectedDiffPage $parallel $id $section $layout -Split:$split -Offset $offset -Limit 100
                            $oracle=if($split){Get-BcSplitPresentationPage -Rows $loaded -Index $index -Offset $offset -Limit 100}else{Get-BcDiffContextPage -Rows $loaded -Index $index -Offset $offset -Limit 100}
                            Assert-True ((ConvertTo-Json -InputObject $page -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $oracle -Depth 100 -Compress)) 'Compact projection page matches full oracle'
                        }
                        if($layout.Count){
                            $last=$layout.Get($layout.Count-1)
                            Assert-True ($layout.Find($loaded.Count-1) -eq $layout.Count-1 -and ($last.start+$last.count) -eq $loaded.Count) 'Compact projection covers last original line'
                            Assert-True ($layout.NextChanged(-1,$false,[Threading.CancellationToken]::None) -eq (Get-BcProjectedDifference -Rows $loaded -Index $index)) 'Compact projected next change'
                        }
                    }
                }
                Assert-True ($null -eq $section.rows) 'Indexed queries leave section unhydrated'
            }
            if($section.lazyKey -ceq '/file/Diff/Rows'){$standaloneDeferred++}
            $deferredSections++
        }
    }
    Assert-True ($deferredSections -gt $standaloneDeferred) 'Production member diffs deferred'
    Assert-True ($standaloneDeferred -gt 0) 'Production standalone diffs deferred'
    $supplementaryArrays=0
    for($id=1;$id -le $parallel.observedCount;$id++){
        $view=Get-BcPresentationDetail $parallel $id -OmitRawJson -LazySupplementary
        $fullView=Get-BcPresentationDetail $parallel $id -OmitRawJson
        Assert-True ($view.overview.summary -ceq $fullView.overview.summary) 'Supplementary projection preserves overview counts'
        foreach($query in @('','synthetic')){
            $actual=Get-BcUuidEvidencePage $view.detail.package -Query $query -Offset 0 -Limit 5 -Session $parallel -Id $id
            $expected=Get-BcUuidEvidencePage $fullView.detail.package -Query $query -Offset 0 -Limit 5
            Assert-True ((ConvertTo-Json -InputObject $actual -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $expected -Depth 100 -Compress)) 'Selective UUID page preserves query and total'
        }
        if($view.detail.package -or $view.detail.xmlStructure){
            Assert-True ((Format-BcXmlEvidence $view.detail -Session $parallel -Id $id) -ceq (Format-BcXmlEvidence $fullView.detail)) 'Selective XML summary preserves exact counts and samples'
        }
        foreach($key in $parallel.store.SegmentKeys($id)){
            $info=$parallel.store.GetArraySegment($id,$key)
            if($null -ne $info -and $info.RowCount -gt 0){$supplementaryArrays++}
        }
    }
    Assert-True ($supplementaryArrays -gt 0) 'Production arrays have paged indexes'
    # Full production graph parity above includes dense histories in both hosts.
    # The reference-only path and candidate must restore the original graph.
    $rawPair=@(Invoke-BcRepositoryObservation -A $a -B $b -MaxWorkers 1|Where-Object {$_.event -ceq 'Pair' -and $_.package}|Select-Object -First 1)[0]
    $reference=ConvertTo-BcPairWireJson $rawPair ([Threading.CancellationToken]::None) -ReferenceOnly
    $candidate=ConvertTo-BcPairWireJson $rawPair ([Threading.CancellationToken]::None)
    Assert-True ($candidate.json -ceq $reference.json -and (ConvertTo-Json -InputObject $rawPair -Depth 100 -Compress) -ceq $reference.json) 'Native fragments preserve exact Pair JSON and restore original graph'
    if((Test-BcNativeJsonHost) -and $script:BcNativeJsonKinds['History']){
        Write-Host "NATIVE FRAGMENTS: $($candidate.nativeFragments)"
        Assert-True ($candidate.nativeFragments -gt 0) 'Qualified native history type uses dense fragments'
    }else{Write-Host 'LIMITATION: native history serializer not qualified on this host; reference retained.'}
    # Literal fallback is independently checked against host reference, including
    # the complete dense Pair; never relax wire parity on an unqualified host.
    $literalProfile=Get-BcLiteralJsonProfile
    if($literalProfile){
        $writer=[CentralBC.Comparator.BoundedJsonTextWriter]::new(16777216,[Threading.CancellationToken]::None)
        try{
            $literalHistoryBytes=[Text.Encoding]::UTF8.GetBytes('<History>'+('<Entry Prop="p" User="" NewStr="&#xA; &#x85; &#x2028; &#x2029; &#xE9; &quot;"><Node Name="n"><Parent Name=""/></Node></Entry>'*300)+'</History>')
            $history=[CentralBC.Comparator.HistoryObservation]::ObserveCaptured($literalHistoryBytes,1000,1000000,[Threading.CancellationToken]::None)
            Assert-True ($null -ne $history -and $literalProfile.TryWrite($writer,$history.PSObject.BaseObject,[Threading.CancellationToken]::None)) 'Qualified literal history writer accepts dense native ordered maps'
            Assert-True ($writer.ToString() -ceq (ConvertTo-Json -InputObject $history -Depth 100 -Compress)) 'Literal history writer exact reference wire'
        }finally{$writer.Dispose()}
        # Force the no-Json.NET path with real native rows and history, then
        # restore the host qualification; any nonidentical shape must fall back.
        $literalRows=[CentralBC.Comparator.ExactText]::Compare(('old'+[char]10)*300,('new'+[char]10)*300,1000,1000000).Rows
        $literalPair=[pscustomobject]@{package=[pscustomobject]@{entries=@([pscustomobject]@{historyA=$history;historyB=$history;diff=[pscustomobject]@{rows=$literalRows}})}}
        $savedQualified=$script:BcNativeJsonQualified;$savedKinds=$script:BcNativeJsonKinds
        try{
            $script:BcNativeJsonQualified=$false;$script:BcNativeJsonKinds=@{}
            $literalReference=ConvertTo-BcPairWireJson $literalPair ([Threading.CancellationToken]::None) -ReferenceOnly
            $literalCandidate=ConvertTo-BcPairWireJson $literalPair ([Threading.CancellationToken]::None)
            Assert-True ($literalCandidate.json -ceq $literalReference.json -and $literalCandidate.nativeFragments -ge 2 -and (ConvertTo-Json -InputObject $literalPair -Depth 100 -Compress) -ceq $literalReference.json) 'Literal transport preserves exact history, rows and original object graph'
        }finally{$script:BcNativeJsonQualified=$savedQualified;$script:BcNativeJsonKinds=$savedKinds}
        $writer=[CentralBC.Comparator.BoundedJsonTextWriter]::new(1000,[Threading.CancellationToken]::None)
        try{Assert-True (-not $literalProfile.TryWrite($writer,[char]::ConvertFromUtf32(0x1F600),[Threading.CancellationToken]::None)) 'Supplementary character deliberately falls back'}finally{$writer.Dispose()}
    }
    $xmlPair=@(Invoke-BcRepositoryObservation -A $a -B $b -MaxWorkers 1|Where-Object {$_.event -ceq 'Pair' -and $_.xmlStructure})[0]
    $xmlReference=ConvertTo-BcPairWireJson $xmlPair ([Threading.CancellationToken]::None) -ReferenceOnly
    $xmlCandidate=ConvertTo-BcPairWireJson $xmlPair ([Threading.CancellationToken]::None)
    Assert-True ($xmlCandidate.json -ceq $xmlReference.json -and (ConvertTo-Json -InputObject $xmlPair -Depth 100 -Compress) -ceq $xmlReference.json) 'Dense standalone XML native fragment preserves complete wire'
    $writer=[CentralBC.Comparator.BoundedJsonTextWriter]::new(4,[Threading.CancellationToken]::None)
    try{
        $writer.Write('1234');$rejected=$false
        try{$writer.Write('5')}catch{$rejected=$true}
        Assert-True ($rejected -and $writer.LimitExceeded -and $writer.ToString() -ceq '1234') 'Native JSON cap rejects before growth'
    }finally{$writer.Dispose()}
    [long]$expectedChars=0;$maxChars=0
    foreach($recordJson in $raw){$expectedChars+=$recordJson.Length;$maxChars=[Math]::Max($maxChars,$recordJson.Length)}
    foreach($s in @($serial,$parallel)){
        $nativeCount=0;foreach($property in $s.final.timings.nativeSerializationOutcomes.PSObject.Properties){$nativeCount+=[int]$property.Value}
        Assert-True ($nativeCount -eq $s.observedCount) 'Exactly one native serialization outcome per record'
        Assert-True ($s.final.timings.serializedUtf16Chars -eq $expectedChars -and $s.final.timings.largestSerializedPairUtf16Chars -eq $maxChars -and $s.final.timings.serializationProjectionMs -ge 0) 'Serialization metrics match exact wire strings without changing evidence'
    }
    Assert-True ($parallel.final.timings.framedEvidenceRecords -gt 0 -and $parallel.final.timings.evidenceFrames -ge $parallel.final.timings.framedEvidenceRecords -and $parallel.final.timings.indexedEvidenceSegments -gt 0) 'Framed evidence metrics reflect actual indexed records'
    $batchMetrics=$parallel.final.timings.spoolArraySerialization
    Assert-True ($batchMetrics.hostBatches -ge 0 -and $batchMetrics.hostRows -ge $batchMetrics.hostBatches -and $batchMetrics.nativeRows -ge $batchMetrics.nativeArrays -and $batchMetrics.hostSingleFallbacks -ge 0) 'Spool serialization path counters'
    Assert-True ($parallel.final.timings.serializationMemorySamples.count -gt 0 -and $parallel.final.timings.serializationMemorySamples.peakPrivateBytes -gt 0 -and $parallel.final.timings.spoolLogicalBytesTotal -ge $parallel.final.timings.largestSpoolLogicalBytes) 'Serialization process memory and logical spool metrics'
    Assert-True (-not $serial.initial.serializationInWorker -and $serial.final.timings.serializationPolicy -like 'CoordinatorElapsed*' -and $parallel.initial.serializationInWorker -and $parallel.final.timings.serializationPolicy -like 'CumulativeWorkerElapsed*') 'Serialization in bounded producer, not persisted in Pair JSON'
    Assert-True ($parallel.final.timings.peakInFlight -ge 1 -and $parallel.final.timings.peakInFlight -le $parallel.initial.outstandingLimit) 'Bounded queue including completed results'
    Assert-True ($parallel.initial.outstandingLimit -le 2*$parallel.initial.initialWorkerLimit -and $parallel.final.timings.peakCompletedWaiting -le $parallel.initial.outstandingLimit -and $parallel.final.timings.ordinalHeadWaitMs -ge 0) 'Bounded ordered completion window and timing'
    Assert-True ($parallel.final.timings.peakActiveWorkers -ge 1 -and $parallel.final.timings.peakActiveWorkers -le $parallel.initial.initialWorkerLimit -and $parallel.final.timings.peakActiveWorkers -le $parallel.final.timings.peakInFlight -and $serial.final.timings.peakActiveWorkers -eq 1) 'Actual executing worker bound'
    Assert-True ($parallel.final.timings.observedSourceBytes -eq $serial.final.timings.observedSourceBytes -and $parallel.final.timings.revalidatedSourceBytes -eq $parallel.final.timings.observedSourceBytes) 'Observed source bytes and rehash scope'
    Assert-True ($parallel.final.timings.distinctMemoryDeferredItems -ge 0 -and $parallel.final.timings.distinctMemoryDeferredItems -le $parallel.final.timings.memoryAdmissionDeferrals -and $parallel.final.timings.distinctMemoryDeferredItems -le $parallel.initial.pairCount) 'Distinct memory deferrals bounded by items and attempts'
    Assert-True ($parallel.final.timings.profiledPackagePairs -ge $parallel.final.timings.reducedPackageReservations -and $parallel.final.timings.profiledPackagePairs -le 6 -and $parallel.final.timings.estimatedReservationReductionBytes -ge 0) 'Package profiling limited to eligible ordinal pairs'
    Assert-True ($parallel.final.timings.completedInvocationsCollectedEarly -ge 0 -and $parallel.final.timings.completedInvocationsCollectedEarly -le $parallel.observedCount) 'Early invocation collection is bounded by actual records'
    Assert-True ($parallel.final.timings.reducedCompletedSpoolReservations -le $parallel.final.timings.completedInvocationsCollectedEarly -and $parallel.final.timings.completedSpoolReservationReductionBytes -ge 0 -and $parallel.final.timings.peakCompletedSpoolLogicalBytes -ge 0 -and $parallel.final.timings.completedSpoolBacklogDeferrals -ge 0) 'Completed spool accounting bounded by actual collection'
    Write-Host "PEAK EXECUTING WORKERS: $($parallel.final.timings.peakActiveWorkers)"
    if($parallel.final.timings.peakActiveWorkers -lt 2){Write-Host 'LIMITATION: memory/CPU admission allowed only sequential work; actual parallelism not exercised.'}
    else{Write-Host "ACTUAL IN-FLIGHT WORK: $($parallel.final.timings.peakInFlight)"}
    Assert-True ($parallel.final.timings.rehashWorkerLimit -ge 1 -and $parallel.final.timings.rehashWorkerLimit -le 4 -and $serial.final.timings.rehashWorkerLimit -eq 1) 'Native bounded rehash admission'
    $inv=[CentralBC.Comparator.Discovery]::Inventory($a,100)
    $file=@($inv.Entries|Where-Object {$_.RelativePath -ceq 'diff.skye'})[0]
    $hash=(Get-FileHash -LiteralPath (Join-Path $a 'diff.skye')).Hash.ToLowerInvariant()
    $req=[CentralBC.Comparator.RehashRequest]::new($inv,$file,'A',$hash)
    $wrong=[CentralBC.Comparator.RehashRequest]::new($inv,$file,'A',('0'*64))
    [CentralBC.Comparator.RehashRequest[]]$batch=@($req,$wrong,$req)
    $check=[CentralBC.Comparator.RehashBatch]::Check($batch,2,[Threading.CancellationToken]::None)
    Assert-True ($check.Length -eq 3 -and $null -eq $check[0] -and $check[1].observedSha256 -ceq $hash -and $null -eq $check[2]) 'Native rehash verifies each expected hash and preserves order'
    $beforeExport=@(Get-ChildItem -LiteralPath $workspace -Force).Count
    $rejected=$false
    try{Export-BcComparisonBundle $parallel $workspace -MaxUncompressedBytes 1|Out-Null}catch{$rejected=$_.Exception.Message -like '*MaxExportBytes*'}
    Assert-True ($rejected -and @(Get-ChildItem -LiteralPath $workspace -Force).Count -eq $beforeExport) 'Impossible export budget rejected before creating staging file'
    $rejected=$false
    try{Export-BcComparisonBundle $parallel $workspace -MaxEntries 1|Out-Null}catch{$rejected=$_.Exception.Message -like '*MaxExportEntries*'}
    Assert-True ($rejected -and @(Get-ChildItem -LiteralPath $workspace -Force).Count -eq $beforeExport) 'Minimum export entry count rejected before staging'
    $export=Export-BcComparisonBundle $parallel $workspace
    Assert-True ([IO.File]::Exists($export.path)) 'Parallel evidence exported and verified'
    Assert-True ($export.timings.buildMs -ge 0 -and $export.timings.verifyMs -ge 0 -and $export.timings.publishMs -ge 0) 'Export stage instrumentation'
    [IO.File]::Delete($export.path)
    $serial.store.Dispose();$serial=$null;$parallel.store.Dispose();$parallel=$null
    # Exercise a real paged XML inventory in both serialization placements
    # and the ordinary RAM path. Identical successful evidence is byte exact.
    $denseRootA=Join-Path $root 'denseA';$denseRootB=Join-Path $root 'denseB'
    foreach($dir in @($denseRootA,$denseRootB)){[void][IO.Directory]::CreateDirectory($dir)}
    $denseXmlA='<Product name="DenseA" modelType="api">'+(('<Item a="same">'+('x'*48)+'</Item>'+"`n")*18000)+'</Product>'
    $denseXmlB=$denseXmlA.Replace('DenseA','DenseB')
    Write-FixtureZip (Join-Path $denseRootA 'dense.zip') $denseXmlA
    Write-FixtureZip (Join-Path $denseRootB 'dense.zip') $denseXmlB
    $denseReference=$null;$denseDisk=$null
    try{
        $denseReference=New-BcComparisonSession -A $denseRootA -B $denseRootB -MaxWorkers 1
        Assert-True ($denseReference.status -ceq 'ObservedStable') ('Dense RAM reference: '+$denseReference.diagnostic)
        foreach($mode in @('Coordinator','Workers')){
            $denseDisk=New-BcComparisonSession -A $denseRootA -B $denseRootB -MaxWorkers 1 -WorkspaceDirectory $workspace -SerializationMode $mode
            Assert-True ($denseDisk.status -ceq 'ObservedStable' -and $denseDisk.store.Read(1) -ceq $denseReference.store.Read(1)) ('Dense paged XML exact canonical parity: '+$mode+' '+$denseDisk.diagnostic)
            $segment=$denseDisk.store.GetArraySegment(1,'/package/definitionA/independentNodes')
            Assert-True ($segment.RowCount -gt 16384 -and @($denseDisk.supplementaryDiagnostics|Where-Object {$_.kind -ceq 'CompactXmlInventory'}).Count -gt 0) 'Real session uses authenticated compact XML pages'
            $denseDisk.store.Dispose();$denseDisk=$null
        }
    }finally{if($denseDisk.store){$denseDisk.store.Dispose()};if($denseReference.store){$denseReference.store.Dispose()}}
    $denseXmlA=$null;$denseXmlB=$null;$denseReference=$null
    # Standalone text must share the exact compact spool contract, not just
    # ZIP members. Test both placements and compare with ordinary RAM evidence.
    [IO.File]::Delete((Join-Path $denseRootA 'dense.zip'));[IO.File]::Delete((Join-Path $denseRootB 'dense.zip'))
    $common=("context`n"*20000)
    [IO.File]::WriteAllText((Join-Path $denseRootA 'dense.skye'),$common+"left`r`n"+$common,[Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText((Join-Path $denseRootB 'dense.skye'),$common+"right`n"+$common,[Text.UTF8Encoding]::new($false))
    $common=$null
    try{
        $denseReference=New-BcComparisonSession -A $denseRootA -B $denseRootB -MaxWorkers 1
        Assert-True ($denseReference.status -ceq 'ObservedStable') 'Standalone dense RAM reference'
        foreach($mode in @('Coordinator','Workers')){
            $denseDisk=New-BcComparisonSession -A $denseRootA -B $denseRootB -MaxWorkers 1 -WorkspaceDirectory $workspace -SerializationMode $mode
            Assert-True ($denseDisk.status -ceq 'ObservedStable' -and $denseDisk.store.Read(1) -ceq $denseReference.store.Read(1)) ('Standalone compact wire parity: '+$mode+' '+$denseDisk.diagnostic)
            $segment=$denseDisk.store.GetArraySegment(1,'/file/Diff/Rows')
            Assert-True ($segment.RowCount -eq 40002 -and @($denseDisk.supplementaryDiagnostics|Where-Object {$_.kind -ceq 'CompactTextEvidence'}).Count -eq 1) 'Standalone paged evidence established'
            $denseDisk.store.Dispose();$denseDisk=$null
        }
    }finally{if($denseDisk.store){$denseDisk.store.Dispose()};if($denseReference.store){$denseReference.store.Dispose()}}
    $denseReference=$null
    # Recovery primitives never promote binary-only observations to complete.
    $invA=[CentralBC.Comparator.Discovery]::Inventory($a,100);$invB=[CentralBC.Comparator.Discovery]::Inventory($b,100)
    $recovered=[CentralBC.Comparator.PairCoordinator]::RecoverBinaryOnly($invA,$invB,$heavy,[Threading.CancellationToken]::None)
    Assert-True ($recovered.BinaryStatus -ceq 'Different' -and $recovered.TextStatus -ceq 'Inconclusive' -and $null -eq $recovered.Diff -and $recovered.Sha256A -and $recovered.Sha256B) 'OOM recovery reads only binary hashes'
    $diagnosticPair=New-BcMemoryDiagnosticPair $heavy $recovered
    $diagnosticIndex=Get-BcEvidenceIndexRow $diagnosticPair
    Assert-True ($diagnosticIndex.incomplete -and $diagnosticIndex.category -ceq 'Different') 'Recovered pair cannot claim complete evidence'
    Assert-True ((Test-BcManagedMemoryFailure ([InvalidOperationException]::new('outer',[OutOfMemoryException]::new()))) -and -not (Test-BcManagedMemoryFailure ([IO.IOException]::new('disk failure')))) 'Only typed managed memory exhaustion admits recovery'
    $recoverWire=ConvertTo-BcSerializedPair $diagnosticPair ([Threading.CancellationToken]::None) $diagnosticIndex $null
    $causes=@(Get-BcIncompleteCauseRows $recoverWire.issue $recoverWire.index.path $recoverWire.index.contentKind)
    Assert-True ($causes.Count -eq 1 -and $causes[0].Cause -ceq 'ProcessMemoryExhausted') 'Recovery remains an explicit technical incompleteness'
    # Exercise the producer wrapper with a typed failure rather than
    # deliberately consuming machine memory. Failures outside the approved
    # diagnostic route remain fatal and carry the exact ordinal path.
    $savedCore=(Get-Command Get-BcPlanItemObservationCore -CommandType Function).ScriptBlock
    function Get-BcPlanItemObservationCore {throw [OutOfMemoryException]::new('Synthetic producer failure')}
    try{
        $failurePath=$null
        try{Get-BcPlanItemObservation $invA $invB $heavy 1MB 1000 1000 ([Threading.CancellationToken]::None) $null @{} $false $null $null $false|Out-Null}
        catch{$ex=$_.Exception;while($ex){if($ex.Data.Contains('BcFailurePath')){$failurePath=$ex.Data['BcFailurePath']};$ex=$ex.InnerException}}
        Assert-True ($failurePath -ceq 'fixture-0.zip') 'Nonrecoverable producer failure identifies ordinal source'
        if([CentralBC.Comparator.WorkerCapacity]::AdmissionAvailableBytes() -ge 512MB){
            $diagnosticContext=[pscustomobject]@{A=$a;B=$b;Directory=$workspace;IdentityA=$invA.RootIdentity;IdentityB=$invB.RootIdentity}
            $result=Get-BcPlanItemObservation $invA $invB $heavy 1MB 1000 1000 ([Threading.CancellationToken]::None) $null @{} $true $null $diagnosticContext $true
            try{
                Assert-True ($result.inconclusive -eq 1 -and $result.pairedObserved -eq 1 -and $result.observed.Count -eq 2 -and $result.pair.index.incomplete -and $result.stageTimings.memoryRecoveredPairs -eq 1 -and $result.stageTimings.memoryRecoveryMs -ge 0) 'Producer failure retains binary-only diagnostic and both rehash requests'
            }finally{if($result.pair.spool){$result.pair.spool.Dispose()}}
        }
    }finally{Set-Item -Path Function:\Get-BcPlanItemObservationCore -Value $savedCore}
    # Inject a managed memory exception into the coordinator serialization
    # only. Do not exhaust runner RAM or alter the production test hooks.
    $savedSerializer=(Get-Command ConvertTo-BcSerializedPair -CommandType Function).ScriptBlock
    $script:bcRecoveryInjected=$false
    function ConvertTo-BcSerializedPair {
        param($Pair,[Threading.CancellationToken]$CancellationToken,$PreparedIndex,$SpoolContext)
        if(-not $script:bcRecoveryInjected -and $Pair.identity.Condition -ceq 'PairedFile' -and $Pair.file.ContentKind -ceq 'Zip'){
            $script:bcRecoveryInjected=$true
            throw [OutOfMemoryException]::new('Synthetic coordinator failure')
        }
        & $savedSerializer $Pair $CancellationToken $PreparedIndex $SpoolContext
    }
    $recoverySession=$null
    try{
        if([CentralBC.Comparator.WorkerCapacity]::AdmissionAvailableBytes() -ge 512MB){
            $recoverySession=New-BcComparisonSession -A $a -B $b -MaxWorkers 1 -WorkspaceDirectory $workspace -RetainDiagnosticPartial
            Assert-True ($script:bcRecoveryInjected -and $recoverySession.status -ceq 'Partial' -and $recoverySession.diagnosticOnly -and -not $recoverySession.publishable -and $recoverySession.incompleteCount -eq 1 -and $recoverySession.final.inconclusivePairs -eq 1 -and $recoverySession.final.timings.coordinatorMemoryRecoveries -eq 1 -and $recoverySession.final.timings.totalMemoryRecoveredPairs -eq 1 -and $recoverySession.observedCount -eq $recoverySession.initial.pairCount) ('Coordinator recovery preserves subsequent ordinal items: '+$recoverySession.diagnostic)
        }
    }finally{
        Set-Item -Path Function:\ConvertTo-BcSerializedPair -Value $savedSerializer
        if($recoverySession.store){$recoverySession.store.Dispose()}
    }
    $candidate=Get-BcComparatorLimits -Path (Join-Path $runtime 'config.homologacao.example.psd1')
    Assert-True ($candidate.MaxCaptureBytes -eq 128MB -and $candidate.MaxLines -eq 1000000 -and $candidate.MaxCells -eq 32000000 -and $candidate.MaxWorkers -eq 4 -and $candidate.SerializationMode -ceq 'Workers' -and $candidate.IsolationMode -ceq 'InProcess' -and $candidate.MaxEvidenceBytes -eq 8GB -and $candidate.PackageLimits.MaxXmlNodes -eq 1000000 -and $candidate.PackageLimits.MaxPackageRows -eq 1000000 -and $candidate.ExportLimits.MaxUncompressedBytes -eq 8GB) 'Capacity candidate validated by production config resolver'
    $defaults=Get-BcComparatorLimits -Path (Join-Path $root 'absent.psd1')
    $example=Get-BcComparatorLimits -Path (Join-Path $runtime 'config.example.psd1')
    foreach($key in @('MaxCaptureBytes','MaxLines','MaxCells','MaxWorkers')){Assert-True ($defaults[$key] -eq $example[$key]) "Example/default mismatch: $key"}
    Assert-True ($defaults.MaxCaptureBytes -eq 67108864 -and $defaults.MaxLines -eq 250000 -and $defaults.MaxCells -eq 8000000 -and $defaults.MaxWorkers -eq 4) 'Expanded effective defaults'
    foreach($key in $defaults.PackageLimits.Keys){Assert-True ($defaults.PackageLimits[$key] -eq $example.PackageLimits[$key]) "Package example/default mismatch: $key"}
    Assert-True ($defaults.PackageLimits.MaxZipEntryBytes -eq 67108864 -and $defaults.PackageLimits.MaxZipTotalBytes -eq 268435456 -and $defaults.PackageLimits.MaxXmlBytes -eq 67108864 -and $defaults.PackageLimits.MaxXmlCharacters -eq 67108864 -and $defaults.PackageLimits.MaxXmlNodes -eq 250000 -and $defaults.PackageLimits.MaxHistoryRecords -eq 50000 -and $defaults.PackageLimits.MaxPackageRows -eq 400000) 'Expanded package defaults'
    $largeConfig=Join-Path $root 'large.psd1'
    [IO.File]::WriteAllText($largeConfig,'@{MaxCaptureBytes=268435456;MaxZipEntryBytes=268435456;MaxZipTotalBytes=1073741824;MaxXmlBytes=268435456;MaxXmlCharacters=134217728;MaxXmlNodes=1000000;MaxLines=375000;MaxCells=32000000;MaxWorkers=1}')
    $large=Get-BcComparatorLimits -Path $largeConfig
    Assert-True ($large.MaxCaptureBytes -eq 268435456 -and $large.MaxLines -eq 375000 -and $large.MaxCells -eq 32000000 -and $large.PackageLimits.MaxZipEntryBytes -eq 268435456 -and $large.PackageLimits.MaxXmlCharacters -eq 134217728) 'Raised optional limits resolved from local config'
    $largeSession=New-BcComparisonSession -A $a -B $b -MaxCaptureBytes $large.MaxCaptureBytes -MaxLines $large.MaxLines -MaxCells $large.MaxCells -PackageLimits $large.PackageLimits
    try{Assert-True ($largeSession.status -ceq 'ObservedStable' -and $largeSession.initial.parameters.maxCaptureBytes -eq 268435456 -and $largeSession.initial.parameters.maxCells -eq 32000000 -and $largeSession.initial.parameters.packageLimits.MaxXmlNodes -eq 1000000) 'High optional limits reach the engine'}finally{if($largeSession.store){$largeSession.store.Dispose()}}
    $configPath=Join-Path $root 'limits.psd1'
    [IO.File]::WriteAllText($configPath,'@{ MaxZipEntries = 9; MaxXmlNodes = 150000; MaxWorkers = 2; MaxExportBytes = 2147483648; MaxExportEntries = 200000; SerializationMode = ''Workers'' }')
    $resolved=Get-BcComparatorLimits -Path $configPath -Overrides @{MaxWorkers=1}
    Assert-True ($resolved.MaxWorkers -eq 1 -and $resolved.PackageLimits.MaxZipEntries -eq 9 -and $resolved.PackageLimits.MaxXmlNodes -eq 150000) 'PSD1 numeric bounds and precedence'
    Assert-True ($resolved.ExportLimits.MaxUncompressedBytes -eq 2147483648 -and $resolved.ExportLimits.MaxEntries -eq 200000 -and -not $resolved.ContainsKey('MaxExportBytes')) 'Export budget resolved separately from observation'
    Assert-True ($resolved.SerializationMode -ceq 'Workers' -and (Get-BcComparatorLimits -Path $configPath -Overrides @{SerializationMode='Coordinator'}).SerializationMode -ceq 'Coordinator') 'Serialization policy and explicit precedence'
    $configured=New-BcComparisonSession -A $a -B $b -MaxWorkers 2 -PackageLimits $resolved.PackageLimits -SerializationMode $resolved.SerializationMode
    try{Assert-True ($configured.status -ceq 'ObservedStable' -and $configured.initial.parameters.packageLimits.MaxZipEntries -eq 9 -and $configured.initial.parameters.workerMemoryBasisBytes -gt 33554432) 'Effective configured limits propagated and admission scaled'}
    finally{if($configured.store){$configured.store.Dispose()}}
    $limited=New-BcComparisonSession -A $a -B $b -MaxWorkers 4 -WorkspaceDirectory $workspace -MaxEvidenceBytes 1
    Assert-True ($limited.status -ceq 'Inconclusive' -and $null -eq $limited.store) 'Quota failure drains tasks and discards store'
    $cts=[Threading.CancellationTokenSource]::new()
    try{
        $events=@(Invoke-BcRepositoryObservation -A $a -B $b -MaxWorkers 4 -CancellationToken $cts.Token|ForEach-Object{
            if($_.event -ceq 'Pair'){$cts.Cancel()}
            $_
        })
        Assert-True ($events[-1].status -ceq 'Cancelled' -and @($events|Where-Object {$_.event -ceq 'Pair'}).Count -eq 1) 'Cancellation drains tasks and emits no additional Pair'
    }finally{$cts.Dispose()}
    $events=@(Invoke-BcRepositoryObservation -A $a -B $b -MaxWorkers 4|ForEach-Object{
        if($_.event -ceq 'Pair'){[IO.File]::WriteAllText((Join-Path $b 'added.txt'),'mutation')}
        $_
    })
    Assert-True ($events[-1].status -ceq 'Inconclusive') 'Mutation still fails final revalidation'
    Assert-True (@(Get-ChildItem -LiteralPath $workspace -Force).Count -eq 0) 'No retained workspace from failed attempts'
    Write-Host 'PASS bounded observation equivalence, export, cancellation, quota and mutation'
}finally{
    if($serial -and $serial.store){$serial.store.Dispose()}
    if($parallel -and $parallel.store){$parallel.store.Dispose()}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
