$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
# One compilation before selecting any synthetic roots; fixture classes not shipped.
$files=@((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
$files+=Join-Path $PSScriptRoot 'AdversarialStreams.cs'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path $files
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'comparison-worker.ps1')
. (Join-Path $runtime 'bundle-export.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
function Assert-Cancelled($ErrorRecord,$Token){
    $cause=$ErrorRecord.Exception
    while($null -ne $cause -and $cause -isnot [OperationCanceledException]){$cause=$cause.InnerException}
    Assert-True ($null -ne $cause -and $cause.CancellationToken.Equals($Token)) 'Expected exact cooperative cancellation, not arbitrary I/O failure'
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-adversarial-'+[guid]::NewGuid().ToString('N'))
$session=$null;$second=$null;$workers=@();$memory=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$dest=Join-Path $root 'Output'
    foreach($dir in @($a,$b,$dest)){[void][IO.Directory]::CreateDirectory($dir)}
    $fa=Join-Path $a 'source.skye';$fb=Join-Path $b 'source.skye'
    [IO.File]::WriteAllText($fa,'before');[IO.File]::WriteAllText($fb,'after')
    $hashA=(Get-FileHash -LiteralPath $fa).Hash;$hashB=(Get-FileHash -LiteralPath $fb).Hash
    $sentinel=Join-Path $dest 'foreign.part';[IO.File]::WriteAllText($sentinel,'preserve')
    $session=New-BcComparisonSession -A $a -B $b -WorkspaceDirectory $dest
    Assert-True ($session.status -ceq 'ObservedStable') 'Stable disk fixture'
    $baseline=@(Get-ChildItem -LiteralPath $dest -Force).Count
    # Exercise the same shared backing seek/read with genuinely concurrent readers.
    foreach($mode in @('RAM','Disk')){
        $backing=if($mode -ceq 'RAM'){[IO.MemoryStream]::new()}else{[CentralBC.Comparator.TemporaryWorkspace]::Open($a,$b,$dest)}
        $store=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,4194304,100)
        try{
            $payloads=[string[]]@(for($i=1;$i -le 16;$i++){('{"id":'+$i+',"text":"'+('x'*($i*1024))+'"}')})
            for($i=0;$i -lt $payloads.Length;$i++){$store.Append(('file-'+$i),$null,'Different',$false,$payloads[$i])}
            $store.Seal($payloads.Length)
            [CentralBC.Comparator.Tests.ConcurrentEvidenceProbe]::ReadAll($store,$payloads)
            Assert-True $store.IsSealed "Concurrent readers retain valid $mode store"
        }finally{$store.Dispose()}
    }
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force).Count -eq $baseline) 'Concurrent read fixture backing removed'
    # Cancel after the destination has accepted bytes, not before the call.
    $cts=[Threading.CancellationTokenSource]::new()
    $cancelWrite=[CentralBC.Comparator.Tests.CancelOnIoStream]::new($cts,$false,$true)
    try{
        $cancelled=$false
        try{Export-BcComparisonBundleToStream $session $cancelWrite -CancellationToken $cts.Token|Out-Null}catch{Assert-Cancelled $_ $cts.Token;$cancelled=$true}
        Assert-True ($cancelled -and $cancelWrite.Writes -gt 0 -and $cancelWrite.Length -eq 0) 'Cancellation during ZIP creation erases partial stream'
    }finally{$cancelWrite.Dispose();$cts.Dispose()}
    $memory=[IO.MemoryStream]::new()
    $built=Export-BcComparisonBundleToStream $session $memory
    # Cancel while reading the ZIP during verification.
    $cts=[Threading.CancellationTokenSource]::new()
    $cancelRead=[CentralBC.Comparator.Tests.CancelOnIoStream]::new($cts,$true,$false)
    try{
        $bytes=$memory.ToArray();$cancelRead.Write($bytes,0,$bytes.Length);$cancelRead.Position=0
        $cancelled=$false
        try{Test-BcComparisonBundleStream $cancelRead $session.id -CancellationToken $cts.Token|Out-Null}catch{Assert-Cancelled $_ $cts.Token;$cancelled=$true}
        Assert-True ($cancelled -and $cancelRead.Reads -gt 0) 'Cancellation during ZIP verification'
    }finally{$cancelRead.Dispose();$cts.Dispose()}
    # Cancel in native publication copy after exclusive .part creation.
    $cts=[Threading.CancellationTokenSource]::new()
    $cancelRead=[CentralBC.Comparator.Tests.CancelOnIoStream]::new($cts,$true,$false)
    try{
        $bytes=$memory.ToArray();$cancelRead.Write($bytes,0,$bytes.Length);$cancelRead.Position=0
        $cancelled=$false
        try{[CentralBC.Comparator.TemporaryWorkspace]::PublishVerified($cancelRead,$a,$session.initial.rootIdentityA,$b,$session.initial.rootIdentityB,$dest,$cts.Token)|Out-Null}catch{Assert-Cancelled $_ $cts.Token;$cancelled=$true}
        Assert-True ($cancelled -and $cancelRead.Reads -gt 0 -and @(Get-ChildItem -LiteralPath $dest -Force).Count -eq $baseline) 'Cancellation in publication removes only owned part'
    }finally{$cancelRead.Dispose();$cts.Dispose()}
    # Independently observed sessions, concurrent physical exports to one directory.
    $second=New-BcComparisonSession -A $a -B $b -WorkspaceDirectory $dest
    Assert-True ($second.status -ceq 'ObservedStable' -and $second.id -cne $session.id) 'Independent observation'
    $workers+=Start-BcExportWorker -Session $session -Directory $dest
    $workers+=Start-BcExportWorker -Session $second -Directory $dest
    $results=@(foreach($worker in $workers){
        if(-not $worker.async.AsyncWaitHandle.WaitOne(120000)){throw 'Concurrent export timeout'}
        Complete-BcComparisonWorker $worker
    })
    Assert-True ($results.Count -eq 2 -and $results[0].path -cne $results[1].path) 'Exclusive concurrent publication'
    foreach($result in $results){
        Assert-True ($result.status -ceq 'ExportedExperimental' -and (Get-FileHash -LiteralPath $result.path).Hash.ToLowerInvariant() -ceq $result.sha256) 'Physical export verified'
        $stream=[IO.File]::OpenRead($result.path)
        try{Assert-True ((Test-BcComparisonBundleStream $stream $result.sessionId).status -ceq 'VerifiedExperimental') 'Independent bundle verification'}finally{$stream.Dispose()}
    }
    Assert-True (([IO.File]::ReadAllText($sentinel)) -ceq 'preserve' -and (Get-FileHash -LiteralPath $fa).Hash -ceq $hashA -and (Get-FileHash -LiteralPath $fb).Hash -ceq $hashB) 'Foreign file and inputs unchanged'
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force -Filter '*.part').Count -eq 1) 'No abandoned owned staging file'
    Write-Host 'PASS deterministic in-flight cancellation, concurrent reads and independent publication'
}finally{
    foreach($worker in $workers){if(-not $worker.completed){Stop-BcComparisonWorker $worker;[void]$worker.async.AsyncWaitHandle.WaitOne();try{Complete-BcComparisonWorker $worker|Out-Null}catch{}}}
    if($memory){$memory.Dispose()}
    if($second -and $second.store){$second.store.Dispose()}
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
