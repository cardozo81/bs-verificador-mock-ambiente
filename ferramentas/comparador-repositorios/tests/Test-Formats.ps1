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
    # Standalone text/SVG review: binary difference always remains Different.
    # Final terminator presence is substantive under the strict EOL contract.
    $utf8=[Text.UTF8Encoding]::new($false)
    $bom=[Text.UTF8Encoding]::new($true)
    $fixtures=@(
        @{name='eol.txt';a="one`r`ntwo`r`n";b="one`ntwo`n";priority='ReviewIdeal'},
        @{name='eol.svg';a="<svg>`r`n<g/>`r`n</svg>";b="<svg>`n<g/>`n</svg>";priority='ReviewIdeal'},
        @{name='mixed.txt';a="a`rb`r`nc";b="a`nb`nc`n";priority='ReviewHigh'},
        @{name='final.txt';a='a';b="a`n";priority='ReviewHigh'},
        @{name='repeat.txt';a="a`r`na`n";b="a`na`r`n";priority='ReviewIdeal'},
        @{name='content.txt';a="one`r`n";b="two`n";priority='ReviewHigh'},
        @{name='space.txt';a="one `r`n";b="one`n";priority='ReviewHigh'},
        @{name='blank.txt';a="one`n";b="one`n`n";priority='ReviewHigh'},
        @{name='bom.txt';a="one`r`n";b="one`n";priority='ReviewHigh';bom=$true},
        @{name='same.txt';a='same';b='same';priority=$null}
    )
    foreach($fixture in $fixtures){
        [IO.File]::WriteAllText((Join-Path $a $fixture.name),$fixture.a,$utf8)
        [IO.File]::WriteAllText((Join-Path $b $fixture.name),$fixture.b,$(if($fixture.bom){$bom}else{$utf8}))
    }
    $ia=[CentralBC.Comparator.Discovery]::Inventory($a,100)
    $ib=[CentralBC.Comparator.Discovery]::Inventory($b,100)
    $plan=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)
    foreach($fixture in $fixtures){
        $pair=@($plan|Where-Object {$_.Condition -ceq 'PairedFile' -and $_.A[0].RelativePath -ceq $fixture.name})[0]
        $result=[CentralBC.Comparator.PairCoordinator]::CompareFile($ia,$ib,$pair,1000,100,10000)
        Assert-True ($result.FileReview -ceq $fixture.priority) "Review priority: $($fixture.name) -> $($result.FileReview)"
        Assert-True ($result.BinaryStatus -ceq $(if($fixture.priority){'Different'}else{'Equal'})) "Binary category unchanged: $($fixture.name)"
        [IO.File]::Delete((Join-Path $a $fixture.name));[IO.File]::Delete((Join-Path $b $fixture.name))
    }
    # Restore the original inventory and plan for the remaining format tests.
    $ia=[CentralBC.Comparator.Discovery]::Inventory($a,100)
    $ib=[CentralBC.Comparator.Discovery]::Inventory($b,100)
    $plan=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)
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
    # Synthetic worksheet records: formula string cache, literal shared/array groups,
    # and an invalid missing String record. No formula is evaluated.
    $formula=[byte[]]$left.Clone()
    $at=1641 # original sheet EOF at workbook stream offset 105
    Set-U16 $formula $at 6;Set-U16 $formula ($at+2) 23
    Set-U16 $formula ($at+6) 2
    Set-U16 $formula ($at+16) 65535
    Set-U16 $formula ($at+24) 1;$formula[$at+26]=30;$at+=27
    Set-U16 $formula $at 519;Set-U16 $formula ($at+2) 7;Set-U16 $formula ($at+4) 4
    [Array]::Copy([Text.Encoding]::ASCII.GetBytes('text'),0,$formula,$at+7,4);$at+=11
    Set-U16 $formula $at 1212;Set-U16 $formula ($at+2) 11
    $formula[$at+8]=2;$formula[$at+9]=3;Set-U16 $formula ($at+12) 1;$formula[$at+14]=30;$at+=15
    Set-U16 $formula $at 545;Set-U16 $formula ($at+2) 15
    Set-U16 $formula ($at+4) 1;Set-U16 $formula ($at+6) 2
    Set-U16 $formula ($at+16) 1;$formula[$at+18]=30;$at+=19
    Set-U16 $formula $at 10
    $f=[CentralBC.Comparator.LegacyWorkbook]::Observe($formula,1000000,1000,$token)
    Assert-True (@($f.Fields|Where-Object {$_.Cell -ceq 'C1' -and $_.Property -ceq 'Value' -and $_.Value -ceq 'text'}).Count -eq 1) 'BIFF formula text cache'
    Assert-True (@($f.Fields|Where-Object {$_.Cell -ceq 'C1:D1' -and $_.Property -ceq 'SharedFormulaRecordHex'}).Count -eq 1) 'BIFF shared formula group literal'
    Assert-True (@($f.Fields|Where-Object {$_.Cell -ceq 'A2:A3' -and $_.Property -ceq 'ArrayFormulaRecordHex'}).Count -eq 1) 'BIFF array formula group literal'
    # Shared group: preceding Formula with PtgExp, ShrFmla cUse=2, follower PtgExp.
    $linked=[byte[]]$left.Clone();$at=1641
    function Write-LinkedFormula($buf,[int]$pos,[int]$column,[int]$anchorColumn,[int]$flags){
        Set-U16 $buf $pos 6;Set-U16 $buf ($pos+2) 27;Set-U16 $buf ($pos+6) $column
        [Array]::Copy([BitConverter]::GetBytes([double]2),0,$buf,$pos+10,8)
        Set-U16 $buf ($pos+18) $flags;Set-U16 $buf ($pos+24) 5
        $buf[$pos+26]=1;Set-U16 $buf ($pos+29) $anchorColumn
    }
    Write-LinkedFormula $linked $at 2 2 8;$at+=31
    Set-U16 $linked $at 1212;Set-U16 $linked ($at+2) 15
    $linked[$at+8]=2;$linked[$at+9]=3;$linked[$at+11]=2;Set-U16 $linked ($at+12) 5
    [Array]::Copy([byte[]]@(0x4c,0,0,0xff,0xff),0,$linked,$at+14,5)
    $at+=19;Write-LinkedFormula $linked $at 3 2 8;$at+=31;Set-U16 $linked $at 10
    $linkedFields=[CentralBC.Comparator.LegacyWorkbook]::Observe($linked,1000000,1000,$token).Fields
    Assert-True (@($linkedFields|Where-Object {$_.Cell -ceq 'C1' -and $_.Property -ceq 'FormulaDerived' -and $_.Value -ceq 'B1'}).Count -eq 1 -and @($linkedFields|Where-Object {$_.Cell -ceq 'D1' -and $_.Property -ceq 'FormulaDerived' -and $_.Value -ceq 'C1'}).Count -eq 1) 'BIFF shared PtgExp anchor and signed relative reference'
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeSharedFormulaTokens('4CFFFFffff',5,0,0) -ceq 'IV65536') 'BIFF relative wrapping'
    $badLink=[byte[]]$linked.Clone();$badLink[1683]=3
    $badFields=[CentralBC.Comparator.LegacyWorkbook]::Observe($badLink,1000000,1000,$token).Fields
    Assert-True (@($badFields|Where-Object {$_.Property -ceq 'FormulaDerived'}).Count -eq 0 -and @($badFields|Where-Object {$_.Property -ceq 'FormulaGroupStatus' -and $_.Value -ceq 'AmbiguousOrIncomplete'}).Count -eq 2) 'BIFF inconsistent cUse never derives expressions'
    $missing=[byte[]]$formula.Clone();Set-U16 $missing 1668 10;Set-U16 $missing 1670 0
    $bad=Compare-BcCapturedWorkbook -Path 'test.xls' -A $formula -B $missing -Limits $limits -CancellationToken $token
    Assert-True ($bad.status -ceq 'Inconclusive' -and $bad.rows.Count -eq 0) 'Missing formula cache fails closed'

    # Strict bounded BIFF8 token rendering: raw tokens and flags remain authoritative.
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens('44000000C01E020005',9,0) -ceq '(A1*2)') 'Relative BIFF8 cell reference and integer multiplication'
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens('2404000100',5,0) -ceq '$B$5') 'Absolute BIFF8 reference'
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens('4404000140',5,0) -ceq 'B$5') 'Mixed BIFF8 reference'
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens('1E02001E03001E04000503',11,0) -ceq '(2+(3*4))') 'BIFF8 RPN preserves operand order and precedence'
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens('450000020000C001C042010400',13,0) -ceq 'SUM(A1:B3)') 'BIFF8 local area and variable SUM'
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens('1E0200411800',6,0) -ceq 'ABS(2)') 'BIFF8 fixed ABS'
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens('170300412242',6,0) -ceq '"A""B"') 'BIFF8 compressed text and quote escaping'
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens('170101A903',5,0) -ceq ('"'+[char]937+'"')) 'BIFF8 Unicode text'
    Assert-True ([CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens('1C07',2,0) -ceq '#DIV/0!') 'BIFF8 error constant'
    foreach($badHex in @('1702014100','17010100D8','17010241','1CFF','450000020000C0000142010400','1E020042010480','1E020042020400','1E0200410400','410000')){
        Assert-True ($null -eq [CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens($badHex,($badHex.Length/2),0)) "BIFF8 unsupported or malformed tokens: $badHex"
    }
    foreach($case in @(@{hex='1E';len=1;flags=0},@{hex='1E01001E0200';len=6;flags=0},@{hex='1E010000';len=3;flags=0},@{hex='1E0100';len=3;flags=8},@{hex='3A000000000000';len=7;flags=0},@{hex='0100000000';len=5;flags=0})){
        Assert-True ($null -eq [CentralBC.Comparator.LegacyWorkbook]::DescribeFormulaTokens($case.hex,$case.len,$case.flags)) 'No inferred expression for truncated, extra, shared, external or unsupported tokens'
    }
    $simpleA=[byte[]]$left.Clone();$at=1641
    Set-U16 $simpleA $at 6;Set-U16 $simpleA ($at+2) 31;Set-U16 $simpleA ($at+6) 2
    [Array]::Copy([BitConverter]::GetBytes([double]2),0,$simpleA,$at+10,8)
    Set-U16 $simpleA ($at+24) 9
    [byte[]]$tokens=@(0x44,0,0,0,0xc0,0x1e,2,0,5)
    [Array]::Copy($tokens,0,$simpleA,$at+26,$tokens.Length)
    Set-U16 $simpleA ($at+35) 10
    $simpleB=[byte[]]$simpleA.Clone();$simpleB[$at+32]=3
    $legacyDiff=Compare-BcCapturedWorkbook -Path 'formula.xls' -A $simpleA -B $simpleB -Limits $limits -CancellationToken $token
    $legacyRow=@($legacyDiff.rows|Where-Object {$_.cell -ceq 'C1' -and $_.property -ceq 'FormulaTokensHex'})[0]
    Assert-True ($legacyDiff.status -ceq 'ObservedWorkbookFields' -and $legacyRow.A -ceq '44000000C01E020005' -and $legacyRow.B -ceq '44000000C01E030005' -and $legacyRow.formulaA.decodedExpression -ceq '(A1*2)' -and $legacyRow.formulaB.decodedExpression -ceq '(A1*3)' -and $legacyRow.formulaB.cache -ceq '2' -and $legacyRow.formulaB.cacheKind -ceq 'number') 'BIFF8 formula difference with unchanged numeric cache and preserved token hex'
    # Build deterministic OPC with independent parts; verify literal differences,
    # including unchanged cell style index whose referenced font changes.
    function New-TestZipBytes($Entries){
        $memory=[IO.MemoryStream]::new()
        $zip=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Create,$true)
        try{
            foreach($name in $Entries.Keys){
                $entry=$zip.CreateEntry($name);$entry.LastWriteTime=[DateTimeOffset]::new(2024,1,1,0,0,0,[TimeSpan]::Zero)
                $bytes=if($Entries[$name] -is [byte[]]){,$Entries[$name]}else{,[Text.Encoding]::UTF8.GetBytes([string]$Entries[$name])}
                $stream=$entry.Open();try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
            }
        }finally{$zip.Dispose()}
        try{return ,$memory.ToArray()}finally{$memory.Dispose()}
    }
    function New-StyledWorkbook([string]$color,[string]$value,[string]$width,[string]$address='A1',[string]$formulaCell=''){
        $ns='http://schemas.openxmlformats.org/spreadsheetml/2006/main'
        $rel='http://schemas.openxmlformats.org/officeDocument/2006/relationships'
        $pkg='http://schemas.openxmlformats.org/package/2006/relationships'
        $entries=[ordered]@{
            '[Content_Types].xml'='<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/></Types>'
            '_rels/.rels'=('<Relationships xmlns="'+$pkg+'"><Relationship Id="b" Type="'+$rel+'/officeDocument" Target="xl/workbook.xml"/></Relationships>')
            'xl/workbook.xml'=('<workbook xmlns="'+$ns+'" xmlns:r="'+$rel+'"><sheets><sheet name="S" sheetId="1" r:id="s" state="hidden"/></sheets></workbook>')
            'xl/_rels/workbook.xml.rels'=('<Relationships xmlns="'+$pkg+'"><Relationship Id="s" Type="'+$rel+'/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="st" Type="'+$rel+'/styles" Target="styles.xml"/><Relationship Id="ss" Type="'+$rel+'/sharedStrings" Target="sharedStrings.xml"/></Relationships>')
            'xl/styles.xml'=('<styleSheet xmlns="'+$ns+'"><numFmts count="1"><numFmt numFmtId="164" formatCode="0.00"/></numFmts><fonts count="1"><font><color rgb="'+$color+'"/></font></fonts><fills count="1"><fill><patternFill patternType="none"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf fontId="0" fillId="0" borderId="0" numFmtId="0"/></cellStyleXfs><cellXfs count="1"><xf fontId="0" fillId="0" borderId="0" numFmtId="164" xfId="0"/></cellXfs></styleSheet>')
            'xl/sharedStrings.xml'=('<sst xmlns="'+$ns+'" count="1" uniqueCount="1"><si><t>'+$value+'</t></si></sst>')
            'xl/worksheets/sheet1.xml'=('<worksheet xmlns="'+$ns+'"><cols><col min="1" max="1" width="'+$width+'"/></cols><sheetData><row r="1" ht="'+$width+'"><c r="'+$address+'" t="s" s="0"><v>0</v></c><c r="B1" t="inlineStr"><is><t>'+$value+'</t></is></c><c r="C1"><f t="array" ref="C1">1+'+$width+'</f><v>2</v></c></row></sheetData></worksheet>')
            'xl/worksheets/_rels/sheet1.xml.rels'=('<Relationships xmlns="'+$pkg+'"><Relationship Id="c" Type="'+$rel+'/comments" Target="../comments1.xml"/><Relationship Id="tc" Type="http://schemas.microsoft.com/office/2017/10/relationships/threadedComment" Target="../threadedComments/threadedComment1.xml"/></Relationships>')
            'xl/comments1.xml'=('<comments xmlns="'+$ns+'"><authors><author>'+$value+'</author></authors><commentList><comment ref="A1" authorId="0"><text><t>'+$value+'</t></text></comment></commentList></comments>')
            'xl/threadedComments/threadedComment1.xml'=('<ThreadedComments xmlns="http://schemas.microsoft.com/office/spreadsheetml/2018/threadedcomments"><threadedComment ref="A1"><text>'+$value+'</text></threadedComment></ThreadedComments>')
        }
        if($formulaCell){$entries['xl/worksheets/sheet1.xml']=[regex]::Replace($entries['xl/worksheets/sheet1.xml'],'<c r="C1">.*?</c>',$formulaCell)}
        return ,(New-TestZipBytes $entries)
    }
    $xa=New-StyledWorkbook 'FF000000' 'old' '12'
    $xb=New-StyledWorkbook 'FFFFFFFF' 'new' '13'
    $book=Compare-BcCapturedWorkbook -Path 'styled.xlsx' -A $xa -B $xb -Limits $limits -CancellationToken $token
    Assert-True ($book.status -ceq 'ObservedWorkbookFields') ("XLSX style fixture: "+$book.diagnostic)
    foreach($field in @(@{cell='A1';property='Value'},@{cell='B1';property='Value'},@{cell='C1';property='Formula'},@{cell='A1';property='AppliedStyleReferences'},@{cell='row:1';property='Row/@ht'},@{cell='columns:1-1';property='Column/@width'},@{cell='A1';property='Comment'},@{cell='A1';property='CommentAuthor'},@{cell='xl/threadedComments/threadedComment1.xml';property='ThreadedCommentsXml'})){
        Assert-True (@($book.rows|Where-Object {$_.sheet -ceq 'S' -and $_.cell -ceq $field.cell -and $_.property -ceq $field.property -and $_.condition -ceq 'Different'}).Count -eq 1) ("XLSX evidence missing: "+$field.property)
    }
    $formulaRow=@($book.rows|Where-Object {$_.sheet -ceq 'S' -and $_.cell -ceq 'C1' -and $_.property -ceq 'Formula'})[0]
    Assert-True ($formulaRow.formulaA.expression -ceq '1+12' -and $formulaRow.formulaB.expression -ceq '1+13' -and $formulaRow.formulaA.hasCache -and $formulaRow.formulaA.cache -ceq '2' -and $formulaRow.formulaB.cache -ceq '2') 'Formula change retains unchanged cached results on both sides'
    . (Join-Path $runtime 'presentation.ps1')
    $legacyPreview=Format-BcWorkbookSide (ConvertFrom-Json (ConvertTo-Json $legacyRow -Depth 8)) B
    Assert-True ($legacyPreview.Contains('=(A1*3)') -and $legacyPreview.Contains('44000000C01E030005') -and $legacyPreview.Contains('Valor em cache (sem recálculo): 2')) 'BIFF8 derived expression, raw tokens and unchanged cache survive JSON'
    $formulaPreview=@((Get-BcWorkbookPage -Evidence $book -Query 'C1').rows|Where-Object {$_.property -ceq 'Formula'})[0]
    Assert-True ($formulaPreview.displayA.Contains('=1+12') -and $formulaPreview.displayB.Contains('=1+13') -and $formulaPreview.displayA.Contains('2') -and $formulaPreview.propertyLabel -ceq 'Fórmula (expressão)') 'Formula preview clearly separates expression and cache'
    Assert-True (@($book.rows|Where-Object {$_.property -ceq 'StyleIndex' -or $_.property -ceq 'AppliedXfXml'}).Count -eq 0) 'Unchanged XF/index must not be marked different'
    # Independent formula/cache cases; literal replacement must not hide the unchanged value.
    $baseCell='<c r="C1"><f>$A$1+A2</f><v>2</v></c>'
    $fa=New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $baseCell
    $fb=New-StyledWorkbook 'FF000000' 'old' '12' 'A1' '<c r="C1"><v>2</v></c>'
    foreach($reverse in @($false,$true)){
        $leftBook=if($reverse){,$fb}else{,$fa}
        $rightBook=if($reverse){,$fa}else{,$fb}
        $changed=Compare-BcCapturedWorkbook -Path 'formula.xlsx' -A $leftBook -B $rightBook -Limits $limits -CancellationToken $token
        $row=@($changed.rows|Where-Object {$_.cell -ceq 'C1' -and $_.property -ceq 'Formula'})[0]
        $literal=if($reverse){$row.literalA}else{$row.literalB}
        $raw=if($reverse){$row.A}else{$row.B}
        Assert-True ($changed.status -ceq 'ObservedWorkbookFields' -and $literal.hasValue -and $literal.value -ceq '2' -and $null -eq $raw -and $row.condition -ceq $(if($reverse){'OnlyB'}else{'OnlyA'})) 'Formula/literal transition keeps raw absence and observed literal value'
        $side=if($reverse){'A'}else{'B'}
        Assert-True ((Format-BcWorkbookSide $row $side).Contains('Valor literal: 2')) 'Formula/literal transition is explicit in shared presentation'
        $roundtrip=ConvertFrom-Json (ConvertTo-Json $row -Depth 8)
        Assert-True ((Format-BcWorkbookSide $roundtrip $side) -ceq (Format-BcWorkbookSide $row $side)) 'JSON roundtrip preserves formula/literal presentation'
    }
    foreach($case in @(
        @{cell='<c r="C1"><f>$A$1+A2</f><v>3</v></c>';kind='n';cache='3';present=$true},
        @{cell='<c r="C1" t="str"><f>$A$1+A2</f><v>text</v></c>';kind='str';cache='text';present=$true},
        @{cell='<c r="C1" t="b"><f>$A$1+A2</f><v>1</v></c>';kind='b';cache='1';present=$true},
        @{cell='<c r="C1" t="e"><f>$A$1+A2</f><v>#DIV/0!</v></c>';kind='e';cache='#DIV/0!';present=$true},
        @{cell='<c r="C1" t="str"><f>$A$1+A2</f><v/></c>';kind='str';cache='';present=$true},
        @{cell='<c r="C1"><f>$A$1+A2</f></c>';kind='n';cache=$null;present=$false}
    )){
        $other=New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $case.cell
        $changed=Compare-BcCapturedWorkbook -Path 'formula.xlsx' -A $fa -B $other -Limits $limits -CancellationToken $token
        $row=@($changed.rows|Where-Object {$_.cell -ceq 'C1' -and $_.property -ceq 'Value'})[0]
        Assert-True ($changed.status -ceq 'ObservedWorkbookFields' -and $row.formulaB.expression -ceq '$A$1+A2' -and $row.formulaB.cacheKind -ceq $case.kind -and $row.formulaB.hasCache -eq $case.present -and [object]::Equals($row.formulaB.cache,$case.cache)) 'Unchanged expression with changed cache type/value/presence'
    }
    # OOXML shared anchor/follower: retain the literal group context even when only cache changes.
    $sharedA='<c r="C1"><f t="shared" si="0" ref="C1:D1">$A$1+A2</f><v>2</v></c><c r="D1"><f t="shared" si="0"/><v>3</v></c>'
    $sharedB=$sharedA.Replace('<v>3</v>','<v>4</v>')
    $ga=New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $sharedA
    $gb=New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $sharedB
    $group=Compare-BcCapturedWorkbook -Path 'shared.xlsx' -A $ga -B $gb -Limits $limits -CancellationToken $token
    $row=@($group.rows|Where-Object {$_.cell -ceq 'D1' -and $_.property -ceq 'Value'})[0]
    Assert-True ($group.status -ceq 'ObservedWorkbookFields' -and $row.formulaA.formulaType -ceq 'shared' -and $row.formulaB.sharedIndex -ceq '0' -and $row.formulaB.expression -ceq '' -and $row.formulaB.cache -ceq '4') 'Shared follower cache with unexpanded literal group identity'
    $preview=Format-BcWorkbookSide (ConvertFrom-Json (ConvertTo-Json $row -Depth 8)) B
    Assert-True ($preview.Contains('Grupo compartilhado (si): 0') -and $preview.Contains('sem expressão própria') -and $preview.Contains('Expressão derivada da âncora (não é o texto original): =$A$1+B2')) 'Shared follower presentation survives JSON and distinguishes absent original from derived expression'
    Assert-True ($row.formulaB.decodedExpression -ceq '$A$1+B2' -and $row.formulaB.groupAnchor -ceq 'C1' -and $row.formulaB.groupStatus -ceq 'DerivedLocalA1') 'Shared follower translation preserves absolute coordinates'
    Assert-True ((Format-BcWorkbookSide $row 'B').Contains('$A$1+B2')) 'Derived expression displayed by shared presenter'
    $changedAnchor=$sharedA.Replace('$A$1+A2','$A1+A$2')
    $groupChanged=Compare-BcCapturedWorkbook -Path 'shared.xlsx' -A $ga -B (New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $changedAnchor) -Limits $limits -CancellationToken $token
    $derivedRow=@($groupChanged.rows|Where-Object {$_.cell -ceq 'D1' -and $_.property -ceq 'FormulaDerived'})[0]
    Assert-True ($derivedRow.A -ceq '$A$1+B2' -and $derivedRow.B -ceq '$A1+B$2' -and $derivedRow.formulaB.expression -ceq '') 'Derived follower diff with unchanged literal and cache'
    $ambiguous=$sharedA.Replace('ref="C1:D1"','ref="C1"')
    $groupBad=Compare-BcCapturedWorkbook -Path 'shared.xlsx' -A $ga -B (New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $ambiguous) -Limits $limits -CancellationToken $token
    $badRow=@($groupBad.rows|Where-Object {$_.cell -ceq 'D1' -and $_.property -ceq 'FormulaGroupStatus'})[0]
    Assert-True ($badRow.B -ceq 'AmbiguousOrIncomplete' -and $null -eq $badRow.formulaB.decodedExpression) 'Out of range follower never inferred'
    $supportedRange=$sharedA.Replace('$A$1+A2','SUM(A1:A2,$A$1)')
    $rangeGroup=Compare-BcCapturedWorkbook -Path 'shared.xlsx' -A $ga -B (New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $supportedRange) -Limits $limits -CancellationToken $token
    $rangeRow=@($rangeGroup.rows|Where-Object {$_.cell -ceq 'D1' -and $_.property -ceq 'FormulaDerived'})[0]
    Assert-True ($rangeRow.B -ceq 'SUM(B1:B2,$A$1)') 'Shared local function and area translation'
    # Independent synthetic formula: strings that look like addresses are not translated.
    $complex='IF(A1="A1",0,COUNTIFS($A$1:$A$9,A1,$B$1:$B$9,"<="&B1)-2)'
    $derived=Convert-BcWorkbookSharedExpression $complex (Get-BcWorkbookGridPoint 'C1') (Get-BcWorkbookGridPoint 'D1')
    Assert-True ($derived -ceq 'IF(B1="A1",0,COUNTIFS($A$1:$A$9,B1,$B$1:$B$9,"<="&C1)-2)') 'Nested local functions, strings and mixed references'
    $escaped=[Security.SecurityElement]::Escape($complex)
    $complexGroup=$sharedA.Replace('$A$1+A2',$escaped)
    $complexExplicit='<c r="C1"><f>'+$escaped+'</f><v>2</v></c><c r="D1"><f>'+[Security.SecurityElement]::Escape($derived)+'</f><v>3</v></c>'
    # 140 cells with style reference changes and no content changes.
    $noise=[Text.StringBuilder]::new()
    for($i=0;$i -lt 140;$i++){
        $address=([char](65+[int][Math]::Floor($i/26))).ToString()+([char](65+($i%26))).ToString()+'1'
        [void]$noise.Append('<c r="'+$address+'" t="n" s="0"><v>7</v></c>')
    }
    $complexGroup+='<c r="E1"><v>1</v></c>'+$noise.ToString()
    $complexExplicit+='<c r="E1"><v>1</v></c>'+$noise.ToString()
    $ca=New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $complexGroup
    $cb=New-StyledWorkbook 'FFFFFFFF' 'old' '12' 'A1' $complexExplicit
    $content=Compare-BcCapturedWorkbook -Path 'content.xlsx' -A $ca -B $cb -Limits $limits -CancellationToken $token
    Assert-True ($content.contentStatus -ceq 'Observed' -and (Get-BcWorkbookPage -Evidence $content -Category Content).total -eq 0 -and $content.rows.Count -gt 0) ('Shared versus explicit formula is representation only; style evidence retained: '+$content.contentDiagnostic)
    $modified=$complexExplicit.Replace('-2)</f><v>3','-3)</f><v>3').Replace('<c r="E1"><v>1</v></c>','<c r="E1"><v>2</v></c>')
    $cc=New-StyledWorkbook 'FFFFFFFF' 'old' '12' 'A1' $modified
    $content=Compare-BcCapturedWorkbook -Path 'content.xlsx' -A $ca -B $cc -Limits $limits -CancellationToken $token
    $page=Get-BcWorkbookPage -Evidence $content -Category Content
    Assert-True ($content.contentStatus -ceq 'Observed' -and $page.total -eq 2 -and (Get-BcWorkbookPage -Evidence $content -Category Formulas -Query 'D1' -ExactCell).total -eq 1 -and (Get-BcWorkbookPage -Evidence $content -Category Values -Query 'E1' -ExactCell).total -eq 1 -and $content.rows.Count -gt 140) 'Exactly two content changes isolated from over 140 technical differences'
    $display=(Get-BcWorkbookPage -Evidence $content -Category Formulas).rows[0]
    Assert-True ($display.displayA.Contains('=IF(B1="A1"') -and $display.displayA.Contains('derivada da âncora')) 'Complete derived expression and origin remain visible'
    Assert-True (($display.formulaSegmentsA.text -join '') -ceq ('Fórmula: ='+$derived) -and @($display.formulaSegmentsA|Where-Object {$_.changed -and $_.text -ceq '2'}).Count -eq 1 -and @($display.formulaSegmentsB|Where-Object {$_.changed -and $_.text -ceq '3'}).Count -eq 1) 'Official inline spans preserve complete expression and highlight changed digits'
    $counts=@(Get-BcWorkbookCategoryChoices $content 'S')
    Assert-True (@($counts|Where-Object {$_.Key -ceq 'Content'})[0].Count -eq 2 -and @($counts|Where-Object {$_.Key -ceq 'Style'})[0].Count -gt 140 -and @(Get-BcWorkbookCategoryChoices $content 'Other'|Where-Object {$_.Key -ceq 'Content'})[0].Count -eq 0) 'Category counts reflect selected sheet'
    $projected=@($content.contentRows|Where-Object {$_.cell -ceq 'D1'})[0]
    $roundtrip=ConvertFrom-Json (ConvertTo-Json $projected -Depth 12)
    Assert-True (((ConvertTo-BcWorkbookDisplayRow $roundtrip).formulaSegmentsA.text -join '') -ceq ($display.formulaSegmentsA.text -join '')) 'Inline evidence survives JSON roundtrip'
    Assert-True ((Get-BcWorkbookPage -Evidence $group -Category Cache).total -eq 1 -and (Get-BcWorkbookPage -Evidence $group -Category Content).total -eq 0) 'Cache-only change is not content'
    $textMapA=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $textMapB=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach($map in @($textMapA,$textMapB)){Add-BcWorkbookField $map 'S' 'A1' 'Cell' 'present' 100;Add-BcWorkbookField $map 'S' 'A1' 'Value' 'same' 100}
    Add-BcWorkbookField $textMapA 'S' 'A1' 'Type' 's' 100;Add-BcWorkbookField $textMapB 'S' 'A1' 'Type' 'inlineStr' 100
    Assert-True ((Get-BcWorkbookContentProjection $textMapA $textMapB 100 $token).Count -eq 0) 'Text storage representation does not become a content change'
    # Synthetic identifier: same prefix, only the final character changes.
    $textMapA.Clear();$textMapB.Clear()
    foreach($map in @($textMapA,$textMapB)){Add-BcWorkbookField $map 'S' 'A1' 'Cell' 'present' 100;Add-BcWorkbookField $map 'S' 'A1' 'Type' 's' 100}
    Add-BcWorkbookField $textMapA 'S' 'A1' 'Value' 'SYN-0007' 100
    Add-BcWorkbookField $textMapB 'S' 'A1' 'Value' 'SYN-0009' 100
    $valueRows=Get-BcWorkbookContentProjection $textMapA $textMapB 100 $token
    $valueRow=ConvertTo-BcWorkbookDisplayRow (ConvertFrom-Json (ConvertTo-Json $valueRows[0] -Depth 12))
    Assert-True ($valueRows.Count -eq 1 -and $valueRows[0].inlineKind -ceq 'Value' -and $valueRows[0].inline.status -ceq 'Complete') 'Literal value change captures official inline evidence'
    Assert-True (($valueRow.formulaSegmentsA.text -join '') -ceq 'SYN-0007' -and ($valueRow.formulaSegmentsB.text -join '') -ceq 'SYN-0009' -and @($valueRow.formulaSegmentsA|Where-Object {$_.changed -and $_.text -ceq '7' -and $_.tone -ceq 'Remove'}).Count -eq 1 -and @($valueRow.formulaSegmentsB|Where-Object {$_.changed -and $_.text -ceq '9' -and $_.tone -ceq 'Add'}).Count -eq 1 -and [string]::IsNullOrEmpty($valueRow.displayDetailA)) 'Exact literal value highlight survives JSON without formula prefix'
    $shortBudget=[long]7
    $shortInline=Get-BcWorkbookContentInline '1' '2' ([ref]$shortBudget) $token
    Assert-True ($shortInline.status -ceq 'Complete' -and $shortBudget -eq 0 -and $shortInline.A.Count -eq 1 -and $shortInline.B.Count -eq 1 -and $shortInline.A[0].Start -eq 0 -and $shortInline.A[0].Length -eq 1 -and $shortInline.B[0].Start -eq 0 -and $shortInline.B[0].Length -eq 1) 'Single-character replacement reserves scan and matrix budget'
    $insufficientBudget=[long]6
    $shortLimited=Get-BcWorkbookContentInline '1' '2' ([ref]$insufficientBudget) $token
    Assert-True ($shortLimited.status -ceq 'Limited' -and $insufficientBudget -eq 6) 'Conservative reservation respects remaining workbook budget'
    $emptyBudget=[long]0
    $limited=Get-BcWorkbookContentInline 'SYN-0007' 'SYN-0009' ([ref]$emptyBudget) $token
    Assert-True ($limited.status -ceq 'Limited') 'Value highlight uses same bounded engine'
    $valueRows[0].inline=$limited
    $limitedRow=ConvertTo-BcWorkbookDisplayRow $valueRows[0]
    Assert-True ($limitedRow.displayDetailA.Contains('SYN-0007') -and $limitedRow.displayDetailA.Contains('valor integral preservado')) 'Budget limit preserves full value'
    $unsupported=$sharedA.Replace('$A$1+A2','SUM(Table1[Value])')
    $groupUnsupported=Compare-BcCapturedWorkbook -Path 'shared.xlsx' -A $ga -B (New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $unsupported) -Limits $limits -CancellationToken $token
    Assert-True ((Get-BcWorkbookPage -Evidence $groupUnsupported -Category Content -Query 'D1' -ExactCell).total -eq 0 -and (Get-BcWorkbookPage -Evidence $groupUnsupported -Category Pending -Query 'D1' -ExactCell).total -eq 1) 'Unknown follower separated from confirmed content without silently dropping pending evidence'
    $badRow=@($groupUnsupported.rows|Where-Object {$_.cell -ceq 'D1' -and $_.property -ceq 'FormulaGroupStatus'})[0]
    Assert-True ($badRow.B -ceq 'UnsupportedExpressionOrBounds' -and $null -eq $badRow.formulaB.decodedExpression) 'Unsupported shared grammar remains literal'
    $previewUnsupported=Format-BcWorkbookSide (ConvertFrom-Json (ConvertTo-Json $badRow -Depth 8)) B
    Assert-True ($previewUnsupported.Contains('sem expressão própria') -and -not $previewUnsupported.Contains('Expressão derivada da âncora (não é o texto original):')) 'Unsupported follower does not display an invented expression after JSON roundtrip'
    $matrixA='<c r="C1"><f t="array" ref="C1:D1">SUM($A$1:A2)</f><v>2</v></c>'
    $matrixB=$matrixA.Replace('SUM($A$1:A2)','SUM($A$1:A3)')
    $ma=New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $matrixA
    $mb=New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $matrixB
    $matrix=Compare-BcCapturedWorkbook -Path 'array.xlsx' -A $ma -B $mb -Limits $limits -CancellationToken $token
    $row=@($matrix.rows|Where-Object {$_.cell -ceq 'C1' -and $_.property -ceq 'Formula'})[0]
    Assert-True ($matrix.status -ceq 'ObservedWorkbookFields' -and $row.formulaA.range -ceq 'C1:D1' -and $row.formulaB.formulaType -ceq 'array' -and $row.formulaB.expression -ceq 'SUM($A$1:A3)' -and $row.formulaB.cache -ceq '2') 'Array formula retains literal range and unchanged cache'
    Assert-True ((Format-BcWorkbookSide $row B).Contains('Intervalo declarado (ref): C1:D1')) 'Array interval visible even when unchanged'
    $matrixFollowerA=$matrixA+'<c r="D1"><v>4</v></c>'
    $matrixFollowerB=$matrixFollowerA.Replace('<v>4</v>','<v>5</v>')
    $mf=Compare-BcCapturedWorkbook -Path 'array.xlsx' -A (New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $matrixFollowerA) -B (New-StyledWorkbook 'FF000000' 'old' '12' 'A1' $matrixFollowerB) -Limits $limits -CancellationToken $token
    $follower=@($mf.rows|Where-Object {$_.cell -ceq 'D1' -and $_.property -ceq 'Value'})[0]
    Assert-True ($follower.formulaB.kind -ceq 'OOXMLArrayMember' -and $follower.formulaB.groupAnchor -ceq 'C1' -and $follower.formulaB.range -ceq 'C1:D1' -and $null -eq $follower.formulaB.expression -and $follower.formulaB.cache -ceq '5') 'Array follower observed value without invented formula'
    Assert-True ((Format-BcWorkbookSide $follower B).Contains('sem expressão própria')) 'Array follower presentation'
    foreach($name in @('source.ts','source.tsx','source.toml','source.py','source.vue','source.tsv','schema.xsd','view.xaml')){
        Assert-True ([CentralBC.Comparator.ContentPolicy]::IsTextCandidate($name)) "Explicit text policy: $name"
    }
    Assert-True ([CentralBC.Comparator.ContentPolicy]::IsXmlCandidate('schema.xsd') -and [CentralBC.Comparator.ContentPolicy]::IsXmlCandidate('view.xaml')) 'XML-family policy'
    $invalid=New-StyledWorkbook 'FFFFFFFF' 'new' '13' 'XFE1'
    $bad=Compare-BcCapturedWorkbook -Path 'styled.xlsx' -A $xa -B $invalid -Limits $limits -CancellationToken $token
    Assert-True ($bad.status -ceq 'Inconclusive' -and $bad.rows.Count -eq 0) 'Out-of-grid XLSX address rejected'
    [IO.File]::WriteAllBytes((Join-Path $a 'nested-excel.zip'),(New-TestZipBytes ([ordered]@{'docs/styled.xlsx'=$xa;'docs/legacy.xls'=$left})))
    [IO.File]::WriteAllBytes((Join-Path $b 'nested-excel.zip'),(New-TestZipBytes ([ordered]@{'docs/styled.xlsx'=$xb;'docs/legacy.xls'=$right})))
    $ia=[CentralBC.Comparator.Discovery]::Inventory($a,100);$ib=[CentralBC.Comparator.Discovery]::Inventory($b,100)
    $pair=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)|Where-Object {$_.Condition -ceq 'PairedFile' -and $_.A[0].RelativePath -ceq 'nested-excel.zip'}
    $captured=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$pair,1000000)
    $nested=Compare-BcCapturedPackage -Captured $captured -MaxCaptureBytes 1000000
    Assert-True ($nested.status -ceq 'ObservedInternalBytes' -and $nested.memberCoverage -ceq 'VerifiedAllMembers' -and @($nested.entries|Where-Object {$_.workbook.status -ceq 'ObservedWorkbookFields'}).Count -eq 2) ("Nested Excel: "+$nested.diagnostic)
    # Presence-only workbook inside paired ZIP, both formats and sides.
    [IO.File]::WriteAllBytes((Join-Path $a 'exclusive-excel.zip'),(New-TestZipBytes ([ordered]@{'only-a.xlsx'=$xa;'invalid.xls'=[byte[]]@(1,2,3)})))
    [IO.File]::WriteAllBytes((Join-Path $b 'exclusive-excel.zip'),(New-TestZipBytes ([ordered]@{'only-b.xls'=$right})))
    $ia=[CentralBC.Comparator.Discovery]::Inventory($a,100);$ib=[CentralBC.Comparator.Discovery]::Inventory($b,100)
    $pair=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)|Where-Object {$_.Condition -ceq 'PairedFile' -and $_.A[0].RelativePath -ceq 'exclusive-excel.zip'}
    $capture=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$pair,1000000)
    $presence=Compare-BcCapturedPackage -Captured $capture -MaxCaptureBytes 1000000
    $wa=@($presence.entries|Where-Object {$_.path -ceq 'only-a.xlsx'})[0]
    $wb=@($presence.entries|Where-Object {$_.path -ceq 'only-b.xls'})[0]
    Assert-True ($presence.status -ceq 'ObservedInternalBytes' -and $presence.memberCoverage -ceq 'VerifiedAllMembers' -and $presence.diffCoverage -ceq 'PresenceOnly') 'Optional workbook preview never invalidates presence'
    Assert-True ($wa.workbook.status -ceq 'ObservedWorkbookFields' -and $wa.workbook.exclusiveSide -ceq 'A' -and @($wa.workbook.rows|Where-Object {$_.condition -cne 'OnlyA'}).Count -eq 0) 'Exclusive XLSX A inside ZIP'
    Assert-True ($wb.workbook.status -ceq 'ObservedWorkbookFields' -and $wb.workbook.exclusiveSide -ceq 'B' -and @($wb.workbook.rows|Where-Object {$_.condition -cne 'OnlyB'}).Count -eq 0) 'Exclusive XLS B inside ZIP'
    Assert-True (@(Get-BcWorkbookSections ([pscustomobject]@{package=$presence})).Count -eq 3) 'Unilateral workbook sections include explicit unavailable member'
    $limits.MaxPackageRows=1
    $limited=Compare-BcCapturedWorkbook -Path 'test.xls' -A $left -B $right -Limits $limits -CancellationToken $token
    Assert-True ($limited.status -ceq 'Inconclusive' -and $limited.rows.Count -eq 0) 'BIFF field quota fail closed'
    Write-Host 'PASS XLS, XLSX, PDF and CSV coverage and dispatch; BIFF8 numeric and string projection'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
