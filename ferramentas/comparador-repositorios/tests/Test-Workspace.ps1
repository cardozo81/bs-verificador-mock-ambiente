$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
. (Join-Path $runtime 'current-comparison.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-leased-'+[guid]::NewGuid().ToString('N'))
$controller=$null;$stream=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$dest=Join-Path $root 'workspace'
    foreach($dir in @($a,$b,$dest,(Join-Path $a 'nested'),(Join-Path $b 'nested'))){[void][IO.Directory]::CreateDirectory($dir)}
    $fa=Join-Path $a 'nested/source.skye';$fb=Join-Path $b 'nested/source.skye'
    [IO.File]::WriteAllText($fa,'first');[IO.File]::WriteAllText($fb,'second')
    $hashA=(Get-FileHash -LiteralPath $fa).Hash
    $hashB=(Get-FileHash -LiteralPath $fb).Hash
    foreach($bad in @($a,$b,$root,(Join-Path $a 'nested'),(Join-Path $dest 'missing'))){
        $rejected=$false
        try{$stream=[CentralBC.Comparator.TemporaryWorkspace]::Open($a,$b,$bad)}
        catch{$rejected=$true}
        finally{if($stream){$stream.Dispose();$stream=$null}}
        Assert-True $rejected "Unsafe workspace accepted: $bad"
    }
    $alias=Join-Path $dest 'alias'
    try{
        [void](New-Item -ItemType Junction -Path $alias -Target $a -ErrorAction Stop)
        $rejected=$false
        try{$stream=[CentralBC.Comparator.TemporaryWorkspace]::Open($a,$b,$alias)}catch{$rejected=$true}
        finally{if($stream){$stream.Dispose();$stream=$null}}
        Assert-True $rejected 'Junction destination rejected'
    }finally{if(Test-Path -LiteralPath $alias){[IO.Directory]::Delete($alias)}}
    $stream=[CentralBC.Comparator.TemporaryWorkspace]::Open($a,$b,$dest)
    $stream.WriteByte(97);$stream.Position=0
    Assert-True ($stream.ReadByte() -eq 97) 'Read and write the same native handle'
    $stream.Dispose();$stream=$null
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force).Count -eq 0) 'Kernel deletes own temporary file on close'
    $controller=New-BcCurrentComparisonController
    $first=Invoke-BcCurrentComparison -Controller $controller -A $a -B $b -WorkspaceDirectory $dest
    Assert-True ($first.replaced -and $first.attempt.status -ceq 'ObservedStable' -and $controller.current.storageMode -ceq 'TemporaryFile') "Disk candidate: $($first.attempt.diagnostic)"
    $old=$controller.current
    $counts=Get-BcCurrentComparisonDirectoryCounts -Controller $controller -Directory 'nested'
    Assert-True ($counts['Different'] -eq 1 -and -not $counts.ContainsKey('Directory')) 'Descendant counts exclude directory row itself'
    $detail=Get-BcComparisonSessionDetail $old -Id (@(Get-BcComparisonSessionPage $old -Category Different)[0].Id)|ConvertFrom-Json
    Assert-True ($detail.file.Diff.Rows[0].Text -ceq 'first') 'Official evidence read from disk'
    $ownedCount=@(Get-ChildItem -LiteralPath $dest -Force).Count
    $blocked=Invoke-BcCurrentComparison -Controller $controller -A $dest -B $b
    Assert-True (-not $blocked.replaced -and $blocked.attempt.status -ceq 'Inconclusive' -and $blocked.attempt.diagnostic -like 'Previous workspace*' -and $controller.current.id -ceq $old.id) 'Retained workspace cannot become a source'
    $newA=Join-Path $root 'newA';$newB=Join-Path $root 'newB'
    [void][IO.Directory]::CreateDirectory($newA);[void][IO.Directory]::CreateDirectory($newB)
    $blocked=Invoke-BcCurrentComparison -Controller $controller -A $newA -B $newB -WorkspaceDirectory $a
    Assert-True (-not $blocked.replaced -and $blocked.attempt.status -ceq 'Inconclusive' -and $blocked.attempt.diagnostic -like 'New workspace*' -and $controller.current.id -ceq $old.id) 'New workspace cannot write into retained sources'
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force).Count -eq $ownedCount -and @(Get-ChildItem -LiteralPath $a -Force).Count -eq 1) 'Blocked attempts preserve source and owned backing'
    $bad=Invoke-BcCurrentComparison -Controller $controller -A $a -B $b -WorkspaceDirectory $dest -MaxEvidenceBytes 1
    Assert-True (-not $bad.replaced -and $bad.attempt.status -ceq 'Inconclusive' -and $controller.current.id -ceq $old.id -and $old.store.IsSealed) 'Failed candidate preserves current'
    Assert-True ($bad.attempt.diagnostic -like '*Evidence byte limit exceeded*Used=0; Next=*Limit=1; Remaining=1 bytes*' -and $bad.attempt.maxEvidenceBytes -eq 1 -and $bad.attempt.payloadBytes -eq 0 -and $bad.attempt.observedCount -eq 0 -and $bad.attempt.plannedCount -eq 2) 'Capacity failure retains exact quota and counters, not unsealed store'
    $cts=[System.Threading.CancellationTokenSource]::new()
    try{
        $cts.Cancel()
        $cancel=Invoke-BcCurrentComparison -Controller $controller -A $a -B $b -WorkspaceDirectory $dest -CancellationToken $cts.Token
        Assert-True (-not $cancel.replaced -and $cancel.attempt.status -ceq 'Cancelled' -and $controller.current.id -ceq $old.id) 'Cancellation preserves current'
    }finally{$cts.Dispose()}
    Assert-True ((Get-FileHash -LiteralPath $fa).Hash -ceq $hashA -and (Get-FileHash -LiteralPath $fb).Hash -ceq $hashB) 'Source bytes unchanged'
    [IO.File]::WriteAllText($fb,'first')
    $second=Invoke-BcCurrentComparison -Controller $controller -A $a -B $b -WorkspaceDirectory $dest
    Assert-True ($second.replaced -and $second.currentId -cne $old.id -and -not $old.store.IsSealed -and $controller.current.counts['Equal'] -eq 1) 'Fresh candidate replaces and disposes old'
    Close-BcCurrentComparisonController $controller
    Assert-True ($controller.disposed -and $null -eq $controller.current -and @(Get-ChildItem -LiteralPath $dest -Force).Count -eq 0) 'Close clears current and only owned files'
    # Dense diff: the same literal evidence must fit compressed disk and remain
    # byte-for-byte identical to an uncompressed RAM session.
    $denseA=Join-Path $newA 'dense.skye';$denseB=Join-Path $newB 'dense.skye'
    $lines=@(1..2000|ForEach-Object {'line-{0:D4} synthetic repeated context' -f $_})
    [IO.File]::WriteAllText($denseA,(($lines -join [char]10)+[char]10),[Text.UTF8Encoding]::new($false))
    $lines[999]+=' changed'
    [IO.File]::WriteAllText($denseB,(($lines -join [char]10)+[char]10),[Text.UTF8Encoding]::new($false))
    $ram=$null;$disk=$null
    try{
        $ram=New-BcComparisonSession -A $newA -B $newB
        $disk=New-BcComparisonSession -A $newA -B $newB -WorkspaceDirectory $dest -MaxEvidenceBytes 65536
        Assert-True ($ram.status -ceq 'ObservedStable' -and $disk.status -ceq 'ObservedStable') "Dense sessions: $($ram.diagnostic) / $($disk.diagnostic)"
        Assert-True ($disk.logicalPayloadBytes -gt 65536 -and $disk.payloadBytes -lt 65536 -and $disk.logicalPayloadBytes -eq $ram.payloadBytes) 'Dense compressed disk avoids physical quota failure without changing evidence'
        Assert-True ($ram.store.Read(1) -ceq $disk.store.Read(1)) 'Exact same evidence in both backings'
    }finally{if($ram -and $ram.store){$ram.store.Dispose()};if($disk -and $disk.store){$disk.store.Dispose()}}
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force).Count -eq 0) 'Dense backing discarded on close'
    Write-Host 'PASS handle-relative temporary workspace and current comparison lifecycle'
}finally{
    if($stream){$stream.Dispose()}
    if($controller -and -not $controller.disposed){Close-BcCurrentComparisonController $controller}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
