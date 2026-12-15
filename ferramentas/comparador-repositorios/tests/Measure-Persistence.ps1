# Synthetic experiment only. No input repository path or arbitrary provider discovery.
# RAM/SegmentFile and opt-in Windows system SQLite, ASCII fixture contract only.
[CmdletBinding()]
param([ValidateRange(1,100000)][int]$Records=6150,
      [ValidateRange(64,32768)][int]$PayloadChars=2048,
      [ValidateRange(1,10)][int]$Repetitions=3,[switch]$IncludeSqlite)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
if(-not ('CentralBC.Comparator.IndexedEvidenceStore' -as [type])){
    . (Join-Path $runtime 'compiler-options.ps1')
    $compilerOptions=Get-BcRuntimeCompilerOptions
    Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
}
$sqliteVersion=$null
if($IncludeSqlite){
    Add-Type -Path (Join-Path $PSScriptRoot 'SqlitePersistenceCandidate.cs')
    $sqliteVersion=[CentralBC.Benchmark.SqlitePersistenceCandidate]::Version
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-store-fixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
try{
    $body='x'*$PayloadChars
    $result=@(for($repeat=1;$repeat -le $Repetitions;$repeat++){
        $modes=if($repeat%2 -eq 1){@('RAM','SegmentFile')}else{@('SegmentFile','RAM')}
        if($IncludeSqlite){$modes=if($repeat%2 -eq 1){@('RAM','SegmentFile','SQLiteSystem')}else{@('SQLiteSystem','SegmentFile','RAM')}}
        foreach($mode in $modes){
            $file=Join-Path $root ([guid]::NewGuid().ToString('N')+'.dat')
            $stream=$null;$store=$null
            $budget=[long]$Records*($PayloadChars+256)
            try{
                $setup=[Diagnostics.Stopwatch]::StartNew()
                if($mode -ceq 'SQLiteSystem'){$store=[CentralBC.Benchmark.SqlitePersistenceCandidate]::new($file,$budget,$Records)}
                else{
                    $stream=if($mode -ceq 'RAM'){[IO.MemoryStream]::new()}else{[IO.File]::Open($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
                    $store=[CentralBC.Comparator.IndexedEvidenceStore]::new($stream,$budget,$Records)
                }
                $setup.Stop()
                $proc=[Diagnostics.Process]::GetCurrentProcess()
                $before=[GC]::GetTotalMemory($true)
                $timer=[Diagnostics.Stopwatch]::StartNew()
                for($i=1;$i -le $Records;$i++){
                    $path='folder{0:D4}\file{1:D6}.skye' -f ($i%40),$i
                    $category=if($i%4 -eq 0){'Different'}else{'Equal'}
                    $json='{"path":"'+$path.Replace('\','\\')+'","text":"'+$body+'"}'
                    if($mode -ceq 'SQLiteSystem'){$store.Append($path,$category,$json)}else{$store.Append($path,$null,$category,$false,$json)}
                }
                $store.Seal($Records);$timer.Stop();$write=$timer.Elapsed.TotalMilliseconds
                $timer.Restart()
                $page=@(if($mode -ceq 'SQLiteSystem'){$store.Page('Different','folder',0,100)}else{$store.Page('Different','folder',$false,0,100)})
                if($page.Count -ne [Math]::Min(100,[Math]::Floor($Records/4))){throw 'Filter count differs from fixture.'}
                $expectedId=4
                foreach($row in $page){
                    if($row.Id -ne $expectedId){throw 'Page order differs from fixture.'};$expectedId+=4
                    $value=$store.Read($row.Id)|ConvertFrom-Json
                    if($value.path -cne $row.Path -or $value.text -cne $body){throw 'Persistence round trip failed.'}
                }
                $timer.Stop();$query=$timer.Elapsed.TotalMilliseconds
                $proc.Refresh()
                [pscustomobject]@{mode=$mode;repeat=$repeat;records=$Records;payloadChars=$PayloadChars;payloadBytes=$store.PayloadBytes;writeMs=$write;filterAndReadMs=$query;managedBytesDelta=([GC]::GetTotalMemory($false)-$before);processWorkingSetBytes=$proc.WorkingSet64;processPeakWorkingSetBytes=$proc.PeakWorkingSet64;setupMs=$setup.Elapsed.TotalMilliseconds;sqliteVersion=$(if($mode -ceq 'SQLiteSystem'){$sqliteVersion});fileBytes=$(if($mode -cne 'RAM'){([IO.FileInfo]::new($file)).Length}else{0})}
            }finally{if($store){$store.Dispose()}elseif($stream){$stream.Dispose()};if([IO.File]::Exists($file)){[IO.File]::Delete($file)}}
        }
    })
    $result
    # Process peak is cumulative; not isolated peak per candidate. Not a repository benchmark.
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
