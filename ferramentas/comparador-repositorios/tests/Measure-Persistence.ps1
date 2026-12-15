# Synthetic experiment only. No input repository path, no provider discovery.
# One equivalent payload/index contract over RAM and a temporary file.
[CmdletBinding()]
param([ValidateRange(1,100000)][int]$Records=6150,
      [ValidateRange(64,32768)][int]$PayloadChars=2048,
      [ValidateRange(1,10)][int]$Repetitions=3)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
if(-not ('CentralBC.Comparator.IndexedEvidenceStore' -as [type])){
    Add-Type -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-store-fixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
try{
    $body='x'*$PayloadChars
    $result=@(for($repeat=1;$repeat -le $Repetitions;$repeat++){
        $modes=if($repeat%2 -eq 1){@('RAM','SegmentFile')}else{@('SegmentFile','RAM')}
        foreach($mode in $modes){
            $file=Join-Path $root ([guid]::NewGuid().ToString('N')+'.dat')
            $stream=if($mode -ceq 'RAM'){[IO.MemoryStream]::new()}else{[IO.File]::Open($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
            $store=[CentralBC.Comparator.IndexedEvidenceStore]::new($stream,([long]$Records*($PayloadChars+256)),$Records)
            try{
                $proc=[Diagnostics.Process]::GetCurrentProcess()
                $before=[GC]::GetTotalMemory($true)
                $timer=[Diagnostics.Stopwatch]::StartNew()
                for($i=1;$i -le $Records;$i++){
                    $path='folder{0:D4}\file{1:D6}.skye' -f ($i%40),$i
                    $category=if($i%4 -eq 0){'Different'}else{'Equal'}
                    $json='{"path":"'+$path.Replace('\','\\')+'","text":"'+$body+'"}'
                    $store.Append($path,$null,$category,$false,$json)
                }
                $store.Seal($Records);$timer.Stop();$write=$timer.Elapsed.TotalMilliseconds
                $timer.Restart()
                $page=@($store.Page('Different','folder', $false,0,100))
                if($page.Count -ne [Math]::Min(100,[Math]::Floor($Records/4))){throw 'Filter count differs from fixture.'}
                foreach($row in $page){
                    $value=$store.Read($row.Id)|ConvertFrom-Json
                    if($value.path -cne $row.Path -or $value.text -cne $body){throw 'Persistence round trip failed.'}
                }
                $timer.Stop();$query=$timer.Elapsed.TotalMilliseconds
                $proc.Refresh()
                [pscustomobject]@{mode=$mode;repeat=$repeat;records=$Records;payloadChars=$PayloadChars;payloadBytes=$store.PayloadBytes;writeMs=$write;filterAndReadMs=$query;managedBytesDelta=([GC]::GetTotalMemory($false)-$before);processWorkingSetBytes=$proc.WorkingSet64;processPeakWorkingSetBytes=$proc.PeakWorkingSet64;fileBytes=$(if($mode -ceq 'SegmentFile'){$stream.Length}else{0})}
            }finally{$store.Dispose();if([IO.File]::Exists($file)){[IO.File]::Delete($file)}}
        }
    })
    $result
    # Process peak is cumulative; not isolated peak per candidate. Not a repository benchmark.
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
