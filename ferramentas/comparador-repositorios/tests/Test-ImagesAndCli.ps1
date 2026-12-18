$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
$cli=Join-Path $runtime 'comparar-repositorios.ps1'
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
# Verify the adapter fails closed without compiling/loading a runtime.
$unloaded=& $cli -A 'C:\unused-a' -B 'C:\unused-b' -NoProgress
Assert-True ($unloaded.code -eq 1 -and $unloaded.status -ceq 'RuntimeUnavailable') 'No implicit compilation or source access'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
. (Join-Path $runtime 'comparison-session.ps1')
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-image-'+[guid]::NewGuid().ToString('N'))
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$dest=Join-Path $root 'Workspace'
    foreach($dir in @($a,$b,$dest)){[void][IO.Directory]::CreateDirectory($dir)}
    $extensions=@('png','apng','jpg','JPEG','jpe','jfif','gif','webp','avif','ico','bmp','tif','tiff','heic','heif','svgz','jxl')
    # Byte fixtures deliberately do not claim valid encoded images.
    foreach($extension in $extensions){
        $name='asset.'+$extension
        [IO.File]::WriteAllBytes((Join-Path $a $name),[byte[]]@(1,2,3))
        [IO.File]::WriteAllBytes((Join-Path $b $name),[byte[]]@(1,2,4))
        Assert-True ([CentralBC.Comparator.ContentPolicy]::IsBinaryImageCandidate($name) -and -not [CentralBC.Comparator.ContentPolicy]::IsTextCandidate($name)) "Image dispatch: $name"
    }
    [IO.File]::WriteAllBytes((Join-Path $a 'equal.webp'),[byte[]]@(7,8,9))
    [IO.File]::WriteAllBytes((Join-Path $b 'equal.webp'),[byte[]]@(7,8,9))
    [IO.File]::WriteAllBytes((Join-Path $b 'only.png'),[byte[]]@(3,4,5))
    $svgA='<svg xmlns="http://www.w3.org/2000/svg"><rect width="1" height="1"/></svg>'
    $svgB=$svgA.Replace('width="1"','width="2"')
    [IO.File]::WriteAllText((Join-Path $a 'icon.svg'),$svgA)
    [IO.File]::WriteAllText((Join-Path $b 'icon.svg'),$svgB)
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $images=@($events|Where-Object {$_.event -ceq 'Pair' -and $_.file.ContentKind -ceq 'BinaryImage' -and $_.file.BinaryStatus -ceq 'Different'})
    Assert-True ($images.Count -eq $extensions.Count) 'All raster/compressed image extensions compared'
    foreach($image in $images){
        Assert-True ($image.file.TextStatus -ceq 'NotApplicableBinaryImage' -and $image.file.SizeA -eq $image.file.SizeB -and $image.file.Sha256A -cne $image.file.Sha256B -and $null -eq $image.file.Diff) 'Same-size change without fake pixel diff'
    }
    $svg=@($events|Where-Object {$_.file.RelativePath -ceq 'icon.svg'})[0]
    Assert-True ($svg.file.ContentKind -ceq 'SvgXml' -and $svg.file.TextStatus -ceq 'Different' -and $svg.xmlStructure.status -ceq 'Different') 'SVG literal and structure'
    Assert-True ([CentralBC.Comparator.RasterPreview]::DetectFormat([Text.Encoding]::UTF8.GetBytes($svgA)) -ceq 'SVG') 'SVG signature recognized independently of name'
    Assert-True ([CentralBC.Comparator.RasterPreview]::DetectFormat([Text.Encoding]::UTF8.GetBytes('<svg/>')) -ceq 'Unknown') 'Unqualified XML is not inferred as SVG'
    $only=@($events|Where-Object {$_.exclusiveFile.path -ceq 'only.png'})[0]
    Assert-True ($only.exclusiveFile.contentKind -ceq 'BinaryImage' -and $only.exclusiveFile.status -ceq 'Observed' -and $only.exclusiveFile.imagePreview.status -ceq 'Unavailable') 'Exclusive image evidence; invalid optional preview does not change presence'
    $equal=@($events|Where-Object {$_.file.RelativePath -ceq 'equal.webp'})[0]
    Assert-True ($equal.file.ContentKind -ceq 'BinaryImage' -and $equal.file.BinaryStatus -ceq 'Equal') 'Identical bytes'
    Assert-True ($events[-1].status -ceq 'ObservedStable') 'Stable image comparison'
    $result=& $cli -A $a -B $b -WorkspaceDirectory $dest -ContentKind BinaryImage -Category Different -Limit 3 -NoProgress
    Assert-True ($result.code -eq 0 -and $result.status -ceq 'ObservedStable' -and $result.rows.Count -eq 3 -and -not $result.publishable) "CLI candidate: $($result.diagnostic)"
    Assert-True (@($result.rows|Where-Object {$_.ContentKind -cne 'BinaryImage' -or $_.Category -cne 'Different'}).Count -eq 0) 'Official indexed image filter'
    Assert-True ($result.counts['Different'] -eq ($extensions.Count+1) -and $result.counts['Equal'] -eq 1 -and $result.counts['OnlyB'] -eq 1) 'Counts independent of filters'
    $detail=& $cli -A $a -B $b -DetailId $result.rows[0].Id -NoProgress
    Assert-True ($detail.code -eq 0 -and $detail.detail.file.ContentKind -ceq 'BinaryImage' -and $detail.id -cne $result.id) 'Fresh comparison and explicit detail'
    $scoped=& $cli -A $a -B $b -ScanScope @{FormatOperator='Only';FormatKeys=@('png')} -NoProgress
    Assert-True ($scoped.code -eq 0 -and $scoped.initial.scanScope.coverage -ceq 'SelectedFormats' -and $scoped.initial.scanScope.effective.FormatKeys -contains 'png') 'CLI forwards and validates the session scan scope'
    $exact=& $cli -A $a -B $b -ContentKind SvgXml -SearchMode Exact -Query 'icon.svg' -NoProgress
    Assert-True ($exact.code -eq 0 -and $exact.rows.Count -eq 1 -and $exact.rows[0].Path -ceq 'icon.svg') 'CLI posterior exact search and SVG filter use sealed evidence'
    Assert-True (@(Get-ChildItem -LiteralPath $dest -Force).Count -eq 0) 'CLI closes its workspace'
    $limited=& $cli -A $a -B $b -MaxEvidenceBytes 1 -NoProgress
    Assert-True ($limited.code -eq 2 -and $limited.rows.Count -eq 0) 'Incomplete not exposed as stable'
    $blocked=& $cli -A $a -B $b -WorkspaceDirectory $a -NoProgress
    Assert-True ($blocked.code -eq 2 -and $blocked.rows.Count -eq 0) 'Overlap rejected'
    $cts=[System.Threading.CancellationTokenSource]::new()
    try{$cts.Cancel();$cancel=& $cli -A $a -B $b -CancellationToken $cts.Token -NoProgress
        Assert-True ($cancel.code -eq 3 -and $cancel.status -ceq 'Cancelled') 'Cancellation code'
    }finally{$cts.Dispose()}
    # Valid minimal RGB PNG; only one side exists, bytes must remain captured after mutation.
    $png=[Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC')
    [IO.File]::WriteAllBytes((Join-Path $a 'valid.png'),$png)
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $valid=@($events|Where-Object {$_.exclusiveFile.path -ceq 'valid.png'})[0].exclusiveFile
    Assert-True ($valid.imagePreview.status -ceq 'Captured' -and $valid.imagePreview.width -eq 1 -and $valid.imagePreview.height -eq 1 -and $valid.imagePreview.side -ceq 'A' -and $events[-1].status -ceq 'ObservedStable') 'Valid unilateral PNG'
    [IO.File]::WriteAllBytes((Join-Path $a 'valid.png'),[byte[]]@(0))
    $opened=[CentralBC.Comparator.RasterPreview]::Open($valid.imagePreview.base64,$valid.sha256,$valid.imagePreview.maxBytes,[Threading.CancellationToken]::None)
    Assert-True ([Convert]::ToBase64String($opened) -ceq [Convert]::ToBase64String($png)) 'Image preview uses original captured bytes, never rereads source'
    $bad=[byte[]]$png.Clone();$bad[45]=$bad[45] -bxor 1
    $badPreview=[CentralBC.Comparator.RasterPreview]::Capture($bad,'B',4194304,[Threading.CancellationToken]::None)
    Assert-True ($badPreview.status -ceq 'Unavailable' -and $null -eq $badPreview.base64) 'Bad PNG checksum rejects optional preview'
    $limitedPreview=[CentralBC.Comparator.RasterPreview]::Capture($png,'B',1,[Threading.CancellationToken]::None)
    Assert-True ($limitedPreview.status -ceq 'Unavailable') 'Image byte budget'
    foreach($encoded in @(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNoAAAAggCBd81ytgAAAABJRU5ErkJggg==',
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR4nGNo+A8AAgIBgG5WixMAAAAASUVORK5CYII='
    )){
        $gray=[Convert]::FromBase64String($encoded)
        $grayPreview=[CentralBC.Comparator.RasterPreview]::Capture($gray,'A',4194304,[Threading.CancellationToken]::None)
        Assert-True ($grayPreview.status -ceq 'Captured' -and $grayPreview.width -eq 1 -and $grayPreview.height -eq 1) 'Static grayscale PNG with and without alpha'
        $grayOpen=[CentralBC.Comparator.RasterPreview]::Open($grayPreview.base64,[CentralBC.Comparator.ZipIntegrity]::Sha256($gray),4194304,[Threading.CancellationToken]::None)
        Assert-True ([Convert]::ToBase64String($grayOpen) -ceq $encoded) 'Grayscale preview verifies exact source bytes'
    }
    [IO.File]::Delete((Join-Path $a 'valid.png'))
    # ZIP members use the same verified byte capture and shared presentation.
    foreach($side in @('A','B')){
        $dir=if($side -ceq 'A'){$a}else{$b}
        $stream=[IO.File]::Open((Join-Path $dir 'pictures.zip'),[IO.FileMode]::CreateNew)
        $zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        try{
            $member=$zip.CreateEntry($side+'.png');$output=$member.Open()
            try{$output.Write($png,0,$png.Length)}finally{$output.Dispose()}
        }finally{$zip.Dispose()}
    }
    . (Join-Path $runtime 'bundle-export.ps1')
    $imagesSession=New-BcComparisonSession -A $a -B $b
    $bundle=[IO.MemoryStream]::new();$archive=$null
    try{
        Assert-True ($imagesSession.status -ceq 'ObservedStable') 'ZIP raster preview does not invalidate mandatory comparison'
        $page=Get-BcPresentationPage $imagesSession -Query 'pictures.zip' -SearchMode Exact
        Assert-True ($page.total -eq 1) 'ZIP image record found'
        $id=$page.rows[0].Id;$view=Get-BcPresentationDetail $imagesSession $id
        Assert-True ($view.imageSections.Count -eq 2 -and $view.imageSections[0].preview.side -ceq 'A' -and $view.imageSections[1].preview.side -ceq 'B') 'Both unilateral internal PNGs retained'
        foreach($section in $view.imageSections){
            $captured=[CentralBC.Comparator.RasterPreview]::Open($section.preview.base64,$section.sha256,$section.preview.maxBytes,[Threading.CancellationToken]::None)
            Assert-True ([Convert]::ToBase64String($captured) -ceq [Convert]::ToBase64String($png)) 'Internal PNG matches verified SHA'
        }
        $built=Export-BcComparisonBundleToStream $imagesSession $bundle -Filter @{Query='pictures.zip';SearchMode='Exact'}
        Assert-True ($built.status -ceq 'BuiltExperimental') 'Filtered offline PNG bundle'
        $bundle.Position=0;$archive=[IO.Compression.ZipArchive]::new($bundle,[IO.Compression.ZipArchiveMode]::Read,$true)
        $reader=[IO.StreamReader]::new($archive.GetEntry(('pair-'+$id+'.html')).Open())
        try{$html=$reader.ReadToEnd()}finally{$reader.Dispose()}
        Assert-True ([regex]::Matches($html,'src="data:image/png;base64,').Count -eq 2 -and $html.Contains('A.png') -and $html.Contains('B.png')) 'Both image sections embedded offline'
    }finally{if($archive){$archive.Dispose()};$bundle.Dispose();if($imagesSession.store){$imagesSession.store.Dispose()}}
    [IO.File]::Delete((Join-Path $a 'pictures.zip'));[IO.File]::Delete((Join-Path $b 'pictures.zip'))
    [IO.File]::WriteAllText((Join-Path $b 'icon.svg'),'<!DOCTYPE svg [<!ENTITY e SYSTEM "file:///C:/not-read">]><svg>&e;</svg>')
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $svg=@($events|Where-Object {$_.file.RelativePath -ceq 'icon.svg'})[0]
    Assert-True ($svg.file.BinaryStatus -ceq 'Different' -and $svg.xmlStructure.status -ceq 'Inconclusive' -and $events[-1].status -ceq 'Partial') 'SVG DTD blocked; binary evidence retained'
    Write-Host 'PASS external image policies, SVG safety and CLI adapter'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
