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
    . (Join-Path $runtime 'compare-package.ps1')
    . (Join-Path $runtime 'comparator-config.ps1')
    # Synthetic BIFF8/CFB stream (not a complete Excel application-generated workbook).
    function Set-U16($buf,[int]$at,[uint16]$value){[Array]::Copy([BitConverter]::GetBytes($value),0,$buf,$at,2)}
    function Set-U32($buf,[int]$at,[uint32]$value){[Array]::Copy([BitConverter]::GetBytes($value),0,$buf,$at,4)}
    function New-BiffFixture([double]$value){
        $buf=New-Object byte[] 5632
        [Array]::Copy([byte[]]@(208,207,17,224,161,177,26,225),0,$buf,0,8)
        Set-U16 $buf 24 62;Set-U16 $buf 26 3;Set-U16 $buf 28 65534;Set-U16 $buf 30 9;Set-U16 $buf 32 6
        Set-U32 $buf 44 1;Set-U32 $buf 48 1;Set-U32 $buf 56 4096;Set-U32 $buf 60 4294967294;Set-U32 $buf 68 4294967294
        for($i=0;$i -lt 109;$i++){Set-U32 $buf (76+4*$i) 4294967295};Set-U32 $buf 76 0
        for($i=0;$i -lt 128;$i++){Set-U32 $buf (512+4*$i) 4294967295}
        Set-U32 $buf 512 4294967293;Set-U32 $buf 516 4294967294
        for($i=2;$i -lt 9;$i++){Set-U32 $buf (512+4*$i) ($i+1)};Set-U32 $buf 548 4294967294
        foreach($spec in @(@{at=1024;name='Root Entry';type=5;child=1;start=4294967294;size=0},@{at=1152;name='Workbook';type=2;child=4294967295;start=2;size=4096})){
            $name=[Text.Encoding]::Unicode.GetBytes($spec.name+[char]0);[Array]::Copy($name,0,$buf,$spec.at,$name.Length)
            Set-U16 $buf ($spec.at+64) $name.Length;$buf[$spec.at+66]=$spec.type;$buf[$spec.at+67]=1
            Set-U32 $buf ($spec.at+68) 4294967295;Set-U32 $buf ($spec.at+72) 4294967295;Set-U32 $buf ($spec.at+76) $spec.child
            Set-U32 $buf ($spec.at+116) $spec.start;Set-U32 $buf ($spec.at+120) $spec.size
        }
        $at=1536
        # global BOF, BoundSheet8, SST with a compressed one-character string, EOF
        Set-U16 $buf $at 2057;Set-U16 $buf ($at+2) 16;Set-U16 $buf ($at+4) 1536;Set-U16 $buf ($at+6) 5;$at+=20
        Set-U16 $buf $at 133;Set-U16 $buf ($at+2) 9;Set-U32 $buf ($at+4) 53;$buf[$at+10]=1;$buf[$at+12]=83;$at+=13
        Set-U16 $buf $at 252;Set-U16 $buf ($at+2) 12;Set-U32 $buf ($at+4) 1;Set-U32 $buf ($at+8) 1;Set-U16 $buf ($at+12) 1;$buf[$at+15]=88;$at+=16
        Set-U16 $buf $at 10;$at+=4
        Set-U16 $buf $at 2057;Set-U16 $buf ($at+2) 16;Set-U16 $buf ($at+4) 1536;Set-U16 $buf ($at+6) 16;$at+=20
        Set-U16 $buf $at 515;Set-U16 $buf ($at+2) 14;[Array]::Copy([BitConverter]::GetBytes($value),0,$buf,$at+10,8);$at+=18
        Set-U16 $buf $at 253;Set-U16 $buf ($at+2) 10;Set-U16 $buf ($at+6) 1;$at+=14
        Set-U16 $buf $at 10
        return ,$buf
    }
    $left=New-BiffFixture 1.0;$right=New-BiffFixture 2.0
    $token=[Threading.CancellationToken]::None;$limits=Get-BcPackageLimitDefaults
    $book=Compare-BcCapturedWorkbook -Path 'test.xls' -A $left -B $right -Limits $limits -CancellationToken $token
    $cell=@($book.rows|Where-Object {$_.sheet -ceq 'S' -and $_.cell -ceq 'A1' -and $_.property -ceq 'Value'})
    Assert-True ($book.status -ceq 'ObservedWorkbookFields' -and $cell.Count -eq 1 -and $cell[0].A -ceq '1' -and $cell[0].B -ceq '2') "BIFF8 numeric preview: $($book.diagnostic)"
    $literal=[CentralBC.Comparator.LegacyWorkbook]::Observe($left,1000000,1000,$token)
    Assert-True (@($literal.Fields|Where-Object {$_.Cell -ceq 'B1' -and $_.Property -ceq 'Value' -and $_.Value -ceq 'X'}).Count -eq 1) 'BIFF8 LabelSst'
    $broken=[byte[]]$right.Clone();Set-U32 $broken 520 2
    $bad=Compare-BcCapturedWorkbook -Path 'test.xls' -A $left -B $broken -Limits $limits -CancellationToken $token
    Assert-True ($bad.status -ceq 'Inconclusive' -and $bad.rows.Count -eq 0) 'CFB cyclic chain fails closed'
    # Genuine BIFF8 generated by LibreOffice Calc 25.2.3.2, Excel 97 export.
    # Numeric A1=1, B1="Olá Ω", C1=12001 characters spanning three SST records,
    # D1=A1*2 with numeric cache; gzip preserves the application-generated bytes.
    $encoded=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'fixtures/calc-biff8-a.xls.gz.b64') -Raw
    $compressed=[IO.MemoryStream]::new([Convert]::FromBase64String($encoded))
    $gzip=[IO.Compression.GZipStream]::new($compressed,[IO.Compression.CompressionMode]::Decompress)
    $output=[IO.MemoryStream]::new()
    try{$gzip.CopyTo($output);$real=$output.ToArray()}finally{$gzip.Dispose();$compressed.Dispose();$output.Dispose()}
    Assert-True ([CentralBC.Comparator.ZipIntegrity]::Sha256($real) -ieq 'd091dfa2242ed79bd5dc7311bb60532498411811f993d9ad460ec0c1dbba68eb') 'Independent Calc fixture hash'
    $observed=[CentralBC.Comparator.LegacyWorkbook]::Observe($real,1000000,1000,$token)
    $long=@($observed.Fields|Where-Object {$_.Cell -ceq 'C1' -and $_.Property -ceq 'Value'})
    Assert-True ($long.Count -eq 1 -and $long[0].Value -ceq (('abc'+[char]937)*3000+'A')) 'Real XLS continued SST Unicode'
    Assert-True (@($observed.Fields|Where-Object {$_.Cell -ceq 'B1' -and $_.Property -ceq 'Value' -and $_.Value -ceq ('Ol'+[char]225+' '+[char]937)}).Count -eq 1) 'Real XLS short Unicode'
    Assert-True (@($observed.Fields|Where-Object {$_.Cell -ceq 'D1' -and $_.Property -ceq 'Value' -and $_.Value -ceq '2'}).Count -eq 1) 'Real XLS numeric formula cache'
    # Repackage the original 109-byte synthetic BIFF8 stream in a mini FAT chain.
    $mini=[byte[]]$left.Clone()
    Set-U32 $mini 60 3;Set-U32 $mini 64 1
    Set-U32 $mini 520 4294967294;Set-U32 $mini 524 4294967294
    for($i=4;$i -le 9;$i++){Set-U32 $mini (512+4*$i) 4294967295}
    Set-U32 $mini 1140 2;Set-U32 $mini 1144 128
    Set-U32 $mini 1268 0;Set-U32 $mini 1272 109
    for($i=0;$i -lt 128;$i++){Set-U32 $mini (2048+4*$i) 4294967295}
    Set-U32 $mini 2048 1;Set-U32 $mini 2052 4294967294
    $m=[CentralBC.Comparator.LegacyWorkbook]::Observe($mini,1000000,1000,$token)
    Assert-True (@($m.Fields|Where-Object {$_.Cell -ceq 'B1' -and $_.Property -ceq 'Value' -and $_.Value -ceq 'X'}).Count -eq 1) 'Mini FAT stream'
    Set-U32 $mini 2052 0
    $miniBad=Compare-BcCapturedWorkbook -Path 'test.xls' -A $left -B $mini -Limits $limits -CancellationToken $token
    Assert-True ($miniBad.status -ceq 'Inconclusive' -and $miniBad.rows.Count -eq 0) 'Mini FAT cycle fails closed'
    $limits.MaxPackageRows=1
    $limited=Compare-BcCapturedWorkbook -Path 'test.xls' -A $left -B $right -Limits $limits -CancellationToken $token
    Assert-True ($limited.status -ceq 'Inconclusive' -and $limited.rows.Count -eq 0) 'BIFF field quota fail closed'
    Write-Host 'PASS XLS, XLSX, PDF and CSV coverage and dispatch; BIFF8 numeric and string projection'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
