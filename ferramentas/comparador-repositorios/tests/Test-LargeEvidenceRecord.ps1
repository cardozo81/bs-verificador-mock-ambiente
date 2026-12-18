# Explicit >2 GiB capacity certification, without a monolithic allocation.
# Run in a fresh PowerShell host; needs at least 3 GiB of free temporary disk.
[CmdletBinding()]
param([string]$Directory=[IO.Path]::GetTempPath(),[switch]$IncludeTransport)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
Add-Type -Path @((Join-Path $runtime 'ExactText.cs'),(Join-Path $runtime 'IndexedEvidenceStore.cs'),(Join-Path $runtime 'ZipIntegrity.cs'))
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
    $ascii=[Text.Encoding]::ASCII
    $digest=[Security.Cryptography.SHA256]::Create()
    try{
        # Produce actual pages of 256 independent JSON rows. Each row is
        # bounded to 256 KiB; the last page lies beyond Int32.MaxValue.
        $prefix='{"rows":'
        $spool.Write($prefix);$bytes=$ascii.GetBytes($prefix)
        [void]$digest.TransformBlock($bytes,0,$bytes.Length,$bytes,0)
        $arrayStart=$spool.BeginSegment()
        $spool.Write('[');$bytes=$ascii.GetBytes('[')
        [void]$digest.TransformBlock($bytes,0,$bytes.Length,$bytes,0)
        $row='"'+('x'*256KB)+'"'
        $rowBytes=$ascii.GetBytes($row);$comma=$ascii.GetBytes(',')
        for($page=0;$page -lt 33;$page++){
            if($page -gt 0){$spool.Write(',');[void]$digest.TransformBlock($comma,0,1,$comma,0)}
            $pageStart=$spool.BeginSegment()
            if($page -eq 32){
                $tailRow='"after-2gib-page"';$bytes=$ascii.GetBytes($tailRow)
                $spool.Write($tailRow);[void]$digest.TransformBlock($bytes,0,$bytes.Length,$bytes,0)
            }else{
                for($i=0;$i -lt 256;$i++){
                    if($i -gt 0){$spool.Write(',');[void]$digest.TransformBlock($comma,0,1,$comma,0)}
                    $spool.Write($row);[void]$digest.TransformBlock($rowBytes,0,$rowBytes.Length,$rowBytes,0)
                }
            }
            $spool.EndSegment(('/rows/@'+$page),$pageStart)
        }
        $spool.Write(']');$spool.EndSegment('/rows',$arrayStart)
        $bytes=$ascii.GetBytes(']');[void]$digest.TransformBlock($bytes,0,$bytes.Length,$bytes,0)
        $spool.SetArraySegmentInfo('/rows',8193,33,$true)
        $suffix=',"tail":';$spool.Write($suffix);$bytes=$ascii.GetBytes($suffix)
        [void]$digest.TransformBlock($bytes,0,$bytes.Length,$bytes,0)
        $tailStart=$spool.BeginSegment()
        $tail='"after-2gib"';$spool.Write($tail);$spool.EndSegment('/tail',$tailStart)
        $bytes=$ascii.GetBytes($tail+'}')
        [void]$digest.TransformFinalBlock($bytes,0,$bytes.Length)
        $spool.Write('}');$spool.Complete()
        $expected=[BitConverter]::ToString($digest.Hash).Replace('-','').ToLowerInvariant()
    }finally{$digest.Dispose()}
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
    $textPage=$store.ReadEvidenceTextPage(1,'',32768,$token)
    if($textPage.StartByte -ne 2147483648L -or $textPage.Text.Length -eq 0){throw '64-bit canonical JSON text page mismatch'}
    $tailPage=$store.ReadEvidenceTextPage(1,'/tail',0,$token)
    if($tailPage.Text -cne '"after-2gib"' -or $tailPage.PageCount -ne 1){throw '64-bit indexed text page mismatch'}
    $info=$store.GetArraySegment(1,'/rows')
    if($info.RowCount -ne 8193 -or $info.ChunkCount -ne 33){throw 'Large array metadata mismatch'}
    if($store.ReadArrayChunk(1,'/rows',32,$token) -cne '["after-2gib-page"]'){throw 'Authenticated page beyond 2 GiB mismatch'}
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
