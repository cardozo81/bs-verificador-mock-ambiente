$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
$prepared=& (Join-Path $runtime 'initialize-comparator.ps1')
if($prepared.status -cne 'PreparedExperimental'){throw 'Runtime preparation'}
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'bundle-export.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
# Independent pre-optimization assembly of both HTML views.
function New-BcLegacyBundleDiffHtmlForTest($Page,$SplitPage){
    $split=[Text.StringBuilder]::new();$unified=[Text.StringBuilder]::new()
    [void]$split.Append('<table><thead><tr><th class="num">A</th><th>Conteúdo A</th><th class="num">B</th><th>Conteúdo B</th></tr></thead><tbody>')
    [void]$unified.Append('<table><thead><tr><th class="num">A</th><th class="num">B</th><th>Alteração</th></tr></thead><tbody>')
    foreach($row in $SplitPage.rows){
        $a=ConvertTo-BcHtmlText $row.lineA;$b=ConvertTo-BcHtmlText $row.lineB
        $left=if($row.kind -cne 'Add'){'<pre>'+(Format-BcBundleDiffText ([pscustomobject]@{segments=$row.segmentsA;ending=$row.endingA}))+'</pre>'}else{''}
        $right=if($row.kind -cne 'Remove'){'<pre>'+(Format-BcBundleDiffText ([pscustomobject]@{segments=$row.segmentsB;ending=$row.endingB}))+'</pre>'}else{''}
        $lc=if($row.toneA -ceq 'Remove'){'remove'}else{''};$rc=if($row.toneB -ceq 'Add'){'add'}else{''}
        $attr=if($row.kind -ceq 'Aligned'){' data-alignment="official"'}else{''}
        [void]$split.Append('<tr'+$attr+'><td>'+$a+'</td><td class="'+$lc+'">'+$left+'</td><td>'+$b+'</td><td class="'+$rc+'">'+$right+'</td></tr>')
    }
    foreach($row in $Page.rows){
        $a=ConvertTo-BcHtmlText $row.lineA;$b=ConvertTo-BcHtmlText $row.lineB
        $text=Format-BcBundleDiffText $row
        $class=switch -CaseSensitive ($row.kind){'Remove'{'remove'} 'Add'{'add'} 'Equal'{''} default{throw 'Unknown official diff row.'}}
        $symbol=switch -CaseSensitive ($row.kind){'Remove'{'-'} 'Add'{'+'} default{' '}}
        [void]$unified.Append('<tr class="'+$class+'"><td>'+$a+'</td><td>'+$b+'</td><td><pre>'+$symbol+' '+$text+'</pre></td></tr>')
    }
    '<details open><summary>Lado a lado (split)</summary>'+$split.ToString()+'</tbody></table></details><details><summary>Unificado (unified)</summary>'+$unified.ToString()+'</tbody></table></details>'
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-present-'+[guid]::NewGuid().ToString('N'))
$session=$null;$memory=$null;$archive=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B'
    foreach($dir in @($a,$b)){[void][IO.Directory]::CreateDirectory($dir)}
    $left='<script>alert(1)</script>'+[char]13+[char]10
    $right='<script>alert(2)</script>'+[char]10
    [IO.File]::WriteAllText((Join-Path $a '=danger.skye'),$left)
    [IO.File]::WriteAllText((Join-Path $b '=danger.skye'),$right)
    [IO.File]::WriteAllBytes((Join-Path $a 'asset.webp'),[byte[]]@(1,2))
    [IO.File]::WriteAllBytes((Join-Path $b 'asset.webp'),[byte[]]@(1,3))
    $session=New-BcComparisonSession -A $a -B $b
    Assert-True ($session.status -ceq 'ObservedStable') "Session: $($session.diagnostic)"
    $page=Get-BcPresentationPage $session -Category Different -Limit 1
    Assert-True ($page.total -eq 2 -and $page.rows.Count -eq 1 -and $page.sessionId -ceq $session.id) 'Filtered total and page'
    $view=Get-BcPresentationDetail $session $page.rows[0].Id
    Assert-True ($view.diffSections.Count -eq 1) 'One official diff section'
    $diff=Get-BcDiffPresentationPage -Rows $view.diffSections[0].rows -Limit 1
    $next=Get-BcDiffPresentationPage -Rows $view.diffSections[0].rows -Offset 1 -Limit 1
    Assert-True ($diff.total -eq 2 -and $diff.rows[0].original -ceq $left -and $diff.rows[0].ending -ceq 'CRLF' -and $next.rows[0].original -ceq $right -and $next.rows[0].ending -ceq 'LF') 'Exact original and terminator'
    Assert-True ((@($diff.rows[0].segments|ForEach-Object {$_.text}) -join '') -ceq $diff.rows[0].text -and @($diff.rows[0].segments|Where-Object {$_.changed}).Count -gt 0) 'Official spans reconstruct body without new diff'
    Assert-True ($view.overview.summary.Contains($view.detail.file.Sha256A) -and $view.overview.summary.Contains($view.detail.file.Sha256B)) 'Summary retains both hashes'
    [IO.File]::WriteAllText((Join-Path $b '=danger.skye'),'new source')
    $memory=[IO.MemoryStream]::new()
    $built=Export-BcComparisonBundleToStream $session $memory -PageSize 1
    Assert-True ($built.status -ceq 'BuiltExperimental' -and -not $built.publishable -and $built.entries -gt 4) 'Bundle creation'
    $memory.Position=0
    $archive=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read,$true)
    function Read-Entry([string]$name){
        $entry=$archive.GetEntry($name);if($null -eq $entry){throw "Missing $name"}
        $stream=$entry.Open();$m=[IO.MemoryStream]::new()
        try{$stream.CopyTo($m);return ,$m.ToArray()}finally{$m.Dispose();$stream.Dispose()}
    }
    $encoding=[Text.UTF8Encoding]::new($false,$true)
    $manifest=ConvertFrom-Json ($encoding.GetString((Read-Entry 'manifest.json')))
    Assert-True ($manifest.sessionId -ceq $session.id -and $manifest.components.Count -eq ($archive.Entries.Count-1)) 'Manifest coverage'
    Assert-True ($manifest.initial.policyVersion -eq 2 -and $manifest.initial.runtimeIdentity.moduleVersionId -ceq ([CentralBC.Comparator.ExactText].Assembly.ManifestModule.ModuleVersionId.ToString())) 'Manifest records observed runtime identity'
    foreach($component in $manifest.components){
        $bytes=Read-Entry $component.path
        Assert-True ($bytes.LongLength -eq $component.size -and [CentralBC.Comparator.ZipIntegrity]::Sha256($bytes) -ceq $component.sha256) "Hash $($component.path)"
    }
    $html=$encoding.GetString((Read-Entry 'diff-1-0-1.html'))
    Assert-True ($html.Contains('&lt;script&gt;') -and -not $html.Contains('<script>') -and $html.Contains('split') -and $html.Contains('unified') -and $html.Contains('CRLF')) 'Inert offline diff'
    Assert-True ($html.Contains('Conteúdo A') -and $html.Contains('Conteúdo B')) 'Neutral A/B headings'
    Assert-True ((Get-BcPresentationLabel 'Different') -ceq 'Diferente' -and (Get-BcPresentationLabel 'UnknownContractValue') -ceq 'UnknownContractValue') 'Display-only mapping and unknown literal'
    Assert-True ($html.Contains('data-alignment="official"') -and $html.Contains('CRLF') -and $html.Contains('[LF]') -and $null -eq $archive.GetEntry('diff-1-0-2.html')) 'Aligned pair kept together even at PageSize 1; Unified has both originals'
    $json=$encoding.GetString((Read-Entry 'pair-1.json'))
    Assert-True ($json -ceq $view.json -and -not $json.Contains('new source')) 'Original official evidence'
    $csv=$encoding.GetString((Read-Entry 'inventory.csv'))
    Assert-True ($csv.Contains(([string][char]34+" '=danger.skye".TrimStart()+[char]34))) 'CSV formula guard'
    $archive.Dispose();$archive=$null
    $subset=[IO.MemoryStream]::new()
    try{
        $filter=@{Category='ExceptEqual';Query='asset.webp';NameOnly=$true;SearchMode='Exact'}
        Export-BcComparisonBundleToStream $session $subset -Filter $filter -PageSize 1|Out-Null
        $verified=Test-BcComparisonBundleStream $subset $session.id
        Assert-True ($verified.records -eq 1) 'Filtered bundle verification with non-contiguous original ID'
        $archive=[IO.Compression.ZipArchive]::new($subset,[IO.Compression.ZipArchiveMode]::Read,$true)
        $m=ConvertFrom-Json ($encoding.GetString((Read-Entry 'manifest.json')))
        Assert-True ($m.contractVersion -eq 2 -and $m.records -eq 1 -and $m.sessionRecords -eq 2 -and $m.recordIds[0] -eq 2 -and $null -eq $archive.GetEntry('pair-1.json') -and $null -ne $archive.GetEntry('pair-2.json')) 'Filtered ZIP excludes all detail for nonmatching records'
        $archive.Dispose();$archive=$null
    }finally{if($archive){$archive.Dispose();$archive=$null};$subset.Dispose()}
    # Empty and multi-page filtered streams must verify without leaking records.
    foreach($scope in @(@{Category='ExceptEqual';Query='no-such-file'},@{Category='ExceptEqual'})){
        $selected=(Get-BcPresentationPage $session @scope -Limit 1).total
        $subset=[IO.MemoryStream]::new()
        try{
            Export-BcComparisonBundleToStream $session $subset -Filter $scope -PageSize 1|Out-Null
            $verified=Test-BcComparisonBundleStream $subset $session.id
            Assert-True ($verified.records -eq $selected) 'Filtered export covers every page or zero matches'
            $archive=[IO.Compression.ZipArchive]::new($subset,[IO.Compression.ZipArchiveMode]::Read,$true)
            $m=ConvertFrom-Json ($encoding.GetString((Read-Entry 'manifest.json')))
            Assert-True ($m.contractVersion -eq 2 -and @($m.recordIds).Count -eq $selected -and @($archive.Entries|Where-Object {$_.FullName -cmatch '^pair-[0-9]+\.json
    $tampered=[IO.MemoryStream]::new()
    try{
        $bytes=$memory.ToArray();$tampered.Write($bytes,0,$bytes.Length);$tampered.Position=0
        $edit=[IO.Compression.ZipArchive]::new($tampered,[IO.Compression.ZipArchiveMode]::Update,$true)
        try{
            $entry=$edit.GetEntry('inventory.csv');$stream=$entry.Open()
            try{$first=$stream.ReadByte();$stream.Position=0;$stream.WriteByte([byte]($first -bxor 1))}finally{$stream.Dispose()}
        }finally{$edit.Dispose()}
        $rejected=$false
        try{Test-BcComparisonBundleStream $tampered $session.id|Out-Null}catch{$rejected=$_.Exception.Message -like '*integrity mismatch*'}
        Assert-True $rejected 'Equal-size component tampering rejected'
    }finally{$tampered.Dispose()}
    $small=[IO.MemoryStream]::new()
    try{
        $rejected=$false
        try{Export-BcComparisonBundleToStream $session $small -MaxEntries 1|Out-Null}catch{$rejected=$true}
        Assert-True ($rejected -and $small.Length -eq 0) 'Failed bundle erased'
    }finally{$small.Dispose()}
    $cts=[Threading.CancellationTokenSource]::new()
    try{
        $cts.Cancel();$rejected=$false
        try{[CentralBC.Comparator.ExactText]::Compare('a','b',10,100,$cts.Token)|Out-Null}catch{$rejected=$true}
        Assert-True $rejected 'Cancelled text diff does not return a complete script'
    }finally{$cts.Dispose()}
    $contextRows=@(foreach($i in 0..19){
        [pscustomobject]@{Kind=$(if($i -eq 10){'Remove'}else{'Equal'});Text=('line'+$i+[char]10);LineA=$i+1;LineB=$i+1;ChangedSpans=@()}
    })
    $context=@(Get-BcDiffContextIndex -Rows $contextRows -Context 3)
    for($i=0;$i -lt $contextRows.Count;$i++){
        $j=Find-BcProjectedIndex -Index $context -OriginalIndex $i
        Assert-True ($j -ge 0 -and $i -ge $context[$j].start -and $i -lt $context[$j].start+$context[$j].count) 'Binary projection lookup covers every original row'
    }
    Assert-True ((Find-BcProjectedIndex -Index $context -OriginalIndex -1) -eq -1 -and (Find-BcProjectedIndex -Index $context -OriginalIndex $contextRows.Count) -eq -1) 'Projection lookup rejects out-of-range indices'
    $covered=0
    foreach($entry in $context){
        Assert-True ($entry.start -eq $covered) 'Context projection is ordered and lossless'
        if($entry.kind -ceq 'Context'){
            for($i=$entry.start;$i -lt ($entry.start+$entry.count);$i++){Assert-True ($contextRows[$i].Kind -ceq 'Equal') 'Only equal context may be hidden'}
        }
        $covered+=$entry.count
    }
    Assert-True ($covered -eq $contextRows.Count -and @($context|Where-Object {$_.kind -ceq 'Context'}).Count -eq 2) 'Context index covers every original row'
    $contextPage=Get-BcDiffContextPage -Rows $contextRows -Index $context
    $changed=@($contextPage.rows|Where-Object {$_.kind -ceq 'Remove'})[0]
    Assert-True ($changed.index -eq 10 -and (Get-BcCapturedLineForCopy $changed) -ceq ('line10'+[char]10)) 'Original index and copy'
    $alignedRows=@($view.diffSections[0].rows)
    $splitIndex=@(Get-BcSplitIndex -Rows $alignedRows)
    Assert-True ($splitIndex.Count -eq 1 -and $splitIndex[0].kind -ceq 'Aligned' -and $splitIndex[0].count -eq 2) 'Reciprocal official alignment only'
    $split=Get-BcSplitPresentationPage -Rows $alignedRows -Index $splitIndex -Limit 1
    $unified=Get-BcDiffPresentationPage -Rows $alignedRows -Limit 2
    $cachedSplit=Get-BcSplitPresentationPage -Rows $alignedRows -Index $splitIndex -Limit 1 -ProjectedRows $unified.rows -ProjectedStart 0
    Assert-True ((New-BcBundleDiffHtml $unified $split) -ceq (New-BcBundleDiffHtml $unified $cachedSplit)) 'Shared aligned projection renders byte-identical HTML'
    $legacySingles=Get-BcSplitPresentationPage -Rows $contextRows -Index @(Get-BcSplitIndex -Rows $contextRows) -Offset 1 -Limit 3
    $singleProjection=Get-BcDiffPresentationPage -Rows $contextRows -Offset 1 -Limit 3
    $sharedSingles=Get-BcSplitPresentationPage -Rows $contextRows -Index @(Get-BcSplitIndex -Rows $contextRows) -Offset 1 -Limit 3 -ProjectedRows $singleProjection.rows -ProjectedStart 1
    Assert-True ((New-BcBundleDiffHtml $singleProjection $legacySingles) -ceq (New-BcBundleDiffHtml $singleProjection $sharedSingles)) 'Shared ordinary projection renders byte-identical HTML at nonzero offset'
    Assert-True ((New-BcBundleDiffHtml $unified $cachedSplit) -ceq (New-BcLegacyBundleDiffHtmlForTest $unified $split)) 'Aligned HTML identical to pre-optimization renderer'
    Assert-True ((New-BcBundleDiffHtml $singleProjection $sharedSingles) -ceq (New-BcLegacyBundleDiffHtmlForTest $singleProjection $legacySingles)) 'Equal rows at nonzero offset identical to legacy renderer'
    $reverseRows=@($alignedRows[1],$alignedRows[0])
    $reverseIndex=@(Get-BcSplitIndex -Rows $reverseRows)
    Assert-True ($reverseIndex.Count -eq 1 -and $reverseIndex[0].kind -ceq 'Aligned') 'Both official alignment orders supported'
    $reverseUnified=Get-BcDiffPresentationPage -Rows $reverseRows
    $reverseSplit=Get-BcSplitPresentationPage -Rows $reverseRows -Index $reverseIndex
    Assert-True ((New-BcBundleDiffHtml $reverseUnified $reverseSplit) -ceq (New-BcLegacyBundleDiffHtmlForTest $reverseUnified $reverseSplit)) 'Reverse alignment preserves independent left and right evidence'
    $mixedRows=@(
        [pscustomobject]@{Kind='Equal';Text="&<é>`r";LineA=1;LineB=1;ChangedSpans=@()}
        [pscustomobject]@{Kind='Remove';Text="old`r`n";LineA=2;LineB=$null;ChangedSpans=@()}
        [pscustomobject]@{Kind='Add';Text="new`n";LineA=$null;LineB=2;ChangedSpans=@()}
        [pscustomobject]@{Kind='Equal';Text='';LineA=3;LineB=3;ChangedSpans=@()}
    )
    $mixedUnified=Get-BcDiffPresentationPage -Rows $mixedRows
    $mixedSplit=Get-BcSplitPresentationPage -Rows $mixedRows -Index @(Get-BcSplitIndex -Rows $mixedRows)
    Assert-True ((New-BcBundleDiffHtml $mixedUnified $mixedSplit) -ceq (New-BcLegacyBundleDiffHtmlForTest $mixedUnified $mixedSplit)) 'Unaligned additions/removals, escaping, CR/LF/CRLF and empty body identical'
    Assert-True ($null -eq $singleProjection.rows[0].PSObject.Properties['toneA']) 'Unified projection remains unmodified'
    Assert-True ($split.rows[0].lineA -eq 1 -and $split.rows[0].lineB -eq 1 -and (Get-BcSplitCapturedLineForCopy $split.rows[0] -Side A) -ceq $left -and (Get-BcSplitCapturedLineForCopy $split.rows[0] -Side B) -ceq $right) 'Split preserves both literal sides'
    Assert-True ((Get-BcProjectedDifference -Rows $alignedRows -Index $splitIndex) -eq 0 -and (Get-BcProjectedDifference -Rows $alignedRows -Index $splitIndex -OriginalIndex 0) -eq -1) 'Split navigation does not revisit same aligned pair'
    $single=(Get-BcSplitPresentationPage -Rows @($alignedRows[0]) -Index @([pscustomobject]@{kind='Row';start=0;count=1})).rows[0]
    $rejected=$false;try{Get-BcSplitCapturedLineForCopy $single -Side B|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'Cannot copy nonexistent side'
    $multi=[CentralBC.Comparator.ExactText]::Compare("a`nb","x`ny",100,1000)
    $unaligned=@(Get-BcSplitIndex -Rows @($multi.Rows))
    Assert-True ($unaligned.Count -eq $multi.Rows.Length -and @($unaligned|Where-Object {$_.kind -ceq 'Aligned'}).Count -eq 0) 'Never align unproven multiline blocks'
    $eol=[CentralBC.Comparator.ExactText]::Compare("a`r`nb`r`n","a`nb`n",100,1000)
    $eolIndex=@(Get-BcSplitIndex -Rows @($eol.Rows))
    $eolPage=Get-BcSplitPresentationPage -Rows @($eol.Rows) -Index $eolIndex
    Assert-True ($eolPage.rows.Count -eq 2 -and $eolPage.rows[0].eolOnly -and $eolPage.rows[0].toneA -ceq 'Equal' -and $eolPage.rows[0].endingA -ceq 'CRLF' -and $eolPage.rows[0].endingB -ceq 'LF') 'Only EOL aligned without marking body changed'
    $menu=@(& (Join-Path $PSScriptRoot '../../../menu-ferramentas.ps1') -ListOnly)
    Assert-True ($menu.Count -ge 3 -and @($menu|Where-Object {$_.Id -ceq 'verificador-mock'}).Count -eq 1 -and @($menu|Where-Object {$_.Id -ceq 'comparador-repositorios'}).Count -eq 1) 'Root launcher catalog includes both tools'
    . (Join-Path $runtime 'comparator-config.ps1')
    $configPath=Join-Path $root 'config.psd1'
    [IO.File]::WriteAllText($configPath,'@{MaxEntries=21;MaxLines=13}')
    $limits=Get-BcComparatorLimits -Path $configPath -Overrides @{MaxLines=17}
    Assert-True ($limits.MaxEntries -eq 21 -and $limits.MaxLines -eq 17 -and -not $limits.ContainsKey('MaxEvidenceBytes')) 'PSD1 defaults and explicit precedence'
    [IO.File]::WriteAllText($configPath,'@{MaxLines=0}')
    $rejected=$false;try{Get-BcComparatorLimits -Path $configPath|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'Invalid config rejected'
    [IO.File]::WriteAllText($configPath,'@{A="C:\\private"}')
    $rejected=$false;try{Get-BcComparatorLimits -Path $configPath|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'No stored source path'
    $tokens=$null;$errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $runtime 'viewer.ps1'),[ref]$tokens,[ref]$errors)
    Assert-True ($errors.Count -eq 0) 'Native viewer parses'
    Write-Host 'PASS presentation, cancellation, offline bundle integrity and viewer syntax'
}finally{
    if($archive){$archive.Dispose()}
    if($memory){$memory.Dispose()}
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
}).Count -eq $selected) 'Manifest and detail count agree with applied scope'
            if($selected -eq 0){Assert-True ($null -eq $archive.GetEntry('list-1.html')) 'Empty recorte has no list or detail'}
            else{Assert-True ($null -ne $archive.GetEntry('list-2.html')) 'Filtered export traverses second page'}
        }finally{if($archive){$archive.Dispose();$archive=$null};$subset.Dispose()}
    }
    # Mutate a copy: same-sized inventory bytes, unchanged manifest.
    $tampered=[IO.MemoryStream]::new()
    try{
        $bytes=$memory.ToArray();$tampered.Write($bytes,0,$bytes.Length);$tampered.Position=0
        $edit=[IO.Compression.ZipArchive]::new($tampered,[IO.Compression.ZipArchiveMode]::Update,$true)
        try{
            $entry=$edit.GetEntry('inventory.csv');$stream=$entry.Open()
            try{$first=$stream.ReadByte();$stream.Position=0;$stream.WriteByte([byte]($first -bxor 1))}finally{$stream.Dispose()}
        }finally{$edit.Dispose()}
        $rejected=$false
        try{Test-BcComparisonBundleStream $tampered $session.id|Out-Null}catch{$rejected=$_.Exception.Message -like '*integrity mismatch*'}
        Assert-True $rejected 'Equal-size component tampering rejected'
    }finally{$tampered.Dispose()}
    $small=[IO.MemoryStream]::new()
    try{
        $rejected=$false
        try{Export-BcComparisonBundleToStream $session $small -MaxEntries 1|Out-Null}catch{$rejected=$true}
        Assert-True ($rejected -and $small.Length -eq 0) 'Failed bundle erased'
    }finally{$small.Dispose()}
    $cts=[Threading.CancellationTokenSource]::new()
    try{
        $cts.Cancel();$rejected=$false
        try{[CentralBC.Comparator.ExactText]::Compare('a','b',10,100,$cts.Token)|Out-Null}catch{$rejected=$true}
        Assert-True $rejected 'Cancelled text diff does not return a complete script'
    }finally{$cts.Dispose()}
    $contextRows=@(foreach($i in 0..19){
        [pscustomobject]@{Kind=$(if($i -eq 10){'Remove'}else{'Equal'});Text=('line'+$i+[char]10);LineA=$i+1;LineB=$i+1;ChangedSpans=@()}
    })
    $context=@(Get-BcDiffContextIndex -Rows $contextRows -Context 3)
    for($i=0;$i -lt $contextRows.Count;$i++){
        $j=Find-BcProjectedIndex -Index $context -OriginalIndex $i
        Assert-True ($j -ge 0 -and $i -ge $context[$j].start -and $i -lt $context[$j].start+$context[$j].count) 'Binary projection lookup covers every original row'
    }
    Assert-True ((Find-BcProjectedIndex -Index $context -OriginalIndex -1) -eq -1 -and (Find-BcProjectedIndex -Index $context -OriginalIndex $contextRows.Count) -eq -1) 'Projection lookup rejects out-of-range indices'
    $covered=0
    foreach($entry in $context){
        Assert-True ($entry.start -eq $covered) 'Context projection is ordered and lossless'
        if($entry.kind -ceq 'Context'){
            for($i=$entry.start;$i -lt ($entry.start+$entry.count);$i++){Assert-True ($contextRows[$i].Kind -ceq 'Equal') 'Only equal context may be hidden'}
        }
        $covered+=$entry.count
    }
    Assert-True ($covered -eq $contextRows.Count -and @($context|Where-Object {$_.kind -ceq 'Context'}).Count -eq 2) 'Context index covers every original row'
    $contextPage=Get-BcDiffContextPage -Rows $contextRows -Index $context
    $changed=@($contextPage.rows|Where-Object {$_.kind -ceq 'Remove'})[0]
    Assert-True ($changed.index -eq 10 -and (Get-BcCapturedLineForCopy $changed) -ceq ('line10'+[char]10)) 'Original index and copy'
    $alignedRows=@($view.diffSections[0].rows)
    $splitIndex=@(Get-BcSplitIndex -Rows $alignedRows)
    Assert-True ($splitIndex.Count -eq 1 -and $splitIndex[0].kind -ceq 'Aligned' -and $splitIndex[0].count -eq 2) 'Reciprocal official alignment only'
    $split=Get-BcSplitPresentationPage -Rows $alignedRows -Index $splitIndex -Limit 1
    $unified=Get-BcDiffPresentationPage -Rows $alignedRows -Limit 2
    $cachedSplit=Get-BcSplitPresentationPage -Rows $alignedRows -Index $splitIndex -Limit 1 -ProjectedRows $unified.rows -ProjectedStart 0
    Assert-True ((New-BcBundleDiffHtml $unified $split) -ceq (New-BcBundleDiffHtml $unified $cachedSplit)) 'Shared aligned projection renders byte-identical HTML'
    $legacySingles=Get-BcSplitPresentationPage -Rows $contextRows -Index @(Get-BcSplitIndex -Rows $contextRows) -Offset 1 -Limit 3
    $singleProjection=Get-BcDiffPresentationPage -Rows $contextRows -Offset 1 -Limit 3
    $sharedSingles=Get-BcSplitPresentationPage -Rows $contextRows -Index @(Get-BcSplitIndex -Rows $contextRows) -Offset 1 -Limit 3 -ProjectedRows $singleProjection.rows -ProjectedStart 1
    Assert-True ((New-BcBundleDiffHtml $singleProjection $legacySingles) -ceq (New-BcBundleDiffHtml $singleProjection $sharedSingles)) 'Shared ordinary projection renders byte-identical HTML at nonzero offset'
    Assert-True ((New-BcBundleDiffHtml $unified $cachedSplit) -ceq (New-BcLegacyBundleDiffHtmlForTest $unified $split)) 'Aligned HTML identical to pre-optimization renderer'
    Assert-True ((New-BcBundleDiffHtml $singleProjection $sharedSingles) -ceq (New-BcLegacyBundleDiffHtmlForTest $singleProjection $legacySingles)) 'Equal rows at nonzero offset identical to legacy renderer'
    $reverseRows=@($alignedRows[1],$alignedRows[0])
    $reverseIndex=@(Get-BcSplitIndex -Rows $reverseRows)
    Assert-True ($reverseIndex.Count -eq 1 -and $reverseIndex[0].kind -ceq 'Aligned') 'Both official alignment orders supported'
    $reverseUnified=Get-BcDiffPresentationPage -Rows $reverseRows
    $reverseSplit=Get-BcSplitPresentationPage -Rows $reverseRows -Index $reverseIndex
    Assert-True ((New-BcBundleDiffHtml $reverseUnified $reverseSplit) -ceq (New-BcLegacyBundleDiffHtmlForTest $reverseUnified $reverseSplit)) 'Reverse alignment preserves independent left and right evidence'
    $mixedRows=@(
        [pscustomobject]@{Kind='Equal';Text="&<é>`r";LineA=1;LineB=1;ChangedSpans=@()}
        [pscustomobject]@{Kind='Remove';Text="old`r`n";LineA=2;LineB=$null;ChangedSpans=@()}
        [pscustomobject]@{Kind='Add';Text="new`n";LineA=$null;LineB=2;ChangedSpans=@()}
        [pscustomobject]@{Kind='Equal';Text='';LineA=3;LineB=3;ChangedSpans=@()}
    )
    $mixedUnified=Get-BcDiffPresentationPage -Rows $mixedRows
    $mixedSplit=Get-BcSplitPresentationPage -Rows $mixedRows -Index @(Get-BcSplitIndex -Rows $mixedRows)
    Assert-True ((New-BcBundleDiffHtml $mixedUnified $mixedSplit) -ceq (New-BcLegacyBundleDiffHtmlForTest $mixedUnified $mixedSplit)) 'Unaligned additions/removals, escaping, CR/LF/CRLF and empty body identical'
    Assert-True ($null -eq $singleProjection.rows[0].PSObject.Properties['toneA']) 'Unified projection remains unmodified'
    Assert-True ($split.rows[0].lineA -eq 1 -and $split.rows[0].lineB -eq 1 -and (Get-BcSplitCapturedLineForCopy $split.rows[0] -Side A) -ceq $left -and (Get-BcSplitCapturedLineForCopy $split.rows[0] -Side B) -ceq $right) 'Split preserves both literal sides'
    Assert-True ((Get-BcProjectedDifference -Rows $alignedRows -Index $splitIndex) -eq 0 -and (Get-BcProjectedDifference -Rows $alignedRows -Index $splitIndex -OriginalIndex 0) -eq -1) 'Split navigation does not revisit same aligned pair'
    $single=(Get-BcSplitPresentationPage -Rows @($alignedRows[0]) -Index @([pscustomobject]@{kind='Row';start=0;count=1})).rows[0]
    $rejected=$false;try{Get-BcSplitCapturedLineForCopy $single -Side B|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'Cannot copy nonexistent side'
    $multi=[CentralBC.Comparator.ExactText]::Compare("a`nb","x`ny",100,1000)
    $unaligned=@(Get-BcSplitIndex -Rows @($multi.Rows))
    Assert-True ($unaligned.Count -eq $multi.Rows.Length -and @($unaligned|Where-Object {$_.kind -ceq 'Aligned'}).Count -eq 0) 'Never align unproven multiline blocks'
    $eol=[CentralBC.Comparator.ExactText]::Compare("a`r`nb`r`n","a`nb`n",100,1000)
    $eolIndex=@(Get-BcSplitIndex -Rows @($eol.Rows))
    $eolPage=Get-BcSplitPresentationPage -Rows @($eol.Rows) -Index $eolIndex
    Assert-True ($eolPage.rows.Count -eq 2 -and $eolPage.rows[0].eolOnly -and $eolPage.rows[0].toneA -ceq 'Equal' -and $eolPage.rows[0].endingA -ceq 'CRLF' -and $eolPage.rows[0].endingB -ceq 'LF') 'Only EOL aligned without marking body changed'
    $menu=@(& (Join-Path $PSScriptRoot '../../../menu-ferramentas.ps1') -ListOnly)
    Assert-True ($menu.Count -ge 3 -and @($menu|Where-Object {$_.Id -ceq 'verificador-mock'}).Count -eq 1 -and @($menu|Where-Object {$_.Id -ceq 'comparador-repositorios'}).Count -eq 1) 'Root launcher catalog includes both tools'
    . (Join-Path $runtime 'comparator-config.ps1')
    $configPath=Join-Path $root 'config.psd1'
    [IO.File]::WriteAllText($configPath,'@{MaxEntries=21;MaxLines=13}')
    $limits=Get-BcComparatorLimits -Path $configPath -Overrides @{MaxLines=17}
    Assert-True ($limits.MaxEntries -eq 21 -and $limits.MaxLines -eq 17 -and -not $limits.ContainsKey('MaxEvidenceBytes')) 'PSD1 defaults and explicit precedence'
    [IO.File]::WriteAllText($configPath,'@{MaxLines=0}')
    $rejected=$false;try{Get-BcComparatorLimits -Path $configPath|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'Invalid config rejected'
    [IO.File]::WriteAllText($configPath,'@{A="C:\\private"}')
    $rejected=$false;try{Get-BcComparatorLimits -Path $configPath|Out-Null}catch{$rejected=$true}
    Assert-True $rejected 'No stored source path'
    $tokens=$null;$errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $runtime 'viewer.ps1'),[ref]$tokens,[ref]$errors)
    Assert-True ($errors.Count -eq 0) 'Native viewer parses'
    Write-Host 'PASS presentation, cancellation, offline bundle integrity and viewer syntax'
}finally{
    if($archive){$archive.Dispose()}
    if($memory){$memory.Dispose()}
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
