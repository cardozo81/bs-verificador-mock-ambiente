# Synthetic engineering fixture; only terminate the child process created here.
[CmdletBinding()]
param([string]$ChildRoot)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
$files=@((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
$files+=Join-Path $PSScriptRoot 'AdversarialStreams.cs'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path $files
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'bundle-export.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([char]92)
if($ChildRoot){
    $root=[IO.Path]::GetFullPath($ChildRoot)
    if(-not [String]::Equals([IO.Path]::GetDirectoryName($root),$temp,[StringComparison]::OrdinalIgnoreCase) -or
       [IO.Path]::GetFileName($root) -cnotmatch '^bc-abrupt-[a-f0-9]{32}$' -or
       -not (Test-Path -LiteralPath (Join-Path $root 'parent-owned.marker') -PathType Leaf)){
        throw 'Child accepts only a synthetic parent-owned fixture.'
    }
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$dest=Join-Path $root 'Output'
    $session=$null;$memory=$null;$blocked=$null
    try{
        $session=New-BcComparisonSession -A $a -B $b -WorkspaceDirectory $dest
        Assert-True ($session.status -ceq 'ObservedStable') 'Child disk session'
        $memory=[IO.MemoryStream]::new()
        Export-BcComparisonBundleToStream $session $memory|Out-Null
        Assert-True ((Test-BcComparisonBundleStream $memory $session.id).status -ceq 'VerifiedExperimental') 'Child verified bundle'
        $blocked=[CentralBC.Comparator.Tests.PauseOnSecondReadStream]::new($memory.ToArray(),(Join-Path $root 'publication.ready'))
        [CentralBC.Comparator.TemporaryWorkspace]::PublishVerified($blocked,$a,$session.initial.rootIdentityA,$b,$session.initial.rootIdentityB,$dest,[Threading.CancellationToken]::None)|Out-Null
        throw 'Child publication must not finish before forced termination.'
    }finally{
        if($blocked){$blocked.Dispose()}
        if($memory){$memory.Dispose()}
        if($session -and $session.store){$session.store.Dispose()}
    }
    exit 1
}
$root=Join-Path $temp ('bc-abrupt-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $root){throw 'Unexpected fixture collision.'}
[void][IO.Directory]::CreateDirectory($root)
$child=$null;$session=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$dest=Join-Path $root 'Output'
    foreach($dir in @($a,$b,$dest)){[void][IO.Directory]::CreateDirectory($dir)}
    [IO.File]::WriteAllText((Join-Path $root 'parent-owned.marker'),'synthetic')
    $fa=Join-Path $a 'source.skye';$fb=Join-Path $b 'source.skye'
    [IO.File]::WriteAllText($fa,'before');[IO.File]::WriteAllText($fb,'after')
    $hashA=(Get-FileHash -LiteralPath $fa).Hash;$hashB=(Get-FileHash -LiteralPath $fb).Hash
    $foreign=Join-Path $dest 'foreign.part';[IO.File]::WriteAllText($foreign,'preserve')
    $hostExe=(Get-Process -Id $PID).Path
    $argsForChild=@('-NoProfile','-File',('"{0}"' -f $PSCommandPath),'-ChildRoot',('"{0}"' -f $root))
    $stderr=Join-Path $root 'child.stderr'
    $child=Start-Process -FilePath $hostExe -ArgumentList $argsForChild -RedirectStandardOutput (Join-Path $root 'child.stdout') -RedirectStandardError $stderr -PassThru
    $deadline=[Diagnostics.Stopwatch]::StartNew()
    $marker=Join-Path $root 'publication.ready'
    while(-not (Test-Path -LiteralPath $marker -PathType Leaf)){
        if($child.HasExited){throw ('Synthetic child exited early: '+(Get-Content -LiteralPath $stderr -Raw))}
        if($deadline.Elapsed.TotalSeconds -ge 180){throw 'Synthetic child readiness timeout.'}
        Start-Sleep -Milliseconds 100
    }
    Assert-True (-not $child.HasExited) 'Child blocked inside publication'
    $staging=@(Get-ChildItem -LiteralPath $dest -Force -File -Filter '.bc-export-*.part')
    Assert-True ($staging.Count -eq 1 -and @(Get-ChildItem -LiteralPath $dest -Force -File -Filter 'comparacao-*.zip').Count -eq 0) 'Staging exists, no published ZIP'
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force -File -Filter '.bc-compare-*.tmp').Count -eq 1) 'Live disk backing'
    $child.Kill()
    Assert-True ($child.WaitForExit(30000)) 'Synthetic child terminated'
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force -File -Filter '.bc-compare-*.tmp').Count -eq 0) 'Delete-on-close backing removed after process death'
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force -File -Filter 'comparacao-*.zip').Count -eq 0) 'Interrupted copy never published'
    $abandoned=@(Get-ChildItem -LiteralPath $dest -Force -File -Filter '.bc-export-*.part')
    Assert-True ($abandoned.Count -eq 1 -and $abandoned[0].Name -ceq $staging[0].Name) 'Staging remains unclaimed'
    $abandonedHash=(Get-FileHash -LiteralPath $abandoned[0].FullName).Hash
    $session=New-BcComparisonSession -A $a -B $b -WorkspaceDirectory $dest
    Assert-True ($session.status -ceq 'ObservedStable' -and $session.counts['Different'] -eq 1) 'Fresh session'
    $published=Export-BcComparisonBundle $session $dest
    Assert-True ($published.status -ceq 'ExportedExperimental' -and (Get-FileHash -LiteralPath $published.path).Hash.ToLowerInvariant() -ceq $published.sha256) 'Fresh publication'
    $stream=[IO.File]::OpenRead($published.path)
    try{Assert-True ((Test-BcComparisonBundleStream $stream $session.id).status -ceq 'VerifiedExperimental') 'Fresh ZIP verifies'}finally{$stream.Dispose()}
    Assert-True ((Get-FileHash -LiteralPath $abandoned[0].FullName).Hash -ceq $abandonedHash -and [IO.File]::ReadAllText($foreign) -ceq 'preserve') 'No scavenging of abandoned or foreign parts'
    Assert-True ((Get-FileHash -LiteralPath $fa).Hash -ceq $hashA -and (Get-FileHash -LiteralPath $fb).Hash -ceq $hashB -and
        @(Get-ChildItem -LiteralPath $a -Force).Count -eq 1 -and @(Get-ChildItem -LiteralPath $b -Force).Count -eq 1) 'Synthetic sources untouched'
    $session.store.Dispose();$session=$null
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force -File -Filter '.bc-compare-*.tmp').Count -eq 0) 'Fresh backing discarded'
    Write-Host 'PASS abrupt synthetic process death, unpublished staging, fresh session and preservation'
}finally{
    if($child -and -not $child.HasExited){$child.Kill();[void]$child.WaitForExit(30000)}
    if($session -and $session.store){$session.store.Dispose()}
    if((-not $child -or $child.HasExited) -and (Test-Path -LiteralPath $root)){Remove-Item -LiteralPath $root -Recurse -Force}
    if($child){$child.Dispose()}
}
