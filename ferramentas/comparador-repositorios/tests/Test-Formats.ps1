$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-formats-'+[guid]::NewGuid().ToString('N'))
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B'
    foreach($dir in @($a,$b)){[void][IO.Directory]::CreateDirectory($dir)}
    # Synthetic byte fixtures exercise nominal/integrity dispatch, not format validity.
    foreach($name in @('book.xls','book.XLSX','document.pdf')){
        [IO.File]::WriteAllBytes((Join-Path $a $name),[byte[]]@(1,2,3))
        [IO.File]::WriteAllBytes((Join-Path $b $name),[byte[]]@(1,2,4))
        Assert-True ([CentralBC.Comparator.ContentPolicy]::IsDocumentBinaryCandidate($name)) "Binary document policy: $name"
        Assert-True (-not [CentralBC.Comparator.ContentPolicy]::IsTextCandidate($name)) "No text guess: $name"
        Assert-True (-not [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($name)) "No Definition dispatch: $name"
    }
    [IO.File]::WriteAllText((Join-Path $a 'data.csv'),"id;value"+[char]10+"1;A"+[char]10)
    [IO.File]::WriteAllText((Join-Path $b 'data.csv'),"id;value"+[char]10+"1;B"+[char]10)
    [IO.File]::WriteAllBytes((Join-Path $a 'only-a.pdf'),[byte[]]@(9))
    $ia=[CentralBC.Comparator.Discovery]::Inventory($a,100)
    $ib=[CentralBC.Comparator.Discovery]::Inventory($b,100)
    $plan=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)
    Assert-True (@($plan|Where-Object {$_.Condition -ceq 'PairedFile'}).Count -eq 4) 'All four formats inventoried and paired'
    Assert-True (@($plan|Where-Object {$_.Condition -ceq 'OnlyA' -and $_.A[0].RelativePath -ceq 'only-a.pdf'}).Count -eq 1) 'PDF presence'
    foreach($pair in @($plan|Where-Object {$_.Condition -ceq 'PairedFile'})){
        $result=[CentralBC.Comparator.PairCoordinator]::CompareFile($ia,$ib,$pair,1000,100,10000)
        Assert-True ($result.BinaryStatus -ceq 'Different' -and $result.SizeA -eq $result.SizeB -and $result.Sha256A -cne $result.Sha256B) "Integrity: $($result.RelativePath)"
        if($result.RelativePath -ceq 'data.csv'){
            Assert-True ($result.TextStatus -ceq 'Different' -and $result.Diff.Rows.Count -eq 3) 'CSV literal diff'
        }else{
            Assert-True ($result.TextStatus -ceq 'NotApplicableBinaryDocument' -and $null -eq $result.Diff) 'No fabricated semantic diff'
        }
    }
    Write-Host 'PASS XLS, XLSX, PDF and CSV coverage and dispatch'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
