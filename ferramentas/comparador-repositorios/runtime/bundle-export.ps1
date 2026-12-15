# Experimental offline bundle builder: no path, no final-file publication.
. (Join-Path $PSScriptRoot 'presentation.ps1')
function ConvertTo-BcHtmlText([AllowNull()][object]$Value){
    [System.Net.WebUtility]::HtmlEncode([string]$Value)
}
function New-BcBundleHtml([string]$Title,[string]$Body){
    $safe=ConvertTo-BcHtmlText $Title
    $head='<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src ''none''; style-src ''unsafe-inline''; base-uri ''none''; form-action ''none''"><title>'
    $style='</title><style>body{font:14px system-ui,sans-serif;color:#1f2328;background:#fff;margin:24px}main{max-width:1200px;margin:auto}a{color:#0969da}table{width:100%;border-collapse:collapse;table-layout:fixed}th,td{border:1px solid #d0d7de;padding:6px;text-align:left;vertical-align:top;overflow-wrap:anywhere}th{background:#f6f8fa}pre,code{font:13px Consolas,monospace;white-space:pre-wrap;overflow-wrap:anywhere;margin:0}.add{background:#dafbe1}.remove{background:#ffebe9}.note{padding:12px;background:#fff8c5;border:1px solid #d4a72c}.num{width:56px;color:#57606a}mark{background:#f2cc60;color:#1f2328}details{margin:12px 0}nav{margin:12px 0}</style></head><body><main><h1>'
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
    $bytes=$State.encoding.GetBytes($Text)
    if($State.count -ge $State.maxEntries -or $bytes.LongLength -gt ($State.maxBytes-$State.bytes)){
        throw 'Export entry or uncompressed byte budget exceeded.'
    }
    $entry=$Archive.CreateEntry($Name,[IO.Compression.CompressionLevel]::Optimal)
    $stream=$entry.Open()
    try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
    $State.bytes+=$bytes.LongLength;$State.count++
    if(-not $Manifest){
        $State.files.Add([pscustomobject]@{path=$Name;size=$bytes.LongLength;sha256=[CentralBC.Comparator.ZipIntegrity]::Sha256($bytes)})
    }
}
function Format-BcBundleDiffText($Row){
    $value=[string]$Row.text
    $sb=[Text.StringBuilder]::new();$position=0
    foreach($span in @($Row.spans|Where-Object {$null -ne $_})){
        $start=[Math]::Min($value.Length,[int]$span.Start)
        $end=[Math]::Min([long]$value.Length,[long]$span.Start+[long]$span.Length)
        if($start -lt $position -or $end -lt $start -or $start -lt 0){throw 'Invalid official span.'}
        [void]$sb.Append((ConvertTo-BcHtmlText ($value.Substring($position,$start-$position))))
        if($end -gt $start){[void]$sb.Append('<mark>'+(ConvertTo-BcHtmlText ($value.Substring($start,[int]($end-$start))))+'</mark>')}
        $position=[int]$end
    }
    [void]$sb.Append((ConvertTo-BcHtmlText ($value.Substring($position))))
    [void]$sb.Append(' <small>['+(ConvertTo-BcHtmlText $Row.ending)+']</small>')
    $sb.ToString()
}
function New-BcBundleDiffHtml($Page){
    $split=[Text.StringBuilder]::new();$unified=[Text.StringBuilder]::new()
    [void]$split.Append('<table><thead><tr><th class="num">A</th><th>Antes</th><th class="num">B</th><th>Depois</th></tr></thead><tbody>')
    [void]$unified.Append('<table><thead><tr><th class="num">A</th><th class="num">B</th><th>Alteração</th></tr></thead><tbody>')
    foreach($row in $Page.rows){
        $a=ConvertTo-BcHtmlText $row.lineA;$b=ConvertTo-BcHtmlText $row.lineB
        $text=Format-BcBundleDiffText $row
        $class=switch -CaseSensitive ($row.kind){'Remove'{'remove'} 'Add'{'add'} 'Equal'{''} default{throw 'Unknown official diff row.'}}
        $left=if($row.kind -cne 'Add'){'<pre>'+$text+'</pre>'}else{''}
        $right=if($row.kind -cne 'Remove'){'<pre>'+$text+'</pre>'}else{''}
        $lc=if($row.kind -ceq 'Remove'){'remove'}else{''};$rc=if($row.kind -ceq 'Add'){'add'}else{''}
        $symbol=switch -CaseSensitive ($row.kind){'Remove'{'-'} 'Add'{'+'} default{' '}}
        [void]$split.Append('<tr><td>'+$a+'</td><td class="'+$lc+'">'+$left+'</td><td>'+$b+'</td><td class="'+$rc+'">'+$right+'</td></tr>')
        [void]$unified.Append('<tr class="'+$class+'"><td>'+$a+'</td><td>'+$b+'</td><td><pre>'+$symbol+' '+$text+'</pre></td></tr>')
    }
    '<details open><summary>Lado a lado (split)</summary>'+$split.ToString()+'</tbody></table></details><details><summary>Unificado (unified)</summary>'+$unified.ToString()+'</tbody></table></details>'
}
function Export-BcComparisonBundleToStream {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][IO.Stream]$Destination,
        [ValidateRange(1,8589934592)][long]$MaxUncompressedBytes=1073741824,
        [ValidateRange(1,1000000)][int]$MaxEntries=100000,
        [ValidateRange(1,500)][int]$PageSize=100,
        [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None)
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
        $total=$Session.store.Count
        $index=[Text.StringBuilder]::new();$csv=[Text.StringBuilder]::new()
        [void]$csv.AppendLine('"id","path","alternatePath","category","contentKind","sizeA","sizeB","sha256A","sha256B"')
        [void]$index.Append('<p class="note">Evidência local experimental. Pode conter informações internas. Não é snapshot simultâneo, prova de autoria ou homologação. Não contém os binários originais.</p>')
        [void]$index.Append('<p>A: '+(ConvertTo-BcHtmlText $Session.initial.rootA)+'</p><p>B: '+(ConvertTo-BcHtmlText $Session.initial.rootB)+'</p>')
        [void]$index.Append('<p>Sessão: '+(ConvertTo-BcHtmlText $Session.id)+' | '+$total+' registros</p><p><a href="manifest.json">Manifesto</a> · <a href="inventory.csv">Inventário CSV</a></p><ul>')
        for($offset=0;$offset -lt $total;$offset+=$PageSize){
            $page=Get-BcPresentationPage $Session -Offset $offset -Limit $PageSize
            $pageNumber=[int]($offset/$PageSize)+1
            [void]$index.Append('<li><a href="list-'+$pageNumber+'.html">Registros '+($offset+1)+'–'+($offset+$page.rows.Count)+'</a></li>')
            $list=[Text.StringBuilder]::new()
            [void]$list.Append('<nav><a href="index.html">Índice</a></nav><table><thead><tr><th>Caminho</th><th>Condição</th><th>Tipo</th></tr></thead><tbody>')
            foreach($row in $page.rows){
                $CancellationToken.ThrowIfCancellationRequested()
                $id=$row.Id;$view=Get-BcPresentationDetail $Session $id;$record=$view.detail
                $sizeA=$null;$sizeB=$null;$hashA=$null;$hashB=$null
                if($null -ne $record.file){$sizeA=$record.file.SizeA;$sizeB=$record.file.SizeB;$hashA=$record.file.Sha256A;$hashB=$record.file.Sha256B}
                elseif($null -ne $record.exclusiveFile){
                    if($record.exclusiveFile.side -ceq 'A'){$sizeA=$record.exclusiveFile.size;$hashA=$record.exclusiveFile.sha256}
                    else{$sizeB=$record.exclusiveFile.size;$hashB=$record.exclusiveFile.sha256}
                }
                $fields=@($id,$row.Path,$row.AlternatePath,$row.Category,$row.ContentKind,$sizeA,$sizeB,$hashA,$hashB)
                $csvLine=(@(foreach($field in $fields){ConvertTo-BcCsvField $field}) -join ',')
                if($csv.Length+$csvLine.Length+2 -gt $MaxUncompressedBytes){throw 'CSV budget exceeded.'}
                [void]$csv.AppendLine($csvLine)
                [void]$list.Append('<tr><td><a href="pair-'+$id+'.html">'+(ConvertTo-BcHtmlText $row.Path)+'</a></td><td>'+(ConvertTo-BcHtmlText $row.Category)+'</td><td>'+(ConvertTo-BcHtmlText $row.ContentKind)+'</td></tr>')
                Add-BcBundleEntry $archive $state ('pair-'+$id+'.json') $view.json
                $body=[Text.StringBuilder]::new()
                [void]$body.Append('<nav><a href="list-'+$pageNumber+'.html">Lista</a> · <a href="pair-'+$id+'.json">Evidência JSON integral</a></nav><p>'+(ConvertTo-BcHtmlText $row.Category)+' · '+(ConvertTo-BcHtmlText $row.ContentKind)+'</p>')
                [void]$body.Append('<table><tr><th></th><th>A</th><th>B</th></tr><tr><th>Bytes</th><td>'+(ConvertTo-BcHtmlText $sizeA)+'</td><td>'+(ConvertTo-BcHtmlText $sizeB)+'</td></tr><tr><th>SHA-256</th><td><code>'+(ConvertTo-BcHtmlText $hashA)+'</code></td><td><code>'+(ConvertTo-BcHtmlText $hashB)+'</code></td></tr></table>')
                foreach($section in $view.diffSections){
                    [void]$body.Append('<h2>'+(ConvertTo-BcHtmlText $section.label)+'</h2><p>'+(ConvertTo-BcHtmlText $section.status)+' · '+$section.rows.Count+' linhas de evidência</p><ul>')
                    for($diffOffset=0;$diffOffset -lt $section.rows.Count;$diffOffset+=$PageSize){
                        $diffPage=Get-BcDiffPresentationPage -Rows $section.rows -Offset $diffOffset -Limit $PageSize
                        $number=[int]($diffOffset/$PageSize)+1
                        $name='diff-'+$id+'-'+$section.id+'-'+$number+'.html'
                        [void]$body.Append('<li><a href="'+$name+'">Linhas '+($diffOffset+1)+'–'+($diffOffset+$diffPage.rows.Count)+'</a></li>')
                        $diffBody='<nav><a href="pair-'+$id+'.html">Arquivo</a> · <a href="pair-'+$id+'.json">JSON</a></nav>'+(New-BcBundleDiffHtml $diffPage)
                        Add-BcBundleEntry $archive $state $name (New-BcBundleHtml ($section.label+' · '+$number) $diffBody)
                    }
                    [void]$body.Append('</ul>')
                }
                [void]$body.Append('<p>Estrutura XML, entradas ZIP, histórico e diagnósticos estão no JSON integral quando disponíveis. A ausência de diff textual não implica igualdade.</p>')
                Add-BcBundleEntry $archive $state ('pair-'+$id+'.html') (New-BcBundleHtml $row.Path ($body.ToString()))
            }
            [void]$list.Append('</tbody></table>')
            Add-BcBundleEntry $archive $state ('list-'+$pageNumber+'.html') (New-BcBundleHtml ('Arquivos · '+$pageNumber) ($list.ToString()))
        }
        [void]$index.Append('</ul>')
        Add-BcBundleEntry $archive $state 'index.html' (New-BcBundleHtml 'Comparação de repositórios' ($index.ToString()))
        Add-BcBundleEntry $archive $state 'inventory.csv' ($csv.ToString())
        $manifest=[ordered]@{contractVersion=1;sessionId=$Session.id;status='ObservedStable';publishable=$false;
            initial=$Session.initial;final=$Session.final;counts=$Session.counts;records=$total;algorithm='CentralBC.Comparator.ExactText v1; SHA-256';
            csvPolicy='Spreadsheet formula prefix for risky fields; JSON retains literal data.';
            limitations='Experimental local evidence; no snapshot, signature, original binary files, or certification. Manifest excludes its own hash.';
            components=$state.files.ToArray()}
        Add-BcBundleEntry $archive $state 'manifest.json' (ConvertTo-Json -InputObject $manifest -Depth 100 -Compress -WarningAction Stop) -Manifest
        $archive.Dispose();$archive=$null
        $Destination.Flush();$CancellationToken.ThrowIfCancellationRequested();$completed=$true
        [pscustomobject]@{status='BuiltExperimental';publishable=$false;sessionId=$Session.id;entries=$state.count;bytes=$Destination.Length;uncompressedBytes=$state.bytes}
    }finally{
        try{if($null -ne $archive){$archive.Dispose()}}
        finally{if(-not $completed){$Destination.SetLength(0);$Destination.Position=0}}
    }
}
