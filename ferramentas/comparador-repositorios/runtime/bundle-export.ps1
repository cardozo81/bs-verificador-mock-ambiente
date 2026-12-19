# Experimental offline bundle builder: no path, no final-file publication.
. (Join-Path $PSScriptRoot 'presentation.ps1')
function ConvertTo-BcHtmlText([AllowNull()][object]$Value){
    [System.Net.WebUtility]::HtmlEncode([string]$Value)
}
function New-BcBundleHtml([string]$Title,[string]$Body){
    $safe=ConvertTo-BcHtmlText $Title
    $head='<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src ''none''; img-src data:; style-src ''unsafe-inline''; base-uri ''none''; form-action ''none''"><title>'
    $style='</title><style>body{font:14px system-ui,sans-serif;color:#1f2328;background:#fff;margin:24px}main{max-width:1200px;margin:auto}a{color:#0969da}table{width:100%;border-collapse:collapse;table-layout:fixed}th,td{border:1px solid #d0d7de;padding:6px;text-align:left;vertical-align:top;overflow-wrap:anywhere}th{background:#f6f8fa}pre,code{font:13px Consolas,monospace;white-space:pre-wrap;overflow-wrap:anywhere;margin:0}.add{background:#dafbe1}.remove{background:#ffebe9}.note{padding:12px;background:#fff8c5;border:1px solid #d4a72c}.num{width:56px;color:#57606a}mark{background:#f2cc60;color:#1f2328}mark.filter-hit{background:#67E8F9;color:#000000;font-weight:bold;text-decoration:underline}mark.filter-hit.changed{box-shadow:inset 0 -2px #825000}details{margin:12px 0}nav{margin:12px 0}</style></head><body><main><h1>'
    $head+$safe+$style+$safe+'</h1>'+$Body+'</main></body></html>'
}
function ConvertTo-BcCsvField([AllowNull()][object]$Value){
    $s=[string]$Value
    if($s -match '^[\s\x00-\x1f]*[=+\-@]' -or $s -match '^[\t\r\n]'){$s="'"+$s}
    '"'+$s.Replace('"','""')+'"'
}
function Add-BcBundleEntry {
    param($Archive,$State,[string]$Name,[string]$Text,[switch]$Manifest)
    $State.token.ThrowIfCancellationRequested()
    $length=$State.encoding.GetByteCount($Text)
    if($State.count -ge $State.maxEntries){throw ('MaxExportEntries: export entry limit exceeded. Count={0}; Limit={1}; Next={2}.' -f $State.count,$State.maxEntries,$Name)}
    if($length -gt ($State.maxBytes-$State.bytes)){throw ('MaxExportBytes: expanded export budget exceeded. Used={0}; Next={1}; Limit={2}; Entry={3}.' -f $State.bytes,$length,$State.maxBytes,$Name)}
    $entry=$Archive.CreateEntry($Name,[IO.Compression.CompressionLevel]::Optimal)
    $stream=$entry.Open()
    try{
        $digest=[CentralBC.Comparator.ZipIntegrity]::WriteUtf8($stream,$Text,$length,$State.token)
    }finally{$stream.Dispose()}
    $State.bytes+=[long]$length;$State.count++
    if(-not $Manifest){
        $State.files.Add([pscustomobject]@{path=$Name;size=[long]$length;sha256=$digest})
    }
}
# Stream the canonical bytes into the unpublished ZIP entry. The manifest
# records the verified digest, never a hash of the UI projection.
function Add-BcBundleEvidenceEntry {
    param($Archive,$State,$Session,[int]$Id,[string]$Name)
    $State.token.ThrowIfCancellationRequested()
    $length=$Session.store.RecordLogicalBytes($Id)
    if($State.count -ge $State.maxEntries){throw ('MaxExportEntries: export entry limit exceeded. Count={0}; Limit={1}; Next={2}.' -f $State.count,$State.maxEntries,$Name)}
    if($length -gt ($State.maxBytes-$State.bytes)){throw ('MaxExportBytes: expanded export budget exceeded. Used={0}; Next={1}; Limit={2}; Entry={3}.' -f $State.bytes,$length,$State.maxBytes,$Name)}
    $entry=$Archive.CreateEntry($Name,[IO.Compression.CompressionLevel]::Optimal)
    $stream=$entry.Open()
    try{$digest=$Session.store.CopyRecordTo($Id,$stream,$State.token)}finally{$stream.Dispose()}
    $State.bytes+=[long]$length;$State.count++
    $State.files.Add([pscustomobject]@{path=$Name;size=[long]$length;sha256=$digest})
}
function Format-BcBundleWorkbookSide($Row,[string]$Side){
    $segments=@($Row.('formulaSegments'+$Side))
    $details=ConvertTo-BcHtmlText $Row.('displayDetail'+$Side)
    if(-not $segments.Count){return $details}
    $sb=[Text.StringBuilder]::new()
    foreach($segment in $segments){
        $safe=ConvertTo-BcHtmlText $segment.text
        if($segment.changed){[void]$sb.Append('<mark>'+$safe+'</mark>')}else{[void]$sb.Append($safe)}
    }
    if(-not [string]::IsNullOrEmpty([string]$details)){[void]$sb.Append([Environment]::NewLine+$details)}
    $sb.ToString()
}
function Format-BcBundleDiffText($Row,[ValidateSet('','A','B')][string]$Side=''){
    $sb=[Text.StringBuilder]::new()
    $segments=if($Side){$Row.('segments'+$Side)}else{$Row.segments}
    $ending=if($Side){$Row.('ending'+$Side)}else{$Row.ending}
    foreach($segment in @($segments)){
        $safe=ConvertTo-BcHtmlText $segment.text
        if($segment.filterHit){
            $class=if($segment.changed){'filter-hit changed'}else{'filter-hit'}
            [void]$sb.Append('<mark class="'+$class+'">'+$safe+'</mark>')
        }elseif($segment.changed){[void]$sb.Append('<mark>'+$safe+'</mark>')}
        else{[void]$sb.Append($safe)}
    }
    [void]$sb.Append(' <small>['+(ConvertTo-BcHtmlText $ending)+']</small>')
    $sb.ToString()
}
function New-BcBundleDiffHtml($Page,$SplitPage){
    $split=[Text.StringBuilder]::new();$unified=[Text.StringBuilder]::new()
    [void]$split.Append('<table><thead><tr><th class="num">A</th><th>Conteúdo A</th><th class="num">B</th><th>Conteúdo B</th></tr></thead><tbody>')
    [void]$unified.Append('<table><thead><tr><th class="num">A</th><th class="num">B</th><th>Alteração</th></tr></thead><tbody>')
    # The official projection is bounded to this page; render each original row once.
    # Index identity is ordinal and does not depend on text or line-number uniqueness.
    $rendered=[System.Collections.Generic.Dictionary[int,string]]::new()
    $kinds=[System.Collections.Generic.Dictionary[int,string]]::new()
    foreach($row in $Page.rows){
        $i=[int]$row.index
        $a=ConvertTo-BcHtmlText $row.lineA;$b=ConvertTo-BcHtmlText $row.lineB
        $text=Format-BcBundleDiffText $row
        $class=switch -CaseSensitive ($row.kind){'Remove'{'remove'} 'Add'{'add'} 'Equal'{''} 'LiteralA'{''} 'LiteralB'{''} default{throw 'Unknown official diff row.'}}
        $symbol=switch -CaseSensitive ($row.kind){'Remove'{'-'} 'Add'{'+'} default{' '}}
        $rendered.Add($i,$text);$kinds.Add($i,[string]$row.kind)
        [void]$unified.Append('<tr class="'+$class+'"><td>'+$a+'</td><td>'+$b+'</td><td><pre>'+$symbol+' '+$text+'</pre></td></tr>')
    }
    foreach($row in $SplitPage.rows){
        $i=[int]$row.index
        if(-not $rendered.ContainsKey($i)){throw 'Missing official diff projection row.'}
        $a=ConvertTo-BcHtmlText $row.lineA;$b=ConvertTo-BcHtmlText $row.lineB
        $left='';$right=''
        if($row.kind -ceq 'Aligned'){
            $j=$i+1
            if(-not $rendered.ContainsKey($j)){throw 'Missing official aligned projection row.'}
            if($kinds[$i] -ceq 'Remove' -and $kinds[$j] -ceq 'Add'){$left='<pre>'+$rendered[$i]+'</pre>';$right='<pre>'+$rendered[$j]+'</pre>'}
            elseif($kinds[$i] -ceq 'Add' -and $kinds[$j] -ceq 'Remove'){$left='<pre>'+$rendered[$j]+'</pre>';$right='<pre>'+$rendered[$i]+'</pre>'}
            else{throw 'Invalid official aligned projection kinds.'}
        }else{
            if($kinds[$i] -cne $row.kind){throw 'Invalid official split projection kind.'}
            if($row.kind -cnotin @('Add','LiteralB')){$left='<pre>'+$rendered[$i]+'</pre>'}
            if($row.kind -cnotin @('Remove','LiteralA')){$right='<pre>'+$rendered[$i]+'</pre>'}
        }
        # A shared Equal row can match on only one side. Do not reuse its unified highlight for both columns.
        if($left -and $row.segmentsA){$left='<pre>'+(Format-BcBundleDiffText $row 'A')+'</pre>'}
        if($right -and $row.segmentsB){$right='<pre>'+(Format-BcBundleDiffText $row 'B')+'</pre>'}
        $lc=if($row.toneA -ceq 'Remove'){'remove'}else{''};$rc=if($row.toneB -ceq 'Add'){'add'}else{''}
        $attr=if($row.kind -ceq 'Aligned'){' data-alignment="official"'}else{''}
        if($row.eolOnly){$left=$left.Replace('</pre>',' <small>(Somente EOL)</small></pre>');$right=$right.Replace('</pre>',' <small>(Somente EOL)</small></pre>')}
        [void]$split.Append('<tr'+$attr+'><td>'+$a+'</td><td class="'+$lc+'">'+$left+'</td><td>'+$b+'</td><td class="'+$rc+'">'+$right+'</td></tr>')
    }
    '<details open><summary>Lado a lado (split)</summary>'+$split.ToString()+'</tbody></table></details><details><summary>Unificado (unified)</summary>'+$unified.ToString()+'</tbody></table></details>'
}
function Export-BcComparisonBundleToStream {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][IO.Stream]$Destination,
        [ValidateRange(1,8589934592)][long]$MaxUncompressedBytes=1073741824,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,500)][int]$PageSize=100,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [switch]$ShowProgress,[hashtable]$Filter)
    $ErrorActionPreference='Stop'
    Assert-BcSealedPresentationSession $Session
    if(-not $Destination.CanWrite -or -not $Destination.CanSeek -or $Destination.Length -ne 0 -or $Destination.Position -ne 0){throw 'Fresh empty writable seekable stream required.'}
    $archive=$null
    $state=[pscustomobject]@{bytes=[long]0;count=0;maxBytes=$MaxUncompressedBytes;maxEntries=$MaxEntries;
        token=$CancellationToken;encoding=[Text.UTF8Encoding]::new($false,$true);files=(New-Object 'System.Collections.Generic.List[object]')}
    $completed=$false
    try{
        $CancellationToken.ThrowIfCancellationRequested()
        $archive=[IO.Compression.ZipArchive]::new($Destination,[IO.Compression.ZipArchiveMode]::Create,$true)
        $filtered=$PSBoundParameters.ContainsKey('Filter')
        if($filtered -and $null -eq $Filter){throw 'Filter snapshot required.'}
        $criteria=if($filtered){$Filter.Clone()}else{@{}}
        $total=(Get-BcPresentationPage $Session @criteria -Limit 1).total
        $recordIds=New-Object 'System.Collections.Generic.List[int]'
        $selectedCounts=@{}
        $index=[Text.StringBuilder]::new();$csv=[Text.StringBuilder]::new()
        $scopedExport=$null -ne $Session.initial.scanScope
        $csvHeader='"id","path","alternatePath","category","contentKind","sizeA","sizeB","sha256A","sha256B"'
        if($scopedExport){$csvHeader+=',"packageCondition","reviewPriority","scanInvestigation","incomplete","investigationIncomplete","originalReviewPriority","memberCoverage","detailCoverage","scanCorrespondence"'}
        [void]$csv.AppendLine($csvHeader)
        $csvBytes=[long]$state.encoding.GetByteCount($csv.ToString())
        $newlineBytes=$state.encoding.GetByteCount([Environment]::NewLine)
        [void]$index.Append('<p class="note">Evidência local experimental. Pode conter informações internas. Não é snapshot simultâneo, prova de autoria ou homologação. Não contém uma cópia integral dos repositórios; pode incluir evidências originais capturadas nos limites de prévia.</p>')
        [void]$index.Append('<p>A: '+(ConvertTo-BcHtmlText $Session.initial.rootA)+'</p><p>B: '+(ConvertTo-BcHtmlText $Session.initial.rootB)+'</p>')
        if($Session.initial.scanScope){
            $scope=$Session.initial.scanScope
            [void]$index.Append('<p class="note">Escopo executado: '+(ConvertTo-BcHtmlText $scope.summary)+' | '+(ConvertTo-BcHtmlText (Get-BcExecutedScanCoverageText $Session))+'</p>')
            [void]$index.Append('<details><summary>Parâmetros solicitados e efetivos, cobertura e limites</summary><pre>'+(ConvertTo-BcHtmlText (ConvertTo-Json -InputObject $scope -Depth 10))+'</pre><pre>'+(ConvertTo-BcHtmlText (ConvertTo-Json -InputObject $Session.initial.parameters -Depth 10))+'</pre></details>')
        }
        [void]$index.Append('<p>Sessão: '+(ConvertTo-BcHtmlText $Session.id)+' | '+$total+' registros</p><p><a href="manifest.json">Manifesto</a> · <a href="inventory.csv">Inventário CSV</a></p><ul>')
        [void]$index.Append('<li>'+(ConvertTo-BcHtmlText (Get-BcExportFilterSummary $(if($filtered){$criteria}) $total))+'</li>')
        for($offset=0;$offset -lt $total;$offset+=$PageSize){
            if($ShowProgress){Write-Progress -Id 9 -Activity 'Construindo pacote offline' -Status "$offset / $total registros" -PercentComplete ([int](100*$offset/[Math]::Max(1,$total)))}
            $page=Get-BcPresentationPage $Session @criteria -Offset $offset -Limit $PageSize
            $pageNumber=[int]($offset/$PageSize)+1
            [void]$index.Append('<li><a href="list-'+$pageNumber+'.html">Registros '+($offset+1)+'–'+($offset+$page.rows.Count)+'</a></li>')
            $list=[Text.StringBuilder]::new()
            [void]$list.Append('<nav><a href="index.html">Índice</a></nav><table><thead><tr><th>Caminho</th><th>Condição binária</th><th>Tipo</th><th>Conteúdo ZIP</th><th>Prioridade de revisão</th>'+$(if($scopedExport){'<th>Investigação</th><th>Análise física incompleta</th><th>Investigação incompleta</th><th>Prioridade original</th><th>Cobertura interna</th><th>Correspondências</th>'})+'</tr></thead><tbody>')
            foreach($row in $page.rows){
                $CancellationToken.ThrowIfCancellationRequested()
                $id=$row.Id;$recordIds.Add([int]$id);$selectedCounts[$row.Category]=1+[int]$selectedCounts[$row.Category]
                $view=Get-BcPresentationDetail $Session $id -CancellationToken $CancellationToken -OmitRawJson -LazySupplementary;$record=$view.detail
                $sizeA=$null;$sizeB=$null;$hashA=$null;$hashB=$null
                if($null -ne $record.file){$sizeA=$record.file.SizeA;$sizeB=$record.file.SizeB;$hashA=$record.file.Sha256A;$hashB=$record.file.Sha256B}
                elseif($null -ne $record.exclusiveFile){
                    if($record.exclusiveFile.side -ceq 'A'){$sizeA=$record.exclusiveFile.size;$hashA=$record.exclusiveFile.sha256}
                    else{$sizeB=$record.exclusiveFile.size;$hashB=$record.exclusiveFile.sha256}
                }
                elseif($null -ne $record.conflictFile){
                    if($record.conflictFile.side -ceq 'A'){$sizeA=$record.conflictFile.size;$hashA=$record.conflictFile.sha256}
                    else{$sizeB=$record.conflictFile.size;$hashB=$record.conflictFile.sha256}
                }
                $fields=@($id,$row.Path,$row.AlternatePath,$row.Category,$row.ContentKind,$sizeA,$sizeB,$hashA,$hashB)
                if($scopedExport){
                    $package=if($record.package){$record.package}else{$record.exclusiveFile.packagePreview}
                    $originalReview=if($package.definitionReview){$package.definitionReview.priority}else{$record.file.FileReview}
                    $memberCoverage=$package.memberCoverage
                    $detailCoverage=$package.scanDetailCoverage
                    $fields+=@($row.PackageCondition,$row.ReviewPriority,$row.ScanInvestigation,$row.Incomplete,$row.InvestigationIncomplete,$originalReview,$memberCoverage,$detailCoverage,$row.ScanCorrespondence)
                }
                $csvLine=(@(foreach($field in $fields){ConvertTo-BcCsvField $field}) -join ',')
                $nextCsvBytes=[long]$state.encoding.GetByteCount($csvLine)+$newlineBytes
                if(($csvBytes+$nextCsvBytes) -gt ($state.maxBytes-$state.bytes)){throw ('MaxExportBytes: expanded export budget exceeded. Used={0}; Next={1}; Limit={2}; Entry=inventory.csv.' -f ($state.bytes+$csvBytes),$nextCsvBytes,$state.maxBytes)}
                $csvBytes+=$nextCsvBytes
                [void]$csv.AppendLine($csvLine)
                [void]$list.Append('<tr><td><a href="pair-'+$id+'.html">'+(ConvertTo-BcHtmlText $row.Path)+'</a></td><td>'+(ConvertTo-BcHtmlText (Get-BcFileConditionLabel $row.Category))+'</td><td>'+(ConvertTo-BcHtmlText (Get-BcPresentationLabel $row.ContentKind))+'</td><td>'+(ConvertTo-BcHtmlText (Get-BcPresentationLabel $row.PackageCondition))+'</td><td>'+(ConvertTo-BcHtmlText (Get-BcPresentationLabel $row.ReviewPriority))+'</td>'+$(if($scopedExport){'<td>'+(ConvertTo-BcHtmlText (Get-BcPresentationLabel $row.ScanInvestigation))+'</td><td>'+(ConvertTo-BcHtmlText $(if($row.Incomplete){'Sim'}else{'Não'}))+'</td><td>'+(ConvertTo-BcHtmlText $(if($row.InvestigationIncomplete){'Sim'}else{'Não'}))+'</td><td>'+(ConvertTo-BcHtmlText (Get-BcPresentationLabel $originalReview))+'</td><td>'+(ConvertTo-BcHtmlText (($memberCoverage,$detailCoverage|Where-Object {$_}) -join ' / '))+'</td><td>'+(ConvertTo-BcHtmlText $row.ScanCorrespondence)+'</td>'})+'</tr>')
                Add-BcBundleEvidenceEntry $archive $state $Session $id ('pair-'+$id+'.json')
                $body=[Text.StringBuilder]::new()
                [void]$body.Append('<nav><a href="list-'+$pageNumber+'.html">Lista</a> · <a href="pair-'+$id+'.json">Evidência JSON integral</a></nav><p>'+(ConvertTo-BcHtmlText (Get-BcFileConditionLabel $row.Category))+' · '+(ConvertTo-BcHtmlText (Get-BcPresentationLabel $row.ContentKind))+'</p>')
                [void]$body.Append('<table><tr><th></th><th>A</th><th>B</th></tr><tr><th>Bytes</th><td>'+(ConvertTo-BcHtmlText $sizeA)+'</td><td>'+(ConvertTo-BcHtmlText $sizeB)+'</td></tr><tr><th>SHA-256</th><td><code>'+(ConvertTo-BcHtmlText $hashA)+'</code></td><td><code>'+(ConvertTo-BcHtmlText $hashB)+'</code></td></tr></table>')
                if($scopedExport -and $row.ScanInvestigation){
                    [void]$body.Append('<h2>Investigação</h2><p>'+(ConvertTo-BcHtmlText (Get-BcPresentationLabel $row.ScanInvestigation))+' · '+(ConvertTo-BcHtmlText $row.ScanCorrespondence)+'</p>')
                    if($row.ScanInvestigation -ceq 'Match'){
                        $matches=@(Get-BcConfirmedMatchRows $view $Session -LimitPerSide 50)
                        if($matches.Count){
                            [void]$body.Append('<p>Campos confirmados: até 50 registros por lado; índices e conteúdo integral na evidência JSON. Realce literal no diff não comprova a combinação dos critérios.</p><table><thead><tr><th>Lado</th><th>Documento</th><th>Registro</th><th>Campo</th><th>Evidência</th></tr></thead><tbody>')
                            foreach($match in $matches){
                                $CancellationToken.ThrowIfCancellationRequested()
                                $value=ConvertTo-BcHtmlText $match.value
                                if($match.highlight){$value='<mark class="filter-hit">'+$value+'</mark>'}
                                [void]$body.Append('<tr><td>'+(ConvertTo-BcHtmlText $match.side)+'</td><td>'+(ConvertTo-BcHtmlText $match.path)+'</td><td>'+(ConvertTo-BcHtmlText $match.record)+'</td><td>'+(ConvertTo-BcHtmlText $match.field)+'</td><td><pre>'+$value+'</pre></td></tr>')
                            }
                            [void]$body.Append('</tbody></table>')
                        }
                    }
                }
                if($view.diffSections.Count -eq 0){[void]$body.Append('<p>'+(ConvertTo-BcHtmlText $view.noTextDiffMessage)+'</p>')}
                foreach($section in $view.diffSections){
                    $CancellationToken.ThrowIfCancellationRequested()
                    if($section.lazyKey){$section.rows=Get-BcDeferredMemberDiffRows $Session $id $section -CancellationToken $CancellationToken}
                    try{
                    [void]$body.Append('<h2>'+(ConvertTo-BcHtmlText $section.label)+'</h2><p>'+(ConvertTo-BcHtmlText (Get-BcPresentationLabel $section.status))+' · Intralinha: '+(ConvertTo-BcHtmlText (Get-BcInlinePresentationLabel $section.inlineStatus))+' · '+$section.rows.Count+' linhas de evidência</p><ul>')
                    # Page on the shared split index so aligned pairs cannot straddle pages.
                    # Unified uses exactly the corresponding original range, in original order.
                    $splitIndex=@(Get-BcSplitIndex -Rows $section.rows)
                    for($diffOffset=0;$diffOffset -lt $splitIndex.Count;$diffOffset+=$PageSize){
                        $CancellationToken.ThrowIfCancellationRequested()
                        $first=$splitIndex[$diffOffset].start
                        $last=$splitIndex[[Math]::Min($splitIndex.Count,$diffOffset+$PageSize)-1]
                        $end=$last.start+$last.count
                        $originalRows=@(for($j=$first;$j -lt $end;$j+=500){
                            (Get-BcDiffPresentationPage -Rows $section.rows -Offset $j -Limit ([Math]::Min(500,$end-$j))).rows
                        })
                        # Both views consume the same bounded projection of the official rows.
                        $splitPage=Get-BcSplitPresentationPage -Rows $section.rows -Index $splitIndex -Offset $diffOffset -Limit $PageSize -ProjectedRows $originalRows -ProjectedStart $first
                        $diffPage=[pscustomobject]@{rows=$originalRows}
                        if($scopedExport -and $row.ScanInvestigation -ceq 'Match'){
                            $scope=$Session.initial.scanScope.effective
                            Set-BcConfirmedCommentHighlights $diffPage $section $view.detail.package $scope $false
                            Set-BcHistoryTextHighlights $diffPage $section $view.detail.package $scope $false
                            Set-BcConfirmedCommentHighlights $splitPage $section $view.detail.package $scope $true
                            Set-BcHistoryTextHighlights $splitPage $section $view.detail.package $scope $true
                        }
                        $number=[int]($diffOffset/$PageSize)+1
                        $name='diff-'+$id+'-'+$section.id+'-'+$number+'.html'
                        [void]$body.Append('<li><a href="'+$name+'">Linhas de evidência '+($first+1)+'–'+$end+'</a></li>')
                        $diffBody='<nav><a href="pair-'+$id+'.html">Arquivo</a> · <a href="pair-'+$id+'.json">JSON</a></nav>'+(New-BcBundleDiffHtml $diffPage $splitPage)
                        Add-BcBundleEntry $archive $state $name (New-BcBundleHtml ('{0} · {1}' -f $section.label,$number) $diffBody)
                    }
                    [void]$body.Append('</ul>')
                    }finally{if($section.lazyKey){$section.rows=$null};$splitIndex=$null;$originalRows=$null;$splitPage=$null;$diffPage=$null}
                }
                $bookNumber=0
                foreach($book in @(Get-BcWorkbookSections $record)){
                    $bookNumber++
                    $bookTotal=@($book.evidence.rows|Where-Object {$null -ne $_}).Count
                    if($book.evidence.contentStatus -ceq 'Observed'){
                        $groups=[ordered]@{Content=[Collections.Generic.List[object]]::new();Cache=[Collections.Generic.List[object]]::new();Pending=[Collections.Generic.List[object]]::new()}
                        foreach($cr in $book.evidence.contentRows){
                            $CancellationToken.ThrowIfCancellationRequested()
                            $group=if($cr.categories -ccontains 'Content'){'Content'}elseif($cr.categories -ccontains 'Pending'){'Pending'}else{'Cache'}
                            $groups[$group].Add($cr)
                        }
                        $labels=@{Content='Alterações de conteúdo';Cache='Resultados em cache sem alteração de conteúdo';Pending='Pendências de interpretação'}
                        $number=0
                        [void]$body.Append('<h2>Conteúdo Excel - '+(ConvertTo-BcHtmlText $book.label)+'</h2><p>Cada célula aparece em um grupo principal; alterações de cache e pendências simultâneas permanecem no rótulo ou contexto. Evidência técnica integral abaixo.</p>')
                        foreach($key in $groups.Keys){
                            $group=$groups[$key];$label=$labels[$key]
                            [void]$body.Append('<h3>'+(ConvertTo-BcHtmlText $label)+' ('+$group.Count+')</h3><ul>')
                            for($co=0;$co -lt $group.Count;$co+=$PageSize){
                                $CancellationToken.ThrowIfCancellationRequested();$number++
                                $name='workbook-content-'+$id+'-'+$bookNumber+'-'+$number+'.html'
                                [void]$body.Append('<li><a href="'+$name+'">Células '+($co+1)+'–'+[Math]::Min($group.Count,$co+$PageSize)+'</a></li>')
                                $part=[Text.StringBuilder]::new()
                                [void]$part.Append('<nav><a href="pair-'+$id+'.html">Arquivo</a> · <a href="pair-'+$id+'.json">JSON</a></nav><table><thead><tr><th>Planilha</th><th>Célula</th><th>Alteração / pendência</th><th>A</th><th>B</th><th>Condição</th></tr></thead><tbody>')
                                for($ci=$co;$ci -lt [Math]::Min($group.Count,$co+$PageSize);$ci++){
                                    $CancellationToken.ThrowIfCancellationRequested()
                                    $wr=ConvertTo-BcWorkbookDisplayRow $group[$ci]
                                    [void]$part.Append('<tr>')
                                    foreach($field in @($wr.sheet,$wr.cell,$wr.propertyLabel)){[void]$part.Append('<td><pre>'+(ConvertTo-BcHtmlText $field)+'</pre></td>')}
                                    foreach($side in @('A','B')){[void]$part.Append('<td><pre>'+(Format-BcBundleWorkbookSide $wr $side)+'</pre></td>')}
                                    [void]$part.Append('<td><pre>'+(ConvertTo-BcHtmlText $wr.conditionLabel)+'</pre></td></tr>')
                                }
                                [void]$part.Append('</tbody></table>')
                                Add-BcBundleEntry $archive $state $name (New-BcBundleHtml ('{0} · {1} {2}' -f $book.label,$label,$number) ($part.ToString()))
                            }
                            [void]$body.Append('</ul>')
                        }
                    }else{[void]$body.Append('<p>Projeção de conteúdo não estabelecida: '+(ConvertTo-BcHtmlText $book.evidence.contentDiagnostic)+'</p>')}
                    [void]$body.Append('<h2>Planilhas - '+(ConvertTo-BcHtmlText $book.label)+'</h2><p>'+(ConvertTo-BcHtmlText ('{0} - {1}' -f $book.evidence.status,$book.evidence.diagnostic))+' | '+$bookTotal+' diferenças</p><ul>')
                    for($bookOffset=0;$bookOffset -lt $bookTotal;$bookOffset+=$PageSize){
                        $CancellationToken.ThrowIfCancellationRequested()
                        $bookPage=Get-BcWorkbookPage -Evidence $book.evidence -Offset $bookOffset -Limit $PageSize
                        $number=[int]($bookOffset/$PageSize)+1
                        $name='workbook-'+$id+'-'+$bookNumber+'-'+$number+'.html'
                        [void]$body.Append('<li><a href="'+$name+'">Diferenças '+($bookOffset+1)+'–'+($bookOffset+$bookPage.rows.Count)+'</a></li>')
                        $part=[Text.StringBuilder]::new()
                        [void]$part.Append('<nav><a href="pair-'+$id+'.html">Arquivo</a> · <a href="pair-'+$id+'.json">JSON</a></nav><table><thead><tr><th>Planilha</th><th>Célula / parte</th><th>Propriedade</th><th>A</th><th>B</th><th>Condição</th></tr></thead><tbody>')
                        foreach($wr in $bookPage.rows){
                            $CancellationToken.ThrowIfCancellationRequested()
                            [void]$part.Append('<tr>')
                            foreach($field in @($wr.sheet,$wr.cell,$wr.propertyLabel,$wr.displayA,$wr.displayB,$wr.conditionLabel)){[void]$part.Append('<td><pre>'+(ConvertTo-BcHtmlText $field)+'</pre></td>')}
                            [void]$part.Append('</tr>')
                        }
                        [void]$part.Append('</tbody></table>')
                        Add-BcBundleEntry $archive $state $name (New-BcBundleHtml ('{0} · Planilhas {1}' -f $book.label,$number) ($part.ToString()))
                    }
                    [void]$body.Append('</ul>')
                }
                [void]$body.Append('<h2>Resumo da evidência</h2><pre>'+(ConvertTo-BcHtmlText $view.overview.summary)+'</pre>')
                foreach($section in @($view.imageSections)){
                    $image=$section.preview
                    $png=[CentralBC.Comparator.RasterPreview]::Open($image.base64,$section.sha256,[int]$image.maxBytes,$CancellationToken)
                    $encoded=[Convert]::ToBase64String($png)
                    [void]$body.Append('<h2>Prévia PNG — '+(ConvertTo-BcHtmlText $section.label)+' — somente '+(ConvertTo-BcHtmlText $image.side)+'</h2><p>O outro lado não contém o arquivo. Não é comparação de pixels.</p><img alt="Imagem capturada" style="max-width:100%;height:auto" src="data:image/png;base64,'+$encoded+'">')
                }
                if($null -ne $record.xmlStructure -or $null -ne $record.package.xmlStructure -or $null -ne $record.package.definitionA.inventory -or $null -ne $record.package.definitionB.inventory){
                    [void]$body.Append('<details><summary>Estrutura XML e comentários</summary><pre>'+(ConvertTo-BcHtmlText (Format-BcXmlEvidence $record -Session $Session -Id $id))+'</pre></details>')
                }
                if($view.overview.entries.Count -gt 0){
                    [void]$body.Append('<h2>Entradas ZIP e históricos</h2><p>'+ $view.overview.entries.Count +' entradas observadas; todos os campos capturados no JSON integral.</p><ul>')
                    for($memberOffset=0;$memberOffset -lt $view.overview.entries.Count;$memberOffset+=$PageSize){
                        $CancellationToken.ThrowIfCancellationRequested()
                        $memberPage=Get-BcPackageMemberPage -Entries $view.overview.entries -Offset $memberOffset -Limit $PageSize
                        $number=[int]($memberOffset/$PageSize)+1
                        $name='members-'+$id+'-'+$number+'.html'
                        [void]$body.Append('<li><a href="'+$name+'">Entradas '+($memberOffset+1)+'–'+($memberOffset+$memberPage.rows.Count)+'</a></li>')
                        $part=[Text.StringBuilder]::new()
                        [void]$part.Append('<nav><a href="pair-'+$id+'.html">Arquivo</a> · <a href="pair-'+$id+'.json">JSON</a></nav><table><thead><tr><th>Entrada / papel</th><th>Condição</th><th>Bytes e SHA-256 A/B</th><th>Histórico A/B</th><th>ZIP interno / cobertura</th><th>CRC-32 A/B</th></tr></thead><tbody>')
                        foreach($entry in $memberPage.rows){
                            $CancellationToken.ThrowIfCancellationRequested()
                            [void]$part.Append('<tr><td>'+(ConvertTo-BcHtmlText ('{0} | {1}' -f $entry.path,(Get-BcPresentationLabel $entry.role)))+'</td><td>'+(ConvertTo-BcHtmlText (Get-BcPresentationLabel $entry.condition))+'</td><td><pre>'+(ConvertTo-BcHtmlText ('A: '+$entry.sizeA+' | '+$entry.sha256A+[Environment]::NewLine+'B: '+$entry.sizeB+' | '+$entry.sha256B))+'</pre></td><td>'+(ConvertTo-BcHtmlText ('{0} / {1}' -f $entry.historyA.status,$entry.historyB.status))+'</td><td>'+(ConvertTo-BcHtmlText $(if($entry.nestedPackage){(Get-BcPresentationLabel $entry.nestedPackage.packageCondition)+' | '+(Get-BcPresentationLabel $entry.nestedPackage.status)+' | '+$entry.nestedPackage.diagnostic}))+'</td><td>'+(ConvertTo-BcHtmlText ('{0} / {1}' -f $entry.crc32A,$entry.crc32B))+'</td></tr>')
                        }
                        [void]$part.Append('</tbody></table>')
                        Add-BcBundleEntry $archive $state $name (New-BcBundleHtml ('{0} · Entradas ZIP {1}' -f $row.Path,$number) ($part.ToString()))
                    }
                    [void]$body.Append('</ul>')
                }
                [void]$body.Append('<p>A ausência de diff textual não implica igualdade. Consulte o JSON integral para todos os campos capturados.</p>')
                Add-BcBundleEntry $archive $state ('pair-'+$id+'.html') (New-BcBundleHtml $row.Path ($body.ToString()))
            }
            [void]$list.Append('</tbody></table>')
            Add-BcBundleEntry $archive $state ('list-'+$pageNumber+'.html') (New-BcBundleHtml ('Arquivos · '+$pageNumber) ($list.ToString()))
        }
        [void]$index.Append('</ul>')
        Add-BcBundleEntry $archive $state 'index.html' (New-BcBundleHtml 'Comparação de repositórios' ($index.ToString()))
        Add-BcBundleEntry $archive $state 'inventory.csv' ($csv.ToString())
        $manifest=[ordered]@{contractVersion=1;sessionId=$Session.id;status='ObservedStable';publishable=$false;
            initial=$Session.initial;final=$Session.final;counts=$Session.counts;records=$total;algorithm='CentralBC.Comparator.ExactText v2 (bounded literal line and scalar edit scripts); SHA-256';
            csvPolicy='Spreadsheet formula prefix for risky fields; JSON retains literal data.';
            limitations='Experimental local evidence; no snapshot, signature, full repository copy, or certification. May include original evidence captured within preview limits. Manifest excludes its own hash.';
            components=$state.files.ToArray()}
        if($filtered){
            $manifest.contractVersion=2;$manifest.counts=$selectedCounts
            $manifest.exportScope='Filtered';$manifest.filter=$criteria;$manifest.recordIds=$recordIds.ToArray()
            $manifest.sessionRecords=$Session.store.Count;$manifest.sessionCounts=$Session.counts
        }
        Add-BcBundleEntry $archive $state 'manifest.json' (ConvertTo-Json -InputObject $manifest -Depth 100 -Compress -WarningAction Stop) -Manifest
        $archive.Dispose();$archive=$null
        $Destination.Flush();$CancellationToken.ThrowIfCancellationRequested();$completed=$true
        [pscustomobject]@{status='BuiltExperimental';publishable=$false;sessionId=$Session.id;entries=$state.count;bytes=$Destination.Length;uncompressedBytes=$state.bytes}
    }finally{
        if($ShowProgress){Write-Progress -Id 9 -Activity 'Construindo pacote offline' -Completed}
        try{if($null -ne $archive){$archive.Dispose()}}
        finally{if(-not $completed){$Destination.SetLength(0);$Destination.Position=0}}
    }
}


