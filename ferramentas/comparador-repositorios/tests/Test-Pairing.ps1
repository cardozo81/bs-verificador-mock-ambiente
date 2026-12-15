$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-pairing-'+[guid]::NewGuid().ToString('N'))
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B'
    foreach($dir in @('A/left','B/right','A/CaseFolder','B/casefolder','A/conflict')){
        [void][IO.Directory]::CreateDirectory((Join-Path $root $dir))
    }
    foreach($path in @('A/left/same.skye','B/right/same.skye','A/CaseFolder/a.txt','B/casefolder/b.txt','B/conflict')){
        [IO.File]::WriteAllText((Join-Path $root $path),'synthetic')
    }
    [IO.File]::WriteAllBytes((Join-Path $a 'paired.skye'),[byte[]]@(97,13,10,98,10))
    [IO.File]::WriteAllBytes((Join-Path $b 'paired.skye'),[byte[]]@(97,13,10,99,10))
    [IO.File]::WriteAllBytes((Join-Path $a 'bom.skye'),[byte[]]@(97,10))
    [IO.File]::WriteAllBytes((Join-Path $b 'bom.skye'),[byte[]]@(239,187,191,97,10))
    [IO.File]::WriteAllBytes((Join-Path $a 'invalid.skye'),[byte[]]@(192,175))
    [IO.File]::WriteAllBytes((Join-Path $b 'invalid.skye'),[byte[]]@(97,10))
    [IO.File]::WriteAllText((Join-Path $a 'extension.csv'),'same')
    [IO.File]::WriteAllText((Join-Path $b 'extension.txt'),'same')
    $ia=[CentralBC.Comparator.Discovery]::Inventory($a,100)
    $ib=[CentralBC.Comparator.Discovery]::Inventory($b,100)
    $plan=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)
    Assert-True (@($plan|Where-Object {$_.Condition -ceq 'TypeConflict'}).Count -eq 1) 'File vs directory'
    Assert-True (@($plan|Where-Object {$_.Condition -ceq 'AmbiguousPath'}).Count -eq 3) 'Case-only parent and descendants are ambiguous'
    Assert-True (@($plan|Where-Object {$_.Condition -ceq 'PairedFile'}).Count -eq 3) 'No basename-based pairing'
    Assert-True (@($plan|Where-Object {$_.Condition -ceq 'OnlyA' -and $_.A[0].RelativePath -ceq 'left\same.skye'}).Count -eq 1) 'Homonym in A'
    Assert-True (@($plan|Where-Object {$_.Condition -ceq 'OnlyB' -and $_.B[0].RelativePath -ceq 'right\same.skye'}).Count -eq 1) 'Homonym in B'
    Assert-True (@($plan|Where-Object {$_.Condition -ceq 'OnlyA' -and $_.A[0].RelativePath -ceq 'extension.csv'}).Count -eq 1) 'Different extension is not a pair'
    Assert-True (@($plan|Where-Object {$_.Condition -ceq 'OnlyB' -and $_.B[0].RelativePath -ceq 'extension.txt'}).Count -eq 1) 'Different extension is not a pair'
    $exclusive=$plan|Where-Object {$_.Condition -ceq 'OnlyA' -and $_.A[0].RelativePath -ceq 'left\same.skye'}
    $rejected=$false
    try{[void][CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$exclusive,100)}catch{$rejected=$true}
    Assert-True $rejected 'Direct capture refuses exclusive file'
    $pair=$plan|Where-Object {$_.Condition -ceq 'PairedFile' -and $_.A[0].RelativePath -ceq 'paired.skye'}
    $result=[CentralBC.Comparator.PairCoordinator]::CompareFile($ia,$ib,$pair,100,100,10000)
    Assert-True ($result.BinaryStatus -ceq 'Different' -and $result.TextStatus -ceq 'Different') 'Root .skye diff'
    Assert-True ($result.Diff.Rows.Count -eq 3 -and $result.Diff.Rows[0].Kind -ceq 'Equal') 'Exact .skye line evidence'
    Assert-True ($result.Diff.Rows[1].LineA -eq 2 -and $result.Diff.Rows[2].LineB -eq 2) 'Line numbers'
    $pair=$plan|Where-Object {$_.Condition -ceq 'PairedFile' -and $_.A[0].RelativePath -ceq 'bom.skye'}
    $result=[CentralBC.Comparator.PairCoordinator]::CompareFile($ia,$ib,$pair,100,100,10000)
    Assert-True ($result.BinaryStatus -ceq 'Different' -and $result.TextStatus -ceq 'Equal' -and -not $result.BomA -and $result.BomB) 'Representation is not textual change'
    $pair=$plan|Where-Object {$_.Condition -ceq 'PairedFile' -and $_.A[0].RelativePath -ceq 'invalid.skye'}
    $result=[CentralBC.Comparator.PairCoordinator]::CompareFile($ia,$ib,$pair,100,100,10000)
    Assert-True ($result.BinaryStatus -ceq 'Different' -and $result.TextStatus -ceq 'Inconclusive') 'Invalid encoding'
    # Same-length replacement/metadata change after initial inventory must not be certified.
    $pair=$plan|Where-Object {$_.Condition -ceq 'PairedFile' -and $_.A[0].RelativePath -ceq 'paired.skye'}
    $changed=Join-Path $a 'paired.skye'
    [IO.File]::SetLastWriteTimeUtc($changed,[IO.File]::GetLastWriteTimeUtc($changed).AddMinutes(2))
    $result=[CentralBC.Comparator.PairCoordinator]::CompareFile($ia,$ib,$pair,100,100,10000)
    Assert-True ($result.BinaryStatus -ceq 'Inconclusive' -and $null -eq $result.Diff) 'Metadata drift before read'
    $partial=[CentralBC.Comparator.Discovery]::Inventory($b,1)
    $plan=[CentralBC.Comparator.Pairing]::Plan($ia,$partial)
    Assert-True (@($plan|Where-Object {$_.Condition -in @('OnlyA','OnlyB')}).Count -eq 0) 'Incomplete coverage never asserts absence'
    Write-Host 'PASS nominal pairing and external skye candidate'
}finally{
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
