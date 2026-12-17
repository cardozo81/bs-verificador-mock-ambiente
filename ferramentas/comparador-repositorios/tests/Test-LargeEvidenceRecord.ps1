# Explicit >2 GiB capacity certification, without a monolithic allocation.
# Run in a fresh PowerShell host; needs at least 3 GiB of free temporary disk.
[CmdletBinding()]
param([string]$Directory=[IO.Path]::GetTempPath(),[switch]$IncludeTransport)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
Add-Type -Path @((Join-Path $runtime 'IndexedEvidenceStore.cs'),(Join-Path $runtime 'ZipIntegrity.cs'))
$token=[Threading.CancellationToken]::None
$root=Join-Path $Directory ('bc-large-record-'+[guid]::NewGuid().ToString('N'))
$drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($root)))
$required=if($IncludeTransport){7GB}else{3GB}
if($drive.AvailableFreeSpace -lt $required){throw 'Insufficient disk space for explicit large-record test.'}
[void][IO.Directory]::CreateDirectory($root)
$spool=$null;$store=$null;$source=$null;$backing=$null;$pipe=$null;$target=$null;$received=$null
try{
    $source=[IO.File]::Open((Join-Path $root 'spool'),[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $spool=[CentralBC.Comparator.EvidenceJsonSpool]::new($source,$token);$source=$null
    $spool.Write('{"rows":')
    $start=$spool.BeginSegment();$spool.Write('["')
    $chunk='x'*1MB
    $ascii=[Text.Encoding]::ASCII
    $digest=[Security.Cryptography.SHA256]::Create()
    try{
        $prefix=$ascii.GetBytes('{"rows":["')
        [void]$digest.TransformBlock($prefix,0,$prefix.Length,$prefix,0)
        $bytes=$ascii.GetBytes($chunk)
        for($i=0;$i -lt 2048;$i++){$spool.Write($chunk);[void]$digest.TransformBlock($bytes,0,$bytes.Length,$bytes,0)}
        $suffix=$ascii.GetBytes('"],"tail":"after-2gib"}')
        [void]$digest.TransformFinalBlock($suffix,0,$suffix.Length)
        $expected=[BitConverter]::ToString($digest.Hash).Replace('-','').ToLowerInvariant()
    }finally{$digest.Dispose()}
    $spool.Write('"]');$spool.EndSegment('/rows',$start);$spool.SetArraySegmentInfo('/rows',1,1,$true)
    $spool.Write(',"tail":');$start=$spool.BeginSegment();$spool.Write('"after-2gib"');$spool.EndSegment('/tail',$start)
    $spool.Write('}');$spool.Complete()
    if($spool.LogicalBytes -le [int]::MaxValue){throw 'Expected >2 GiB logical record'}
    $selected=$spool
    if($IncludeTransport){
        $pipe=[IO.File]::Open((Join-Path $root 'pipe'),[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        $spool.WriteTransport($pipe,'{}',$token);$pipe.Position=0
        $target=[IO.File]::Open((Join-Path $root 'received'),[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        $received=[CentralBC.Comparator.EvidenceJsonSpool]::ReadTransport($pipe,$target,8GB,$token);$target=$null
        $selected=$received.Spool
        if($selected.LogicalBytes -ne $spool.LogicalBytes -or $received.Envelope -cne '{}'){throw 'Large transport mismatch'}
    }
    $backing=[IO.File]::Open((Join-Path $root 'store'),[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $store=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,64MB,1,$true);$backing=$null
    $store.AppendSpool('synthetic.zip',$null,'Different','Zip',$false,$selected,$null,$null,$false,$null,$null,$token)
    $store.Seal(1)
    if($store.RecordLogicalBytes(1) -ne $spool.LogicalBytes){throw '64-bit record length mismatch'}
    if($store.ReadSegment(1,'/tail',$token) -cne '"after-2gib"'){throw '64-bit offset mismatch'}
    if($store.ReadDetailProjection(1,$true,$token) -cne '{"rows":[],"tail":"after-2gib"}'){throw 'Large projection mismatch'}
    $rejected=$false;try{[void]$store.Read(1)}catch{$rejected=$true}
    if(-not $rejected -or -not $store.IsSealed){throw 'Monolithic read was admitted or faulted the valid store'}
    $hash=$store.CopyRecordTo(1,[IO.Stream]::Null,$token)
    if($hash -cne $expected){throw 'Independent streamed digest mismatch'}
    [pscustomobject]@{status='Passed';logicalBytes=$store.RecordLogicalBytes(1);physicalBytes=$store.PayloadBytes;sha256=$hash;transport=[bool]$IncludeTransport}
}finally{
    if($store){$store.Dispose()};if($received){$received.Dispose()};if($spool){$spool.Dispose()}
    if($source){$source.Dispose()};if($backing){$backing.Dispose()};if($pipe){$pipe.Dispose()};if($target){$target.Dispose()}
    Remove-Item -LiteralPath $root -Recurse -Force
}