# Verify the manifest against the exact archive stream, without extraction.
function Test-BcComparisonBundleStream {
    [CmdletBinding()]
    param([Parameter(Mandatory)][IO.Stream]$Stream,[Parameter(Mandatory)][string]$SessionId,
        [ValidateRange(1,8589934592)][long]$MaxUncompressedBytes=1073741824,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [switch]$ShowProgress)
    $ErrorActionPreference='Stop'
    if(-not $Stream.CanRead -or -not $Stream.CanSeek){throw 'Readable seekable bundle required.'}
    $archive=$null
    try{
        $CancellationToken.ThrowIfCancellationRequested()
        $Stream.Position=0
        $archive=[IO.Compression.ZipArchive]::new($Stream,[IO.Compression.ZipArchiveMode]::Read,$true)
        if($archive.Entries.Count -gt $MaxEntries){throw 'Bundle entry limit exceeded.'}
        $index=New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
        $total=[long]0
        foreach($entry in $archive.Entries){
            $CancellationToken.ThrowIfCancellationRequested()
            if($entry.FullName -cnotmatch '^(index\.html|inventory\.csv|manifest\.json|list-[1-9][0-9]*\.html|pair-[1-9][0-9]*\.(html|json)|diff-[1-9][0-9]*-(?:[0-9]+|-[1-9][0-9]*)-[1-9][0-9]*\.html|workbook-(?:content-)?[1-9][0-9]*-[1-9][0-9]*-[1-9][0-9]*\.html|members-[1-9][0-9]*-[1-9][0-9]*\.html)$' -or $index.ContainsKey($entry.FullName)){throw 'Invalid bundle member identity.'}
            if($entry.Length -gt $MaxUncompressedBytes-$total){throw 'Bundle expansion limit exceeded.'}
            $total+=$entry.Length;$index.Add($entry.FullName,$entry)
        }
        foreach($name in @('manifest.json','index.html','inventory.csv')){
            if(-not $index.ContainsKey($name)){throw "Missing required bundle member: $name"}
        }
        $manifestEntry=$index['manifest.json']
        if($manifestEntry.Length -gt 134217728){throw 'Manifest exceeds 128 MiB verification limit.'}
        $data=$manifestEntry.Open();$manifestMemory=[IO.MemoryStream]::new()
        try{
            $buffer=New-Object byte[] 65536
            while(($n=$data.Read($buffer,0,$buffer.Length)) -gt 0){
                $CancellationToken.ThrowIfCancellationRequested()
                if($manifestMemory.Length+$n -gt $manifestEntry.Length){throw 'Manifest expanded beyond declared size.'}
                $manifestMemory.Write($buffer,0,$n)
            }
            if($manifestMemory.Length -ne $manifestEntry.Length){throw 'Manifest size mismatch.'}
            $manifest=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($manifestMemory.ToArray())) -ErrorAction Stop
        }finally{$manifestMemory.Dispose();$data.Dispose()}
        if($manifest.contractVersion -notin @(1,2) -or $manifest.sessionId -cne $SessionId -or $manifest.status -cne 'ObservedStable' -or
           $manifest.publishable -ne $false -or @($manifest.components).Count -ne $index.Count-1){throw 'Bundle manifest contract mismatch.'}
        if(($manifest.records -isnot [int] -and $manifest.records -isnot [long]) -or
           $manifest.records -lt 0 -or $manifest.records -gt 1000000 -or
           2*[long]$manifest.records -gt $index.Count-3){throw 'Bundle record count mismatch.'}
        $ids=[Collections.Generic.HashSet[long]]::new()
        if($manifest.contractVersion -eq 1){
            if($manifest.records -ne $manifest.initial.pairCount){throw 'Bundle record count mismatch.'}
            for($id=1;$id -le $manifest.records;$id++){[void]$ids.Add($id)}
        }else{
            if($manifest.exportScope -cne 'Filtered' -or $null -eq $manifest.filter -or $manifest.sessionRecords -ne $manifest.initial.pairCount -or $manifest.records -gt $manifest.sessionRecords -or @($manifest.recordIds).Count -ne $manifest.records){throw 'Filtered manifest scope mismatch.'}
            $sum=0L
            foreach($prop in $manifest.counts.PSObject.Properties){if(($prop.Value -isnot [int] -and $prop.Value -isnot [long]) -or $prop.Value -lt 0){throw 'Invalid filtered count.'};$sum+=$prop.Value}
            if($sum -ne $manifest.records){throw 'Filtered manifest count mismatch.'}
            $last=0L
            foreach($id in $manifest.recordIds){
                if(($id -isnot [int] -and $id -isnot [long]) -or $id -le $last -or $id -gt $manifest.sessionRecords -or -not $ids.Add([long]$id)){throw 'Invalid filtered record identity.'}
                $last=$id
            }
        }
        foreach($id in $ids){
            $CancellationToken.ThrowIfCancellationRequested()
            if(-not $index.ContainsKey('pair-'+$id+'.json') -or -not $index.ContainsKey('pair-'+$id+'.html')){throw 'Missing required record evidence.'}
        }
        foreach($name in $index.Keys){
            if($name -cmatch '^(pair|diff|workbook(?:-content)?|members)-([1-9][0-9]*)[.-]' -and -not $ids.Contains([long]$Matches[2])){throw 'Unexpected record evidence.'}
        }
        $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $buffer=New-Object byte[] 65536
        $verifiedCount=0
        foreach($component in $manifest.components){
            if($ShowProgress){Write-Progress -Id 9 -Activity 'Verificando componentes' -Status "$verifiedCount / $($manifest.components.Count)" -PercentComplete ([int](100*$verifiedCount/[Math]::Max(1,$manifest.components.Count)))}
            $CancellationToken.ThrowIfCancellationRequested()
            if($component.path -ceq 'manifest.json' -or -not $index.ContainsKey($component.path) -or -not $seen.Add($component.path) -or
               $component.sha256 -cnotmatch '^[0-9a-f]{64}$'){throw 'Invalid manifest component.'}
            $entry=$index[$component.path]
            if($entry.Length -ne $component.size){throw 'Bundle member size mismatch.'}
            $data=$entry.Open();$sha=[Security.Cryptography.SHA256]::Create()
            try{
                $read=[long]0
                while(($n=$data.Read($buffer,0,$buffer.Length)) -gt 0){
                    $CancellationToken.ThrowIfCancellationRequested()
                    $read+=$n;if($read -gt $entry.Length){throw 'Bundle member grew.'}
                    [void]$sha.TransformBlock($buffer,0,$n,$buffer,0)
                }
                [void]$sha.TransformFinalBlock([byte[]]@(),0,0)
                $hash=[BitConverter]::ToString($sha.Hash).Replace('-','').ToLowerInvariant()
                if($read -ne $entry.Length -or $hash -cne $component.sha256){throw 'Bundle member integrity mismatch.'}
            }finally{$sha.Dispose();$data.Dispose()}
            $verifiedCount++
        }
        $CancellationToken.ThrowIfCancellationRequested()
        [pscustomobject]@{status='VerifiedExperimental';sessionId=$SessionId;entries=$index.Count;uncompressedBytes=$total;records=$manifest.records}
    }finally{if($ShowProgress){Write-Progress -Id 9 -Activity 'Verificando componentes' -Completed};if($null -ne $archive){$archive.Dispose()};$Stream.Position=0}
}
function Export-BcComparisonBundle {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][string]$Directory,
        [ValidateRange(1,8589934592)][long]$MaxUncompressedBytes=1073741824,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,500)][int]$PageSize=100,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
        [switch]$ShowProgress,[hashtable]$Filter)
    $ErrorActionPreference='Stop'
    Assert-BcSealedPresentationSession $Session
    $CancellationToken.ThrowIfCancellationRequested()
    $filtered=$PSBoundParameters.ContainsKey('Filter')
    if($filtered -and $null -eq $Filter){throw 'Filter snapshot required.'}
    $selected=if($filtered){(Get-BcPresentationPage $Session @Filter -Limit 1).total}else{$Session.store.Count}
    $minimumEntries=2L*$selected+[long][Math]::Ceiling($selected/[double]$PageSize)+3
    if($minimumEntries -gt $MaxEntries){throw ('MaxExportEntries: minimum required={0}; Limit={1}. Diff pages may require additional entries.' -f $minimumEntries,$MaxEntries)}
    if(-not $filtered -and $Session.store.LogicalPayloadBytes -gt $MaxUncompressedBytes){throw ('MaxExportBytes: evidencias JSON sozinhas excedem o limite expandido. Observado={0}; Limite={1}. HTML e CSV exigem capacidade adicional.' -f $Session.store.LogicalPayloadBytes,$MaxUncompressedBytes)}
    if([string]::IsNullOrWhiteSpace($Session.initial.rootIdentityA) -or [string]::IsNullOrWhiteSpace($Session.initial.rootIdentityB)){throw 'Source identities required for protected export.'}
    $staging=[CentralBC.Comparator.TemporaryWorkspace]::Open($Session.initial.rootA,$Session.initial.rootB,$Directory,$Session.initial.rootIdentityA,$Session.initial.rootIdentityB)
    try{
        $phaseClock=[Diagnostics.Stopwatch]::StartNew()
        $scope=@{};if($filtered){$scope.Filter=$Filter.Clone()}
        $built=Export-BcComparisonBundleToStream $Session $staging @scope -MaxUncompressedBytes $MaxUncompressedBytes -MaxEntries $MaxEntries -PageSize $PageSize -CancellationToken $CancellationToken -ShowProgress:$ShowProgress
        $buildMs=$phaseClock.Elapsed.TotalMilliseconds;$phaseClock.Restart()
        $verified=Test-BcComparisonBundleStream $staging $Session.id -MaxUncompressedBytes $MaxUncompressedBytes -MaxEntries $MaxEntries -CancellationToken $CancellationToken -ShowProgress:$ShowProgress
        $verifyMs=$phaseClock.Elapsed.TotalMilliseconds;$phaseClock.Restart()
        if($ShowProgress){Write-Progress -Id 9 -Activity 'Publicando ZIP verificado' -Status 'Copiando, revalidando e renomeando arquivo' -PercentComplete -1}
        $published=[CentralBC.Comparator.TemporaryWorkspace]::PublishVerified($staging,$Session.initial.rootA,$Session.initial.rootIdentityA,
            $Session.initial.rootB,$Session.initial.rootIdentityB,$Directory,$CancellationToken)
        [pscustomobject]@{status='ExportedExperimental';publishable=$false;sessionId=$Session.id;path=$published.Path;size=$published.Size;
            sha256=$published.Sha256;entries=$verified.entries;uncompressedBytes=$verified.uncompressedBytes;timings=[pscustomobject]@{buildMs=$buildMs;verifyMs=$verifyMs;publishMs=$phaseClock.Elapsed.TotalMilliseconds}}
    }finally{if($ShowProgress){Write-Progress -Id 9 -Activity 'Publicando ZIP verificado' -Completed};$staging.Dispose()}
}

