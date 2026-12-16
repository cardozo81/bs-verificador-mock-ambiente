$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'presentation.ps1')
$fixture=& (Join-Path $PSScriptRoot 'New-HomologationFixture.ps1')
$session=$null
try{
    $session=New-BcComparisonSession -A $fixture.A -B $fixture.B -WorkspaceDirectory $fixture.workspace
    if($session.status -cne 'ObservedStable'){throw ('Fixture: '+$session.status+' '+$session.diagnostic)}
    foreach($key in $fixture.expected.Keys){
        if($session.counts[$key] -ne $fixture.expected[$key]){throw ('Unexpected fixture count: '+$key)}
    }
    if($session.store.Count -ne 22){throw 'Unexpected fixture total.'}
    $page=Get-BcPresentationPage $session -Query data.xml
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    $xml=Format-BcXmlEvidence $detail.detail
    if(-not $xml.Contains('old') -or -not $xml.Contains('new')){throw 'XML comment projection missing.'}
    $page=Get-BcPresentationPage $session -Query generic.zip
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    if(@($detail.diffSections|Where-Object {$_.label -ceq 'nested/inside.skye'}).Count -ne 1){throw 'Internal skye fixture missing.'}
    $page=Get-BcPresentationPage $session -Query definition.zip
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    if($detail.detail.package.definitionA.metadata.name -cne 'Synthetic' -or $detail.detail.package.xmlStructure.status -cne 'Different'){throw 'Definition fixture missing.'}
    $history=@($detail.detail.package.entries|Where-Object {$_.role -ceq 'HistoryRaw'})[0]
    if($history.historyA.records[0].newValue -cne 'one' -or $history.historyB.records[0].newValue -cne 'two'){throw 'History fixture mismatch.'}
    $page=Get-BcPresentationPage $session -Query icon.svg
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    if($detail.detail.xmlStructure.status -cne 'Different'){throw 'SVG structural fixture mismatch.'}
    foreach($extension in @('png','jpg','gif','webp','ico','avif')){
        $name='valid.'+$extension
        $page=Get-BcPresentationPage $session -Query $name
        if($page.rows.Count -ne 1){throw ('Missing representative image: '+$name)}
        $detail=Get-BcPresentationDetail $session $page.rows[0].Id
        $file=$detail.detail.file
        $fa=Join-Path $fixture.A $name;$fb=Join-Path $fixture.B $name
        $hashA=(Get-FileHash -LiteralPath $fa).Hash.ToLowerInvariant()
        $hashB=(Get-FileHash -LiteralPath $fb).Hash.ToLowerInvariant()
        if($file.ContentKind -cne 'BinaryImage' -or $file.BinaryStatus -cne 'Different' -or
           $file.TextStatus -cne 'NotApplicableBinaryImage' -or $null -ne $file.Diff -or
           $file.Sha256A -cne $hashA -or $file.Sha256B -cne $hashB -or
           $file.SizeA -ne ([IO.FileInfo]::new($fa)).Length -or $file.SizeB -ne ([IO.FileInfo]::new($fb)).Length){
            throw ('Invalid binary evidence for representative image: '+$name)
        }
    }
    # Golden hashes of the JPEG files independently decoded offline. A previous
    # shortened quantization table still passed binary dispatch; prevent recurrence.
    if((Get-FileHash -LiteralPath (Join-Path $fixture.A 'valid.jpg')).Hash.ToLowerInvariant() -cne '4cc49a6bba88763227c33fc9ce82d4334da731a49b06fe815d1d87e0a4920ae2' -or
       (Get-FileHash -LiteralPath (Join-Path $fixture.B 'valid.jpg')).Hash.ToLowerInvariant() -cne 'c074e43f79cec8819811c3070f50451534546190d032483dd2097ed6bb07defc'){throw 'JPEG fixture byte regression.'}
    foreach($extension in @('pdf','xlsx')){
        $name='valid.'+$extension
        $page=Get-BcPresentationPage $session -Query $name
        if($page.rows.Count -ne 1){throw ('Missing representative document: '+$name)}
        $detail=Get-BcPresentationDetail $session $page.rows[0].Id
        $file=$detail.detail.file
        $fa=Join-Path $fixture.A $name;$fb=Join-Path $fixture.B $name
        if($file.ContentKind -cne 'BinaryDocument' -or $file.BinaryStatus -cne 'Different' -or
           $file.TextStatus -cne 'NotApplicableBinaryDocument' -or $null -ne $file.Diff -or $null -ne $detail.detail.package -or
           $file.Sha256A -cne (Get-FileHash -LiteralPath $fa).Hash.ToLowerInvariant() -or
           $file.Sha256B -cne (Get-FileHash -LiteralPath $fb).Hash.ToLowerInvariant() -or
           $file.SizeA -ne ([IO.FileInfo]::new($fa)).Length -or $file.SizeB -ne ([IO.FileInfo]::new($fb)).Length){
            throw ('Invalid binary evidence for representative document: '+$name)
        }
    }
    $page=Get-BcPresentationPage $session -Query 'valid.xlsx'
    $workbook=(Get-BcPresentationDetail $session $page.rows[0].Id).detail.workbook
    $cell=@($workbook.rows|Where-Object {$_.sheet -ceq 'Synthetic' -and $_.cell -ceq 'A1' -and $_.property -ceq 'Value'})
    if($workbook.status -cne 'ObservedWorkbookFields' -or $cell.Count -ne 1 -or $cell[0].A -cne '1' -or $cell[0].B -cne '2'){throw 'Workbook literal A1 diff missing.'}
    $preview=Get-BcWorkbookPage -Evidence $workbook -Sheet 'Synthetic' -Query 'A1'
    if($preview.total -ne 1 -or $preview.rows[0].condition -cne 'Different'){throw 'Workbook filtered preview mismatch.'}
    # Independently inspect test-owned fixtures.
    for($i=1;$i -le 2;$i++){
        $source=if($i -eq 1){$fixture.A}else{$fixture.B}
        $pdf=[IO.File]::ReadAllText((Join-Path $source 'valid.pdf'))
        $xref=[regex]::Match($pdf,'startxref\n([0-9]+)\n%%EOF\n$')
        if(-not $xref.Success -or $pdf.Substring([int]$xref.Groups[1].Value,4) -cne 'xref' -or
           -not $pdf.Contains('(Synthetic '+$i+')')){throw 'PDF fixture xref/content mismatch.'}
        $stream=[IO.File]::OpenRead((Join-Path $source 'valid.xlsx'))
        try{
            $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read,$true)
            try{
                if($archive.Entries.Count -ne 5){throw 'Workbook package fixture mismatch.'}
                $reader=[IO.StreamReader]::new($archive.GetEntry('xl/worksheets/sheet1.xml').Open())
                try{[xml]$sheet=$reader.ReadToEnd()}finally{$reader.Dispose()}
                $cells=@($sheet.worksheet.sheetData.row.c)
                $aCell=@($cells|Where-Object {$_.r -ceq 'A1'})[0];$bCell=@($cells|Where-Object {$_.r -ceq 'B1'})[0]
                $expectedFormula=if($i -eq 1){'1+1'}else{'2*1'}
                if([string]$aCell.v -cne [string]$i -or [string]$bCell.f -cne $expectedFormula -or [string]$bCell.v -cne '2'){throw 'Workbook cell/formula fixture mismatch.'}
            }finally{$archive.Dispose()}
        }finally{$stream.Dispose()}
    }
    Write-Host 'PASS practical fixture, image hashes, PDF binary and XLSX cell evidence'
}finally{
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $fixture.root){Remove-Item -LiteralPath $fixture.root -Recurse -Force}
}
