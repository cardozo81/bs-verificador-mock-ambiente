# Test-owned synthetic package only; no access to user repositories.
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'bundle-export.ps1')
$fixture=& (Join-Path $PSScriptRoot 'New-HomologationFixture.ps1')
$session=$null
try{
    $a=Join-Path $fixture.A 'danger.skye';$b=Join-Path $fixture.B 'danger.skye'
    $utf8=[Text.UTF8Encoding]::new($false)
    $prefix='<script>window.__bcFixtureExecuted='
    $suffix='</script><img src="https://example.invalid/bc-fixture" onerror="window.__bcFixtureExecuted=3">'
    [IO.File]::WriteAllText($a,($prefix+'1'+$suffix+[char]10),$utf8)
    [IO.File]::WriteAllText($b,($prefix+'2'+$suffix+[char]10),$utf8)
    $session=New-BcComparisonSession -A $fixture.A -B $fixture.B -WorkspaceDirectory $fixture.workspace
    if($session.status -cne 'ObservedStable' -or $session.store.Count -ne 23){throw 'Unexpected offline fixture session.'}
    $result=Export-BcComparisonBundle $session $fixture.workspace -PageSize 5
    if($result.status -cne 'ExportedExperimental' -or (Get-FileHash -LiteralPath $result.path).Hash.ToLowerInvariant() -cne $result.sha256){throw 'Offline fixture publication mismatch.'}
    $stream=[IO.File]::OpenRead($result.path)
    try{$verified=Test-BcComparisonBundleStream $stream $session.id;if($verified.records -ne 23){throw 'Offline fixture manifest mismatch.'}}finally{$stream.Dispose()}
    $session.store.Dispose();$session=$null
    # Both exact synthetic source paths cease to exist before the browser starts.
    [IO.Directory]::Move($fixture.A,(Join-Path $fixture.root 'Closed-A'))
    [IO.Directory]::Move($fixture.B,(Join-Path $fixture.root 'Closed-B'))
    if((Test-Path -LiteralPath $fixture.A) -or (Test-Path -LiteralPath $fixture.B)){throw 'Original fixture roots still available.'}
    $offline=Join-Path $fixture.root 'Offline'
    Expand-Archive -LiteralPath $result.path -DestinationPath $offline -ErrorAction Stop
    & node (Join-Path $PSScriptRoot 'Test-OfflineBundleBrowser.cjs') $offline
    if($LASTEXITCODE -ne 0){throw 'Offline browser regression failed.'}
}finally{
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $fixture.root){Remove-Item -LiteralPath $fixture.root -Recurse -Force}
}
