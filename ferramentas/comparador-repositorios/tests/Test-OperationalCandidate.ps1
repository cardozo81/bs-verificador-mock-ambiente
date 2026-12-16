$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'current-comparison.ps1')
. (Join-Path $runtime 'comparison-worker.ps1')
. (Join-Path $runtime 'bundle-export.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-operational-'+[guid]::NewGuid().ToString('N'))
$controller=$null;$worker=$null;$file=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$dest=Join-Path $root 'Output'
    foreach($dir in @($a,$b,$dest,(Join-Path $a 'nested'),(Join-Path $b 'nested'))){[void][IO.Directory]::CreateDirectory($dir)}
    $fa=Join-Path $a 'nested/source.skye';$fb=Join-Path $b 'nested/source.skye'
    [IO.File]::WriteAllText($fa,'old');[IO.File]::WriteAllText($fb,'new')
    $hashA=(Get-FileHash -LiteralPath $fa).Hash;$hashB=(Get-FileHash -LiteralPath $fb).Hash
    $sentinel=Join-Path $dest 'existing.zip';[IO.File]::WriteAllText($sentinel,'do not overwrite')
    $controller=New-BcCurrentComparisonController
    $worker=Start-BcComparisonWorker -Controller $controller -A $a -B $b
    if(-not $worker.async.AsyncWaitHandle.WaitOne(120000)){Stop-BcComparisonWorker $worker;throw 'Synthetic worker timeout.'}
    $attempt=Complete-BcComparisonWorker $worker
    Assert-True ($attempt.replaced -and $controller.current.status -ceq 'ObservedStable') "Worker: $($attempt.attempt.diagnostic)"
    $session=$controller.current
    $folder=Get-BcDirectoryPresentationPage $session
    Assert-True ($folder.rows.Count -eq 1 -and $folder.rows[0].Path -ceq 'nested' -and $folder.rows[0].ContentKind -ceq 'Directory') 'Root folder navigation'
    $folder=Get-BcDirectoryPresentationPage $session -Directory nested
    Assert-True ($folder.rows.Count -eq 1 -and $folder.rows[0].Path -ceq 'nested\source.skye') 'Directory children'
    $view=Get-BcPresentationDetail $session $folder.rows[0].Id
    Assert-True ((Get-BcNextDifference -Rows $view.diffSections[0].rows) -eq 0 -and (Get-BcNextDifference -Rows $view.diffSections[0].rows -Index 1 -Previous) -eq 0) 'Change navigation'
    Assert-True ($folder.rows[0].SizeA -eq 3 -and $folder.rows[0].SizeB -eq 3 -and -not $folder.rows[0].HasDirectory) 'Indexed sizes without reading detail'
    Assert-True ((Find-BcDiffLine -Rows $view.diffSections[0].rows -Query 'NEW') -eq 1 -and (Find-BcDiffLine -Rows $view.diffSections[0].rows -Query 'absent') -eq -1) 'Captured diff search'
    $tree=Get-BcFolderPresentationPage $session -Limit 1
    Assert-True ($tree.total -eq 1 -and $tree.rows[0].Path -ceq 'nested') 'Lazy tree folder-only page'
    $worker=Start-BcExportWorker -Session $session -Directory $dest
    if(-not $worker.async.AsyncWaitHandle.WaitOne(120000)){Stop-BcComparisonWorker $worker;throw 'Export worker timeout.'}
    $export=Complete-BcComparisonWorker $worker
    Assert-True ($export.status -ceq 'ExportedExperimental' -and [IO.File]::Exists($export.path) -and $export.sha256 -ceq (Get-FileHash -LiteralPath $export.path).Hash.ToLowerInvariant()) 'Physical export and hash'
    $file=[IO.File]::OpenRead($export.path)
    $verified=Test-BcComparisonBundleStream $file $session.id
    Assert-True ($verified.status -ceq 'VerifiedExperimental' -and $verified.entries -eq $export.entries) 'Independent verification of physical ZIP'
    $file.Dispose();$file=$null
    $hostExe=(Get-Process -Id $PID).Path
    $verifier=Join-Path $runtime 'verificar-pacote-comparacao.ps1'
    # Assert the intentional rejection first, then verify a valid package so the
    # workflow host does not inherit an expected nonzero native exit code.
    $raw=& $hostExe -NoProfile -NonInteractive -File $verifier -Path $export.path -ExpectedSha256 ('0'*64) -SessionId $session.id
    $code=$LASTEXITCODE;$checked=($raw -join [Environment]::NewLine)|ConvertFrom-Json
    Assert-True ($code -eq 1 -and $checked.diagnostic -like '*SHA-256 mismatch*') 'Independent verifier rejects wrong external hash'
    $raw=& $hostExe -NoProfile -NonInteractive -File $verifier -Path $export.path -ExpectedSha256 $export.sha256 -SessionId $session.id
    $code=$LASTEXITCODE;$checked=($raw -join [Environment]::NewLine)|ConvertFrom-Json
    Assert-True ($code -eq 0 -and $checked.code -eq 0 -and $checked.records -eq $session.store.Count -and $checked.sha256 -ceq $export.sha256) "Independent verifier: $($checked.diagnostic)"
    Assert-True (([IO.File]::ReadAllText($sentinel)) -ceq 'do not overwrite' -and @(Get-ChildItem -LiteralPath $dest -Force).Count -eq 2) 'No overwritten or residual staging files'
    $rejected=$false
    try{Export-BcComparisonBundle $session $a|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'Overlap blocked'
    $alias=Join-Path $dest 'alias-to-A'
    try{
        [void](New-Item -ItemType Junction -Path $alias -Target $a -ErrorAction Stop)
        $rejected=$false
        try{Export-BcComparisonBundle $session $alias|Out-Null}catch{$rejected=$true}
        Assert-True ($rejected -and @(Get-ChildItem -LiteralPath $a -Force).Count -eq 1) 'Reparse destination cannot write into a source'
    }finally{if(Test-Path -LiteralPath $alias){[IO.Directory]::Delete($alias)}}
    $rejected=$false
    try{Export-BcComparisonBundle $session $dest -MaxEntries 1|Out-Null}catch{$rejected=$true}
    Assert-True ($rejected -and @(Get-ChildItem -LiteralPath $dest -Force).Count -eq 2) 'Failed export leaves no final file'
    $cts=[Threading.CancellationTokenSource]::new()
    try{
        $cts.Cancel();$rejected=$false
        try{Export-BcComparisonBundle $session $dest -CancellationToken $cts.Token|Out-Null}catch{$rejected=$true}
        Assert-True ($rejected -and @(Get-ChildItem -LiteralPath $dest -Force).Count -eq 2) 'Cancelled export leaves no final file'
    }finally{$cts.Dispose()}
    $source=[Threading.CancellationTokenSource]::new();$source.Cancel()
    $worker=Start-BcExportWorker -Session $session -Directory $dest -CancellationSource $source
    if(-not $worker.async.AsyncWaitHandle.WaitOne(120000)){Stop-BcComparisonWorker $worker;throw 'Cancelled worker timeout.'}
    $cancelled=Complete-BcComparisonWorker $worker
    Assert-True ($cancelled.status -ceq 'Cancelled' -and @(Get-ChildItem -LiteralPath $dest -Force).Count -eq 2) 'Pre-cancelled export worker leaves no final file'
    Assert-True ((Get-FileHash -LiteralPath $fa).Hash -ceq $hashA -and (Get-FileHash -LiteralPath $fb).Hash -ceq $hashB) 'Sources unchanged'
    $moved=Join-Path $root 'A-original'
    [IO.Directory]::Move($a,$moved)
    [void][IO.Directory]::CreateDirectory($a)
    try{
        $rejected=$false
        try{Export-BcComparisonBundle $session $dest|Out-Null}catch{$rejected=$true}
        Assert-True ($rejected -and @(Get-ChildItem -LiteralPath $dest -Force).Count -eq 2) 'Replaced source identity rejects export before staging'
    }finally{[IO.Directory]::Delete($a);[IO.Directory]::Move($moved,$a)}
    # A partially analyzed but revalidated inventory may be inspected only in a
    # separate diagnostic session. It cannot replace or export a stable session.
    $invalidA=Join-Path $a 'invalid.skye';$invalidB=Join-Path $b 'invalid.skye'
    [IO.File]::WriteAllText($invalidA,'valid');[IO.File]::WriteAllBytes($invalidB,[byte[]]@(255))
    $worker=Start-BcComparisonWorker -Controller $controller -A $a -B $b -WorkspaceDirectory $dest -RetainDiagnosticPartial
    if(-not $worker.async.AsyncWaitHandle.WaitOne(120000)){Stop-BcComparisonWorker $worker;throw 'Diagnostic worker timeout.'}
    $attempt=Complete-BcComparisonWorker $worker
    Assert-True (-not $attempt.replaced -and $attempt.diagnosticReady -and $controller.current.id -ceq $session.id) 'Separate diagnostic preserves current valid session'
    $diagnostic=$controller.diagnosticSession
    Assert-True ($diagnostic.status -ceq 'Partial' -and $diagnostic.diagnosticOnly -and -not $diagnostic.publishable) 'Explicit diagnostic state'
    $page=Get-BcPresentationPage $diagnostic -IncompleteOnly
    Assert-True ($page.total -eq 1 -and $page.rows[0].Path -ceq 'invalid.skye' -and $page.rows[0].Incomplete) 'Filter incomplete evidence'
    $detail=Get-BcPresentationDetail $diagnostic $page.rows[0].Id
    Assert-True ($detail.detail.file.TextStatus -ceq 'Inconclusive') 'Diagnostic detail preserves original failure'
    $good=Get-BcPresentationPage $diagnostic -Query 'source.skye'
    Assert-True ($good.total -eq 1 -and -not $good.rows[0].Incomplete) 'Other observed evidence inspectable'
    $rejected=$false
    try{Export-BcComparisonBundle $diagnostic $dest|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'Diagnostic export forbidden'
    $rejected=$false
    try{Invoke-BcCurrentComparison -Controller $controller -A $a -B $b|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'Diagnostic must close before another attempt'
    Close-BcDiagnosticComparison $controller
    Assert-True ($null -eq $controller.diagnosticSession -and $controller.current.id -ceq $session.id -and @(Get-ChildItem -LiteralPath $dest -Force).Count -eq 2) 'Diagnostic backing disposed without touching current'
    $list=Export-BcChangedFileList -Session $session -Directory $dest -Filter @{NameOnly=$true;SearchMode='Exact';Query='source.skye'}
    Assert-True ($list.records -eq 1 -and $list.path.EndsWith('.txt') -and [IO.File]::ReadAllText($list.path).Contains('nested\source.skye') -and (Get-FileHash -LiteralPath $list.path).Hash.ToLowerInvariant() -ceq $list.sha256) 'Protected TXT contains exact filtered relative path'
    [IO.File]::Delete($list.path)
    $rejected=$false
    try{Export-BcChangedFileList -Session $session -Directory $a|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'TXT rejects source destination'
    $coverage=Invoke-BcCurrentComparison -Controller $controller -A $a -B $b -MaxEntries 1 -RetainDiagnosticPartial
    Assert-True (-not $coverage.diagnosticReady -and -not $coverage.replaced) 'Incomplete inventory not retained'
    foreach($name in @('viewer.ps1','iniciar-comparador.ps1','iniciar-comparador-cli.ps1','comparison-worker.ps1','worker-progress.ps1')){
        $tokens=$null;$errors=$null
        [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $runtime $name),[ref]$tokens,[ref]$errors)
        Assert-True ($errors.Count -eq 0) "Parse $name"
    }
    # Independent nested ZIP export scenario after the original session checks.
    function New-NestedFixtureBytes([string]$Member,[byte[]]$Bytes){
        $stream=[IO.MemoryStream]::new()
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$true)
        try{
            $entry=$archive.CreateEntry($Member,[IO.Compression.CompressionLevel]::NoCompression)
            $es=$entry.Open()
            try{$es.Write($Bytes,0,$Bytes.Length)}finally{$es.Dispose()}
        }finally{$archive.Dispose()}
        try{return ,$stream.ToArray()}finally{$stream.Dispose()}
    }
    $na=Join-Path $root 'NestedA';$nb=Join-Path $root 'NestedB';$nd=Join-Path $root 'NestedOutput'
    foreach($dir in @($na,$nb,$nd)){[void][IO.Directory]::CreateDirectory($dir)}
    foreach($side in @(@{path=$na;text='left'},@{path=$nb;text='right'})){
        $inner=New-NestedFixtureBytes 'inside.skye' ([Text.Encoding]::UTF8.GetBytes($side.text))
        [IO.File]::WriteAllBytes((Join-Path $side.path 'outer.zip'),(New-NestedFixtureBytes 'inner.zip' $inner))
        [IO.File]::WriteAllText((Join-Path $side.path 'excluded.txt'),$side.text)
    }
    $nestedController=New-BcCurrentComparisonController
    try{
        $nestedAttempt=Invoke-BcCurrentComparison -Controller $nestedController -A $na -B $nb
        Assert-True ($nestedAttempt.replaced -and $nestedController.current.status -ceq 'ObservedStable') 'Nested ZIP operational session'
        $ns=$nestedController.current
        $filter=@{NameOnly=$true;SearchMode='Exact';Query='outer.zip'}
        $page=Get-BcPresentationPage $ns @filter
        $nv=Get-BcPresentationDetail $ns $page.rows[0].Id
        Assert-True ($page.total -eq 1 -and $nv.diffSections[0].label -ceq 'inner.zip > inside.skye') 'Nested official presentation path'
        $exportNested=Export-BcComparisonBundle $ns $nd -Filter $filter -PageSize 1
        $file=[IO.File]::OpenRead($exportNested.path)
        $verifiedNested=Test-BcComparisonBundleStream $file $ns.id
        Assert-True ($verifiedNested.status -ceq 'VerifiedExperimental') 'Nested filtered bundle manifest verification'
        $file.Position=0
        $archive=[IO.Compression.ZipArchive]::new($file,[IO.Compression.ZipArchiveMode]::Read,$true)
        try{
            function Read-ExportEntry([string]$Name){
                $reader=[IO.StreamReader]::new($archive.GetEntry($Name).Open())
                try{$reader.ReadToEnd()}finally{$reader.Dispose()}
            }
            $id=$page.rows[0].Id
            $manifest=Read-ExportEntry 'manifest.json'|ConvertFrom-Json
            $html=Read-ExportEntry ('pair-'+$id+'.html')
            $json=Read-ExportEntry ('pair-'+$id+'.json')|ConvertFrom-Json
            Assert-True ($manifest.records -eq 1 -and $manifest.recordIds[0] -eq $id -and $html.Contains('inner.zip &gt; inside.skye') -and $json.package.entries[0].nestedPackage.entries[0].path -ceq 'inside.skye') 'Filtered HTML/JSON hierarchy and original record ID'
            $memberOne='members-'+$id+'-1.html';$memberTwo='members-'+$id+'-2.html'
            Assert-True ($html.Contains('href="'+$memberOne+'"') -and $html.Contains('href="'+$memberTwo+'"') -and $null -eq $archive.GetEntry('members-'+$id+'-3.html')) 'All member pages linked with exact page boundaries'
            $memberHtml=Read-ExportEntry $memberTwo
            Assert-True ($memberHtml.Contains('inner.zip &gt; inside.skye') -and $memberHtml.Contains($json.package.entries[0].nestedPackage.entries[0].sha256A)) 'Nested member page includes captured path and SHA'
            Assert-True (@($manifest.components|Where-Object {$_.path -ceq $memberTwo}).Count -eq 1) 'Member page covered by verified manifest'
        }finally{$archive.Dispose();$file.Dispose();$file=$null}
        $txt=Export-BcChangedFileList -Session $ns -Directory $nd -Filter $filter
        Assert-True ($txt.records -eq 1 -and [IO.File]::ReadAllText($txt.path).Trim() -ceq 'outer.zip') 'Filtered TXT contains top-level relative path only'
        $emptyTxt=Export-BcChangedFileList -Session $ns -Directory $nd -Filter @{NameOnly=$true;SearchMode='Exact';Query='absent.zip'}
        Assert-True ($emptyTxt.records -eq 0 -and [IO.File]::ReadAllText($emptyTxt.path).Length -eq 0) 'Empty filtered TXT has no headings or blank lines'
    }finally{Close-BcCurrentComparisonController $nestedController}
    Write-Host 'PASS worker, navigation, protected export and verification'
}finally{
    if($file){$file.Dispose()}
    if($worker -and -not $worker.completed){
        Stop-BcComparisonWorker $worker
        [void]$worker.async.AsyncWaitHandle.WaitOne()
        try{[void](Complete-BcComparisonWorker $worker)}catch{}
    }
    if($controller -and -not $controller.disposed){Close-BcCurrentComparisonController $controller}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