# Compact inventory list; no rereading original files or detail payloads.
function Export-BcChangedFileList {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][string]$Directory,
        [hashtable]$Filter=@{},[System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None)
    $ErrorActionPreference='Stop'
    Assert-BcReadablePresentationSession $Session
    if([string]::IsNullOrWhiteSpace($Session.initial.rootIdentityA) -or [string]::IsNullOrWhiteSpace($Session.initial.rootIdentityB)){throw 'Source identities required for protected export.'}
    $staging=[CentralBC.Comparator.TemporaryWorkspace]::Open($Session.initial.rootA,$Session.initial.rootB,$Directory,$Session.initial.rootIdentityA,$Session.initial.rootIdentityB)
    $writer=$null
    try{
        $writer=[IO.StreamWriter]::new($staging,[Text.UTF8Encoding]::new($true,$true),65536,$true)
        if($Session.status -ceq 'Partial'){$writer.WriteLine('[DIAGNOSTICO PARCIAL - apenas registros completos observados; nao representa comparacao integral]')}
        if($Session.initial.scanScope){
            if($Session.initial.scanScope.coverage -ceq 'FullWithReviewPolicy'){$writer.WriteLine('[VARREDURA INTEGRAL - politica de relevancia configurada]')}else{$writer.WriteLine('[VARREDURA PERSONALIZADA - lista restrita aos arquivos analisados; nao representa comparacao integral]')}
            $writer.WriteLine('[Escopo: '+$Session.initial.scanScope.summary+']')
            $writer.WriteLine('['+(Get-BcExecutedScanCoverageText $Session)+']')
            $writer.WriteLine('[Cobertura: '+(ConvertTo-Json -InputObject $Session.initial.scanScope -Compress -Depth 10)+']')
            $writer.WriteLine('[Filtro posterior: '+(ConvertTo-Json -InputObject $Filter -Compress -Depth 5)+']')
        }
        $total=0
        foreach($target in @('Different','OnlyA','OnlyB')){
            $CancellationToken.ThrowIfCancellationRequested()
            $mode=if($Filter.SearchMode){[string]$Filter.SearchMode}else{'Contains'}
            $paths=$Session.store.ChangedPaths($target,[string]$Filter.Category,[string]$Filter.Query,[string]$Filter.ContentKind,[bool]$Filter.IncompleteOnly,[string]$Filter.PackageCondition,[bool]$Filter.FolderOnly,[string]$Filter.Directory,[bool]$Filter.NameOnly,$mode,[bool]$Filter.CaseSensitive,[string]$Filter.ReviewPriority,[string]$Filter.ScanInvestigation)
            foreach($path in $paths){$CancellationToken.ThrowIfCancellationRequested();$writer.WriteLine($path);$total++}
        }
        $writer.Dispose();$writer=$null
        $published=[CentralBC.Comparator.TemporaryWorkspace]::PublishVerifiedText($staging,$Session.initial.rootA,$Session.initial.rootIdentityA,$Session.initial.rootB,$Session.initial.rootIdentityB,$Directory,$CancellationToken)
        [pscustomobject]@{status='ListExported';diagnosticOnly=($Session.status -ceq 'Partial');path=$published.Path;sha256=$published.Sha256;records=$total}
    }finally{if($writer){$writer.Dispose()};$staging.Dispose()}
}
