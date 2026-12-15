$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-comparator-'+[guid]::NewGuid().ToString('N'))
try{
    $a=Join-Path $root 'A'
    $b=Join-Path $root 'B'
    [void][IO.Directory]::CreateDirectory((Join-Path $a 'empty'))
    [void][IO.Directory]::CreateDirectory((Join-Path $a 'nested'))
    [void][IO.Directory]::CreateDirectory($b)
    $fileA=Join-Path $a 'source.skye'
    $fileB=Join-Path $b 'source.skye'
    [IO.File]::WriteAllBytes($fileA,[byte[]]@(97,10))
    [IO.File]::WriteAllBytes($fileB,[byte[]]@(98,10))
    $hidden=Join-Path $a 'nested/source.skye'
    [IO.File]::WriteAllBytes($hidden,[byte[]]@(97,10))
    [IO.File]::SetAttributes($hidden,[IO.FileAttributes]::Hidden)
    $inventory=[CentralBC.Comparator.Discovery]::Inventory($a,100)
    Assert-True ($inventory.Status -ceq 'Observed' -and $inventory.Entries.Count -eq 4) 'Full inventory'
    Assert-True (@($inventory.Entries|Where-Object {$_.RelativePath -ceq 'empty' -and $_.Kind -ceq 'Directory'}).Count -eq 1) 'Empty directory'
    Assert-True (@($inventory.Entries|Where-Object {$_.RelativePath -ceq 'nested\source.skye'}).Count -eq 1) 'Hidden file and full identity'
    $left=[CentralBC.Comparator.ReadOnlyFiles]::Read($fileA,100,$true)
    $right=[CentralBC.Comparator.ReadOnlyFiles]::Read($fileB,100,$true)
    Assert-True ($left.Status -ceq 'Observed' -and $right.Status -ceq 'Observed') 'Stable reads'
    Assert-True ($left.Size -eq $right.Size -and $left.Sha256 -cne $right.Sha256) 'Same size different content'
    Assert-True ($left.Sha256 -ceq (Get-FileHash -LiteralPath $fileA).Hash.ToLowerInvariant()) 'Independent hash'
    Assert-True ($left.Bytes.Length -eq 2 -and $left.Bytes[0] -eq 97 -and $left.Bytes[1] -eq 10) 'Captured original'
    Assert-True (-not [string]::IsNullOrWhiteSpace($left.ObservedMetadata.PhysicalIdentity) -and $left.ObservedMetadata.PhysicalIdentity -ceq @($inventory.Entries|Where-Object {$_.RelativePath -ceq 'source.skye'})[0].PhysicalIdentity) 'Inventory and read share a handle identity'
    Assert-True (-not [string]::IsNullOrWhiteSpace($inventory.RootIdentity)) 'Root identity observed'
    $junction=Join-Path $a 'junction'
    try{
        [void](New-Item -ItemType Junction -Path $junction -Target $b -ErrorAction Stop)
        $blockedInventory=[CentralBC.Comparator.Discovery]::Inventory($a,100)
        Assert-True ($blockedInventory.Status -ceq 'Partial' -and @($blockedInventory.Entries|Where-Object {$_.RelativePath -like 'junction*'}).Count -eq 0) 'Junction not followed'
        $blockedRead=[CentralBC.Comparator.ReadOnlyFiles]::Read((Join-Path $junction 'source.skye'),100,$true)
        Assert-True ($blockedRead.Status -ceq 'Inconclusive' -and $null -eq $blockedRead.Bytes) 'Handle rejects reparse ancestor'
    }finally{if(Test-Path -LiteralPath $junction){[IO.Directory]::Delete($junction)}}
    $limited=[CentralBC.Comparator.ReadOnlyFiles]::Read($fileA,1,$true)
    Assert-True ($limited.Status -ceq 'Observed' -and $limited.CaptureStatus -ceq 'LimitExceeded' -and $null -eq $limited.Bytes -and $limited.Sha256 -ceq $left.Sha256) 'Hash despite capture limit'
    Assert-True ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate('foo.SKYE')) 'Explicit .skye policy'
    $missing=[CentralBC.Comparator.ReadOnlyFiles]::Read((Join-Path $a 'missing'),100,$true)
    Assert-True ($missing.Status -ceq 'Inconclusive' -and $null -eq $missing.Sha256) 'Missing read is not evidence'
    $lock=[IO.File]::Open($fileA,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::ReadWrite)
    try{
        $busy=[CentralBC.Comparator.ReadOnlyFiles]::Read($fileA,100,$true)
        Assert-True ($busy.Status -ceq 'Inconclusive') 'Existing writer cannot be compared'
    }finally{$lock.Dispose()}
    # A hard link added outside A must change metadata without permitting writes.
    $alias=Join-Path $root 'hardlink.skye'
    try{
        [void](New-Item -ItemType HardLink -Path $alias -Target $fileA -ErrorAction Stop)
        $linked=[CentralBC.Comparator.ReadOnlyFiles]::Read($fileA,100,$true)
        Assert-True ($linked.Status -ceq 'Observed' -and $linked.Sha256 -ceq $left.Sha256 -and $linked.ObservedMetadata.PhysicalIdentity -ceq $left.ObservedMetadata.PhysicalIdentity -and $linked.ObservedMetadata.LinkCount -gt $left.ObservedMetadata.LinkCount) 'Hardlink identity and count observed without modifying bytes'
        Assert-True (-not [CentralBC.Comparator.ConsistencyComparison]::SameMetadata($left.ObservedMetadata,$linked.ObservedMetadata)) 'Link-count change invalidates earlier evidence'
    }finally{if([IO.File]::Exists($alias)){[IO.File]::Delete($alias)}}
    $limitedInventory=[CentralBC.Comparator.Discovery]::Inventory($a,1)
    Assert-True ($limitedInventory.Status -ceq 'Partial') 'Inventory limit explicit'
    foreach($bad in @('relative.txt','C:\some\..\file','C:\foo:stream','\\server\share')){
        $blocked=$false
        try{[void][CentralBC.Comparator.ReadOnlyFiles]::LocalPath($bad)}catch{$blocked=$true}
        Assert-True $blocked "Unsafe path accepted: $bad"
    }
    Assert-True ((Get-FileHash -LiteralPath $fileA).Hash.ToLowerInvariant() -ceq $left.Sha256) 'Input preserved'
    Write-Host 'PASS read-only inventory and evidence candidates'
}finally{
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
