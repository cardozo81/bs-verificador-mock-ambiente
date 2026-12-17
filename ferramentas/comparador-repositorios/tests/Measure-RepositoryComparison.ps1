# Synthetic fixtures only, generated in a new owned temporary directory.
# Reference profile is opt-in and requires substantial local disk and time.
[CmdletBinding()]
param([ValidateSet('Smoke','Reference','Cardinality60k','DenseDefinitions','Zip563')][string]$Profile='Smoke',
      [ValidateSet('RAM','TemporaryFile','Both')][string]$Storage='Both',
      [ValidateRange(1,10)][int]$Repetitions=1,
      [ValidateRange(1,8)][int]$MaxWorkers=1,
      [ValidateSet('Coordinator','Workers')][string]$SerializationMode='Coordinator',
      [ValidateRange(1,8589934592)][long]$DiskEvidenceBytes=1073741824,
      [ValidateSet(0,25,100)][int[]]$DifferencePercent=@(0,25,100),
      [ValidateRange(1,8589934592)][long]$ExportBudgetBytes=1073741824,
      [switch]$IncludeExport,[switch]$IncludeEvidenceDigest)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
$startup=[Diagnostics.Stopwatch]::StartNew()
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'bundle-export.ps1')
$startup.Stop()
$spec=if($Profile -ceq 'Reference'){
    @{zip=650;excel=500;text=2000;image=3000;zipBytes=5000000;excelBytes=1500000;textBytes=100000;imageBytes=500000}
}elseif($Profile -ceq 'Cardinality60k'){
    @{zip=3000;excel=2500;text=10000;image=14500;zipBytes=20000;excelBytes=8000;textBytes=2000;imageBytes=4000}
}elseif($Profile -ceq 'Zip563'){
    @{zip=563;excel=0;text=0;image=0;zipBytes=100000;excelBytes=8000;textBytes=2000;imageBytes=4000}
}elseif($Profile -ceq 'DenseDefinitions'){
    @{zip=100;excel=10;text=20;image=20;zipBytes=100000;excelBytes=8000;textBytes=2000;imageBytes=4000}
}else{
    @{zip=4;excel=3;text=5;image=6;zipBytes=20000;excelBytes=8000;textBytes=2000;imageBytes=4000}
}
$expected=$spec.zip+$spec.excel+$spec.text+$spec.image
$estimated=[long]2*($spec.zip*$spec.zipBytes+[long]$spec.excel*$spec.excelBytes+[long]$spec.text*$spec.textBytes+[long]$spec.image*$spec.imageBytes)
$temp=[IO.Path]::GetTempPath()
$drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($temp))
$required=$estimated+$(if($Profile -cin @('Reference','Cardinality60k','DenseDefinitions','Zip563')){[long]2147483648}else{[long]67108864})
if($Storage -cne 'RAM'){$required=[Math]::Max($required,$estimated+$DiskEvidenceBytes)}
if($IncludeExport){$required+=[long]2*$ExportBudgetBytes}
if($drive.AvailableFreeSpace -lt $required){throw "Synthetic benchmark needs $required free bytes on its temporary drive."}
$root=Join-Path $temp ('bc-benchmark-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
function New-BenchmarkBytes([int]$Length,[int]$Seed){
    $bytes=New-Object byte[] $Length
    [Random]::new($Seed).NextBytes($bytes)
    return ,$bytes
}
function New-BenchmarkZip([string]$Path,[byte[]]$Payload,[bool]$Changed=$false,[int]$Variant=0,[int]$Day=1){
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        $entries=[ordered]@{
            'Definition_Benchmark.xml'=[Text.Encoding]::UTF8.GetBytes('<Product name="Benchmark" modelType="api"><Item id="fixture"/></Product>')
            'Editor/History.log'=[Text.Encoding]::UTF8.GetBytes('<History><Entry Prop="DefaultValue" User="fixture" NewStr="1"><Node Name="Item" Type="Attribute"/></Entry></History>')
            'resources/data.bin'=$Payload
        }
        if($Profile -cin @('DenseDefinitions','Zip563')){
            $xml=New-Object 'System.Collections.Generic.List[string]'
            $hist=New-Object 'System.Collections.Generic.List[string]'
            $xml.Add($(if($Profile -ceq 'Zip563' -and $Changed){'<Product name="Benchmark" modelType="process" subModelType="other">'}else{'<Product name="Benchmark" modelType="api">'}));$hist.Add('<History>')
            $items=if($Profile -ceq 'Zip563'){@(80,250,600,1000)[$Variant%4]}else{1000}
            for($i=1;$i -le $items;$i++){
                $value=if($Changed -and $i%50 -eq 0){'changed'}else{'original'}
                if($Profile -ceq 'Zip563'){
                    $id='00000000-0000-0000-0000-{0:D12}' -f $i
                    $reference='00000000-0000-0000-0000-{0:D12}' -f ([Math]::Max(1,$i-1))
                    $xml.Add(('<Item id="item-{0:D4}" value="{1}"><UUID>{2}</UUID><TargetUUID>{3}</TargetUUID></Item>' -f $i,$value,$id,$reference))
                }else{$xml.Add(('<Item id="item-{0:D4}" value="{1}"/>' -f $i,$value))}
                $hist.Add(('<Entry Prop="Value" User="fixture" NewStr="{1}"><Node Name="item-{0:D4}" Type="Attribute"/></Entry>' -f $i,$value))
            }
            $xml.Add('</Product>');$hist.Add('</History>')
            $entries['Definition_Benchmark.xml']=[Text.Encoding]::UTF8.GetBytes(($xml.ToArray() -join [char]10))
            $entries['Editor/History.log']=[Text.Encoding]::UTF8.GetBytes(($hist.ToArray() -join [char]10))
        }
        foreach($name in $entries.Keys){
            $entry=$archive.CreateEntry($name,[IO.Compression.CompressionLevel]::NoCompression)
            $entry.LastWriteTime=[DateTimeOffset]::new(2024,1,$Day,0,0,0,[TimeSpan]::Zero)
            $data=$entry.Open()
            try{$bytes=$entries[$name];$data.Write($bytes,0,$bytes.Length)}finally{$data.Dispose()}
        }
    }finally{if($archive){$archive.Dispose()}else{$stream.Dispose()}}
}
function Get-BenchmarkRelative([string]$Group,[int]$Index,[string[]]$Extensions){
    $extension=$Extensions[$Index%$Extensions.Count]
    if($Group -ceq 'text' -and $Index -eq 0){return 'root.skye'}
    # Repeated basenames across distinct branches; ordinal relative identity.
    $folder='{0}\layer\branch-{1:D4}\items' -f $Group,[int][Math]::Floor($Index/10)
    $name='file-{0:D2}.{1}' -f ($Index%10),$extension
    $folder+'\'+$name
}
function Copy-BenchmarkPair([string]$Template,[string]$Relative){
    foreach($dir in @($a,$b)){
        $target=Join-Path $dir $Relative
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        [IO.File]::Copy($Template,$target,$false)
    }
}
function Get-NearRank([double[]]$Values,[double]$Quantile){
    $sorted=@($Values|Sort-Object)
    if($sorted.Count -eq 0){return $null}
    $sorted[[Math]::Max(0,[int][Math]::Ceiling($sorted.Count*$Quantile)-1)]
}
$session=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$workspace=Join-Path $root 'workspace'
    $templates=Join-Path $root 'templates'
    foreach($dir in @($a,$b,$workspace,$templates)){[void][IO.Directory]::CreateDirectory($dir)}
    $payload=New-BenchmarkBytes $spec.zipBytes 490
    $zipA=Join-Path $templates 'original.zip';$zipB=Join-Path $templates 'changed.zip'
    New-BenchmarkZip $zipA $payload
    $payload[0]=$payload[0] -bxor 1
    New-BenchmarkZip $zipB $payload $true
    $payload=$null
    $zipVariants=@()
    if($Profile -ceq 'Zip563'){
        for($variant=0;$variant -lt 4;$variant++){
            $original=Join-Path $templates ('v'+$variant+'-original.zip')
            $changedZip=Join-Path $templates ('v'+$variant+'-changed.zip')
            $packed=Join-Path $templates ('v'+$variant+'-packaging.zip')
            $data=New-BenchmarkBytes (@(10000,50000,100000,350000)[$variant]) (590+$variant)
            New-BenchmarkZip $original $data $false $variant 1
            New-BenchmarkZip $packed $data $false $variant 2
            $data[0]=$data[0] -bxor 1
            New-BenchmarkZip $changedZip $data $true $variant 1
            $zipVariants+=@{original=$original;changed=$changedZip;packaging=$packed}
        }
        $data=$null
    }
    $excel=Join-Path $templates 'excel.bin';$image=Join-Path $templates 'image.bin';$text=Join-Path $templates 'text.txt'
    [IO.File]::WriteAllBytes($excel,(New-BenchmarkBytes $spec.excelBytes 491))
    [IO.File]::WriteAllBytes($image,(New-BenchmarkBytes $spec.imageBytes 492))
    [IO.File]::WriteAllText($text,('x'*$spec.textBytes),[Text.UTF8Encoding]::new($false))
    $zipPaths=New-Object 'System.Collections.Generic.List[string]'
    for($i=0;$i -lt $spec.zip;$i++){
        $relative=Get-BenchmarkRelative zip $i @('zip')
        $zipPaths.Add($relative)
        $source=if($Profile -ceq 'Zip563'){$zipVariants[$i%4].original}else{$zipA}
        Copy-BenchmarkPair $source $relative
    }
    for($i=0;$i -lt $spec.excel;$i++){Copy-BenchmarkPair $excel (Get-BenchmarkRelative excel $i @('xls','xlsx'))}
    for($i=0;$i -lt $spec.text;$i++){Copy-BenchmarkPair $text (Get-BenchmarkRelative text $i @('skye','css','csv','js','txt'))}
    for($i=0;$i -lt $spec.image;$i++){Copy-BenchmarkPair $image (Get-BenchmarkRelative image $i @('png','jpg','gif','webp','avif','ico'))}
    foreach($dir in @($a,$b)){[void][IO.Directory]::CreateDirectory((Join-Path $dir 'empty'))}
    $exclusive=0
    if($Profile -ceq 'Zip563'){
        foreach($dir in @($a,$b)){
            [IO.File]::WriteAllText((Join-Path $dir ('only-'+[IO.Path]::GetFileName($dir)+'.skye')),'exclusive')
            $exclusive++
        }
    }
    $physicalFiles=@(Get-ChildItem -LiteralPath $a,$b -File -Recurse -Force)
    if($physicalFiles.Count -ne (2*$expected+$exclusive)){throw 'Fixture file count mismatch.'}
    $physicalBytes=($physicalFiles|Measure-Object -Property Length -Sum).Sum
    $physicalFiles=$null
    $hardware=[ordered]@{os=[Environment]::OSVersion.VersionString;hostVersion=$PSVersionTable.PSVersion.ToString();architecture=$env:PROCESSOR_ARCHITECTURE;
        logicalProcessors=[Environment]::ProcessorCount;driveType=$drive.DriveType.ToString();physicalRamBytes=$null;processorName=$null;
        diskModelNotEstablished=$true;diskModel=$null;diskBusType=$null;diskMediaType=$null;initialFreeBytes=$drive.AvailableFreeSpace;requiredFreeBytes=$required}
    try{
        $hardware.physicalRamBytes=(Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory
        $hardware.processorName=@(Get-CimInstance Win32_Processor -ErrorAction Stop|ForEach-Object {$_.Name}) -join '; '
    }catch{}
    try{
        $letter=$drive.Name.Substring(0,1)
        $partition=Get-Partition -DriveLetter $letter -ErrorAction Stop
        $disk=Get-Disk -Number $partition.DiskNumber -ErrorAction Stop
        $hardware.diskModel=[string]$disk.FriendlyName;$hardware.diskBusType=[string]$disk.BusType
        $hardware.diskModelNotEstablished=[string]::IsNullOrWhiteSpace($hardware.diskModel)
        $physical=@(Get-PhysicalDisk -ErrorAction Stop|Where-Object {$_.DeviceId -eq [string]$disk.Number})
        if($physical.Count -eq 1){$hardware.diskMediaType=[string]$physical[0].MediaType}
    }catch{}
    Write-Host ('BC_BENCHMARK_FIXTURE '+(ConvertTo-Json -InputObject ([ordered]@{profile=$Profile;files=(2*$expected+$exclusive);commonPairs=$expected;exclusiveFiles=$exclusive;sourceBytes=$physicalBytes;hardware=$hardware}) -Depth 5 -Compress))
    $samples=New-Object 'System.Collections.Generic.List[object]'
    foreach($percent in $DifferencePercent){
        $changed=[int][Math]::Floor($spec.zip*$percent/100)
        $actualBytes=$physicalBytes
        $packagingCount=0
        for($i=0;$i -lt $zipPaths.Count;$i++){
            $original=$zipA
            $template=if($i -lt $changed){$zipB}else{$zipA}
            if($Profile -ceq 'Zip563'){
                $variant=$zipVariants[$i%4];$original=$variant.original
                $template=$variant.original
                if($i -lt $changed){
                    if($i%5 -eq 0){$template=$variant.packaging;$packagingCount++}else{$template=$variant.changed}
                }
            }
            [IO.File]::Copy($template,(Join-Path $b $zipPaths[$i]),$true)
            $actualBytes+=([IO.FileInfo]::new($template)).Length-([IO.FileInfo]::new($original)).Length
        }
        for($repeat=1;$repeat -le $Repetitions;$repeat++){
            $modes=if($Storage -ceq 'Both'){if($repeat%2 -eq 1){@('RAM','TemporaryFile')}else{@('TemporaryFile','RAM')}}else{@($Storage)}
            foreach($mode in $modes){
                Write-Host ('BC_BENCHMARK_START profile='+$Profile+' scenario='+$percent+' mode='+$mode+' repeat='+$repeat)
                $params=@{A=$a;B=$b;MaxWorkers=$MaxWorkers;SerializationMode=$SerializationMode}
                if($mode -ceq 'TemporaryFile'){$params.WorkspaceDirectory=$workspace;$params.MaxEvidenceBytes=$DiskEvidenceBytes}
                else{$params.MaxEvidenceBytes=268435456}
                $process=[Diagnostics.Process]::GetCurrentProcess();$process.Refresh()
                $cpuBefore=$process.TotalProcessorTime.TotalMilliseconds
                $timer=[Diagnostics.Stopwatch]::StartNew()
                try{
                    $session=New-BcComparisonSession @params
                    $timer.Stop();$elapsed=$timer.Elapsed.TotalMilliseconds
                    if($session.status -cne 'ObservedStable'){throw "Benchmark session failed: $($session.status) $($session.diagnostic)"}
                    if([int]$session.counts['Different'] -ne $changed -or [int]$session.counts['Equal'] -ne $expected-$changed -or
                       $session.final.revalidatedFiles -ne (2*$expected+$exclusive)){throw 'Benchmark evidence does not match deterministic expected result.'}
                    if($Profile -ceq 'Zip563'){
                        if($session.counts['OnlyA'] -ne 1 -or $session.counts['OnlyB'] -ne 1){throw 'Exclusive fixture mismatch.'}
                        $packagingObserved=0
                        for($offset=0;$offset -lt $changed;$offset+=100){
                            $packagePage=Get-BcPresentationPage $session -Category Different -Offset $offset -Limit 100
                            foreach($entry in $packagePage.rows){if($entry.PackageCondition -ceq 'PackagingOnly'){$packagingObserved++}}
                        }
                        if($packagingObserved -ne $packagingCount){throw 'Packaging-only fixture mismatch.'}
                    }
                    $process.Refresh();$cpu=$process.TotalProcessorTime.TotalMilliseconds-$cpuBefore
                    $working=$process.WorkingSet64;$peak=$process.PeakWorkingSet64
                    $timer.Restart();$page=Get-BcPresentationPage $session -Category Different -Limit 100;$timer.Stop();$filter=$timer.Elapsed.TotalMilliseconds
                    if($page.total -ne $changed){throw 'Filtered count mismatch.'}
                    $timer.Restart();$folders=Get-BcFolderPresentationPage $session -Limit 100;$timer.Stop();$expand=$timer.Elapsed.TotalMilliseconds
                    if($folders.total -ne $(if($Profile -ceq 'Zip563'){2}else{5})){throw "Root folder count mismatch: $($folders.total)"}
                    $timer.Restart()
                    $row=if($page.rows.Count){$page.rows[0]}else{$equalPage=Get-BcPresentationPage $session -Category Equal -Limit 1;$equalPage.rows[0]}
                    $view=Get-BcPresentationDetail $session $row.Id -OmitRawJson
                    $timer.Stop();$detail=$timer.Elapsed.TotalMilliseconds
                    $detailPhases=$view.timings;$firstDiffPageMs=$null
                    foreach($section in $view.diffSections){
                        if($section.rows.Count -eq 0){continue}
                        $timer.Restart()
                        $context=@(Get-BcDiffContextIndex -Rows $section.rows)
                        $projection=@(Get-BcSplitIndex -Rows $section.rows -ContextIndex $context)
                        $first=Get-BcSplitPresentationPage -Rows $section.rows -Index $projection -Limit 100
                        $timer.Stop();$firstDiffPageMs=$timer.Elapsed.TotalMilliseconds
                        break
                    }
                    $timer.Restart();$overview=Get-BcDirectoryPresentationPage $session -Limit 100;$timer.Stop();$summaryMs=$timer.Elapsed.TotalMilliseconds
                    $exportMs=$null;$exportBytes=$null;$exportStages=$null;$exportExpandedBytes=$null;$exportEntries=$null
                    if($IncludeExport){
                        $timer.Restart();$export=Export-BcComparisonBundle $session $workspace -MaxUncompressedBytes $ExportBudgetBytes;$timer.Stop()
                        $exportMs=$timer.Elapsed.TotalMilliseconds;$exportBytes=$export.size;$exportStages=$export.timings;$exportExpandedBytes=$export.uncompressedBytes;$exportEntries=$export.entries
                        # Only the exact generated benchmark export is removed.
                        [IO.File]::Delete($export.path)
                    }
                    # Opt-in: hash full wire outside the timed comparison.
                    # Raw identity metadata can vary across regenerated fixtures.
                    $wireDigest=$null;$digestMs=$null
                    if($IncludeEvidenceDigest){
                    $digestTimer=[Diagnostics.Stopwatch]::StartNew()
                    $hash=[Security.Cryptography.SHA256]::Create()
                    try{
                        for($recordId=1;$recordId -le $session.observedCount;$recordId++){
                            $wire=$session.store.Read($recordId)
                            $digest=[CentralBC.Comparator.ZipIntegrity]::WriteUtf8([IO.Stream]::Null,$wire,[Text.Encoding]::UTF8.GetByteCount($wire),[Threading.CancellationToken]::None)
                            $recordBytes=[Text.Encoding]::ASCII.GetBytes($digest)
                            [void]$hash.TransformBlock($recordBytes,0,$recordBytes.Length,$recordBytes,0)
                        }
                        [void]$hash.TransformFinalBlock([byte[]]@(),0,0)
                        $wireDigest=[BitConverter]::ToString($hash.Hash).Replace('-','').ToLowerInvariant()
                    }finally{$hash.Dispose()}
                    $digestMs=$digestTimer.Elapsed.TotalMilliseconds
                    }
                    $sample=[pscustomobject]@{ordinalWireDigest=$wireDigest;evidenceDigestMs=$digestMs;profile=$Profile;zipDifferencePercent=$percent;actualDifferentZipPairs=$changed;mode=$mode;repeat=$repeat;
                        expectedEqual=$expected-$changed;observedEqual=[int]$session.counts['Equal'];observedDifferent=[int]$session.counts['Different'];revalidatedFiles=$session.final.revalidatedFiles;
                        files=($expected*2+$exclusive);exclusiveFiles=$exclusive;packagingOnlyPairs=$packagingCount;sourceBytes=$actualBytes;elapsedMs=$elapsed;maxWorkersRequested=$MaxWorkers;initialWorkerLimit=$session.initial.initialWorkerLimit;peakInFlight=$session.final.timings.peakInFlight;peakActiveWorkers=$session.final.timings.peakActiveWorkers;pairsPerMinute=($expected*60000/[Math]::Max(1,$elapsed));stageTimings=$session.final.timings;cpuMs=$cpu;
                        processWorkingSetBytes=$working;processPeakWorkingSetBytes=$peak;payloadBytes=$session.payloadBytes;logicalPayloadBytes=$session.logicalPayloadBytes;storageRatio=$($session.payloadBytes/[Math]::Max(1,$session.logicalPayloadBytes));
                        filterMs=$filter;treePageMs=$expand;detailMs=$detail;detailPhases=$detailPhases;firstDiffPageMs=$firstDiffPageMs;summaryQueryMs=$summaryMs;serializationMode=$SerializationMode;exportMs=$exportMs;exportBytes=$exportBytes;exportStages=$exportStages;exportExpandedBytes=$exportExpandedBytes;exportEntries=$exportEntries}
                    $samples.Add($sample)
                }finally{if($session -and $session.store){$session.store.Dispose()};$session=$null}
                if(@(Get-ChildItem -LiteralPath $workspace -Force).Count -ne 0){throw 'Benchmark workspace was not fully discarded.'}
                Write-Host ('BC_BENCHMARK_SAMPLE '+(ConvertTo-Json -InputObject $sample -Depth 8 -Compress))
            }
        }
    }
    $aggregates=@(foreach($group in @($samples|Group-Object zipDifferencePercent,mode)){
        $rows=@($group.Group)
        [pscustomobject]@{scenario=$rows[0].zipDifferencePercent;mode=$rows[0].mode;samples=$rows.Count;
            elapsedP50Ms=Get-NearRank @($rows.elapsedMs) 0.50;elapsedP95Ms=Get-NearRank @($rows.elapsedMs) 0.95;
            filterP50Ms=Get-NearRank @($rows.filterMs) 0.50;filterP95Ms=Get-NearRank @($rows.filterMs) 0.95;
            treeP50Ms=Get-NearRank @($rows.treePageMs) 0.50;treeP95Ms=Get-NearRank @($rows.treePageMs) 0.95;
            summaryQueryP50Ms=Get-NearRank @($rows.summaryQueryMs) 0.50;summaryQueryP95Ms=Get-NearRank @($rows.summaryQueryMs) 0.95;
            detailP50Ms=Get-NearRank @($rows.detailMs) 0.50;detailP95Ms=Get-NearRank @($rows.detailMs) 0.95;
            exportP50Ms=$(if($IncludeExport){Get-NearRank @($rows.exportMs) 0.50});exportP95Ms=$(if($IncludeExport){Get-NearRank @($rows.exportMs) 0.95})}
    })
    # Separate moderate text probe; does not change the Reference/Smoke file counts.
    $navA=Join-Path $root 'navigationA';$navB=Join-Path $root 'navigationB'
    foreach($dir in @($navA,$navB)){[void][IO.Directory]::CreateDirectory($dir)}
    $left=New-Object 'System.Collections.Generic.List[string]'
    $right=New-Object 'System.Collections.Generic.List[string]'
    for($i=1;$i -le 2000;$i++){
        $line='line-{0:D4} synthetic context' -f $i
        $left.Add($line)
        $right.Add($(if($i%100 -eq 0){$line+' changed'}else{$line}))
    }
    [IO.File]::WriteAllText((Join-Path $navA 'moderate.skye'),(($left.ToArray() -join [char]10)+[char]10),[Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText((Join-Path $navB 'moderate.skye'),(($right.ToArray() -join [char]10)+[char]10),[Text.UTF8Encoding]::new($false))
    $navigationSession=$null
    try{
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $navigationSession=New-BcComparisonSession -A $navA -B $navB
        $timer.Stop();$moderateComparisonMs=$timer.Elapsed.TotalMilliseconds
        if($navigationSession.status -cne 'ObservedStable' -or $navigationSession.counts['Different'] -ne 1){throw 'Moderate text probe failed.'}
        $navigationPage=Get-BcPresentationPage $navigationSession -Category Different -Limit 1
        $timer.Restart()
        $navigationDetail=Get-BcPresentationDetail $navigationSession $navigationPage.rows[0].Id -OmitRawJson
        $section=$navigationDetail.diffSections[0]
        $rows=@($section.rows)
        $context=@(Get-BcDiffContextIndex -Rows $rows)
        $projection=@(Get-BcSplitIndex -Rows $rows -ContextIndex $context)
        $firstPage=Get-BcSplitPresentationPage -Rows $rows -Index $projection -Limit 100
        $timer.Stop();$moderateMs=$timer.Elapsed.TotalMilliseconds
        if(@($rows|Where-Object {$_.Kind -ceq 'Add'}).Count -ne 20 -or @($rows|Where-Object {$_.Kind -ceq 'Remove'}).Count -ne 20){throw 'Moderate text expected changes mismatch.'}
        $navigationTimes=New-Object 'System.Collections.Generic.List[double]'
        $original=-1
        for($step=0;$step -lt 20;$step++){
            $timer.Restart()
            $original=Get-BcProjectedDifference -Rows $rows -Index $projection -OriginalIndex $original
            if($original -lt 0){throw 'Moderate navigation missed a change.'}
            $index=Find-BcProjectedIndex -Index $projection -OriginalIndex $original
            if($index -lt 0){throw 'Moderate navigation projection mismatch.'}
            $display=Get-BcSplitPresentationPage -Rows $rows -Index $projection -Offset ([int]([Math]::Floor($index/100)*100)) -Limit 100
            $timer.Stop()
            $navigationTimes.Add($timer.Elapsed.TotalMilliseconds)
        }
        $navigation=[pscustomobject]@{syntheticLinesPerSide=2000;changedLines=20;comparisonMs=$moderateComparisonMs;detailAndInitialProjectionMs=$moderateMs;
            navigationSamples=$navigationTimes.Count;navigationP50Ms=Get-NearRank $navigationTimes.ToArray() 0.50;
            navigationP95Ms=Get-NearRank $navigationTimes.ToArray() 0.95;navigationMaxMs=($navigationTimes|Measure-Object -Maximum).Maximum}
    }finally{if($navigationSession -and $navigationSession.store){$navigationSession.store.Dispose()}}
    [pscustomobject]@{profile=$Profile;synthetic=$true;startupMs=$startup.Elapsed.TotalMilliseconds;hardware=$hardware;moderateTextProjection=$navigation;
        specification=$spec;samples=$samples.ToArray();aggregates=$aggregates;
        limitations='Synthetic byte fixtures are not codec/Office validation. Process peak is cumulative, not isolated per run; OS cache uncontrolled. Storage/presentation and moderate-text navigation timings do not measure interactive WPF; process startup measurement includes runtime preparation, not rendering. No SQLite candidate measured. Smoke and Cardinality60k are not reference homologation. Cardinality60k has small files and 30000 common pairs; DenseDefinitions has 100 ZIP pairs with 1000 XML items and history records per side. Zip563 has 563 common ZIP pairs and two exclusive files; four synthetic size/density variants, UUID fields, histories, mixed model types, and packaging-only differences. Not a measured production distribution. Physical and logical evidence bytes are reported separately.'}
}finally{
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
