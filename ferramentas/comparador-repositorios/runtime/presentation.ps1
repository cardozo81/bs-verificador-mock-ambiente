# Read-only projections of the official evidence store. No source access.
# Human-facing labels only. Unknown values remain literal; no contract rewriting.
function Get-BcPresentationLabel {
    param([AllowNull()][AllowEmptyString()][string]$Value)
    switch -CaseSensitive ($Value){
        '' {''}
        'Equal' {'Igual'}
        'ExceptEqual' {'Exceto iguais'}
        'EolOnly' {'Somente EOL'}
        'Different' {'Diferente'}
        'PackagingOnly' {'Somente empacotamento'}
        'InternalContentDifferent' {'Conteúdo interno diferente'}
        'NotEstablished' {'Não estabelecido'}
        'GenericZip' {'ZIP genérico (sem Definition reconhecida)'}
        'DefinitionZip' {'ZIP de Definition'}
        'ReviewHigh' {'Revisão altamente necessária'}
        'ReviewIdeal' {'Revisão ideal'}
        'ReviewPoint' {'Revisão pontual'}
        'ReviewUndetermined' {'Revisão indeterminada'}
        'NoReviewTrigger' {'Sem prioridade de revisão'}
        'DefinitionCandidate' {'Possível Definition não interpretada'}
        'BinaryOnly' {'Somente evidência binária interna'}
        'PresenceOnly' {'Somente presença/ausência interna'}
        'TextOrStructured' {'Diff textual/estrutural disponível'}
        'MixedCoverage' {'Diff disponível e membros apenas binários/exclusivos'}
        'NoContentDifference' {'Sem diferença interna comprovada'}
        'OnlyA' {'Somente A'}
        'OnlyB' {'Somente B'}
        'Directory' {'Diretório'}
        'PairedFile' {'Arquivo em A e B'}
        'PairedDirectory' {'Diretório em A e B'}
        'TypeConflict' {'Conflito arquivo/diretório'}
        'Inconclusive' {'Inconclusivo'}
        'Partial' {'Parcial'}
        'Complete' {'Completo'}
        'Observed' {'Observado'}
        'ObservedStable' {'Observação estável'}
        'Failed' {'Falha'}
        'Cancelled' {'Cancelado'}
        'BinaryImage' {'Imagem binária'}
        'SvgXml' {'SVG (XML)'}
        'BinaryDocument' {'Documento binário'}
        'Zip' {'ZIP'}
        'DeclaredText' {'Texto'}
        'ExtensionlessCandidate' {'Sem extensão (candidato a texto)'}
        'UnclassifiedBinary' {'Binário não classificado'}
        'Unclassified' {'Não classificado'}
        'NotEvaluated' {'Não avaliado'}
        'NotEvaluatedIdenticalBytes' {'Não avaliado: bytes iguais'}
        'NotApplicable' {'Não aplicável'}
        'NotApplicableBinaryImage' {'Não aplicável: imagem binária'}
        'NotApplicableBinaryDocument' {'Não aplicável: documento binário'}
        'NotApplicableNestedZip' {'ZIP interno: somente evidência binária do membro'}
        'NestedZipInspected' {'ZIP interno inspecionado'}
        'NestedZipIncomplete' {'Inspeção do ZIP interno incompleta'}
        'LiteralA' {'Original A — sem alinhamento'}
        'LiteralB' {'Original B — sem alinhamento'}
        'LiteralPreview' {'Prévia literal sem alinhamento'}
        'Add' {'Adição'}
        'Remove' {'Remoção'}
        'Context' {'Contexto'}
        'Aligned' {'Alinhado'}
        'HistoryRaw' {'Histórico original'}
        'MainXml' {'XML principal'}
        'Complementary' {'Complementar'}
        default {$Value}
    }
}
# Intraline availability is distinct from completeness of the original line script.
function Get-BcInlinePresentationLabel {
    param([AllowNull()][string]$Value)
    if($Value -ceq 'Inconclusive'){return 'Realce intralinha indisponível (limite); linhas integrais preservadas'}
    if($Value -ceq 'UnalignedBlocks'){return 'Blocos sem alinhamento intralinha especulativo'}
    Get-BcPresentationLabel $Value
}
# Repository-level file categories only; workbook and ZIP member labels remain generic.
function Get-BcFileConditionLabel {
    param([AllowNull()][AllowEmptyString()][string]$Value)
    switch -CaseSensitive ($Value){
        'ExceptEqual' {'Todas as divergências e pendências'}
        'Different' {'Arquivos diferentes'}
        default {Get-BcPresentationLabel $Value}
    }
}
function Assert-BcSealedPresentationSession {
    param($Session)
    if($null -eq $Session -or $Session.status -cne 'ObservedStable' -or
       $null -eq $Session.store -or -not $Session.store.IsSealed){throw 'Sealed stable session required.'}
}
# Diagnostic stores are readable only by presentation; export retains the strict stable assertion.
function Assert-BcReadablePresentationSession {
    param($Session)
    if($null -ne $Session -and $Session.status -ceq 'Partial' -and $Session.diagnosticOnly -eq $true -and
       $Session.publishable -eq $false -and $null -ne $Session.store -and $Session.store.IsSealed){return}
    Assert-BcSealedPresentationSession $Session
}
function Get-BcPresentationPage {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session,[string]$Category,[string]$ContentKind,[string]$Query,
          [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,[switch]$IncompleteOnly,
          [string]$PackageCondition,[string]$ReviewPriority,[switch]$FolderOnly,[string]$Directory='',[switch]$NameOnly,
          [ValidateSet('Contains','Exact','Starts','Ends')][string]$SearchMode='Contains',[switch]$CaseSensitive)
    Assert-BcReadablePresentationSession $Session
    $total=$Session.store.QueryCount($Category,$Query,$ContentKind,[bool]$IncompleteOnly,$PackageCondition,[bool]$FolderOnly,$Directory,[bool]$NameOnly,$SearchMode,[bool]$CaseSensitive,$ReviewPriority)
    [pscustomobject]@{sessionId=$Session.id;total=$total;offset=$Offset;limit=$Limit;
        rows=@($Session.store.QueryPage($Category,$Query,$ContentKind,[bool]$IncompleteOnly,$PackageCondition,[bool]$FolderOnly,$Directory,[bool]$NameOnly,$SearchMode,[bool]$CaseSensitive,$Offset,$Limit,$ReviewPriority))}
}
function Get-BcExportFilterSummary([hashtable]$Filter,[int]$Total){
    if($null -eq $Filter){return "Sessão completa: $Total registros."}
    $category=if($Filter.Category){Get-BcFileConditionLabel $Filter.Category}else{'Todos'}
    $kind=if($Filter.ContentKind){Get-BcPresentationLabel $Filter.ContentKind}else{'Todos'}
    $zip=if($Filter.PackageCondition){Get-BcPresentationLabel $Filter.PackageCondition}else{'Todos'}
    $review=if($Filter.ReviewPriority){Get-BcPresentationLabel $Filter.ReviewPriority}else{'Todos'}
    $folder=if($Filter.FolderOnly){if($Filter.Directory){$Filter.Directory}else{'Raiz'}}else{'Pesquisa global'}
    $search=if($Filter.Query){$mode=switch($Filter.SearchMode){'Exact'{'Exatamente'} 'Starts'{'Começa com'} 'Ends'{'Termina com'} default{'Contém'}}; $field=if($Filter.NameOnly){'Nome'}else{'Caminho'}; $field+' '+$mode+' "'+$Filter.Query+'"'+$(if($Filter.CaseSensitive){' (distingue caixa)'})}else{'Sem pesquisa'}
    return ("Filtro aplicado: $Total registros (todas as páginas). Condição: $category; tipo: $kind; ZIP: $zip; prioridade de revisão: $review; local: $folder; $search; somente incompletos: "+$(if($Filter.IncompleteOnly){'Sim'}else{'Não'})+'.')
}
function Get-BcDisplaySegments {
    param([AllowEmptyString()][string]$Original,[int]$BodyLength,[object[]]$Spans,[string]$Kind)
    if($BodyLength -lt 0 -or $BodyLength -gt $Original.Length){throw 'Invalid body length.'}
    $position=0;$previousEnd=0
    foreach($span in @($Spans|Where-Object {$null -ne $_})){
        $start=[long]$span.Start;$end=$start+[long]$span.Length
        if($start -lt $previousEnd -or $end -lt $start -or $end -gt $Original.Length){throw 'Invalid official span.'}
        $previousEnd=$end
        $visibleStart=[int][Math]::Min([long]$BodyLength,$start)
        $visibleEnd=[int][Math]::Min([long]$BodyLength,$end)
        if($visibleStart -gt $position){
            [pscustomobject]@{text=$Original.Substring($position,$visibleStart-$position);changed=$false;tone='Equal'}
        }
        if($visibleEnd -gt $visibleStart){
            [pscustomobject]@{text=$Original.Substring($visibleStart,$visibleEnd-$visibleStart);changed=$true;tone=$Kind}
        }
        $position=$visibleEnd
    }
    if($position -lt $BodyLength){
        [pscustomobject]@{text=$Original.Substring($position,$BodyLength-$position);changed=$false;tone='Equal'}
    }
}
function ConvertTo-BcDiffDisplayRow($Row,[int]$Index){
    $value=[string]$row.Text
    $ending='None';$length=$value.Length
    if($value.EndsWith(([string][char]13+[char]10))){$ending='CRLF';$length-=2}
    elseif($value.EndsWith([string][char]10)){$ending='LF';$length--}
    elseif($value.EndsWith([string][char]13)){$ending='CR';$length--}
    $body=$value.Substring(0,$length)
    $spans=@($row.ChangedSpans|Where-Object {$null -ne $_})
    $segments=@(Get-BcDisplaySegments -Original $value -BodyLength $length -Spans $spans -Kind $row.Kind)
    [pscustomobject]@{index=$Index;kind=$row.Kind;lineA=$row.LineA;lineB=$row.LineB;
        text=$body;ending=$ending;original=$value;eolOnly=($row.EolOnly -eq $true);
        textA=$(if($row.Kind -cnotin @('Add','LiteralB')){$body});textB=$(if($row.Kind -cnotin @('Remove','LiteralA')){$body});
        endingA=$(if($row.Kind -cnotin @('Add','LiteralB')){$ending});endingB=$(if($row.Kind -cnotin @('Remove','LiteralA')){$ending});
        spans=$spans;segments=$segments;segmentsA=@(if($row.Kind -cnotin @('Add','LiteralB')){$segments});segmentsB=@(if($row.Kind -cnotin @('Remove','LiteralA')){$segments});alignedLine=$row.AlignedLine;inlineStatus=$row.InlineStatus}
}
function Get-BcDiffPresentationPage {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    $last=[Math]::Min($Rows.Count,$Offset+$Limit)
    $page=@(for($i=$Offset;$i -lt $last;$i++){
        ConvertTo-BcDiffDisplayRow $Rows[$i] $i
    })
    [pscustomobject]@{total=$Rows.Count;offset=$Offset;limit=$Limit;rows=$page}
}
# Presentation only: binary identity and internal member identity are distinct.
# Reconstruct the B inventory only from verified positional evidence, never from a source.
function Get-BcDefinitionNodesFromEvidence {
    param($Package,[ValidateSet('A','B')][string]$Side)
    if($null -eq $Package){return}
    $definition=$Package.('definition'+$Side)
    if($null -eq $definition.inventory -or $definition.inventory.status -cne 'ObservedLiteralInventory'){return}
    if($Side -ceq 'A' -or $Package.nodeInventoryPolicy -cne 'AWithOrdinalDeltaB'){
        foreach($node in @($definition.independentNodes|Where-Object {$null -ne $_})){$node}
        return
    }
    $map=[System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach($record in @($Package.definitionA.independentNodes|Where-Object {$null -ne $_})){$map.Add($record.position,$record.node)}
    foreach($delta in @($Package.xmlStructure.differences|Where-Object {$null -ne $_})){
        if($null -eq $delta.B){[void]$map.Remove($delta.position)}else{$map[$delta.position]=$delta.B}
    }
    if($map.Count -ne $definition.inventory.nodeCount){throw 'Inventário B não corresponde à contagem observada.'}
    [string[]]$keys=@($map.Keys);[Array]::Sort($keys,[StringComparer]::Ordinal)
    foreach($key in $keys){[pscustomobject]@{position=$key;node=$map[$key]}}
}
# Search only captured literal UUID occurrences; not a semantic resolver.
function Get-BcUuidEvidencePage {
    param($Package,[string]$Query='',[ValidateSet('Both','A','B')][string]$Side='Both',
          [ValidateSet('All','Unique','Missing','Ambiguous','Empty')][string]$Resolution='All',
          [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,$Session,[int]$Id)
    $rows=New-Object 'System.Collections.Generic.List[object]'
    $total=0
    foreach($current in @('A','B')){
        if($Side -cne 'Both' -and $Side -cne $current){continue}
        $inv=$Package.('definition'+$current).inventory
        if($null -eq $inv){continue}
        foreach($kind in @('uuidDeclarations','uuidReferences')){
            $deferred=$null
            if($inv.bcArraySegments){$deferred=$inv.bcArraySegments[$kind]}
            $unfiltered=$null -ne $deferred -and -not $Query -and $Resolution -ceq 'All'
            $skip=0;$take=[int]::MaxValue
            if($unfiltered){
                $skip=[Math]::Min($deferred.RowCount,[Math]::Max(0,$Offset-$total))
                $take=[Math]::Min($Limit-$rows.Count,$deferred.RowCount-$skip)
            }
            # Stream matching chunks into the bounded page. Only an unfiltered
            # indexed array can skip directly by ordinal.
            Get-BcEvidenceArrayItems $inv $kind $Session $Id -Skip $skip -Limit $take | ForEach-Object {
                $item=$_
                if($null -eq $item){return}
                if($Resolution -cne 'All' -and $item.resolution -cne $Resolution){return}
                if($Query){
                    $match=$false
                    foreach($field in @($item.value,$item.name,$item.position,$item.ownerPosition,$item.uniqueDeclarationPosition)){
                        if($null -ne $field -and ([string]$field).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){$match=$true;break}
                    }
                    if(-not $match){return}
                }
                if(($unfiltered -or $total -ge $Offset) -and $rows.Count -lt $Limit){
                    $rows.Add([pscustomobject]@{side=$current;kind=$item.kind;name=$item.name;value=$item.value;position=$item.position;ownerPosition=$item.ownerPosition;resolution=$item.resolution;declarationCount=$item.declarationCount;uniqueDeclarationPosition=$item.uniqueDeclarationPosition})
                }
                if(-not $unfiltered){$total++}
            }
            if($unfiltered){$total+=$deferred.RowCount}
        }
    }
    [pscustomobject]@{total=$total;offset=$Offset;rows=$rows.ToArray()}
}

function Get-BcNoTextDiffMessage {
    param($Detail)
    if($null -eq $Detail){return 'Selecione um arquivo para consultar a evidência.'}
    if($Detail.package){
        if($Detail.package.diffCoverage -ceq 'BinaryOnly'){return 'Conteúdo interno diferente, comprovado por tamanho/SHA-256. Os membros divergentes não possuem diff textual/estrutural suportado. Consulte ZIP; não é igualdade nem falha de integridade.'}
        if($Detail.package.diffCoverage -ceq 'PresenceOnly'){return 'Diferenças de presença nas entradas internas. Consulte ZIP para os membros exclusivos e as prévias textuais disponíveis.'}
        if($Detail.package.memberCoverage -cne 'VerifiedAllMembers' -and $Detail.package.status -cne 'ObservedInternalBytes'){
            return ('Análise interna incompleta. Ausência de diff não prova igualdade. Consulte Resumo e ZIP. Diagnóstico: '+$Detail.package.diagnostic)
        }
        if($Detail.package.packageCondition -ceq 'PackagingOnly' -and $Detail.package.status -ceq 'Partial'){
            return 'Entradas internas verificadas iguais, mas a análise complementar está incompleta. Consulte Resumo e os diagnósticos; não equivale a uma comparação integral.'
        }
        if($Detail.package.packageCondition -ceq 'PackagingOnly'){
            return 'Somente empacotamento: os ZIPs têm SHA-256 externos distintos, mas as entradas internas verificadas têm os mesmos caminhos, tamanhos e SHA-256. Não há diff textual. O tamanho externo igual não significa bytes idênticos. A causa exata da diferença de empacotamento não foi identificada.'
        }
        if($Detail.package.status -ceq 'Partial'){
            return ('Membros ZIP verificados, mas análise complementar incompleta. Diagnóstico: '+$Detail.package.diagnostic)
        }
        if($Detail.package.packageCondition -ceq 'InternalContentDifferent'){
            return 'Há diferenças nas entradas internas, mas não há linhas de diff textual disponíveis. Consulte ZIP para arquivos exclusivos, binários ou demais evidências, e Estrutura XML quando disponível.'
        }
    }
    if($Detail.exclusiveFile){
        $f=$Detail.exclusiveFile;$absent=if($f.side -ceq 'A'){'B'}else{'A'}
        if($f.preview.status -ceq 'Complete' -and $f.preview.lineCount -eq 0){return ('Arquivo existente e vazio em '+$f.side+'; arquivo inexistente em '+$absent+'.')}
        if($f.preview.status -ceq 'Unavailable'){return ('Arquivo somente em '+$f.side+'; arquivo inexistente em '+$absent+'. Prévia indisponível: '+$f.preview.diagnostic)}
        return ('Arquivo somente em '+$f.side+'; arquivo inexistente em '+$absent+'. Consulte Resumo para evidências disponíveis.')
    }
    if($Detail.file.BinaryStatus -ceq 'Equal'){
        if($Detail.file.ContentKind -ceq 'Zip'){return 'ZIPs com SHA-256 e tamanho iguais. A inspeção interna não foi repetida; não há diferença binária observada.'}
        return 'Arquivos com SHA-256 e tamanho iguais. Não há diferença binária observada.'
    }
    if($Detail.workbook){return ('Diferença binária observada. Consulte Planilhas: '+$Detail.workbook.status+' - '+$Detail.workbook.diagnostic)}
    if($Detail.file.BinaryStatus -ceq 'Different'){
        return 'Diferença binária observada. Não há linhas de diff textual disponíveis; consulte Resumo e, quando disponível, Estrutura XML.'
    }
    return 'Não há linhas de diff textual para esta evidência. Consulte Resumo.'
}
# Projection only; the official JSON retains each archive's own member paths.
# The separator is unambiguous: '>' is prohibited in a verified internal path.
function Get-BcPackageDisplayEntries($Package,[string]$Prefix='',$SegmentPath=$null){
    $ordinal=-1
    foreach($entry in $Package.entries){
        $ordinal++
        if($null -eq $entry){continue}
        $key=if($null -ne $SegmentPath){$SegmentPath+'/entries/'+$ordinal}else{$null}
        if($Prefix -or $null -ne $key){
            $display=$entry|Select-Object *
            if($Prefix){$display.path=$Prefix+' > '+$entry.path}
        }else{$display=$entry}
        if($null -ne $key){$display|Add-Member -NotePropertyName evidenceSegmentKey -NotePropertyValue $key -Force}
        $display
        if($null -ne $entry.nestedPackage){
            $nestedKey=if($null -ne $key){$key+'/nestedPackage'}else{$null}
            Get-BcPackageDisplayEntries $entry.nestedPackage $display.path $nestedKey
        }
    }
}
# A bounded page from the already captured, flattened member inventory.
function Get-BcPackageMemberPage {
    param([AllowEmptyCollection()][object[]]$Entries=@(),[string]$Query,
        [ValidateSet('','Equal','Different','OnlyA','OnlyB','ExceptEqual')][string]$Condition='',
        [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    $rows=[Collections.Generic.List[object]]::new();$total=0
    if(-not $Query -and -not $Condition){
        $total=$Entries.Count
        for($i=$Offset;$i -lt [Math]::Min($total,$Offset+$Limit);$i++){$rows.Add($Entries[$i])}
    }else{
        foreach($entry in $Entries){
            if($Condition -ceq 'ExceptEqual'){if($entry.condition -ceq 'Equal'){continue}}
            elseif($Condition -and $entry.condition -cne $Condition){continue}
            if($Query -and ([string]$entry.path).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -lt 0){continue}
            if($total -ge $Offset -and $rows.Count -lt $Limit){$rows.Add($entry)}
            $total++
        }
    }
    [pscustomobject]@{rows=$rows.ToArray();total=$total;offset=$Offset}
}
function Get-BcLiteralPreviewSections($Preview,[int]$Id,[string]$Label){
    if($null -eq $Preview -or $Preview.Policy -cne 'IndependentLiteralSidesNotAligned'){return}
    foreach($side in @('A','B')){
        $other=if($side -ceq 'A'){'B'}else{'A'}
        $evidence=$Preview.$side
        $idOffset=if($side -ceq 'A'){1}else{2}
        $suffix=if([string]$evidence.Text -ceq ''){' (arquivo vazio)'}else{''}
        [pscustomobject]@{id=(-2*$Id-$idOffset);label=($Label+' — original '+$side+$suffix+'; '+$other+' não exibido nesta seção, não ausente');status='LiteralPreview';inlineStatus='NotApplicable';rows=@([CentralBC.Comparator.ExactText]::ProjectLiteral([string]$evidence.Text,$side,[int]$Preview.MaxLines))}
    }
}
# Common WPF/HTML projection of verified unilateral raster captures.
function Get-BcImagePreviewSections($Detail,[object[]]$Entries){
    $f=$Detail.exclusiveFile
    if($f.imagePreview.status -ceq 'Captured'){
        [pscustomobject]@{label=$f.path;preview=$f.imagePreview;sha256=$f.sha256}
    }
    foreach($entry in $Entries){
        if($entry.imagePreview.status -cne 'Captured'){continue}
        [pscustomobject]@{label=$entry.path;preview=$entry.imagePreview;sha256=$(if($entry.imagePreview.side -ceq 'A'){$entry.sha256A}else{$entry.sha256B})}
    }
}
# Viewer-only source references. Offline export continues using captured
# PNG sections exclusively and never rereads source files.
function Get-BcViewerImageSections($View){
    foreach($section in @($View.imageSections)){if($null -ne $section){$section}}
    $d=$View.detail;$f=$d.file
    if($null -ne $f -and $f.ContentKind -ceq 'BinaryImage' -and $f.BinaryStatus -cin @('Equal','Different')){
        $sources=@{}
        foreach($side in @('A','B')){
            $entries=@($d.identity.$side)
            if($entries.Count -eq 1 -and $entries[0].Kind -ceq 'File'){
                $sources[$side]=[pscustomobject]@{path=$entries[0].RelativePath;size=$f.('Size'+$side);sha256=$f.('Sha256'+$side)}
            }
        }
        if($sources.Count -eq 2){[pscustomobject]@{label=$f.RelativePath;localSources=$sources}}
    }elseif($d.exclusiveFile -and $d.exclusiveFile.imagePreview.status -cne 'Captured' -and
        [CentralBC.Comparator.ContentPolicy]::IsBinaryImageCandidate($d.exclusiveFile.path) -and $d.exclusiveFile.sha256){
        $f=$d.exclusiveFile
        if($f.side -cin @('A','B')){[pscustomobject]@{label=$f.path;localSources=@{$f.side=[pscustomobject]@{path=$f.path;size=$f.size;sha256=$f.sha256}}}}
    }
}
function Get-BcVerifiedLocalImageBytes($Session,$Source,[string]$Side){
    Assert-BcReadablePresentationSession $Session
    if($Side -cnotin @('A','B') -or $null -eq $Source -or $Source.sha256 -cnotmatch '^[a-f0-9]{64}
function Get-BcPresentationEvidenceSegment {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][int]$Id,[Parameter(Mandatory)][string]$Key,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    Assert-BcReadablePresentationSession $Session
    if(-not $Session.store.HasSegment($Id,$Key)){return [pscustomobject]@{indexed=$false;key=$Key;value=$null}}
    $json=$Session.store.ReadSegment($Id,$Key,$CancellationToken)
    $CancellationToken.ThrowIfCancellationRequested()
    $value=ConvertFrom-Json -InputObject $json -ErrorAction Stop
    [pscustomobject]@{indexed=$true;key=$Key;value=$value}
}
# Presentation-only annotations on omitted arrays. The canonical record and
# the export projection never receive these properties.
function Add-BcSupplementaryArrayIndex($Session,[int]$Id,$Detail){
    foreach($key in $Session.store.SegmentKeys($Id)){
        if($key -cnotmatch '/(?:independentNodes|inventory/uuidDeclarations|inventory/uuidReferences|xmlStructure/differences|xmlComments/[AB]|history[AB]/records)$'){continue}
        $info=$Session.store.GetArraySegment($Id,$key)
        if($null -eq $info -or $info.RowCount -eq 0){continue}
        $parts=$key.TrimStart('/').Split('/')
        $owner=$Detail
        for($i=0;$i -lt $parts.Length-1;$i++){
            if($null -eq $owner){throw 'Indexed supplementary evidence parent missing.'}
            if($owner -is [array]){$owner=$owner[[int]$parts[$i]]}
            else{$owner=$owner.($parts[$i])}
        }
        if($null -eq $owner){throw 'Indexed supplementary evidence parent missing.'}
        $name=$parts[$parts.Length-1]
        if($null -eq $owner.PSObject.Properties[$name] -or @($owner.$name).Count -ne 0){throw 'Supplementary projection did not omit indexed array.'}
        if($null -eq $owner.PSObject.Properties['bcArraySegments']){$owner|Add-Member -NotePropertyName bcArraySegments -NotePropertyValue @{}}
        $owner.bcArraySegments[$name]=$info
    }
}
function Get-BcEvidenceArrayCount($Owner,[string]$Name,[switch]$NonNull){
    if($null -eq $Owner){return 0}
    $info=$null
    if($Owner.bcArraySegments){$info=$Owner.bcArraySegments[$Name]}
    if($null -ne $info){return [int]$info.RowCount}
    if($NonNull){return @($Owner.$Name|Where-Object {$null -ne $_}).Count}
    return @($Owner.$Name).Count
}
# Parse arrays in the same nested-object context as the canonical Pair.
# Windows PowerShell 5.1 has different top-level array pipeline/wrapper
# semantics; unwrapping after pipeline enumeration does not preserve shape.
function ConvertFrom-BcEvidenceArrayJson {
    param([Parameter(Mandatory)][string]$Json,[int]$ExpectedCount)
    $envelope=ConvertFrom-Json -InputObject ('{"items":'+$Json+'}') -ErrorAction Stop
    if($envelope.items -isnot [array] -or $envelope.items.Length -ne $ExpectedCount){throw 'Indexed evidence array cardinality mismatch.'}
    return ,@($envelope.items)
}
function Get-BcEvidenceArrayItems {
    param($Owner,[string]$Name,$Session,[int]$Id,[int]$Skip=0,[int]$Limit=[int]::MaxValue)
    if($null -eq $Owner -or $Limit -le 0){return}
    $info=$null
    if($Owner.bcArraySegments){$info=$Owner.bcArraySegments[$Name]}
    if($null -eq $info){
        $index=0;$emitted=0
        foreach($item in $Owner.$Name){
            if($index++ -lt $Skip){continue}
            if($emitted -ge $Limit){break}
            $item;$emitted++
        }
        return
    }
    if($null -eq $Session){throw 'Deferred evidence requires an authenticated session.'}
    Assert-BcReadablePresentationSession $Session
    $emitted=0
    for($chunk=[int][Math]::Floor($Skip/256.0);$chunk -lt $info.ChunkCount -and $emitted -lt $Limit;$chunk++){
        $json=$Session.store.ReadArrayChunk($Id,$info.Key,$chunk,[Threading.CancellationToken]::None)
        $expected=[Math]::Min(256,$info.RowCount-$chunk*256)
        $items=ConvertFrom-BcEvidenceArrayJson -Json $json -ExpectedCount $expected
        $json=$null
        $start=[Math]::Max(0,$Skip-$chunk*256)
        for($j=$start;$j -lt $items.Count -and $emitted -lt $Limit;$j++){
            $items[$j];$emitted++
        }
        $items=$null
    }
}
function Get-BcPresentationDetail {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][ValidateRange(1,1000000)][int]$Id,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None,[switch]$OmitRawJson,[switch]$LazyMemberDiff,[switch]$LazySupplementary)
    Assert-BcReadablePresentationSession $Session
    if($LazySupplementary){$LazyMemberDiff=$true}
    if($LazyMemberDiff -and -not $OmitRawJson){throw 'Selective detail requires omission of raw JSON.'}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $json=if($LazySupplementary){$Session.store.ReadDetailProjection($Id,$true,$CancellationToken)}elseif($LazyMemberDiff){$Session.store.ReadMemberDiffProjection($Id,$CancellationToken)}else{$Session.store.Read($Id,$CancellationToken)}
    $readMs=$clock.Elapsed.TotalMilliseconds;$rawChars=$json.Length
    $CancellationToken.ThrowIfCancellationRequested()
    $detail=ConvertFrom-Json -InputObject $json -ErrorAction Stop
    $parseEnd=$clock.Elapsed.TotalMilliseconds
    if($LazySupplementary){Add-BcSupplementaryArrayIndex $Session $Id $detail}
    # WPF can release the raw string as soon as it has parsed the verified record.
    # Its raw tab reads the same sealed record only on explicit access.
    if($OmitRawJson){$json=$null}
    $CancellationToken.ThrowIfCancellationRequested()
    # UI/export projection only: the canonical record retains optional ZIP
    # evidence under exclusiveFile, not a fabricated paired package.
    $packageKey='/package'
    if($null -eq $detail.package -and $detail.exclusiveFile.packagePreview){$detail.package=$detail.exclusiveFile.packagePreview;$packageKey='/exclusiveFile/packagePreview'}
    if($null -eq $detail.workbook -and $detail.exclusiveFile.workbookPreview){$detail.workbook=$detail.exclusiveFile.workbookPreview}
    $sections=New-Object 'System.Collections.Generic.List[object]'
    if($detail.file.LiteralPreview){foreach($section in @(Get-BcLiteralPreviewSections $detail.file.LiteralPreview 0 'Arquivo')){$sections.Add($section)}}
    elseif($null -ne $detail.file -and $null -ne $detail.file.Diff){
        $deferred=if($LazyMemberDiff){$Session.store.GetDiffSegment($Id,'/file/Diff/Rows')}else{$null}
        if($null -ne $deferred -and $deferred.RowCount -gt 0){
            $sections.Add([pscustomobject]@{id=0;label='Arquivo';status=$detail.file.Diff.Status;inlineStatus=$detail.file.Diff.InlineStatus;rows=$null;lazyKey=$deferred.Key;rowCount=$deferred.RowCount;indexedReviewable=$deferred.Reviewable})
        }else{
        $sections.Add([pscustomobject]@{id=0;label='Arquivo';status=$detail.file.Diff.Status;inlineStatus=$detail.file.Diff.InlineStatus;rows=@($detail.file.Diff.Rows)})
        }
    }
    if($detail.exclusiveFile.preview.status -ceq 'Complete'){
        $p=$detail.exclusiveFile.preview;$absent=if($p.side -ceq 'A'){'B'}else{'A'}
        $sections.Add([pscustomobject]@{id=0;label=('Arquivo somente '+$p.side+' — '+$absent+' inexistente');status='Complete';inlineStatus='NotApplicable';rows=@([CentralBC.Comparator.ExactText]::ProjectExclusive([string]$p.text,[string]$p.side,[int]$p.maxLines))})
    }
    $entries=if($LazyMemberDiff){,@(Get-BcPackageDisplayEntries $detail.package '' $packageKey)}else{,@(Get-BcPackageDisplayEntries $detail.package)}
    $entryNumber=0
    foreach($entry in $entries){
        $entryNumber++
        if($entry.literalPreview){foreach($section in @(Get-BcLiteralPreviewSections $entry.literalPreview $entryNumber $entry.path)){$sections.Add($section)}}
        elseif($null -ne $entry.diff){
            $deferred=if($LazyMemberDiff -and $entry.evidenceSegmentKey){$Session.store.GetDiffSegment($Id,($entry.evidenceSegmentKey+'/diff/rows'))}else{$null}
            if($null -ne $deferred -and $deferred.RowCount -gt 0){
                $sections.Add([pscustomobject]@{id=$entryNumber;label=$entry.path;status=$entry.diff.status;inlineStatus=$entry.diff.inlineStatus;rows=$null;lazyKey=$deferred.Key;rowCount=$deferred.RowCount;indexedReviewable=$deferred.Reviewable})
            }else{
                $sections.Add([pscustomobject]@{id=$entryNumber;label=$entry.path;status=$entry.diff.status;inlineStatus=$entry.diff.inlineStatus;rows=@($entry.diff.rows)})
            }
        }elseif($entry.preview.status -ceq 'Complete'){
            $p=$entry.preview;$absent=if($p.side -ceq 'A'){'B'}else{'A'}
            $sections.Add([pscustomobject]@{id=$entryNumber;label=($entry.path+' — somente '+$p.side+'; '+$absent+' inexistente');status='Complete';inlineStatus='NotApplicable';rows=@([CentralBC.Comparator.ExactText]::ProjectExclusive([string]$p.text,[string]$p.side,[int]$p.maxLines))})
        }
    }
    $overview=Get-BcEvidenceOverview $detail -ProjectedEntries $entries
    $view=[pscustomobject]@{id=$Id;sessionId=$Session.id;detail=$detail;json=$json;diffSections=$sections.ToArray();overview=$overview;imageSections=@(Get-BcImagePreviewSections $detail $overview.entries);noTextDiffMessage=(Get-BcNoTextDiffMessage $detail)}
    if($OmitRawJson){$view|Add-Member -NotePropertyName timings -NotePropertyValue ([pscustomobject]@{storeReadMs=$readMs;jsonParseMs=$parseEnd-$readMs;projectionMs=$clock.Elapsed.TotalMilliseconds-$parseEnd;rawUtf16Chars=$rawChars})}
    $view
}


# Hydrate only the active member's diff. Counts from the producer are checked
# before the UI can review or navigate the section.
function Get-BcDeferredMemberDiffRows {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][int]$Id,[Parameter(Mandatory)]$Section,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    Assert-BcReadablePresentationSession $Session
    if(-not $Section.lazyKey){return ,@($Section.rows)}
    $json=$Session.store.ReadSegment($Id,[string]$Section.lazyKey,$CancellationToken)
    $CancellationToken.ThrowIfCancellationRequested()
    $rows=ConvertFrom-BcEvidenceArrayJson -Json $json -ExpectedCount ([int]$Section.rowCount)
    $reviewable=$false
    foreach($line in $rows){if($null -ne $line -and $line.Kind -cne 'Equal'){$reviewable=$true;break}}
    if($reviewable -ne [bool]$Section.indexedReviewable){throw 'Deferred member reviewability mismatch.'}
    return ,$rows
}
# Direct member-diff paging with authenticated chunks and original indices.
function Get-BcDeferredDiffIndexInfo($Session,[int]$Id,$Section){
    if(-not $Section.lazyKey){return $null}
    Assert-BcReadablePresentationSession $Session
    $info=$Session.store.GetArraySegment($Id,[string]$Section.lazyKey)
    if($null -ne $info -and $info.RowCount -ne [int]$Section.rowCount){throw 'Deferred diff index cardinality mismatch.'}
    return $info
}
function Read-BcDeferredDiffChunk($Session,[int]$Id,$Info,[int]$Chunk,[Threading.CancellationToken]$Token){
    $Token.ThrowIfCancellationRequested()
    $json=$Session.store.ReadArrayChunk($Id,$Info.Key,$Chunk,$Token)
    $Token.ThrowIfCancellationRequested()
    return ,(ConvertFrom-BcEvidenceArrayJson -Json $json -ExpectedCount ([Math]::Min(256,$Info.RowCount-$Chunk*256)))
}
function Get-BcDeferredDiffPage {
    param($Session,[int]$Id,$Section,[ValidateRange(0,2000000)][int]$Offset=0,
        [ValidateRange(1,500)][int]$Limit=100,[Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $Token.ThrowIfCancellationRequested()
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info){throw 'Deferred diff has no paged index.'}
    $last=[Math]::Min($info.RowCount,$Offset+$Limit)
    $rows=[Collections.Generic.List[object]]::new()
    for($chunk=[int][Math]::Floor($Offset/256.0);$Offset -lt $last -and $chunk -lt $info.ChunkCount -and $chunk*256 -lt $last;$chunk++){
        $items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token
        for($i=[Math]::Max($Offset,$chunk*256);$i -lt [Math]::Min($last,($chunk+1)*256);$i++){
            $Token.ThrowIfCancellationRequested()
            $rows.Add((ConvertTo-BcDiffDisplayRow $items[$i-$chunk*256] $i))
        }
        $items=$null
    }
    [pscustomobject]@{total=$info.RowCount;offset=$Offset;limit=$Limit;rows=$rows.ToArray()}
}
# Build coordinate/flag arrays by reading authenticated chunks in order.
function New-BcDeferredDiffLayout {
    param($Session,[int]$Id,$Section,[switch]$Fold,[switch]$Split,
        [ValidateRange(0,100)][int]$Context=3,[Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info){throw 'Deferred diff has no paged index.'}
    $builder=[CentralBC.Comparator.DiffLayoutBuilder]::new($info.RowCount,[bool]$Fold,[bool]$Split,$Context)
    for($chunk=0;$chunk -lt $info.ChunkCount;$chunk++){
        $items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token
        foreach($row in $items){
            $Token.ThrowIfCancellationRequested()
            $builder.Add([string]$row.Kind,[int]$row.LineA,[int]$row.LineB,[int]$row.AlignedLine,($row.InlineStatus -ceq 'Complete'))
        }
        $items=$null;$row=$null
    }
    $builder.Finish()
}
function Get-BcDeferredProjectedDiffPage {
    param($Session,[int]$Id,$Section,[CentralBC.Comparator.DiffLayoutIndex]$Layout,
        [switch]$Split,[ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,
        [Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info -or $Layout.OriginalTotal -ne $info.RowCount){throw 'Deferred layout cardinality mismatch.'}
    $items=$null;$current=-1
    $rows=[Collections.Generic.List[object]]::new()
    $end=[Math]::Min($Layout.Count,$Offset+$Limit)
    for($i=$Offset;$i -lt $end;$i++){
        $Token.ThrowIfCancellationRequested()
        $entry=$Layout.Get($i)
        if($entry.kind -ceq 'Context'){
            $display=ConvertTo-BcContextDisplayRow $entry
        }else{
            $pair=[Collections.Generic.List[object]]::new()
            for($j=$entry.start;$j -lt $entry.start+$entry.count;$j++){
                $chunk=[int][Math]::Floor($j/256.0)
                if($chunk -ne $current){$items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token;$current=$chunk}
                $pair.Add((ConvertTo-BcDiffDisplayRow $items[$j-$chunk*256] $j))
            }
            if($entry.kind -ceq 'Aligned'){
                if(-not $Split){throw 'Aligned item in unified layout.'}
                $rows.Add((ConvertTo-BcAlignedDiffDisplayRow ($pair.ToArray()) $entry.start));continue
            }
            $display=$pair[0]
        }
        if($Split){$display=ConvertTo-BcSplitSingleDisplayRow $display}
        $rows.Add($display)
    }
    [pscustomobject]@{total=$Layout.Count;offset=$Offset;limit=$Limit;rows=$rows.ToArray();originalTotal=$info.RowCount}
}
function Find-BcDeferredDiffMatch {
    param($Session,[int]$Id,$Section,[ValidateRange(-1,2000000)][int]$Index=-1,
        [AllowEmptyString()][string]$Query='', [switch]$Change,[switch]$Previous,
        [Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $Token.ThrowIfCancellationRequested()
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info){throw 'Deferred diff has no paged index.'}
    if(-not $Change -and [string]::IsNullOrEmpty($Query)){return -1}
    $i=if($Previous){[Math]::Min($Index-1,$info.RowCount-1)}else{$Index+1}
    $step=if($Previous){-1}else{1}
    $current=-1;$items=$null
    while($i -ge 0 -and $i -lt $info.RowCount){
        $Token.ThrowIfCancellationRequested()
        $chunk=[int][Math]::Floor($i/256.0)
        if($chunk -ne $current){
            $items=$null
            $items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token
            $current=$chunk
        }
        $row=$items[$i-$chunk*256]
        if($Change){if($row.Kind -cne 'Equal'){return $i}}
        elseif(([string]$row.Text).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){return $i}
        $i+=$step
    }
    return -1
}
function Get-BcDirectoryPresentationPage {
    param([Parameter(Mandatory)]$Session,[string]$Directory='',
        [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    Assert-BcReadablePresentationSession $Session
    $rows=@($Session.store.DirectoryPage($Directory,$Offset,$Limit))
    [pscustomobject]@{sessionId=$Session.id;directory=$Directory;offset=$Offset;limit=$Limit;rows=$rows;total=$Session.store.DirectoryChildCount($Directory);
        counts=$Session.store.DirectoryCounts($Directory)}
}
function Get-BcNextDifference {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
        [ValidateRange(-1,2000000)][int]$Index=-1,[switch]$Previous)
    if($Previous){
        for($i=[Math]::Min($Index-1,$Rows.Count-1);$i -ge 0;$i--){if($Rows[$i].Kind -cne 'Equal'){return $i}}
    }else{
        for($i=$Index+1;$i -lt $Rows.Count;$i++){if($Rows[$i].Kind -cne 'Equal'){return $i}}
    }
    return -1
}


function Get-BcFolderPresentationPage {
    param([Parameter(Mandatory)]$Session,[string]$Directory='',
        [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    Assert-BcReadablePresentationSession $Session
    [pscustomobject]@{sessionId=$Session.id;directory=$Directory;offset=$Offset;limit=$Limit;
        total=$Session.store.DirectoryFolderCount($Directory);
        rows=@($Session.store.DirectoryFolderPage($Directory,$Offset,$Limit))}
}
function Get-BcEvidenceOverview {
    param([Parameter(Mandatory)]$Detail,[AllowEmptyCollection()][object[]]$ProjectedEntries)
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('Condição: '+(Get-BcFileConditionLabel $Detail.identity.Condition))
    if($null -ne $Detail.file){
        $file=$Detail.file
        $lines.Add('Caminho físico: '+$file.RelativePath)
        $lines.Add('Binário: '+(Get-BcFileConditionLabel $file.BinaryStatus)+' | Conteúdo: '+(Get-BcPresentationLabel $file.ContentKind)+' | Texto: '+(Get-BcPresentationLabel $file.TextStatus))
        $lines.Add('A bytes: '+$file.SizeA+' | SHA-256: '+$file.Sha256A)
        $lines.Add('B bytes: '+$file.SizeB+' | SHA-256: '+$file.Sha256B)
        if($file.FileReview){
            $lines.Add('Prioridade de revisão: '+(Get-BcPresentationLabel $file.FileReview))
            if($file.FileReview -ceq 'ReviewIdeal'){$lines.Add('Somente EOL: conteúdo, codificação e BOM preservados.')}
            else{$lines.Add('Diferença não comprovada como exclusivamente EOL.')}
        }
        if($file.EncodingA -or $file.EncodingB){
            $lines.Add('Codificação A: '+$file.EncodingA+' | BOM: '+$file.BomA)
            $lines.Add('Codificação B: '+$file.EncodingB+' | BOM: '+$file.BomB)
        }
        if($file.Diff){$lines.Add('Diff: '+(Get-BcPresentationLabel $file.Diff.Status)+' | Intralinha: '+(Get-BcInlinePresentationLabel $file.Diff.InlineStatus));if($file.Diff.InlineDiagnostic){$lines.Add($file.Diff.InlineDiagnostic)}}
        if($file.Diagnostic -and $null -eq $Detail.package){$lines.Add('Diagnóstico: '+$file.Diagnostic)}
    }
    if($null -ne $Detail.exclusiveFile){
        $f=$Detail.exclusiveFile
        $lines.Add('Lado exclusivo: '+$f.side+' | '+$f.path+' | '+$f.status)
        $lines.Add('Arquivo inexistente no lado '+$(if($f.side -ceq 'A'){'B'}else{'A'})+'.')
        if($f.preview){
            $lines.Add('Prévia textual: '+(Get-BcPresentationLabel $f.preview.status))
            if($f.preview.status -ceq 'Complete'){$lines.Add('Linhas: '+$f.preview.lineCount+' | Codificação: '+$f.preview.encoding+' | BOM: '+$f.preview.bom)}
            elseif($f.preview.diagnostic){$lines.Add('Limitação complementar: '+$f.preview.diagnostic)}
        }
        if($f.imagePreview){
            $p=$f.imagePreview
            if($p.status -ceq 'Captured'){$lines.Add('Prévia PNG capturada: '+$p.width+' × '+$p.height+' px; somente '+$f.side+'; não é comparação de pixels.')}
            else{$lines.Add('Prévia de imagem indisponível: '+$p.diagnostic)}
        }
        $lines.Add('Bytes: '+$f.size+' | SHA-256: '+$f.sha256)
    }
    if($null -ne $Detail.conflictFile){
        $f=$Detail.conflictFile
        $lines.Add('Conflito arquivo/diretório: arquivo no lado '+$f.side+'; outro lado é diretório.')
        $lines.Add('Bytes: '+$f.size+' | SHA-256: '+$f.sha256+' | '+$f.status)
    }
    if($null -ne $Detail.xmlStructure){
        $lines.Add('XML externo: '+$Detail.xmlStructure.status+' | Diferenças: '+(Get-BcEvidenceArrayCount $Detail.xmlStructure 'differences'))
        if($Detail.xmlStructure.doctypeIgnored){$lines.Add('DOCTYPE externo não resolvido; comparação estrutural sem validação DTD. Original preservado no diff.')}
    }
    if($Detail.workbook){$lines.Add('Excel: '+$Detail.workbook.status+' | Diferenças projetadas: '+@($Detail.workbook.rows).Count+' | '+$Detail.workbook.diagnostic)}
    $entries=@()
    if($null -ne $Detail.package){
        $package=$Detail.package
        $lines.Add('ZIP: '+(Get-BcPresentationLabel $package.packageCondition)+' | '+$package.status)
        $lines.Add('Cobertura dos membros: '+$package.memberCoverage)
        if($package.definitionReview){
            $lines.Add('Revisão da Definition: '+(Get-BcPresentationLabel $package.definitionReview.priority))
            foreach($trigger in @($package.definitionReview.triggers|Where-Object {$null -ne $_})){
                $lines.Add('Gatilho: '+$trigger.path+' | '+(Get-BcPresentationLabel $trigger.condition))
            }
            if($package.definitionReview.diagnostic){$lines.Add([string]$package.definitionReview.diagnostic)}
            $lines.Add('Consulte a aba ZIP para todos os membros divergentes, inclusive os que não definem a prioridade.')
        }
        if($package.packageKindA){$lines.Add('Estrutura ZIP A/B: '+(Get-BcPresentationLabel $package.packageKindA)+' / '+(Get-BcPresentationLabel $package.packageKindB));$lines.Add('Cobertura do diff interno: '+(Get-BcPresentationLabel $package.diffCoverage))}
        if($package.packageCondition -ceq 'PackagingOnly' -and $package.status -ceq 'ObservedInternalBytes'){
            $lines.Add((Get-BcNoTextDiffMessage $Detail))
        }
        foreach($side in @('A','B')){
            $definition=$package.('definition'+$side)
            if($null -ne $definition){
                $lines.Add('Definition '+$side+': '+$definition.status+' | Nome lógico: '+$definition.metadata.name+' | XML: '+$definition.entry)
                if($definition.metadata){$lines.Add('Tipo '+$side+': '+$definition.metadata.modelType+' | Subtipo: '+$definition.metadata.subModelType)}
                if($definition.inventory){
                    $inv=$definition.inventory
                    $lines.Add('Inventário XML '+$side+': '+$inv.status+' | Nós: '+$inv.nodeCount+' | Elementos: '+$inv.elementCount+' | Atributos: '+$inv.attributeCount)
                    $lines.Add('UUID '+$side+': '+(Get-BcEvidenceArrayCount $inv 'uuidDeclarations' -NonNull)+' declarações candidatas | '+(Get-BcEvidenceArrayCount $inv 'uuidReferences' -NonNull)+' referências candidatas')
                    if($inv.diagnostic){$lines.Add([string]$inv.diagnostic)}
                }
                if($definition.diagnostic){$lines.Add('Diagnóstico '+$side+': '+$definition.diagnostic)}
            }
        }
        if($package.xmlStructure){$lines.Add('XML principal: '+$package.xmlStructure.status+' | Diferenças estruturais XML: '+(Get-BcEvidenceArrayCount $package.xmlStructure 'differences'))}
        $entries=if($PSBoundParameters.ContainsKey('ProjectedEntries')){,@($ProjectedEntries)}else{,@(Get-BcPackageDisplayEntries $package)}
        $lines.Add('Entradas ZIP no nível externo: '+@($package.entries|Where-Object {$null -ne $_}).Count)
        $lines.Add('Entradas ZIP exibidas (todos os níveis observados): '+$entries.Count)
        if($package.nestedBudget){
            $budget=$package.nestedBudget
            $lines.Add(('Orçamento cumulativo ZIP: entradas A/B {0}/{1} de {2} por lado; bytes A/B {3}/{4} de {5} por lado; linhas reservadas {6}/{7}; profundidade máxima {8}' -f $budget.reservedEntriesA,$budget.reservedEntriesB,$budget.maxEntriesPerSide,$budget.reservedBytesA,$budget.reservedBytesB,$budget.maxExpandedBytesPerSide,$budget.retainedDiffRows,$budget.maxDiffRows,$budget.maxDepth))
        }
        $entryCounts=@{Equal=0;Different=0;OnlyA=0;OnlyB=0}
        foreach($entry in $entries){
            $kind=[string]$entry.condition
            if($kind -cin @('Equal','Different','OnlyA','OnlyB')){$entryCounts[$kind]++}
        }
        foreach($kind in @('Equal','Different','OnlyA','OnlyB')){
            $lines.Add('Entradas internas - '+(Get-BcPresentationLabel $kind)+': '+$entryCounts[$kind])
        }
        if($package.memberCoverage -cne 'VerifiedAllMembers' -and $package.status -cne 'ObservedInternalBytes'){$lines.Add('Contagens internas são observadas, não comprovam cobertura completa.')}
        elseif($package.status -ceq 'Partial'){$lines.Add('Membros verificados integralmente; análise complementar incompleta.')}
        $lines.Add('Conflitos arquivo/diretório internos: '+@($package.pathConflicts|Where-Object {$null -ne $_}).Count)
        foreach($conflict in @($package.pathConflicts|Where-Object {$null -ne $_}|Select-Object -First 20)){
            $lines.Add($conflict.path+' | A: '+$conflict.kindA+' | B: '+$conflict.kindB)
        }
        if($package.xmlStructure.xmlComments){$lines.Add('Comentários XML observados: A '+(Get-BcEvidenceArrayCount $package.xmlStructure.xmlComments 'A')+' | B '+(Get-BcEvidenceArrayCount $package.xmlStructure.xmlComments 'B'))}
        if($package.diagnostic){$lines.Add('Diagnóstico ZIP: '+$package.diagnostic)}
    }
    [pscustomobject]@{summary=($lines.ToArray() -join [Environment]::NewLine);entries=$entries}
}
# Human-readable view of confirmed history fields, no guessed prior values.
function Format-BcEntryEvidence {
    param([Parameter(Mandatory)]$Entry,$Session,[int]$Id)
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('Entrada: '+$Entry.path+' | '+(Get-BcPresentationLabel $Entry.condition)+' | '+(Get-BcPresentationLabel $Entry.role))
    $lines.Add('A bytes: '+$Entry.sizeA+' | SHA-256: '+$Entry.sha256A)
    $lines.Add('B bytes: '+$Entry.sizeB+' | SHA-256: '+$Entry.sha256B)
    if($Entry.crc32A -or $Entry.crc32B){$lines.Add('CRC-32 verificado A/B: '+$Entry.crc32A+' / '+$Entry.crc32B)}
    $lines.Add('Texto: '+(Get-BcPresentationLabel $Entry.textStatus))
    if($Entry.imagePreview){
        $p=$Entry.imagePreview
        if($p.status -ceq 'Captured'){$lines.Add('Prévia PNG: '+$p.width+' × '+$p.height+' px; somente '+$p.side+'. Consulte Imagem.')}
        else{$lines.Add('Prévia PNG indisponível: '+$p.diagnostic)}
    }
    if($Entry.preview){
        $lines.Add('Prévia unilateral '+$Entry.preview.side+': '+$Entry.preview.status)
        if($Entry.preview.status -ceq 'Complete'){$lines.Add('Linhas: '+$Entry.preview.lineCount+' | Codificação: '+$Entry.preview.encoding+' | BOM: '+$Entry.preview.bom)}
        elseif($Entry.preview.diagnostic){$lines.Add('Limitação complementar: '+$Entry.preview.diagnostic)}
    }
    if($Entry.nestedPackage){
        $nested=$Entry.nestedPackage
        $lines.Add('ZIP aninhado: '+(Get-BcPresentationLabel $nested.packageCondition)+' | '+(Get-BcPresentationLabel $nested.status)+' | '+(Get-BcPresentationLabel $nested.diffCoverage))
        if($nested.diagnostic){$lines.Add('Diagnóstico ZIP interno: '+$nested.diagnostic)}
        if($nested.definitionA -or $nested.definitionB){
            $lines.Add((Get-BcEvidenceOverview ([pscustomobject]@{package=$nested})).summary)
            if($nested.xmlStructure -or $nested.definitionA.inventory -or $nested.definitionB.inventory){$lines.Add((Format-BcXmlEvidence ([pscustomobject]@{package=$nested}) -Session $Session -Id $Id))}
        }
    }
    elseif($Entry.condition -ceq 'Different' -and $Entry.textStatus -ceq 'NotApplicableNestedZip'){$lines.Add('ZIP aninhado: tamanho e SHA-256 do membro verificados; conteúdo interno do ZIP aninhado não inspecionado.')}
    elseif($Entry.condition -ceq 'Different' -and -not $Entry.diff -and -not $Entry.xmlStructure -and -not $Entry.workbook -and $Entry.textStatus -clike 'NotApplicable*'){$lines.Add('Diferença binária interna comprovada; sem leitor de diff detalhado para este formato.')}
    foreach($side in @('A','B')){
        $history=$Entry.('history'+$side)
        if($null -eq $history){continue}
        $recordCount=Get-BcEvidenceArrayCount $history 'records' -NonNull
        $records=@(Get-BcEvidenceArrayItems $history 'records' $Session $Id -Limit 100 | Where-Object {$null -ne $_})
        if($history.status -ceq 'PartialKnownFields'){$lines.Add('Projeção semântica parcial; XML literal integral preservado no JSON, sem inferência de significado.')}
        $lines.Add('Histórico '+$side+': '+$history.status+' | Registros: '+$recordCount)
        if($history.diagnostic){$lines.Add([string]$history.diagnostic)}
        foreach($record in @($records|Select-Object -First 100)){
            $lines.Add(('#{0} | {1} | {2} | {3} | {4}/{5} | {6} | Novo valor: {7}' -f $record.index,$record.timestampLiteral,$record.user,$record.property,$record.parentName,$record.nodeName,$record.nodeType,$record.newValue))
        }
        if($recordCount -gt 100){$lines.Add('Resumo limitado aos primeiros 100 registros; consulte Evidência JSON para todos os campos capturados.')}
    }
    if($null -ne $Entry.xmlStructure){$lines.Add('XML: '+$Entry.xmlStructure.status+' | Diferenças: '+(Get-BcEvidenceArrayCount $Entry.xmlStructure 'differences'));if($Entry.xmlStructure.doctypeIgnored){$lines.Add('DOCTYPE externo não resolvido; comparação estrutural sem validação DTD. Original preservado no diff.')}}
    if($Session -and $Entry.evidenceSegmentKey){
        # This is a compact projection: deferred arrays are intentionally not
        # represented as empty canonical evidence in the displayed JSON.
        $lines.Add('--- Evidência estruturada da entrada (projeção; arrays com bcArraySegments são consultados sob demanda; conteúdo integral na Evidência JSON) ---')
        $lines.Add((ConvertTo-Json -InputObject (Get-BcEntryOverview $Entry) -Depth 100 -WarningAction Stop))
    }else{
        $lines.Add('--- Evidência estruturada da entrada ---')
        $lines.Add((ConvertTo-Json -InputObject (Get-BcEntryOverview $Entry) -Depth 100 -WarningAction Stop))
    }
    $lines.ToArray() -join [Environment]::NewLine
}
function Get-BcEntryOverview {
    param([Parameter(Mandatory)]$Entry)
    $Entry|Select-Object path,role,contentKind,condition,sizeA,sizeB,sha256A,sha256B,crc32A,crc32B,textStatus,
        xmlStructure,historyA,historyB,workbook
}


# Search is a projection of captured literal rows, never a second diff.
function Find-BcDiffLine {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyString()][string]$Query,
          [ValidateRange(-1,2000000)][int]$After=-1)
    if([string]::IsNullOrEmpty($Query)){return -1}
    for($i=$After+1;$i -lt $Rows.Count;$i++){
        if(([string]$Rows[$i].Text).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){return $i}
    }
    return -1
}


# A context projection contains original row indices; it never deletes evidence.
# Context folds only contiguous Equal rows outside the chosen radius.
function Get-BcDiffContextIndex {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [ValidateRange(0,100)][int]$Context=3)
    if($Rows.Count -ge 4096){
        # Member enumeration is bounded to the existing rows; native code projects
        # indices only. Fall back if the shape cannot preserve one kind per row.
        $kinds=@($Rows.Kind)
        if($kinds.Count -eq $Rows.Count){
            [CentralBC.Comparator.DiffContextProjection]::Build([string[]]$kinds,$Context)
            return
        }
    }
    $result=New-Object 'System.Collections.Generic.List[object]'
    $i=0
    while($i -lt $Rows.Count){
        if($Rows[$i].Kind -cne 'Equal'){
            $result.Add([pscustomobject]@{kind='Row';start=$i;count=1});$i++;continue
        }
        $start=$i
        while($i -lt $Rows.Count -and $Rows[$i].Kind -ceq 'Equal'){$i++}
        $end=$i
        $leading=if($start -gt 0){[Math]::Min($Context,$end-$start)}else{0}
        $trailing=if($end -lt $Rows.Count){[Math]::Min($Context,$end-$start-$leading)}else{0}
        for($j=$start;$j -lt $start+$leading;$j++){$result.Add([pscustomobject]@{kind='Row';start=$j;count=1})}
        $hidden=$end-$start-$leading-$trailing
        if($hidden -gt 0){$result.Add([pscustomobject]@{kind='Context';start=$start+$leading;count=$hidden})}
        for($j=$end-$trailing;$j -lt $end;$j++){$result.Add([pscustomobject]@{kind='Row';start=$j;count=1})}
    }
    $result.ToArray()
}
function ConvertTo-BcContextDisplayRow($item){
[pscustomobject]@{index=$item.start;kind='Context';hiddenCount=$item.count;original=$null;
                segments=@([pscustomobject]@{text=("$($item.count) linhas iguais ocultas — desmarque Recolher contexto para mostrar");tone='Equal';changed=$false});
                segmentsA=@([pscustomobject]@{text=("$($item.count) linhas iguais ocultas — desmarque Recolher contexto para mostrar");tone='Equal';changed=$false});segmentsB=@()}
}
function Get-BcDiffContextPage {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
          [ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    $end=[Math]::Min($Index.Count,$Offset+$Limit)
    $page=@(for($i=$Offset;$i -lt $end;$i++){
        $item=$Index[$i]
        if($item.kind -ceq 'Row'){
            ConvertTo-BcDiffDisplayRow $Rows[$item.start] $item.start
        }else{
            ConvertTo-BcContextDisplayRow $item
        }
    })
    [pscustomobject]@{total=$Index.Count;offset=$Offset;limit=$Limit;rows=$page;originalTotal=$Rows.Count}
}
function Get-BcCapturedLineForCopy {
    param([Parameter(Mandatory)]$Row)
    if($Row.kind -ceq 'Context' -or $null -eq $Row.original){throw 'Select a visible captured line.'}
    # Includes the original terminator; clipboard may normalize on paste.
    [string]$Row.original
}

# Split projection: collapse only adjacent, reciprocal, officially aligned rows.
# The unified edit script is unchanged and each original row remains addressable.
function Get-BcSplitIndex {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [AllowEmptyCollection()][object[]]$ContextIndex)
    $folded=$PSBoundParameters.ContainsKey('ContextIndex')
    $length=if($folded){$ContextIndex.Count}else{$Rows.Count}
    # Unfolded mode no longer materializes a second full array of one-row objects.
    for($i=0;$i -lt $length;$i++){
        $entry=if($folded){$ContextIndex[$i]}else{$null}
        $start=if($folded){$entry.start}else{$i}
        if((-not $folded -or $entry.kind -ceq 'Row') -and $i+1 -lt $length){
            $nextIsAdjacent= -not $folded -or ($ContextIndex[$i+1].kind -ceq 'Row' -and $ContextIndex[$i+1].start -eq $start+1)
            if($nextIsAdjacent){
                $x=$Rows[$start];$y=$Rows[$start+1]
                $a=if($x.Kind -ceq 'Remove'){$x}elseif($y.Kind -ceq 'Remove'){$y}
                $b=if($x.Kind -ceq 'Add'){$x}elseif($y.Kind -ceq 'Add'){$y}
                if($null -ne $a -and $null -ne $b -and $a.InlineStatus -ceq 'Complete' -and $b.InlineStatus -ceq 'Complete' -and
                   $null -ne $a.AlignedLine -and $null -ne $b.AlignedLine -and
                   $a.AlignedLine -eq $b.LineB -and $b.AlignedLine -eq $a.LineA){
                    [pscustomobject]@{kind='Aligned';start=$start;count=2}
                    $i++;continue
                }
            }
        }
        if($folded){$entry}else{[pscustomobject]@{kind='Row';start=$start;count=1}}
    }
}
function ConvertTo-BcAlignedDiffDisplayRow($pair,[int]$Index){
$a=if($pair[0].kind -ceq 'Remove'){$pair[0]}else{$pair[1]}
            $b=if($pair[0].kind -ceq 'Add'){$pair[0]}else{$pair[1]}
            [pscustomobject]@{kind='Aligned';index=$Index;lineA=$a.lineA;lineB=$b.lineB;
                textA=$a.textA;textB=$b.textB;endingA=$a.endingA;endingB=$b.endingB;
                segmentsA=$a.segmentsA;segmentsB=$b.segmentsB;originalA=$a.original;originalB=$b.original;
                eolOnly=($a.eolOnly -and $b.eolOnly);toneA=$(if($a.eolOnly -and $b.eolOnly){'Equal'}else{'Remove'});toneB=$(if($a.eolOnly -and $b.eolOnly){'Equal'}else{'Add'})}
}
function ConvertTo-BcSplitSingleDisplayRow($row){
$row|Add-Member -NotePropertyName toneA -NotePropertyValue $(if($row.kind -ceq 'Remove'){'Remove'}else{'Equal'})
            $row|Add-Member -NotePropertyName toneB -NotePropertyValue $(if($row.kind -ceq 'Add'){'Add'}else{'Equal'})
            $row
}
function Get-BcSplitPresentationPage {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
          [ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,
          [AllowEmptyCollection()][object[]]$ProjectedRows,[int]$ProjectedStart=0)
    $end=[Math]::Min($Index.Count,$Offset+$Limit)
    $reuse=$PSBoundParameters.ContainsKey('ProjectedRows')
    if($reuse -and $end -gt $Offset){
        $first=$Index[$Offset].start;$last=$Index[$end-1]
        if($ProjectedStart -ne $first -or $ProjectedRows.Count -ne ($last.start+$last.count-$first)){throw 'Invalid shared diff projection range.'}
    }
    $page=@(for($i=$Offset;$i -lt $end;$i++){
        $item=$Index[$i]
        if($item.kind -ceq 'Aligned'){
            $pair=if($reuse){$ProjectedRows[($item.start-$ProjectedStart)..($item.start-$ProjectedStart+1)]}else{
                ConvertTo-BcDiffDisplayRow $Rows[$item.start] $item.start
                ConvertTo-BcDiffDisplayRow $Rows[$item.start+1] ($item.start+1)
            }
            ConvertTo-BcAlignedDiffDisplayRow $pair $item.start
        }else{
            $row=if($reuse -and $item.kind -ceq 'Row'){
                $source=$ProjectedRows[$item.start-$ProjectedStart]
                if($source.index -ne $item.start){throw 'Shared diff row identity mismatch.'}
                $source.PSObject.Copy()
            }elseif($item.kind -ceq 'Row'){ConvertTo-BcDiffDisplayRow $Rows[$item.start] $item.start}else{(Get-BcDiffContextPage -Rows $Rows -Index @($item) -Limit 1).rows[0]}
            ConvertTo-BcSplitSingleDisplayRow $row
        }
    })
    [pscustomobject]@{total=$Index.Count;offset=$Offset;limit=$Limit;rows=$page;originalTotal=$Rows.Count}
}
function Get-BcSplitCapturedLineForCopy {
    param([Parameter(Mandatory)]$Row,[ValidateSet('A','B')][string]$Side)
    if($Row.kind -ceq 'Aligned'){
        if(-not $Side){throw 'Selecione a coluna A ou B para copiar a linha alinhada.'}
        return [string]$Row.('original'+$Side)
    }
    if(($Row.kind -cin @('Remove','LiteralA') -and $Side -ceq 'B') -or ($Row.kind -cin @('Add','LiteralB') -and $Side -ceq 'A')){
        throw 'A coluna selecionada não contém linha capturada.'
    }
    Get-BcCapturedLineForCopy $Row
}
# Binary search on the ordered, lossless projection (no diff recomputation).
function Find-BcProjectedIndex {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,[int]$OriginalIndex)
    $low=0;$high=$Index.Count-1
    while($low -le $high){
        $mid=$low+[int][Math]::Floor(($high-$low)/2)
        $item=$Index[$mid]
        if($OriginalIndex -lt $item.start){$high=$mid-1}
        elseif($OriginalIndex -ge $item.start+$item.count){$low=$mid+1}
        else{return $mid}
    }
    return -1
}
# Navigate visible changed items without visiting the same aligned row twice.
function Get-BcProjectedDifference {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
          [int]$OriginalIndex=-1,[switch]$Previous)
    if($Index.Count -eq 0){return -1}
    $current=Find-BcProjectedIndex -Index $Index -OriginalIndex $OriginalIndex
    if($Previous){
        for($i=$current-1;$i -ge 0;$i--){if($Index[$i].kind -cne 'Context' -and $Rows[$Index[$i].start].Kind -cne 'Equal'){return $Index[$i].start}}
    }else{
        for($i=$current+1;$i -lt $Index.Count;$i++){if($Index[$i].kind -cne 'Context' -and $Rows[$Index[$i].start].Kind -cne 'Equal'){return $Index[$i].start}}
    }
    return -1
}
function Format-BcXmlEvidence {
    param($Detail,$Session,[int]$Id)
    $structure=$Detail.xmlStructure
    if($null -eq $structure -and $null -ne $Detail.package){$structure=$Detail.package.xmlStructure}
    if($null -eq $structure -and $null -eq $Detail.package){return 'Nenhuma estrutura XML comparada nesta evidência.'}
    $lines=New-Object 'System.Collections.Generic.List[string]'
    if($null -eq $structure){$lines.Add('Sem comparação estrutural: XML principal ausente ou caminho interno distinto. Inventários independentes abaixo, quando disponíveis.')}
    $diffCount=Get-BcEvidenceArrayCount $structure 'differences' -NonNull
    $diff=@(Get-BcEvidenceArrayItems $structure 'differences' $Session $Id -Limit 100 | Where-Object {$null -ne $_})
    if($null -ne $structure){$lines.Add('XML: '+(Get-BcPresentationLabel $structure.status)+' | Alinhamento: '+$structure.alignment+' | Diferenças: '+$diffCount)}
    $lines.Add('Posição ordinal de filhos; não equivale a identidade por UUID.')
    if($structure.diagnostic){$lines.Add([string]$structure.diagnostic)}
    foreach($d in @($diff|Select-Object -First 100)){
        $lines.Add($d.position+' | '+$d.condition)
        foreach($side in @('A','B')){
            $node=$d.$side
            if($null -eq $node){$lines.Add($side+': [ausente]')}
            else{$lines.Add($side+': '+$node.nodeType+' | '+$node.name+' | namespace: '+$node.namespaceUri+' | valor: '+$node.value)}
        }
    }
    if($diffCount -gt 100){$lines.Add('Resumo: primeiros 100 itens. Evidência JSON contem todos os itens capturados.')}
    if($structure.xmlComments){
        foreach($side in @('A','B')){
            $commentCount=Get-BcEvidenceArrayCount $structure.xmlComments $side -NonNull
            $comments=@(Get-BcEvidenceArrayItems $structure.xmlComments $side $Session $Id -Limit 100 | Where-Object {$null -ne $_})
            $lines.Add('Comentários XML '+$side+': '+$commentCount)
            foreach($item in @($comments|Select-Object -First 100)){$lines.Add($item.position+' | '+$item.value)}
            if($commentCount -gt 100){$lines.Add('Resumo: primeiros 100 comentários; demais na evidência JSON.')}
        }
        $lines.Add([string]$structure.xmlComments.limitation)
    }
    if($Detail.package){
        foreach($side in @('A','B')){
            $definition=$Detail.package.('definition'+$side);$inv=$definition.inventory
            if($null -eq $inv){continue}
            $lines.Add('Inventário Definition '+$side+' | '+$definition.entry+' | Tipo: '+$definition.metadata.modelType+' | '+$inv.status)
            if($inv.diagnostic){$lines.Add([string]$inv.diagnostic);continue}
            foreach($kind in @('uuidDeclarations','uuidReferences')){
                $itemCount=Get-BcEvidenceArrayCount $inv $kind -NonNull
                $items=@(Get-BcEvidenceArrayItems $inv $kind $Session $Id -Limit 100 | Where-Object {$null -ne $_})
                $lines.Add($(if($kind -ceq 'uuidDeclarations'){'Declarações candidatas'}else{'Referências candidatas'})+': '+$itemCount)
                foreach($item in @($items|Select-Object -First 100)){
                    $lines.Add($item.position+' | '+$item.name+' | '+$item.value+' | '+$item.resolution+' ('+$item.declarationCount+')')
                }
                if($itemCount -gt 100){$lines.Add('Resumo dos primeiros 100; JSON contém todas as ocorrências capturadas.')}
            }
            if($side -ceq 'B' -and $Detail.package.nodeInventoryPolicy -ceq 'AWithOrdinalDeltaB'){
                $lines.Add('Inventário B integral reconstruível a partir dos nós A e diferenças posicionais verificadas; JSON contém a representação sem duplicação.')
            }
            if($null -ne $definition.independentNodes){
                $nodeCount=Get-BcEvidenceArrayCount $definition 'independentNodes'
                $nodes=@(Get-BcEvidenceArrayItems $definition 'independentNodes' $Session $Id -Limit 100)
                $lines.Add('Nós XML independentes '+$side+': '+$nodeCount)
                foreach($record in @($nodes|Select-Object -First 100)){
                    $node=$record.node
                    $lines.Add($record.position+' | '+$node.nodeType+' | '+$node.name+' | namespace: '+$node.namespaceUri+' | valor: '+$node.value)
                }
                if($nodeCount -gt 100){$lines.Add('Resumo dos primeiros 100 nós; JSON contém todos os nós capturados.')}
            }
            $lines.Add([string]$inv.limitation)
        }
    }
    $lines.ToArray() -join [Environment]::NewLine
}

function Get-BcWorkbookSections($Detail){
    if($Detail.workbook){[pscustomobject]@{label='Arquivo';evidence=$Detail.workbook}}
    foreach($entry in @(Get-BcPackageDisplayEntries $Detail.package|Where-Object {$null -ne $_.workbook})){[pscustomobject]@{label=$entry.path;evidence=$entry.workbook}}
}
function Get-BcWorkbookPropertyLabel([string]$Property){
    switch -CaseSensitive ($Property){
        'Formula' {'Fórmula (expressão)'}
        'FormulaTokensHex' {'Fórmula (tokens BIFF)'}
        'FormulaTokenLength' {'Comprimento dos tokens (BIFF)'}
        'FormulaFlags' {'Flags da fórmula (BIFF)'}
        'FormulaDerived' {'Expressão derivada'}
        'FormulaGroupAnchor' {'Âncora de grupo de fórmula'}
        'FormulaGroupStatus' {'Cobertura do grupo de fórmula'}
        'FormulaGroupRange' {'Intervalo de grupo (BIFF)'}
        'FormulaGroupKind' {'Tipo de grupo (BIFF)'}
        'FormulaGroupRecordStatus' {'Cobertura do registro de grupo (BIFF)'}
        'ArrayGroupAnchor' {'Âncora da matriz (OOXML)'}
        'ArrayGroupRange' {'Intervalo da matriz (OOXML)'}
        'ArrayGroupStatus' {'Cobertura da matriz (OOXML)'}
        'Value' {'Valor / cache'}
        'FormulaCacheKind' {'Tipo de cache'}
        'FormulaCacheRecordHex' {'Registro bruto do cache'}
        'SharedFormulaRecordHex' {'Grupo compartilhado (BIFF)'}
        'ArrayFormulaRecordHex' {'Grupo matricial (BIFF)'}
        'Part SHA-256' {'SHA-256 da parte'}
        'Type' {'Tipo de célula'}
        'StyleIndex' {'Índice de estilo'}
        'AppliedXfXml' {'Estilo XF literal'}
        'AppliedStyleReferences' {'Referências de estilo'}
        default{if($Property.StartsWith('Formula/@')){'Fórmula: '+$Property.Substring(9)}else{$Property}}
    }
}
function Format-BcWorkbookSide($Row,[string]$Side){
    $raw=$Row.$Side;$ctx=$Row.('formula'+$Side)
    # Field presence is defined by the evidence condition, not by host-specific
    # representation of JSON null. Context objects have explicit discriminators.
    if(($Side -ceq 'A' -and $Row.condition -ceq 'OnlyB') -or ($Side -ceq 'B' -and $Row.condition -ceq 'OnlyA')){$raw=$null}
    if($ctx.kind -cnotin @('OOXMLExpression','BIFF8Tokens','OOXMLArrayMember')){
        $literal=$Row.('literal'+$Side)
        if($literal.hasValue -is [bool]){
            $value=if(-not $literal.hasValue){'[não armazenado]'}elseif([string]::IsNullOrEmpty($literal.value)){'[vazio]'}else{[string]$literal.value}
            $lines=@('Fórmula: [ausente]',('Valor literal: '+$value))
            if($literal.type){$lines+=('Tipo de célula: '+$literal.type)}
            if($Row.property -cne 'Value'){$lines+=('Campo comparado: '+$(if($null -eq $raw){'[ausente]'}else{[string]$raw}))}
            return ($lines -join [Environment]::NewLine)
        }
        if($null -eq $raw){return '[ausente]'}
        if($Row.contentLabel){
            $value=if([string]::IsNullOrEmpty([string]$raw)){'[vazio]'}else{[string]$raw}
            if($Row.contentTypeA -cne $Row.contentTypeB){$value+=[Environment]::NewLine+'Tipo lógico: '+$Row.('contentType'+$Side)}
            return $value
        };return [string]$raw
    }
    $expr=if($ctx.kind -ceq 'BIFF8Tokens'){
        if($ctx.decodedExpression){'='+$ctx.decodedExpression+' [expressão derivada dos tokens; não é o texto original]'}
        else{'[expressão não reconstruída]'}
    }
        elseif([string]::IsNullOrEmpty($ctx.expression)){
            if($Row.contentLabel -and $ctx.decodedExpression){'='+$ctx.decodedExpression+' [derivada da âncora]'}else{'[sem expressão própria; ver atributos do grupo]'}
        }
        else{'='+$ctx.expression}
    $cache=if(-not $ctx.hasCache){'[não armazenado]'}elseif([string]::IsNullOrEmpty($ctx.cache)){'[vazio]'}else{[string]$ctx.cache}
    $lines=@(('Fórmula: '+$expr),('Valor em cache (sem recálculo): '+$cache))
    if($ctx.kind -ceq 'BIFF8Tokens'){
        $lines+=('Tokens BIFF (hex): '+$ctx.expression)
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupAnchor)){$lines+=('Âncora BIFF: '+$ctx.groupAnchor+' | Grupo: '+$ctx.formulaType+' | Intervalo: '+$ctx.range)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupStatus)){$lines+=('Cobertura do grupo: '+$ctx.groupStatus)}
    }
    if(-not [string]::IsNullOrEmpty([string]$ctx.cacheKind)){$lines+=('Tipo de cache: '+$ctx.cacheKind)}
    if($ctx.kind -cin @('OOXMLExpression','OOXMLArrayMember')){
        if($ctx.decodedExpression -and -not ($Row.contentLabel -and -not $ctx.expression)){$lines+=('Expressão derivada da âncora (não é o texto original): ='+$ctx.decodedExpression)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.formulaType)){$lines+=('Tipo de fórmula (atributo t): '+$ctx.formulaType)}
        if($null -ne $ctx.sharedIndex -and [string]$ctx.sharedIndex -cne ''){$lines+=('Grupo compartilhado (si): '+$ctx.sharedIndex)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.range)){$lines+=('Intervalo declarado (ref): '+$ctx.range)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupAnchor)){$lines+=('Âncora do grupo: '+$ctx.groupAnchor)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupStatus)){
            $groupLabel=switch -CaseSensitive ([string]$ctx.groupStatus){
                'ObservedAnchor' {'Âncora observada'}
                'ObservedArrayAnchor' {'Âncora matricial observada'}
                'ObservedArrayMember' {'Célula armazenada da matriz; sem fórmula própria'}
                'ArrayRangeNotEnumerated' {'Intervalo matricial excede orçamento de associação'}
                'DerivedLocalA1' {'Expressão local derivada'}
                'UnsupportedExpressionOrBounds' {'Expressão ou deslocamento não suportado'}
                'InvalidSharedIndex' {'Índice de grupo inválido'}
                'AmbiguousOrIncomplete' {'Grupo ambíguo ou incompleto'}
                default {'Não interpretado'}
            }
            $lines+=('Cobertura do grupo: '+$groupLabel)
        }
    }
    if($Row.property -cnotin @('Formula','FormulaTokensHex','Value')){$lines+=('Campo comparado: '+$(if($null -eq $raw){'[ausente]'}else{[string]$raw}))}
    return ($lines -join [Environment]::NewLine)
}
function Get-BcWorkbookTechnicalCategory([string]$Property){
    if($Property -cin @('StyleIndex','AppliedXfXml','AppliedStyleReferences','StyleXml','XF','Style')){return 'Style'}
    if($Property -cin @('Sheet','Order','Visibility','Merge','ColumnRange') -or $Property.StartsWith('Row/@',[StringComparison]::Ordinal) -or $Property.StartsWith('Column/@',[StringComparison]::Ordinal)){return 'Structure'}
    if($Property -cin @('Comment','CommentAuthor','ThreadedCommentsXml')){return 'Comments'}
    return 'Internal'
}
function Get-BcWorkbookCategoryChoices($Evidence,[string]$Sheet=''){
    $definitions=@(
        @{Key='Content';Label='Alterações de conteúdo'},@{Key='Values';Label='Valores'},@{Key='Formulas';Label='Fórmulas e referências'},@{Key='Cache';Label='Resultados em cache'},@{Key='Pending';Label='Pendências de interpretação'},
        @{Key='Style';Label='Formatação e estilos'},@{Key='Structure';Label='Estrutura da planilha'},@{Key='Comments';Label='Comentários'},@{Key='Internal';Label='Registros internos do Excel'},@{Key='All';Label='Todas as diferenças técnicas'}
    )
    $counts=@{}
    foreach($choice in $definitions){$counts[$choice.Key]=0}
    foreach($row in $Evidence.rows){if($null -eq $row -or ($Sheet -and $row.sheet -cne $Sheet)){continue};$counts['All']++;$counts[(Get-BcWorkbookTechnicalCategory $row.property)]++}
    foreach($row in $Evidence.contentRows){
        if($null -eq $row -or ($Sheet -and $row.sheet -cne $Sheet)){continue}
        foreach($category in $row.categories){$counts[$category]++}
    }
    foreach($choice in $definitions){
        if($choice.Key -cin @('Content','Values','Formulas','Cache','Pending') -and $Evidence.contentStatus -cne 'Observed'){[pscustomobject]@{Key=$choice.Key;Label=$choice.Label+' (indisponível)';Count=$null};continue}
        [pscustomobject]@{Key=$choice.Key;Label=$choice.Label+' ('+$counts[$choice.Key]+')';Count=$counts[$choice.Key]}
    }
}
function Get-BcWorkbookContentDisplay($Row,[string]$Side,[string]$Display){
    $segments=@();$details=$Display
    if($Row.inline.status -ceq 'Complete' -and $Row.inlineKind -ceq 'Value'){
        $value=[string]$Row.$Side
        if($value.Length){
            $segments=@(Get-BcDisplaySegments -Original $value -BodyLength $value.Length -Spans $Row.inline.$Side -Kind $(if($Side -ceq 'A'){'Remove'}else{'Add'}))
            $details=if($Row.contentTypeA -cne $Row.contentTypeB){'Tipo lógico: '+$Row.('contentType'+$Side)}else{''}
        }
    }elseif($Row.inline.status -ceq 'Complete'){
        $expr=[string]$Row.$Side
        if($expr){
            $segments=@([pscustomobject]@{text='Fórmula: =';changed=$false;tone='Equal'})+@(Get-BcDisplaySegments -Original $expr -BodyLength $expr.Length -Spans $Row.inline.$Side -Kind $(if($Side -ceq 'A'){'Remove'}else{'Add'}))
            $ctx=$Row.('formula'+$Side)
            $origin=if($ctx.kind -ceq 'BIFF8Tokens'){'Derivada dos tokens BIFF'}elseif(-not $ctx.expression -and $ctx.decodedExpression){'Derivada da âncora compartilhada'}else{'Expressão literal armazenada'}
            $lineEnd=$Display.IndexOf([Environment]::NewLine,[StringComparison]::Ordinal)
            $details='Origem: '+$origin
            if($lineEnd -ge 0){$details+=$Display.Substring($lineEnd)}
        }
    }elseif($Row.inline.status -ceq 'Limited'){$details+=[Environment]::NewLine+$(if($Row.inlineKind -ceq 'Value'){'Realce intralinha indisponível; valor integral preservado.'}else{'Realce intralinha indisponível; expressão integral preservada.'})}
    [pscustomobject]@{segments=$segments;details=$details}
}
function ConvertTo-BcWorkbookDisplayRow($row){
    $a=Format-BcWorkbookSide $row A;$b=Format-BcWorkbookSide $row B
    $fa=Get-BcWorkbookContentDisplay $row A $a;$fb=Get-BcWorkbookContentDisplay $row B $b
    [pscustomobject]@{sheet=$row.sheet;cell=$row.cell;property=$row.property;propertyLabel=$(if($row.contentLabel){$row.contentLabel}else{Get-BcWorkbookPropertyLabel $row.property});condition=$row.condition;conditionLabel=(Get-BcPresentationLabel $row.condition);A=$row.A;B=$row.B;displayA=$a;displayB=$b;formulaSegmentsA=$fa.segments;formulaSegmentsB=$fb.segments;displayDetailA=$fa.details;displayDetailB=$fb.details;categories=$row.categories}
}
function Get-BcWorkbookPage {
    param($Evidence,[string]$Sheet,[string]$Query,[int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,[ValidateSet('','Different','OnlyA','OnlyB','Inconclusive')][string]$Condition='',[ValidateSet('All','Content','Values','Formulas','Cache','Pending','Style','Structure','Comments','Internal')][string]$Category='All',[switch]$ExactCell)
    $rows=New-Object 'System.Collections.Generic.List[object]';$total=0
    $projected=$Category -cin @('Content','Values','Formulas','Cache','Pending')
    $source=if($projected){,$Evidence.contentRows}else{,$Evidence.rows}
    # The official workbook rows are dense. Unfiltered export can index a page
    # directly rather than scan the entire workbook again for every HTML page.
    if($Category -ceq 'All' -and -not $Sheet -and -not $Query -and -not $Condition){
        if($null -eq $source){$source=@()}
        $total=$source.Count
        for($i=$Offset;$i -lt [Math]::Min($total,$Offset+$Limit);$i++){
            $rows.Add((ConvertTo-BcWorkbookDisplayRow $source[$i]))
        }
        return [pscustomobject]@{rows=$rows.ToArray();total=$total;offset=$Offset}
    }
    foreach($row in $source){
        if($null -eq $row){continue}
        if($projected){if($row.categories -cnotcontains $Category){continue}}
        elseif($Category -cne 'All' -and (Get-BcWorkbookTechnicalCategory $row.property) -cne $Category){continue}
        if($Sheet -and $row.sheet -cne $Sheet){continue}
        if($Condition -and $row.condition -cne $Condition){continue}
        if($Query -and $ExactCell){if($row.cell -ine $Query.Replace('$','')){continue}}
        elseif($Query){
            $match=$false
            foreach($field in @($row.cell,$row.property,$row.A,$row.B,$row.formulaA.expression,$row.formulaB.expression,$row.formulaA.cache,$row.formulaB.cache,$row.formulaA.decodedExpression,$row.formulaB.decodedExpression,$row.literalA.value,$row.literalB.value)){
                if($null -ne $field -and ([string]$field).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){$match=$true;break}
            }
            if(-not $match){continue}
        }
        if($total -ge $Offset -and $rows.Count -lt $Limit){
            $rows.Add((ConvertTo-BcWorkbookDisplayRow $row))
        }
        $total++
    }
    [pscustomobject]@{rows=$rows.ToArray();total=$total;offset=$Offset}
}


# Consolidate compact diagnostic rows from the retained session, not source files or JSON payloads.
function Get-BcIncompleteSummary {
    param([Parameter(Mandatory)]$Session)
    Assert-BcReadablePresentationSession $Session
    $labels=[ordered]@{MaxCaptureBytes='Captura do arquivo';MaxZipEntries='Quantidade de membros ZIP';MaxZipEntryBytes='Tamanho de membro ZIP';MaxZipTotalBytes='Expansão acumulada ZIP';MaxNestedZipDepth='Profundidade de ZIP interno';MaxXmlBytes='Tamanho XML';MaxXmlCharacters='Caracteres XML';MaxHistoryXmlCharacters='Caracteres do histórico (leitura sequencial)';MaxXmlNodes='Nós XML';MaxCompactXmlEvidenceBytes='Orçamento de evidência XML compacta';ProcessMemoryExhausted='Memória do processo esgotada';MaxHistoryRecords='Registros de histórico';MaxPackageRows='Linhas de evidência';MaxLines='Linhas de texto';MaxCells='Complexidade do diff textual';ZipIntegrity='Integridade ZIP não comprovada';ZipUnsupported='Formato ZIP não suportado ou rejeitado';TextEncoding='Codificação ou caracteres textuais';XmlDepth='Profundidade XML: proteção fixa';XmlDtd='DTD bloqueado por segurança';SourceConsistency='Consistência da origem';SourceRead='Leitura da origem';XmlSyntax='Sintaxe XML';Unclassified='Causa sem limite comprovado'}
    $bounds=Get-BcPackageLimitBounds
    $bounds.MaxCaptureBytes=268435456;$bounds.MaxLines=1000000;$bounds.MaxCells=32000000
    $parameters=$Session.initial.parameters
    $all=@($Session.incompleteCauseRows | Where-Object {$_})
    $groups=@(foreach($group in @($all|Group-Object Cause)){
        $key=[string]$group.Name
        $effective=$null;$ceiling=$null;$suggested='Não determinado';$configurable='Não comprovado'
        $values=@($group.Group|Where-Object {$null -ne $_.Observed})
        $maxObserved=$null;$lower=$false
        if($values.Count){
            $maxObserved=($values|Measure-Object Observed -Maximum).Maximum
            $lower=@($values|Where-Object {$_.Observed -eq $maxObserved -and $_.LowerBound}).Count -gt 0
        }
        if($key -ceq 'ProcessMemoryExhausted'){$configurable='Não por estes limites';$suggested='Reexecutar em processo novo; reduzir concorrência; verificar memória e evidência'}
        if($key -ceq 'MaxCompactXmlEvidenceBytes'){$configurable='Proteção arquitetural';$suggested='Consultar cardinalidade e memória; não elevar indiscriminadamente'}
        if($key -in @('ZipIntegrity','ZipUnsupported','TextEncoding','XmlDepth','XmlDtd','SourceConsistency','SourceRead','XmlSyntax')){$configurable='Não por estes limites';$suggested='Inspecionar evidência original'}
        if($bounds.ContainsKey($key)){
            $ceiling=[long]$bounds[$key]
            if($key -in @('MaxCaptureBytes','MaxLines','MaxCells')){$effective=$parameters.$key}
            else{$effective=$parameters.packageLimits.$key}
            if($null -ne $effective){
                if($effective -ge $ceiling -or ($null -ne $maxObserved -and $maxObserved -gt $ceiling)){
                    $suggested=if($key -ceq 'MaxCells'){'Otimizar motor; consultar perfil de alinhamento'}elseif($key -cin @('MaxLines','MaxXmlNodes','MaxPackageRows')){'Rever representação/paginação; consultar cardinalidade'}else{'Teto atingido ou insuficiente'}
                    $configurable='Sem margem suficiente'
                }else{
                    $candidate=[long][Math]::Min([double]$ceiling,[Math]::Max([double]$effective*1.5,[double]$maxObserved))
                    $suggested=[string]$candidate
                    if($key -ceq 'MaxZipEntryBytes' -and $candidate -gt $parameters.packageLimits.MaxZipTotalBytes){$suggested+='; elevar MaxZipTotalBytes também'}
                    $configurable='Possível; validar'
                    if($key -ceq 'MaxCells'){$suggested+=' (não garante alinhamento)'}
                    if($key -cin @('MaxLines','MaxXmlNodes','MaxPackageRows')){$suggested+=' (validar memória e evidência)'}
                }
            }
        }
        [pscustomobject]@{Cause=$key;Label=$labels[$key];Files=$group.Count;Parameter=$(if($bounds.ContainsKey($key)){$key}else{'—'});Effective=$(if($null -ne $effective){[string]$effective}else{'—'});Observed=$(if($null -ne $maxObserved){$(if($lower){'≥ '})+[string]$maxObserved}else{'—'});Suggested=$suggested;Configurable=$configurable;Rows=@($group.Group)}
    })
    [pscustomobject]@{UniqueFiles=[int]$Session.incompleteCount;Occurrences=$all.Count;Groups=@($groups|Sort-Object @{Expression='Files';Descending=$true},Cause)}
}

# Explicit technical log for a stable or retained diagnostic session, never a certified comparison or full source payload.
function Export-BcIncompleteDiagnosticLog {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][string]$Directory,$PresentationMetrics)
    Assert-BcReadablePresentationSession $Session
    $summary=Get-BcIncompleteSummary $Session
    $staging=[CentralBC.Comparator.TemporaryWorkspace]::Open($Session.initial.rootA,$Session.initial.rootB,$Directory,$Session.initial.rootIdentityA,$Session.initial.rootIdentityB)
    $writer=$null
    try{
        $writer=[IO.StreamWriter]::new($staging,[Text.UTF8Encoding]::new($true,$true),65536,$true)
        $writer.WriteLine('Central BC | Log técnico de execução | NÃO certifica comparação')
        $writer.WriteLine('Sessão: '+$Session.id+' | UTC: '+[DateTime]::UtcNow.ToString('o'))
        $writer.WriteLine('Contém caminhos relativos e mensagens técnicas; revisar antes de compartilhar.')
        $writer.WriteLine('Runtime: '+(ConvertTo-Json -InputObject $Session.initial.runtimeIdentity -Compress -Depth 10))
        $writer.WriteLine('Host: '+$Session.initial.hostVersion+' | SO: '+[Environment]::OSVersion.VersionString+' | processo 64 bits: '+[Environment]::Is64BitProcess)
        $writer.WriteLine('Estado: '+$Session.status+' | início UTC: '+$Session.initial.startedUtc+' | conclusão UTC: '+$Session.final.finishedUtc)
        $writer.WriteLine('CPU lógica: '+$Session.initial.processorCount+' | memória física disponível no início (bytes; -1 indisponível): '+$Session.initial.availablePhysicalBytes)
        $writer.WriteLine('Itens analisados: '+$Session.observedCount+' | pares revalidados: '+$Session.final.revalidatedPairs+' | arquivos revalidados: '+$Session.final.revalidatedFiles)
        $writer.WriteLine('Contagens: '+(ConvertTo-Json -InputObject $Session.counts -Compress -Depth 4))
        $writer.WriteLine('Limites efetivos: '+(ConvertTo-Json -InputObject $Session.initial.parameters -Compress -Depth 10))
        $writer.WriteLine('Armazenamento: '+$Session.storageMode+' | bytes físicos: '+$Session.payloadBytes+' | bytes lógicos: '+$Session.logicalPayloadBytes+' | quota: '+$Session.maxEvidenceBytes)
        $writer.WriteLine('Workers iniciais: '+$Session.initial.initialWorkerLimit+' | serialização em worker: '+$Session.initial.serializationInWorker)
        $writer.WriteLine('Tempos: '+(ConvertTo-Json -InputObject $Session.final.timings -Compress -Depth 10))
        if($null -ne $PresentationMetrics){$writer.WriteLine('Consulta WPF (tempos de eventos, sem nomes ou conteúdo): '+(ConvertTo-Json -InputObject $PresentationMetrics -Compress -Depth 5))}
        $writer.WriteLine('Arquivos incompletos: '+$summary.UniqueFiles+' | ocorrências: '+$summary.Occurrences)
        $writer.WriteLine('=== Causas consolidadas ===')
        foreach($group in $summary.Groups){$writer.WriteLine((ConvertTo-Json -InputObject ($group|Select-Object Cause,Files,Parameter,Effective,Observed,Suggested,Configurable) -Compress -Depth 4))}
        $writer.WriteLine('=== Diagnósticos por arquivo, sem diff ou conteúdo integral ===')
        foreach($issue in @($Session.allIncompleteDiagnostics|Where-Object {$_})){
            $writer.WriteLine((ConvertTo-Json -InputObject $issue -Compress -Depth 12))
        }
        $notices=@($Session.supplementaryDiagnostics|Where-Object {$_})
        $writer.WriteLine('=== Limitações complementares e avisos (não são incompletudes): '+$notices.Count+' ===')
        foreach($notice in $notices){$writer.WriteLine((ConvertTo-Json -InputObject $notice -Compress -Depth 4))}
        $writer.Flush();$writer.Dispose();$writer=$null
        [CentralBC.Comparator.TemporaryWorkspace]::PublishDiagnosticLog($staging,$Session.initial.rootA,$Session.initial.rootIdentityA,$Session.initial.rootB,$Session.initial.rootIdentityB,$Directory,[Threading.CancellationToken]::None)
    }finally{if($writer){$writer.Dispose()};$staging.Dispose()}
}
 -or
       -not [CentralBC.Comparator.ContentPolicy]::IsBinaryImageCandidate([string]$Source.path)){throw 'Referência de imagem não verificada.'}
    $ext=[IO.Path]::GetExtension([string]$Source.path)
    if($ext -inotmatch '^\.(png|jpg|jpeg|jpe|jfif|gif|bmp|tif|tiff|ico)
function Get-BcPresentationEvidenceSegment {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][int]$Id,[Parameter(Mandatory)][string]$Key,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    Assert-BcReadablePresentationSession $Session
    if(-not $Session.store.HasSegment($Id,$Key)){return [pscustomobject]@{indexed=$false;key=$Key;value=$null}}
    $json=$Session.store.ReadSegment($Id,$Key,$CancellationToken)
    $CancellationToken.ThrowIfCancellationRequested()
    $value=ConvertFrom-Json -InputObject $json -ErrorAction Stop
    [pscustomobject]@{indexed=$true;key=$Key;value=$value}
}
# Presentation-only annotations on omitted arrays. The canonical record and
# the export projection never receive these properties.
function Add-BcSupplementaryArrayIndex($Session,[int]$Id,$Detail){
    foreach($key in $Session.store.SegmentKeys($Id)){
        if($key -cnotmatch '/(?:independentNodes|inventory/uuidDeclarations|inventory/uuidReferences|xmlStructure/differences|xmlComments/[AB]|history[AB]/records)$'){continue}
        $info=$Session.store.GetArraySegment($Id,$key)
        if($null -eq $info -or $info.RowCount -eq 0){continue}
        $parts=$key.TrimStart('/').Split('/')
        $owner=$Detail
        for($i=0;$i -lt $parts.Length-1;$i++){
            if($null -eq $owner){throw 'Indexed supplementary evidence parent missing.'}
            if($owner -is [array]){$owner=$owner[[int]$parts[$i]]}
            else{$owner=$owner.($parts[$i])}
        }
        if($null -eq $owner){throw 'Indexed supplementary evidence parent missing.'}
        $name=$parts[$parts.Length-1]
        if($null -eq $owner.PSObject.Properties[$name] -or @($owner.$name).Count -ne 0){throw 'Supplementary projection did not omit indexed array.'}
        if($null -eq $owner.PSObject.Properties['bcArraySegments']){$owner|Add-Member -NotePropertyName bcArraySegments -NotePropertyValue @{}}
        $owner.bcArraySegments[$name]=$info
    }
}
function Get-BcEvidenceArrayCount($Owner,[string]$Name,[switch]$NonNull){
    if($null -eq $Owner){return 0}
    $info=$null
    if($Owner.bcArraySegments){$info=$Owner.bcArraySegments[$Name]}
    if($null -ne $info){return [int]$info.RowCount}
    if($NonNull){return @($Owner.$Name|Where-Object {$null -ne $_}).Count}
    return @($Owner.$Name).Count
}
# Parse arrays in the same nested-object context as the canonical Pair.
# Windows PowerShell 5.1 has different top-level array pipeline/wrapper
# semantics; unwrapping after pipeline enumeration does not preserve shape.
function ConvertFrom-BcEvidenceArrayJson {
    param([Parameter(Mandatory)][string]$Json,[int]$ExpectedCount)
    $envelope=ConvertFrom-Json -InputObject ('{"items":'+$Json+'}') -ErrorAction Stop
    if($envelope.items -isnot [array] -or $envelope.items.Length -ne $ExpectedCount){throw 'Indexed evidence array cardinality mismatch.'}
    return ,@($envelope.items)
}
function Get-BcEvidenceArrayItems {
    param($Owner,[string]$Name,$Session,[int]$Id,[int]$Skip=0,[int]$Limit=[int]::MaxValue)
    if($null -eq $Owner -or $Limit -le 0){return}
    $info=$null
    if($Owner.bcArraySegments){$info=$Owner.bcArraySegments[$Name]}
    if($null -eq $info){
        $index=0;$emitted=0
        foreach($item in $Owner.$Name){
            if($index++ -lt $Skip){continue}
            if($emitted -ge $Limit){break}
            $item;$emitted++
        }
        return
    }
    if($null -eq $Session){throw 'Deferred evidence requires an authenticated session.'}
    Assert-BcReadablePresentationSession $Session
    $emitted=0
    for($chunk=[int][Math]::Floor($Skip/256.0);$chunk -lt $info.ChunkCount -and $emitted -lt $Limit;$chunk++){
        $json=$Session.store.ReadArrayChunk($Id,$info.Key,$chunk,[Threading.CancellationToken]::None)
        $expected=[Math]::Min(256,$info.RowCount-$chunk*256)
        $items=ConvertFrom-BcEvidenceArrayJson -Json $json -ExpectedCount $expected
        $json=$null
        $start=[Math]::Max(0,$Skip-$chunk*256)
        for($j=$start;$j -lt $items.Count -and $emitted -lt $Limit;$j++){
            $items[$j];$emitted++
        }
        $items=$null
    }
}
function Get-BcPresentationDetail {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][ValidateRange(1,1000000)][int]$Id,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None,[switch]$OmitRawJson,[switch]$LazyMemberDiff,[switch]$LazySupplementary)
    Assert-BcReadablePresentationSession $Session
    if($LazySupplementary){$LazyMemberDiff=$true}
    if($LazyMemberDiff -and -not $OmitRawJson){throw 'Selective detail requires omission of raw JSON.'}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $json=if($LazySupplementary){$Session.store.ReadDetailProjection($Id,$true,$CancellationToken)}elseif($LazyMemberDiff){$Session.store.ReadMemberDiffProjection($Id,$CancellationToken)}else{$Session.store.Read($Id,$CancellationToken)}
    $readMs=$clock.Elapsed.TotalMilliseconds;$rawChars=$json.Length
    $CancellationToken.ThrowIfCancellationRequested()
    $detail=ConvertFrom-Json -InputObject $json -ErrorAction Stop
    $parseEnd=$clock.Elapsed.TotalMilliseconds
    if($LazySupplementary){Add-BcSupplementaryArrayIndex $Session $Id $detail}
    # WPF can release the raw string as soon as it has parsed the verified record.
    # Its raw tab reads the same sealed record only on explicit access.
    if($OmitRawJson){$json=$null}
    $CancellationToken.ThrowIfCancellationRequested()
    # UI/export projection only: the canonical record retains optional ZIP
    # evidence under exclusiveFile, not a fabricated paired package.
    $packageKey='/package'
    if($null -eq $detail.package -and $detail.exclusiveFile.packagePreview){$detail.package=$detail.exclusiveFile.packagePreview;$packageKey='/exclusiveFile/packagePreview'}
    if($null -eq $detail.workbook -and $detail.exclusiveFile.workbookPreview){$detail.workbook=$detail.exclusiveFile.workbookPreview}
    $sections=New-Object 'System.Collections.Generic.List[object]'
    if($detail.file.LiteralPreview){foreach($section in @(Get-BcLiteralPreviewSections $detail.file.LiteralPreview 0 'Arquivo')){$sections.Add($section)}}
    elseif($null -ne $detail.file -and $null -ne $detail.file.Diff){
        $deferred=if($LazyMemberDiff){$Session.store.GetDiffSegment($Id,'/file/Diff/Rows')}else{$null}
        if($null -ne $deferred -and $deferred.RowCount -gt 0){
            $sections.Add([pscustomobject]@{id=0;label='Arquivo';status=$detail.file.Diff.Status;inlineStatus=$detail.file.Diff.InlineStatus;rows=$null;lazyKey=$deferred.Key;rowCount=$deferred.RowCount;indexedReviewable=$deferred.Reviewable})
        }else{
        $sections.Add([pscustomobject]@{id=0;label='Arquivo';status=$detail.file.Diff.Status;inlineStatus=$detail.file.Diff.InlineStatus;rows=@($detail.file.Diff.Rows)})
        }
    }
    if($detail.exclusiveFile.preview.status -ceq 'Complete'){
        $p=$detail.exclusiveFile.preview;$absent=if($p.side -ceq 'A'){'B'}else{'A'}
        $sections.Add([pscustomobject]@{id=0;label=('Arquivo somente '+$p.side+' — '+$absent+' inexistente');status='Complete';inlineStatus='NotApplicable';rows=@([CentralBC.Comparator.ExactText]::ProjectExclusive([string]$p.text,[string]$p.side,[int]$p.maxLines))})
    }
    $entries=if($LazyMemberDiff){,@(Get-BcPackageDisplayEntries $detail.package '' $packageKey)}else{,@(Get-BcPackageDisplayEntries $detail.package)}
    $entryNumber=0
    foreach($entry in $entries){
        $entryNumber++
        if($entry.literalPreview){foreach($section in @(Get-BcLiteralPreviewSections $entry.literalPreview $entryNumber $entry.path)){$sections.Add($section)}}
        elseif($null -ne $entry.diff){
            $deferred=if($LazyMemberDiff -and $entry.evidenceSegmentKey){$Session.store.GetDiffSegment($Id,($entry.evidenceSegmentKey+'/diff/rows'))}else{$null}
            if($null -ne $deferred -and $deferred.RowCount -gt 0){
                $sections.Add([pscustomobject]@{id=$entryNumber;label=$entry.path;status=$entry.diff.status;inlineStatus=$entry.diff.inlineStatus;rows=$null;lazyKey=$deferred.Key;rowCount=$deferred.RowCount;indexedReviewable=$deferred.Reviewable})
            }else{
                $sections.Add([pscustomobject]@{id=$entryNumber;label=$entry.path;status=$entry.diff.status;inlineStatus=$entry.diff.inlineStatus;rows=@($entry.diff.rows)})
            }
        }elseif($entry.preview.status -ceq 'Complete'){
            $p=$entry.preview;$absent=if($p.side -ceq 'A'){'B'}else{'A'}
            $sections.Add([pscustomobject]@{id=$entryNumber;label=($entry.path+' — somente '+$p.side+'; '+$absent+' inexistente');status='Complete';inlineStatus='NotApplicable';rows=@([CentralBC.Comparator.ExactText]::ProjectExclusive([string]$p.text,[string]$p.side,[int]$p.maxLines))})
        }
    }
    $overview=Get-BcEvidenceOverview $detail -ProjectedEntries $entries
    $view=[pscustomobject]@{id=$Id;sessionId=$Session.id;detail=$detail;json=$json;diffSections=$sections.ToArray();overview=$overview;imageSections=@(Get-BcImagePreviewSections $detail $overview.entries);noTextDiffMessage=(Get-BcNoTextDiffMessage $detail)}
    if($OmitRawJson){$view|Add-Member -NotePropertyName timings -NotePropertyValue ([pscustomobject]@{storeReadMs=$readMs;jsonParseMs=$parseEnd-$readMs;projectionMs=$clock.Elapsed.TotalMilliseconds-$parseEnd;rawUtf16Chars=$rawChars})}
    $view
}


# Hydrate only the active member's diff. Counts from the producer are checked
# before the UI can review or navigate the section.
function Get-BcDeferredMemberDiffRows {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][int]$Id,[Parameter(Mandatory)]$Section,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    Assert-BcReadablePresentationSession $Session
    if(-not $Section.lazyKey){return ,@($Section.rows)}
    $json=$Session.store.ReadSegment($Id,[string]$Section.lazyKey,$CancellationToken)
    $CancellationToken.ThrowIfCancellationRequested()
    $rows=ConvertFrom-BcEvidenceArrayJson -Json $json -ExpectedCount ([int]$Section.rowCount)
    $reviewable=$false
    foreach($line in $rows){if($null -ne $line -and $line.Kind -cne 'Equal'){$reviewable=$true;break}}
    if($reviewable -ne [bool]$Section.indexedReviewable){throw 'Deferred member reviewability mismatch.'}
    return ,$rows
}
# Direct member-diff paging with authenticated chunks and original indices.
function Get-BcDeferredDiffIndexInfo($Session,[int]$Id,$Section){
    if(-not $Section.lazyKey){return $null}
    Assert-BcReadablePresentationSession $Session
    $info=$Session.store.GetArraySegment($Id,[string]$Section.lazyKey)
    if($null -ne $info -and $info.RowCount -ne [int]$Section.rowCount){throw 'Deferred diff index cardinality mismatch.'}
    return $info
}
function Read-BcDeferredDiffChunk($Session,[int]$Id,$Info,[int]$Chunk,[Threading.CancellationToken]$Token){
    $Token.ThrowIfCancellationRequested()
    $json=$Session.store.ReadArrayChunk($Id,$Info.Key,$Chunk,$Token)
    $Token.ThrowIfCancellationRequested()
    return ,(ConvertFrom-BcEvidenceArrayJson -Json $json -ExpectedCount ([Math]::Min(256,$Info.RowCount-$Chunk*256)))
}
function Get-BcDeferredDiffPage {
    param($Session,[int]$Id,$Section,[ValidateRange(0,2000000)][int]$Offset=0,
        [ValidateRange(1,500)][int]$Limit=100,[Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $Token.ThrowIfCancellationRequested()
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info){throw 'Deferred diff has no paged index.'}
    $last=[Math]::Min($info.RowCount,$Offset+$Limit)
    $rows=[Collections.Generic.List[object]]::new()
    for($chunk=[int][Math]::Floor($Offset/256.0);$Offset -lt $last -and $chunk -lt $info.ChunkCount -and $chunk*256 -lt $last;$chunk++){
        $items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token
        for($i=[Math]::Max($Offset,$chunk*256);$i -lt [Math]::Min($last,($chunk+1)*256);$i++){
            $Token.ThrowIfCancellationRequested()
            $rows.Add((ConvertTo-BcDiffDisplayRow $items[$i-$chunk*256] $i))
        }
        $items=$null
    }
    [pscustomobject]@{total=$info.RowCount;offset=$Offset;limit=$Limit;rows=$rows.ToArray()}
}
# Build coordinate/flag arrays by reading authenticated chunks in order.
function New-BcDeferredDiffLayout {
    param($Session,[int]$Id,$Section,[switch]$Fold,[switch]$Split,
        [ValidateRange(0,100)][int]$Context=3,[Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info){throw 'Deferred diff has no paged index.'}
    $builder=[CentralBC.Comparator.DiffLayoutBuilder]::new($info.RowCount,[bool]$Fold,[bool]$Split,$Context)
    for($chunk=0;$chunk -lt $info.ChunkCount;$chunk++){
        $items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token
        foreach($row in $items){
            $Token.ThrowIfCancellationRequested()
            $builder.Add([string]$row.Kind,[int]$row.LineA,[int]$row.LineB,[int]$row.AlignedLine,($row.InlineStatus -ceq 'Complete'))
        }
        $items=$null;$row=$null
    }
    $builder.Finish()
}
function Get-BcDeferredProjectedDiffPage {
    param($Session,[int]$Id,$Section,[CentralBC.Comparator.DiffLayoutIndex]$Layout,
        [switch]$Split,[ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,
        [Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info -or $Layout.OriginalTotal -ne $info.RowCount){throw 'Deferred layout cardinality mismatch.'}
    $items=$null;$current=-1
    $rows=[Collections.Generic.List[object]]::new()
    $end=[Math]::Min($Layout.Count,$Offset+$Limit)
    for($i=$Offset;$i -lt $end;$i++){
        $Token.ThrowIfCancellationRequested()
        $entry=$Layout.Get($i)
        if($entry.kind -ceq 'Context'){
            $display=ConvertTo-BcContextDisplayRow $entry
        }else{
            $pair=[Collections.Generic.List[object]]::new()
            for($j=$entry.start;$j -lt $entry.start+$entry.count;$j++){
                $chunk=[int][Math]::Floor($j/256.0)
                if($chunk -ne $current){$items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token;$current=$chunk}
                $pair.Add((ConvertTo-BcDiffDisplayRow $items[$j-$chunk*256] $j))
            }
            if($entry.kind -ceq 'Aligned'){
                if(-not $Split){throw 'Aligned item in unified layout.'}
                $rows.Add((ConvertTo-BcAlignedDiffDisplayRow ($pair.ToArray()) $entry.start));continue
            }
            $display=$pair[0]
        }
        if($Split){$display=ConvertTo-BcSplitSingleDisplayRow $display}
        $rows.Add($display)
    }
    [pscustomobject]@{total=$Layout.Count;offset=$Offset;limit=$Limit;rows=$rows.ToArray();originalTotal=$info.RowCount}
}
function Find-BcDeferredDiffMatch {
    param($Session,[int]$Id,$Section,[ValidateRange(-1,2000000)][int]$Index=-1,
        [AllowEmptyString()][string]$Query='', [switch]$Change,[switch]$Previous,
        [Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $Token.ThrowIfCancellationRequested()
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info){throw 'Deferred diff has no paged index.'}
    if(-not $Change -and [string]::IsNullOrEmpty($Query)){return -1}
    $i=if($Previous){[Math]::Min($Index-1,$info.RowCount-1)}else{$Index+1}
    $step=if($Previous){-1}else{1}
    $current=-1;$items=$null
    while($i -ge 0 -and $i -lt $info.RowCount){
        $Token.ThrowIfCancellationRequested()
        $chunk=[int][Math]::Floor($i/256.0)
        if($chunk -ne $current){
            $items=$null
            $items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token
            $current=$chunk
        }
        $row=$items[$i-$chunk*256]
        if($Change){if($row.Kind -cne 'Equal'){return $i}}
        elseif(([string]$row.Text).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){return $i}
        $i+=$step
    }
    return -1
}
function Get-BcDirectoryPresentationPage {
    param([Parameter(Mandatory)]$Session,[string]$Directory='',
        [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    Assert-BcReadablePresentationSession $Session
    $rows=@($Session.store.DirectoryPage($Directory,$Offset,$Limit))
    [pscustomobject]@{sessionId=$Session.id;directory=$Directory;offset=$Offset;limit=$Limit;rows=$rows;total=$Session.store.DirectoryChildCount($Directory);
        counts=$Session.store.DirectoryCounts($Directory)}
}
function Get-BcNextDifference {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
        [ValidateRange(-1,2000000)][int]$Index=-1,[switch]$Previous)
    if($Previous){
        for($i=[Math]::Min($Index-1,$Rows.Count-1);$i -ge 0;$i--){if($Rows[$i].Kind -cne 'Equal'){return $i}}
    }else{
        for($i=$Index+1;$i -lt $Rows.Count;$i++){if($Rows[$i].Kind -cne 'Equal'){return $i}}
    }
    return -1
}


function Get-BcFolderPresentationPage {
    param([Parameter(Mandatory)]$Session,[string]$Directory='',
        [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    Assert-BcReadablePresentationSession $Session
    [pscustomobject]@{sessionId=$Session.id;directory=$Directory;offset=$Offset;limit=$Limit;
        total=$Session.store.DirectoryFolderCount($Directory);
        rows=@($Session.store.DirectoryFolderPage($Directory,$Offset,$Limit))}
}
function Get-BcEvidenceOverview {
    param([Parameter(Mandatory)]$Detail,[AllowEmptyCollection()][object[]]$ProjectedEntries)
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('Condição: '+(Get-BcFileConditionLabel $Detail.identity.Condition))
    if($null -ne $Detail.file){
        $file=$Detail.file
        $lines.Add('Caminho físico: '+$file.RelativePath)
        $lines.Add('Binário: '+(Get-BcFileConditionLabel $file.BinaryStatus)+' | Conteúdo: '+(Get-BcPresentationLabel $file.ContentKind)+' | Texto: '+(Get-BcPresentationLabel $file.TextStatus))
        $lines.Add('A bytes: '+$file.SizeA+' | SHA-256: '+$file.Sha256A)
        $lines.Add('B bytes: '+$file.SizeB+' | SHA-256: '+$file.Sha256B)
        if($file.FileReview){
            $lines.Add('Prioridade de revisão: '+(Get-BcPresentationLabel $file.FileReview))
            if($file.FileReview -ceq 'ReviewIdeal'){$lines.Add('Somente EOL: conteúdo, codificação e BOM preservados.')}
            else{$lines.Add('Diferença não comprovada como exclusivamente EOL.')}
        }
        if($file.EncodingA -or $file.EncodingB){
            $lines.Add('Codificação A: '+$file.EncodingA+' | BOM: '+$file.BomA)
            $lines.Add('Codificação B: '+$file.EncodingB+' | BOM: '+$file.BomB)
        }
        if($file.Diff){$lines.Add('Diff: '+(Get-BcPresentationLabel $file.Diff.Status)+' | Intralinha: '+(Get-BcInlinePresentationLabel $file.Diff.InlineStatus));if($file.Diff.InlineDiagnostic){$lines.Add($file.Diff.InlineDiagnostic)}}
        if($file.Diagnostic -and $null -eq $Detail.package){$lines.Add('Diagnóstico: '+$file.Diagnostic)}
    }
    if($null -ne $Detail.exclusiveFile){
        $f=$Detail.exclusiveFile
        $lines.Add('Lado exclusivo: '+$f.side+' | '+$f.path+' | '+$f.status)
        $lines.Add('Arquivo inexistente no lado '+$(if($f.side -ceq 'A'){'B'}else{'A'})+'.')
        if($f.preview){
            $lines.Add('Prévia textual: '+(Get-BcPresentationLabel $f.preview.status))
            if($f.preview.status -ceq 'Complete'){$lines.Add('Linhas: '+$f.preview.lineCount+' | Codificação: '+$f.preview.encoding+' | BOM: '+$f.preview.bom)}
            elseif($f.preview.diagnostic){$lines.Add('Limitação complementar: '+$f.preview.diagnostic)}
        }
        if($f.imagePreview){
            $p=$f.imagePreview
            if($p.status -ceq 'Captured'){$lines.Add('Prévia PNG capturada: '+$p.width+' × '+$p.height+' px; somente '+$f.side+'; não é comparação de pixels.')}
            else{$lines.Add('Prévia de imagem indisponível: '+$p.diagnostic)}
        }
        $lines.Add('Bytes: '+$f.size+' | SHA-256: '+$f.sha256)
    }
    if($null -ne $Detail.conflictFile){
        $f=$Detail.conflictFile
        $lines.Add('Conflito arquivo/diretório: arquivo no lado '+$f.side+'; outro lado é diretório.')
        $lines.Add('Bytes: '+$f.size+' | SHA-256: '+$f.sha256+' | '+$f.status)
    }
    if($null -ne $Detail.xmlStructure){
        $lines.Add('XML externo: '+$Detail.xmlStructure.status+' | Diferenças: '+(Get-BcEvidenceArrayCount $Detail.xmlStructure 'differences'))
        if($Detail.xmlStructure.doctypeIgnored){$lines.Add('DOCTYPE externo não resolvido; comparação estrutural sem validação DTD. Original preservado no diff.')}
    }
    if($Detail.workbook){$lines.Add('Excel: '+$Detail.workbook.status+' | Diferenças projetadas: '+@($Detail.workbook.rows).Count+' | '+$Detail.workbook.diagnostic)}
    $entries=@()
    if($null -ne $Detail.package){
        $package=$Detail.package
        $lines.Add('ZIP: '+(Get-BcPresentationLabel $package.packageCondition)+' | '+$package.status)
        $lines.Add('Cobertura dos membros: '+$package.memberCoverage)
        if($package.definitionReview){
            $lines.Add('Revisão da Definition: '+(Get-BcPresentationLabel $package.definitionReview.priority))
            foreach($trigger in @($package.definitionReview.triggers|Where-Object {$null -ne $_})){
                $lines.Add('Gatilho: '+$trigger.path+' | '+(Get-BcPresentationLabel $trigger.condition))
            }
            if($package.definitionReview.diagnostic){$lines.Add([string]$package.definitionReview.diagnostic)}
            $lines.Add('Consulte a aba ZIP para todos os membros divergentes, inclusive os que não definem a prioridade.')
        }
        if($package.packageKindA){$lines.Add('Estrutura ZIP A/B: '+(Get-BcPresentationLabel $package.packageKindA)+' / '+(Get-BcPresentationLabel $package.packageKindB));$lines.Add('Cobertura do diff interno: '+(Get-BcPresentationLabel $package.diffCoverage))}
        if($package.packageCondition -ceq 'PackagingOnly' -and $package.status -ceq 'ObservedInternalBytes'){
            $lines.Add((Get-BcNoTextDiffMessage $Detail))
        }
        foreach($side in @('A','B')){
            $definition=$package.('definition'+$side)
            if($null -ne $definition){
                $lines.Add('Definition '+$side+': '+$definition.status+' | Nome lógico: '+$definition.metadata.name+' | XML: '+$definition.entry)
                if($definition.metadata){$lines.Add('Tipo '+$side+': '+$definition.metadata.modelType+' | Subtipo: '+$definition.metadata.subModelType)}
                if($definition.inventory){
                    $inv=$definition.inventory
                    $lines.Add('Inventário XML '+$side+': '+$inv.status+' | Nós: '+$inv.nodeCount+' | Elementos: '+$inv.elementCount+' | Atributos: '+$inv.attributeCount)
                    $lines.Add('UUID '+$side+': '+(Get-BcEvidenceArrayCount $inv 'uuidDeclarations' -NonNull)+' declarações candidatas | '+(Get-BcEvidenceArrayCount $inv 'uuidReferences' -NonNull)+' referências candidatas')
                    if($inv.diagnostic){$lines.Add([string]$inv.diagnostic)}
                }
                if($definition.diagnostic){$lines.Add('Diagnóstico '+$side+': '+$definition.diagnostic)}
            }
        }
        if($package.xmlStructure){$lines.Add('XML principal: '+$package.xmlStructure.status+' | Diferenças estruturais XML: '+(Get-BcEvidenceArrayCount $package.xmlStructure 'differences'))}
        $entries=if($PSBoundParameters.ContainsKey('ProjectedEntries')){,@($ProjectedEntries)}else{,@(Get-BcPackageDisplayEntries $package)}
        $lines.Add('Entradas ZIP no nível externo: '+@($package.entries|Where-Object {$null -ne $_}).Count)
        $lines.Add('Entradas ZIP exibidas (todos os níveis observados): '+$entries.Count)
        if($package.nestedBudget){
            $budget=$package.nestedBudget
            $lines.Add(('Orçamento cumulativo ZIP: entradas A/B {0}/{1} de {2} por lado; bytes A/B {3}/{4} de {5} por lado; linhas reservadas {6}/{7}; profundidade máxima {8}' -f $budget.reservedEntriesA,$budget.reservedEntriesB,$budget.maxEntriesPerSide,$budget.reservedBytesA,$budget.reservedBytesB,$budget.maxExpandedBytesPerSide,$budget.retainedDiffRows,$budget.maxDiffRows,$budget.maxDepth))
        }
        $entryCounts=@{Equal=0;Different=0;OnlyA=0;OnlyB=0}
        foreach($entry in $entries){
            $kind=[string]$entry.condition
            if($kind -cin @('Equal','Different','OnlyA','OnlyB')){$entryCounts[$kind]++}
        }
        foreach($kind in @('Equal','Different','OnlyA','OnlyB')){
            $lines.Add('Entradas internas - '+(Get-BcPresentationLabel $kind)+': '+$entryCounts[$kind])
        }
        if($package.memberCoverage -cne 'VerifiedAllMembers' -and $package.status -cne 'ObservedInternalBytes'){$lines.Add('Contagens internas são observadas, não comprovam cobertura completa.')}
        elseif($package.status -ceq 'Partial'){$lines.Add('Membros verificados integralmente; análise complementar incompleta.')}
        $lines.Add('Conflitos arquivo/diretório internos: '+@($package.pathConflicts|Where-Object {$null -ne $_}).Count)
        foreach($conflict in @($package.pathConflicts|Where-Object {$null -ne $_}|Select-Object -First 20)){
            $lines.Add($conflict.path+' | A: '+$conflict.kindA+' | B: '+$conflict.kindB)
        }
        if($package.xmlStructure.xmlComments){$lines.Add('Comentários XML observados: A '+(Get-BcEvidenceArrayCount $package.xmlStructure.xmlComments 'A')+' | B '+(Get-BcEvidenceArrayCount $package.xmlStructure.xmlComments 'B'))}
        if($package.diagnostic){$lines.Add('Diagnóstico ZIP: '+$package.diagnostic)}
    }
    [pscustomobject]@{summary=($lines.ToArray() -join [Environment]::NewLine);entries=$entries}
}
# Human-readable view of confirmed history fields, no guessed prior values.
function Format-BcEntryEvidence {
    param([Parameter(Mandatory)]$Entry,$Session,[int]$Id)
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('Entrada: '+$Entry.path+' | '+(Get-BcPresentationLabel $Entry.condition)+' | '+(Get-BcPresentationLabel $Entry.role))
    $lines.Add('A bytes: '+$Entry.sizeA+' | SHA-256: '+$Entry.sha256A)
    $lines.Add('B bytes: '+$Entry.sizeB+' | SHA-256: '+$Entry.sha256B)
    if($Entry.crc32A -or $Entry.crc32B){$lines.Add('CRC-32 verificado A/B: '+$Entry.crc32A+' / '+$Entry.crc32B)}
    $lines.Add('Texto: '+(Get-BcPresentationLabel $Entry.textStatus))
    if($Entry.imagePreview){
        $p=$Entry.imagePreview
        if($p.status -ceq 'Captured'){$lines.Add('Prévia PNG: '+$p.width+' × '+$p.height+' px; somente '+$p.side+'. Consulte Imagem.')}
        else{$lines.Add('Prévia PNG indisponível: '+$p.diagnostic)}
    }
    if($Entry.preview){
        $lines.Add('Prévia unilateral '+$Entry.preview.side+': '+$Entry.preview.status)
        if($Entry.preview.status -ceq 'Complete'){$lines.Add('Linhas: '+$Entry.preview.lineCount+' | Codificação: '+$Entry.preview.encoding+' | BOM: '+$Entry.preview.bom)}
        elseif($Entry.preview.diagnostic){$lines.Add('Limitação complementar: '+$Entry.preview.diagnostic)}
    }
    if($Entry.nestedPackage){
        $nested=$Entry.nestedPackage
        $lines.Add('ZIP aninhado: '+(Get-BcPresentationLabel $nested.packageCondition)+' | '+(Get-BcPresentationLabel $nested.status)+' | '+(Get-BcPresentationLabel $nested.diffCoverage))
        if($nested.diagnostic){$lines.Add('Diagnóstico ZIP interno: '+$nested.diagnostic)}
        if($nested.definitionA -or $nested.definitionB){
            $lines.Add((Get-BcEvidenceOverview ([pscustomobject]@{package=$nested})).summary)
            if($nested.xmlStructure -or $nested.definitionA.inventory -or $nested.definitionB.inventory){$lines.Add((Format-BcXmlEvidence ([pscustomobject]@{package=$nested}) -Session $Session -Id $Id))}
        }
    }
    elseif($Entry.condition -ceq 'Different' -and $Entry.textStatus -ceq 'NotApplicableNestedZip'){$lines.Add('ZIP aninhado: tamanho e SHA-256 do membro verificados; conteúdo interno do ZIP aninhado não inspecionado.')}
    elseif($Entry.condition -ceq 'Different' -and -not $Entry.diff -and -not $Entry.xmlStructure -and -not $Entry.workbook -and $Entry.textStatus -clike 'NotApplicable*'){$lines.Add('Diferença binária interna comprovada; sem leitor de diff detalhado para este formato.')}
    foreach($side in @('A','B')){
        $history=$Entry.('history'+$side)
        if($null -eq $history){continue}
        $recordCount=Get-BcEvidenceArrayCount $history 'records' -NonNull
        $records=@(Get-BcEvidenceArrayItems $history 'records' $Session $Id -Limit 100 | Where-Object {$null -ne $_})
        if($history.status -ceq 'PartialKnownFields'){$lines.Add('Projeção semântica parcial; XML literal integral preservado no JSON, sem inferência de significado.')}
        $lines.Add('Histórico '+$side+': '+$history.status+' | Registros: '+$recordCount)
        if($history.diagnostic){$lines.Add([string]$history.diagnostic)}
        foreach($record in @($records|Select-Object -First 100)){
            $lines.Add(('#{0} | {1} | {2} | {3} | {4}/{5} | {6} | Novo valor: {7}' -f $record.index,$record.timestampLiteral,$record.user,$record.property,$record.parentName,$record.nodeName,$record.nodeType,$record.newValue))
        }
        if($recordCount -gt 100){$lines.Add('Resumo limitado aos primeiros 100 registros; consulte Evidência JSON para todos os campos capturados.')}
    }
    if($null -ne $Entry.xmlStructure){$lines.Add('XML: '+$Entry.xmlStructure.status+' | Diferenças: '+(Get-BcEvidenceArrayCount $Entry.xmlStructure 'differences'));if($Entry.xmlStructure.doctypeIgnored){$lines.Add('DOCTYPE externo não resolvido; comparação estrutural sem validação DTD. Original preservado no diff.')}}
    if($Session -and $Entry.evidenceSegmentKey){
        # This is a compact projection: deferred arrays are intentionally not
        # represented as empty canonical evidence in the displayed JSON.
        $lines.Add('--- Evidência estruturada da entrada (projeção; arrays com bcArraySegments são consultados sob demanda; conteúdo integral na Evidência JSON) ---')
        $lines.Add((ConvertTo-Json -InputObject (Get-BcEntryOverview $Entry) -Depth 100 -WarningAction Stop))
    }else{
        $lines.Add('--- Evidência estruturada da entrada ---')
        $lines.Add((ConvertTo-Json -InputObject (Get-BcEntryOverview $Entry) -Depth 100 -WarningAction Stop))
    }
    $lines.ToArray() -join [Environment]::NewLine
}
function Get-BcEntryOverview {
    param([Parameter(Mandatory)]$Entry)
    $Entry|Select-Object path,role,contentKind,condition,sizeA,sizeB,sha256A,sha256B,crc32A,crc32B,textStatus,
        xmlStructure,historyA,historyB,workbook
}


# Search is a projection of captured literal rows, never a second diff.
function Find-BcDiffLine {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyString()][string]$Query,
          [ValidateRange(-1,2000000)][int]$After=-1)
    if([string]::IsNullOrEmpty($Query)){return -1}
    for($i=$After+1;$i -lt $Rows.Count;$i++){
        if(([string]$Rows[$i].Text).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){return $i}
    }
    return -1
}


# A context projection contains original row indices; it never deletes evidence.
# Context folds only contiguous Equal rows outside the chosen radius.
function Get-BcDiffContextIndex {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [ValidateRange(0,100)][int]$Context=3)
    if($Rows.Count -ge 4096){
        # Member enumeration is bounded to the existing rows; native code projects
        # indices only. Fall back if the shape cannot preserve one kind per row.
        $kinds=@($Rows.Kind)
        if($kinds.Count -eq $Rows.Count){
            [CentralBC.Comparator.DiffContextProjection]::Build([string[]]$kinds,$Context)
            return
        }
    }
    $result=New-Object 'System.Collections.Generic.List[object]'
    $i=0
    while($i -lt $Rows.Count){
        if($Rows[$i].Kind -cne 'Equal'){
            $result.Add([pscustomobject]@{kind='Row';start=$i;count=1});$i++;continue
        }
        $start=$i
        while($i -lt $Rows.Count -and $Rows[$i].Kind -ceq 'Equal'){$i++}
        $end=$i
        $leading=if($start -gt 0){[Math]::Min($Context,$end-$start)}else{0}
        $trailing=if($end -lt $Rows.Count){[Math]::Min($Context,$end-$start-$leading)}else{0}
        for($j=$start;$j -lt $start+$leading;$j++){$result.Add([pscustomobject]@{kind='Row';start=$j;count=1})}
        $hidden=$end-$start-$leading-$trailing
        if($hidden -gt 0){$result.Add([pscustomobject]@{kind='Context';start=$start+$leading;count=$hidden})}
        for($j=$end-$trailing;$j -lt $end;$j++){$result.Add([pscustomobject]@{kind='Row';start=$j;count=1})}
    }
    $result.ToArray()
}
function ConvertTo-BcContextDisplayRow($item){
[pscustomobject]@{index=$item.start;kind='Context';hiddenCount=$item.count;original=$null;
                segments=@([pscustomobject]@{text=("$($item.count) linhas iguais ocultas — desmarque Recolher contexto para mostrar");tone='Equal';changed=$false});
                segmentsA=@([pscustomobject]@{text=("$($item.count) linhas iguais ocultas — desmarque Recolher contexto para mostrar");tone='Equal';changed=$false});segmentsB=@()}
}
function Get-BcDiffContextPage {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
          [ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    $end=[Math]::Min($Index.Count,$Offset+$Limit)
    $page=@(for($i=$Offset;$i -lt $end;$i++){
        $item=$Index[$i]
        if($item.kind -ceq 'Row'){
            ConvertTo-BcDiffDisplayRow $Rows[$item.start] $item.start
        }else{
            ConvertTo-BcContextDisplayRow $item
        }
    })
    [pscustomobject]@{total=$Index.Count;offset=$Offset;limit=$Limit;rows=$page;originalTotal=$Rows.Count}
}
function Get-BcCapturedLineForCopy {
    param([Parameter(Mandatory)]$Row)
    if($Row.kind -ceq 'Context' -or $null -eq $Row.original){throw 'Select a visible captured line.'}
    # Includes the original terminator; clipboard may normalize on paste.
    [string]$Row.original
}

# Split projection: collapse only adjacent, reciprocal, officially aligned rows.
# The unified edit script is unchanged and each original row remains addressable.
function Get-BcSplitIndex {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [AllowEmptyCollection()][object[]]$ContextIndex)
    $folded=$PSBoundParameters.ContainsKey('ContextIndex')
    $length=if($folded){$ContextIndex.Count}else{$Rows.Count}
    # Unfolded mode no longer materializes a second full array of one-row objects.
    for($i=0;$i -lt $length;$i++){
        $entry=if($folded){$ContextIndex[$i]}else{$null}
        $start=if($folded){$entry.start}else{$i}
        if((-not $folded -or $entry.kind -ceq 'Row') -and $i+1 -lt $length){
            $nextIsAdjacent= -not $folded -or ($ContextIndex[$i+1].kind -ceq 'Row' -and $ContextIndex[$i+1].start -eq $start+1)
            if($nextIsAdjacent){
                $x=$Rows[$start];$y=$Rows[$start+1]
                $a=if($x.Kind -ceq 'Remove'){$x}elseif($y.Kind -ceq 'Remove'){$y}
                $b=if($x.Kind -ceq 'Add'){$x}elseif($y.Kind -ceq 'Add'){$y}
                if($null -ne $a -and $null -ne $b -and $a.InlineStatus -ceq 'Complete' -and $b.InlineStatus -ceq 'Complete' -and
                   $null -ne $a.AlignedLine -and $null -ne $b.AlignedLine -and
                   $a.AlignedLine -eq $b.LineB -and $b.AlignedLine -eq $a.LineA){
                    [pscustomobject]@{kind='Aligned';start=$start;count=2}
                    $i++;continue
                }
            }
        }
        if($folded){$entry}else{[pscustomobject]@{kind='Row';start=$start;count=1}}
    }
}
function ConvertTo-BcAlignedDiffDisplayRow($pair,[int]$Index){
$a=if($pair[0].kind -ceq 'Remove'){$pair[0]}else{$pair[1]}
            $b=if($pair[0].kind -ceq 'Add'){$pair[0]}else{$pair[1]}
            [pscustomobject]@{kind='Aligned';index=$Index;lineA=$a.lineA;lineB=$b.lineB;
                textA=$a.textA;textB=$b.textB;endingA=$a.endingA;endingB=$b.endingB;
                segmentsA=$a.segmentsA;segmentsB=$b.segmentsB;originalA=$a.original;originalB=$b.original;
                eolOnly=($a.eolOnly -and $b.eolOnly);toneA=$(if($a.eolOnly -and $b.eolOnly){'Equal'}else{'Remove'});toneB=$(if($a.eolOnly -and $b.eolOnly){'Equal'}else{'Add'})}
}
function ConvertTo-BcSplitSingleDisplayRow($row){
$row|Add-Member -NotePropertyName toneA -NotePropertyValue $(if($row.kind -ceq 'Remove'){'Remove'}else{'Equal'})
            $row|Add-Member -NotePropertyName toneB -NotePropertyValue $(if($row.kind -ceq 'Add'){'Add'}else{'Equal'})
            $row
}
function Get-BcSplitPresentationPage {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
          [ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,
          [AllowEmptyCollection()][object[]]$ProjectedRows,[int]$ProjectedStart=0)
    $end=[Math]::Min($Index.Count,$Offset+$Limit)
    $reuse=$PSBoundParameters.ContainsKey('ProjectedRows')
    if($reuse -and $end -gt $Offset){
        $first=$Index[$Offset].start;$last=$Index[$end-1]
        if($ProjectedStart -ne $first -or $ProjectedRows.Count -ne ($last.start+$last.count-$first)){throw 'Invalid shared diff projection range.'}
    }
    $page=@(for($i=$Offset;$i -lt $end;$i++){
        $item=$Index[$i]
        if($item.kind -ceq 'Aligned'){
            $pair=if($reuse){$ProjectedRows[($item.start-$ProjectedStart)..($item.start-$ProjectedStart+1)]}else{
                ConvertTo-BcDiffDisplayRow $Rows[$item.start] $item.start
                ConvertTo-BcDiffDisplayRow $Rows[$item.start+1] ($item.start+1)
            }
            ConvertTo-BcAlignedDiffDisplayRow $pair $item.start
        }else{
            $row=if($reuse -and $item.kind -ceq 'Row'){
                $source=$ProjectedRows[$item.start-$ProjectedStart]
                if($source.index -ne $item.start){throw 'Shared diff row identity mismatch.'}
                $source.PSObject.Copy()
            }elseif($item.kind -ceq 'Row'){ConvertTo-BcDiffDisplayRow $Rows[$item.start] $item.start}else{(Get-BcDiffContextPage -Rows $Rows -Index @($item) -Limit 1).rows[0]}
            ConvertTo-BcSplitSingleDisplayRow $row
        }
    })
    [pscustomobject]@{total=$Index.Count;offset=$Offset;limit=$Limit;rows=$page;originalTotal=$Rows.Count}
}
function Get-BcSplitCapturedLineForCopy {
    param([Parameter(Mandatory)]$Row,[ValidateSet('A','B')][string]$Side)
    if($Row.kind -ceq 'Aligned'){
        if(-not $Side){throw 'Selecione a coluna A ou B para copiar a linha alinhada.'}
        return [string]$Row.('original'+$Side)
    }
    if(($Row.kind -cin @('Remove','LiteralA') -and $Side -ceq 'B') -or ($Row.kind -cin @('Add','LiteralB') -and $Side -ceq 'A')){
        throw 'A coluna selecionada não contém linha capturada.'
    }
    Get-BcCapturedLineForCopy $Row
}
# Binary search on the ordered, lossless projection (no diff recomputation).
function Find-BcProjectedIndex {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,[int]$OriginalIndex)
    $low=0;$high=$Index.Count-1
    while($low -le $high){
        $mid=$low+[int][Math]::Floor(($high-$low)/2)
        $item=$Index[$mid]
        if($OriginalIndex -lt $item.start){$high=$mid-1}
        elseif($OriginalIndex -ge $item.start+$item.count){$low=$mid+1}
        else{return $mid}
    }
    return -1
}
# Navigate visible changed items without visiting the same aligned row twice.
function Get-BcProjectedDifference {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
          [int]$OriginalIndex=-1,[switch]$Previous)
    if($Index.Count -eq 0){return -1}
    $current=Find-BcProjectedIndex -Index $Index -OriginalIndex $OriginalIndex
    if($Previous){
        for($i=$current-1;$i -ge 0;$i--){if($Index[$i].kind -cne 'Context' -and $Rows[$Index[$i].start].Kind -cne 'Equal'){return $Index[$i].start}}
    }else{
        for($i=$current+1;$i -lt $Index.Count;$i++){if($Index[$i].kind -cne 'Context' -and $Rows[$Index[$i].start].Kind -cne 'Equal'){return $Index[$i].start}}
    }
    return -1
}
function Format-BcXmlEvidence {
    param($Detail,$Session,[int]$Id)
    $structure=$Detail.xmlStructure
    if($null -eq $structure -and $null -ne $Detail.package){$structure=$Detail.package.xmlStructure}
    if($null -eq $structure -and $null -eq $Detail.package){return 'Nenhuma estrutura XML comparada nesta evidência.'}
    $lines=New-Object 'System.Collections.Generic.List[string]'
    if($null -eq $structure){$lines.Add('Sem comparação estrutural: XML principal ausente ou caminho interno distinto. Inventários independentes abaixo, quando disponíveis.')}
    $diffCount=Get-BcEvidenceArrayCount $structure 'differences' -NonNull
    $diff=@(Get-BcEvidenceArrayItems $structure 'differences' $Session $Id -Limit 100 | Where-Object {$null -ne $_})
    if($null -ne $structure){$lines.Add('XML: '+(Get-BcPresentationLabel $structure.status)+' | Alinhamento: '+$structure.alignment+' | Diferenças: '+$diffCount)}
    $lines.Add('Posição ordinal de filhos; não equivale a identidade por UUID.')
    if($structure.diagnostic){$lines.Add([string]$structure.diagnostic)}
    foreach($d in @($diff|Select-Object -First 100)){
        $lines.Add($d.position+' | '+$d.condition)
        foreach($side in @('A','B')){
            $node=$d.$side
            if($null -eq $node){$lines.Add($side+': [ausente]')}
            else{$lines.Add($side+': '+$node.nodeType+' | '+$node.name+' | namespace: '+$node.namespaceUri+' | valor: '+$node.value)}
        }
    }
    if($diffCount -gt 100){$lines.Add('Resumo: primeiros 100 itens. Evidência JSON contem todos os itens capturados.')}
    if($structure.xmlComments){
        foreach($side in @('A','B')){
            $commentCount=Get-BcEvidenceArrayCount $structure.xmlComments $side -NonNull
            $comments=@(Get-BcEvidenceArrayItems $structure.xmlComments $side $Session $Id -Limit 100 | Where-Object {$null -ne $_})
            $lines.Add('Comentários XML '+$side+': '+$commentCount)
            foreach($item in @($comments|Select-Object -First 100)){$lines.Add($item.position+' | '+$item.value)}
            if($commentCount -gt 100){$lines.Add('Resumo: primeiros 100 comentários; demais na evidência JSON.')}
        }
        $lines.Add([string]$structure.xmlComments.limitation)
    }
    if($Detail.package){
        foreach($side in @('A','B')){
            $definition=$Detail.package.('definition'+$side);$inv=$definition.inventory
            if($null -eq $inv){continue}
            $lines.Add('Inventário Definition '+$side+' | '+$definition.entry+' | Tipo: '+$definition.metadata.modelType+' | '+$inv.status)
            if($inv.diagnostic){$lines.Add([string]$inv.diagnostic);continue}
            foreach($kind in @('uuidDeclarations','uuidReferences')){
                $itemCount=Get-BcEvidenceArrayCount $inv $kind -NonNull
                $items=@(Get-BcEvidenceArrayItems $inv $kind $Session $Id -Limit 100 | Where-Object {$null -ne $_})
                $lines.Add($(if($kind -ceq 'uuidDeclarations'){'Declarações candidatas'}else{'Referências candidatas'})+': '+$itemCount)
                foreach($item in @($items|Select-Object -First 100)){
                    $lines.Add($item.position+' | '+$item.name+' | '+$item.value+' | '+$item.resolution+' ('+$item.declarationCount+')')
                }
                if($itemCount -gt 100){$lines.Add('Resumo dos primeiros 100; JSON contém todas as ocorrências capturadas.')}
            }
            if($side -ceq 'B' -and $Detail.package.nodeInventoryPolicy -ceq 'AWithOrdinalDeltaB'){
                $lines.Add('Inventário B integral reconstruível a partir dos nós A e diferenças posicionais verificadas; JSON contém a representação sem duplicação.')
            }
            if($null -ne $definition.independentNodes){
                $nodeCount=Get-BcEvidenceArrayCount $definition 'independentNodes'
                $nodes=@(Get-BcEvidenceArrayItems $definition 'independentNodes' $Session $Id -Limit 100)
                $lines.Add('Nós XML independentes '+$side+': '+$nodeCount)
                foreach($record in @($nodes|Select-Object -First 100)){
                    $node=$record.node
                    $lines.Add($record.position+' | '+$node.nodeType+' | '+$node.name+' | namespace: '+$node.namespaceUri+' | valor: '+$node.value)
                }
                if($nodeCount -gt 100){$lines.Add('Resumo dos primeiros 100 nós; JSON contém todos os nós capturados.')}
            }
            $lines.Add([string]$inv.limitation)
        }
    }
    $lines.ToArray() -join [Environment]::NewLine
}

function Get-BcWorkbookSections($Detail){
    if($Detail.workbook){[pscustomobject]@{label='Arquivo';evidence=$Detail.workbook}}
    foreach($entry in @(Get-BcPackageDisplayEntries $Detail.package|Where-Object {$null -ne $_.workbook})){[pscustomobject]@{label=$entry.path;evidence=$entry.workbook}}
}
function Get-BcWorkbookPropertyLabel([string]$Property){
    switch -CaseSensitive ($Property){
        'Formula' {'Fórmula (expressão)'}
        'FormulaTokensHex' {'Fórmula (tokens BIFF)'}
        'FormulaTokenLength' {'Comprimento dos tokens (BIFF)'}
        'FormulaFlags' {'Flags da fórmula (BIFF)'}
        'FormulaDerived' {'Expressão derivada'}
        'FormulaGroupAnchor' {'Âncora de grupo de fórmula'}
        'FormulaGroupStatus' {'Cobertura do grupo de fórmula'}
        'FormulaGroupRange' {'Intervalo de grupo (BIFF)'}
        'FormulaGroupKind' {'Tipo de grupo (BIFF)'}
        'FormulaGroupRecordStatus' {'Cobertura do registro de grupo (BIFF)'}
        'ArrayGroupAnchor' {'Âncora da matriz (OOXML)'}
        'ArrayGroupRange' {'Intervalo da matriz (OOXML)'}
        'ArrayGroupStatus' {'Cobertura da matriz (OOXML)'}
        'Value' {'Valor / cache'}
        'FormulaCacheKind' {'Tipo de cache'}
        'FormulaCacheRecordHex' {'Registro bruto do cache'}
        'SharedFormulaRecordHex' {'Grupo compartilhado (BIFF)'}
        'ArrayFormulaRecordHex' {'Grupo matricial (BIFF)'}
        'Part SHA-256' {'SHA-256 da parte'}
        'Type' {'Tipo de célula'}
        'StyleIndex' {'Índice de estilo'}
        'AppliedXfXml' {'Estilo XF literal'}
        'AppliedStyleReferences' {'Referências de estilo'}
        default{if($Property.StartsWith('Formula/@')){'Fórmula: '+$Property.Substring(9)}else{$Property}}
    }
}
function Format-BcWorkbookSide($Row,[string]$Side){
    $raw=$Row.$Side;$ctx=$Row.('formula'+$Side)
    # Field presence is defined by the evidence condition, not by host-specific
    # representation of JSON null. Context objects have explicit discriminators.
    if(($Side -ceq 'A' -and $Row.condition -ceq 'OnlyB') -or ($Side -ceq 'B' -and $Row.condition -ceq 'OnlyA')){$raw=$null}
    if($ctx.kind -cnotin @('OOXMLExpression','BIFF8Tokens','OOXMLArrayMember')){
        $literal=$Row.('literal'+$Side)
        if($literal.hasValue -is [bool]){
            $value=if(-not $literal.hasValue){'[não armazenado]'}elseif([string]::IsNullOrEmpty($literal.value)){'[vazio]'}else{[string]$literal.value}
            $lines=@('Fórmula: [ausente]',('Valor literal: '+$value))
            if($literal.type){$lines+=('Tipo de célula: '+$literal.type)}
            if($Row.property -cne 'Value'){$lines+=('Campo comparado: '+$(if($null -eq $raw){'[ausente]'}else{[string]$raw}))}
            return ($lines -join [Environment]::NewLine)
        }
        if($null -eq $raw){return '[ausente]'}
        if($Row.contentLabel){
            $value=if([string]::IsNullOrEmpty([string]$raw)){'[vazio]'}else{[string]$raw}
            if($Row.contentTypeA -cne $Row.contentTypeB){$value+=[Environment]::NewLine+'Tipo lógico: '+$Row.('contentType'+$Side)}
            return $value
        };return [string]$raw
    }
    $expr=if($ctx.kind -ceq 'BIFF8Tokens'){
        if($ctx.decodedExpression){'='+$ctx.decodedExpression+' [expressão derivada dos tokens; não é o texto original]'}
        else{'[expressão não reconstruída]'}
    }
        elseif([string]::IsNullOrEmpty($ctx.expression)){
            if($Row.contentLabel -and $ctx.decodedExpression){'='+$ctx.decodedExpression+' [derivada da âncora]'}else{'[sem expressão própria; ver atributos do grupo]'}
        }
        else{'='+$ctx.expression}
    $cache=if(-not $ctx.hasCache){'[não armazenado]'}elseif([string]::IsNullOrEmpty($ctx.cache)){'[vazio]'}else{[string]$ctx.cache}
    $lines=@(('Fórmula: '+$expr),('Valor em cache (sem recálculo): '+$cache))
    if($ctx.kind -ceq 'BIFF8Tokens'){
        $lines+=('Tokens BIFF (hex): '+$ctx.expression)
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupAnchor)){$lines+=('Âncora BIFF: '+$ctx.groupAnchor+' | Grupo: '+$ctx.formulaType+' | Intervalo: '+$ctx.range)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupStatus)){$lines+=('Cobertura do grupo: '+$ctx.groupStatus)}
    }
    if(-not [string]::IsNullOrEmpty([string]$ctx.cacheKind)){$lines+=('Tipo de cache: '+$ctx.cacheKind)}
    if($ctx.kind -cin @('OOXMLExpression','OOXMLArrayMember')){
        if($ctx.decodedExpression -and -not ($Row.contentLabel -and -not $ctx.expression)){$lines+=('Expressão derivada da âncora (não é o texto original): ='+$ctx.decodedExpression)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.formulaType)){$lines+=('Tipo de fórmula (atributo t): '+$ctx.formulaType)}
        if($null -ne $ctx.sharedIndex -and [string]$ctx.sharedIndex -cne ''){$lines+=('Grupo compartilhado (si): '+$ctx.sharedIndex)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.range)){$lines+=('Intervalo declarado (ref): '+$ctx.range)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupAnchor)){$lines+=('Âncora do grupo: '+$ctx.groupAnchor)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupStatus)){
            $groupLabel=switch -CaseSensitive ([string]$ctx.groupStatus){
                'ObservedAnchor' {'Âncora observada'}
                'ObservedArrayAnchor' {'Âncora matricial observada'}
                'ObservedArrayMember' {'Célula armazenada da matriz; sem fórmula própria'}
                'ArrayRangeNotEnumerated' {'Intervalo matricial excede orçamento de associação'}
                'DerivedLocalA1' {'Expressão local derivada'}
                'UnsupportedExpressionOrBounds' {'Expressão ou deslocamento não suportado'}
                'InvalidSharedIndex' {'Índice de grupo inválido'}
                'AmbiguousOrIncomplete' {'Grupo ambíguo ou incompleto'}
                default {'Não interpretado'}
            }
            $lines+=('Cobertura do grupo: '+$groupLabel)
        }
    }
    if($Row.property -cnotin @('Formula','FormulaTokensHex','Value')){$lines+=('Campo comparado: '+$(if($null -eq $raw){'[ausente]'}else{[string]$raw}))}
    return ($lines -join [Environment]::NewLine)
}
function Get-BcWorkbookTechnicalCategory([string]$Property){
    if($Property -cin @('StyleIndex','AppliedXfXml','AppliedStyleReferences','StyleXml','XF','Style')){return 'Style'}
    if($Property -cin @('Sheet','Order','Visibility','Merge','ColumnRange') -or $Property.StartsWith('Row/@',[StringComparison]::Ordinal) -or $Property.StartsWith('Column/@',[StringComparison]::Ordinal)){return 'Structure'}
    if($Property -cin @('Comment','CommentAuthor','ThreadedCommentsXml')){return 'Comments'}
    return 'Internal'
}
function Get-BcWorkbookCategoryChoices($Evidence,[string]$Sheet=''){
    $definitions=@(
        @{Key='Content';Label='Alterações de conteúdo'},@{Key='Values';Label='Valores'},@{Key='Formulas';Label='Fórmulas e referências'},@{Key='Cache';Label='Resultados em cache'},@{Key='Pending';Label='Pendências de interpretação'},
        @{Key='Style';Label='Formatação e estilos'},@{Key='Structure';Label='Estrutura da planilha'},@{Key='Comments';Label='Comentários'},@{Key='Internal';Label='Registros internos do Excel'},@{Key='All';Label='Todas as diferenças técnicas'}
    )
    $counts=@{}
    foreach($choice in $definitions){$counts[$choice.Key]=0}
    foreach($row in $Evidence.rows){if($null -eq $row -or ($Sheet -and $row.sheet -cne $Sheet)){continue};$counts['All']++;$counts[(Get-BcWorkbookTechnicalCategory $row.property)]++}
    foreach($row in $Evidence.contentRows){
        if($null -eq $row -or ($Sheet -and $row.sheet -cne $Sheet)){continue}
        foreach($category in $row.categories){$counts[$category]++}
    }
    foreach($choice in $definitions){
        if($choice.Key -cin @('Content','Values','Formulas','Cache','Pending') -and $Evidence.contentStatus -cne 'Observed'){[pscustomobject]@{Key=$choice.Key;Label=$choice.Label+' (indisponível)';Count=$null};continue}
        [pscustomobject]@{Key=$choice.Key;Label=$choice.Label+' ('+$counts[$choice.Key]+')';Count=$counts[$choice.Key]}
    }
}
function Get-BcWorkbookContentDisplay($Row,[string]$Side,[string]$Display){
    $segments=@();$details=$Display
    if($Row.inline.status -ceq 'Complete' -and $Row.inlineKind -ceq 'Value'){
        $value=[string]$Row.$Side
        if($value.Length){
            $segments=@(Get-BcDisplaySegments -Original $value -BodyLength $value.Length -Spans $Row.inline.$Side -Kind $(if($Side -ceq 'A'){'Remove'}else{'Add'}))
            $details=if($Row.contentTypeA -cne $Row.contentTypeB){'Tipo lógico: '+$Row.('contentType'+$Side)}else{''}
        }
    }elseif($Row.inline.status -ceq 'Complete'){
        $expr=[string]$Row.$Side
        if($expr){
            $segments=@([pscustomobject]@{text='Fórmula: =';changed=$false;tone='Equal'})+@(Get-BcDisplaySegments -Original $expr -BodyLength $expr.Length -Spans $Row.inline.$Side -Kind $(if($Side -ceq 'A'){'Remove'}else{'Add'}))
            $ctx=$Row.('formula'+$Side)
            $origin=if($ctx.kind -ceq 'BIFF8Tokens'){'Derivada dos tokens BIFF'}elseif(-not $ctx.expression -and $ctx.decodedExpression){'Derivada da âncora compartilhada'}else{'Expressão literal armazenada'}
            $lineEnd=$Display.IndexOf([Environment]::NewLine,[StringComparison]::Ordinal)
            $details='Origem: '+$origin
            if($lineEnd -ge 0){$details+=$Display.Substring($lineEnd)}
        }
    }elseif($Row.inline.status -ceq 'Limited'){$details+=[Environment]::NewLine+$(if($Row.inlineKind -ceq 'Value'){'Realce intralinha indisponível; valor integral preservado.'}else{'Realce intralinha indisponível; expressão integral preservada.'})}
    [pscustomobject]@{segments=$segments;details=$details}
}
function ConvertTo-BcWorkbookDisplayRow($row){
    $a=Format-BcWorkbookSide $row A;$b=Format-BcWorkbookSide $row B
    $fa=Get-BcWorkbookContentDisplay $row A $a;$fb=Get-BcWorkbookContentDisplay $row B $b
    [pscustomobject]@{sheet=$row.sheet;cell=$row.cell;property=$row.property;propertyLabel=$(if($row.contentLabel){$row.contentLabel}else{Get-BcWorkbookPropertyLabel $row.property});condition=$row.condition;conditionLabel=(Get-BcPresentationLabel $row.condition);A=$row.A;B=$row.B;displayA=$a;displayB=$b;formulaSegmentsA=$fa.segments;formulaSegmentsB=$fb.segments;displayDetailA=$fa.details;displayDetailB=$fb.details;categories=$row.categories}
}
function Get-BcWorkbookPage {
    param($Evidence,[string]$Sheet,[string]$Query,[int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,[ValidateSet('','Different','OnlyA','OnlyB','Inconclusive')][string]$Condition='',[ValidateSet('All','Content','Values','Formulas','Cache','Pending','Style','Structure','Comments','Internal')][string]$Category='All',[switch]$ExactCell)
    $rows=New-Object 'System.Collections.Generic.List[object]';$total=0
    $projected=$Category -cin @('Content','Values','Formulas','Cache','Pending')
    $source=if($projected){,$Evidence.contentRows}else{,$Evidence.rows}
    # The official workbook rows are dense. Unfiltered export can index a page
    # directly rather than scan the entire workbook again for every HTML page.
    if($Category -ceq 'All' -and -not $Sheet -and -not $Query -and -not $Condition){
        if($null -eq $source){$source=@()}
        $total=$source.Count
        for($i=$Offset;$i -lt [Math]::Min($total,$Offset+$Limit);$i++){
            $rows.Add((ConvertTo-BcWorkbookDisplayRow $source[$i]))
        }
        return [pscustomobject]@{rows=$rows.ToArray();total=$total;offset=$Offset}
    }
    foreach($row in $source){
        if($null -eq $row){continue}
        if($projected){if($row.categories -cnotcontains $Category){continue}}
        elseif($Category -cne 'All' -and (Get-BcWorkbookTechnicalCategory $row.property) -cne $Category){continue}
        if($Sheet -and $row.sheet -cne $Sheet){continue}
        if($Condition -and $row.condition -cne $Condition){continue}
        if($Query -and $ExactCell){if($row.cell -ine $Query.Replace('$','')){continue}}
        elseif($Query){
            $match=$false
            foreach($field in @($row.cell,$row.property,$row.A,$row.B,$row.formulaA.expression,$row.formulaB.expression,$row.formulaA.cache,$row.formulaB.cache,$row.formulaA.decodedExpression,$row.formulaB.decodedExpression,$row.literalA.value,$row.literalB.value)){
                if($null -ne $field -and ([string]$field).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){$match=$true;break}
            }
            if(-not $match){continue}
        }
        if($total -ge $Offset -and $rows.Count -lt $Limit){
            $rows.Add((ConvertTo-BcWorkbookDisplayRow $row))
        }
        $total++
    }
    [pscustomobject]@{rows=$rows.ToArray();total=$total;offset=$Offset}
}


# Consolidate compact diagnostic rows from the retained session, not source files or JSON payloads.
function Get-BcIncompleteSummary {
    param([Parameter(Mandatory)]$Session)
    Assert-BcReadablePresentationSession $Session
    $labels=[ordered]@{MaxCaptureBytes='Captura do arquivo';MaxZipEntries='Quantidade de membros ZIP';MaxZipEntryBytes='Tamanho de membro ZIP';MaxZipTotalBytes='Expansão acumulada ZIP';MaxNestedZipDepth='Profundidade de ZIP interno';MaxXmlBytes='Tamanho XML';MaxXmlCharacters='Caracteres XML';MaxHistoryXmlCharacters='Caracteres do histórico (leitura sequencial)';MaxXmlNodes='Nós XML';MaxCompactXmlEvidenceBytes='Orçamento de evidência XML compacta';ProcessMemoryExhausted='Memória do processo esgotada';MaxHistoryRecords='Registros de histórico';MaxPackageRows='Linhas de evidência';MaxLines='Linhas de texto';MaxCells='Complexidade do diff textual';ZipIntegrity='Integridade ZIP não comprovada';ZipUnsupported='Formato ZIP não suportado ou rejeitado';TextEncoding='Codificação ou caracteres textuais';XmlDepth='Profundidade XML: proteção fixa';XmlDtd='DTD bloqueado por segurança';SourceConsistency='Consistência da origem';SourceRead='Leitura da origem';XmlSyntax='Sintaxe XML';Unclassified='Causa sem limite comprovado'}
    $bounds=Get-BcPackageLimitBounds
    $bounds.MaxCaptureBytes=268435456;$bounds.MaxLines=1000000;$bounds.MaxCells=32000000
    $parameters=$Session.initial.parameters
    $all=@($Session.incompleteCauseRows | Where-Object {$_})
    $groups=@(foreach($group in @($all|Group-Object Cause)){
        $key=[string]$group.Name
        $effective=$null;$ceiling=$null;$suggested='Não determinado';$configurable='Não comprovado'
        $values=@($group.Group|Where-Object {$null -ne $_.Observed})
        $maxObserved=$null;$lower=$false
        if($values.Count){
            $maxObserved=($values|Measure-Object Observed -Maximum).Maximum
            $lower=@($values|Where-Object {$_.Observed -eq $maxObserved -and $_.LowerBound}).Count -gt 0
        }
        if($key -ceq 'ProcessMemoryExhausted'){$configurable='Não por estes limites';$suggested='Reexecutar em processo novo; reduzir concorrência; verificar memória e evidência'}
        if($key -ceq 'MaxCompactXmlEvidenceBytes'){$configurable='Proteção arquitetural';$suggested='Consultar cardinalidade e memória; não elevar indiscriminadamente'}
        if($key -in @('ZipIntegrity','ZipUnsupported','TextEncoding','XmlDepth','XmlDtd','SourceConsistency','SourceRead','XmlSyntax')){$configurable='Não por estes limites';$suggested='Inspecionar evidência original'}
        if($bounds.ContainsKey($key)){
            $ceiling=[long]$bounds[$key]
            if($key -in @('MaxCaptureBytes','MaxLines','MaxCells')){$effective=$parameters.$key}
            else{$effective=$parameters.packageLimits.$key}
            if($null -ne $effective){
                if($effective -ge $ceiling -or ($null -ne $maxObserved -and $maxObserved -gt $ceiling)){
                    $suggested=if($key -ceq 'MaxCells'){'Otimizar motor; consultar perfil de alinhamento'}elseif($key -cin @('MaxLines','MaxXmlNodes','MaxPackageRows')){'Rever representação/paginação; consultar cardinalidade'}else{'Teto atingido ou insuficiente'}
                    $configurable='Sem margem suficiente'
                }else{
                    $candidate=[long][Math]::Min([double]$ceiling,[Math]::Max([double]$effective*1.5,[double]$maxObserved))
                    $suggested=[string]$candidate
                    if($key -ceq 'MaxZipEntryBytes' -and $candidate -gt $parameters.packageLimits.MaxZipTotalBytes){$suggested+='; elevar MaxZipTotalBytes também'}
                    $configurable='Possível; validar'
                    if($key -ceq 'MaxCells'){$suggested+=' (não garante alinhamento)'}
                    if($key -cin @('MaxLines','MaxXmlNodes','MaxPackageRows')){$suggested+=' (validar memória e evidência)'}
                }
            }
        }
        [pscustomobject]@{Cause=$key;Label=$labels[$key];Files=$group.Count;Parameter=$(if($bounds.ContainsKey($key)){$key}else{'—'});Effective=$(if($null -ne $effective){[string]$effective}else{'—'});Observed=$(if($null -ne $maxObserved){$(if($lower){'≥ '})+[string]$maxObserved}else{'—'});Suggested=$suggested;Configurable=$configurable;Rows=@($group.Group)}
    })
    [pscustomobject]@{UniqueFiles=[int]$Session.incompleteCount;Occurrences=$all.Count;Groups=@($groups|Sort-Object @{Expression='Files';Descending=$true},Cause)}
}

# Explicit technical log for a stable or retained diagnostic session, never a certified comparison or full source payload.
function Export-BcIncompleteDiagnosticLog {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][string]$Directory,$PresentationMetrics)
    Assert-BcReadablePresentationSession $Session
    $summary=Get-BcIncompleteSummary $Session
    $staging=[CentralBC.Comparator.TemporaryWorkspace]::Open($Session.initial.rootA,$Session.initial.rootB,$Directory,$Session.initial.rootIdentityA,$Session.initial.rootIdentityB)
    $writer=$null
    try{
        $writer=[IO.StreamWriter]::new($staging,[Text.UTF8Encoding]::new($true,$true),65536,$true)
        $writer.WriteLine('Central BC | Log técnico de execução | NÃO certifica comparação')
        $writer.WriteLine('Sessão: '+$Session.id+' | UTC: '+[DateTime]::UtcNow.ToString('o'))
        $writer.WriteLine('Contém caminhos relativos e mensagens técnicas; revisar antes de compartilhar.')
        $writer.WriteLine('Runtime: '+(ConvertTo-Json -InputObject $Session.initial.runtimeIdentity -Compress -Depth 10))
        $writer.WriteLine('Host: '+$Session.initial.hostVersion+' | SO: '+[Environment]::OSVersion.VersionString+' | processo 64 bits: '+[Environment]::Is64BitProcess)
        $writer.WriteLine('Estado: '+$Session.status+' | início UTC: '+$Session.initial.startedUtc+' | conclusão UTC: '+$Session.final.finishedUtc)
        $writer.WriteLine('CPU lógica: '+$Session.initial.processorCount+' | memória física disponível no início (bytes; -1 indisponível): '+$Session.initial.availablePhysicalBytes)
        $writer.WriteLine('Itens analisados: '+$Session.observedCount+' | pares revalidados: '+$Session.final.revalidatedPairs+' | arquivos revalidados: '+$Session.final.revalidatedFiles)
        $writer.WriteLine('Contagens: '+(ConvertTo-Json -InputObject $Session.counts -Compress -Depth 4))
        $writer.WriteLine('Limites efetivos: '+(ConvertTo-Json -InputObject $Session.initial.parameters -Compress -Depth 10))
        $writer.WriteLine('Armazenamento: '+$Session.storageMode+' | bytes físicos: '+$Session.payloadBytes+' | bytes lógicos: '+$Session.logicalPayloadBytes+' | quota: '+$Session.maxEvidenceBytes)
        $writer.WriteLine('Workers iniciais: '+$Session.initial.initialWorkerLimit+' | serialização em worker: '+$Session.initial.serializationInWorker)
        $writer.WriteLine('Tempos: '+(ConvertTo-Json -InputObject $Session.final.timings -Compress -Depth 10))
        if($null -ne $PresentationMetrics){$writer.WriteLine('Consulta WPF (tempos de eventos, sem nomes ou conteúdo): '+(ConvertTo-Json -InputObject $PresentationMetrics -Compress -Depth 5))}
        $writer.WriteLine('Arquivos incompletos: '+$summary.UniqueFiles+' | ocorrências: '+$summary.Occurrences)
        $writer.WriteLine('=== Causas consolidadas ===')
        foreach($group in $summary.Groups){$writer.WriteLine((ConvertTo-Json -InputObject ($group|Select-Object Cause,Files,Parameter,Effective,Observed,Suggested,Configurable) -Compress -Depth 4))}
        $writer.WriteLine('=== Diagnósticos por arquivo, sem diff ou conteúdo integral ===')
        foreach($issue in @($Session.allIncompleteDiagnostics|Where-Object {$_})){
            $writer.WriteLine((ConvertTo-Json -InputObject $issue -Compress -Depth 12))
        }
        $notices=@($Session.supplementaryDiagnostics|Where-Object {$_})
        $writer.WriteLine('=== Limitações complementares e avisos (não são incompletudes): '+$notices.Count+' ===')
        foreach($notice in $notices){$writer.WriteLine((ConvertTo-Json -InputObject $notice -Compress -Depth 4))}
        $writer.Flush();$writer.Dispose();$writer=$null
        [CentralBC.Comparator.TemporaryWorkspace]::PublishDiagnosticLog($staging,$Session.initial.rootA,$Session.initial.rootIdentityA,$Session.initial.rootB,$Session.initial.rootIdentityB,$Directory,[Threading.CancellationToken]::None)
    }finally{if($writer){$writer.Dispose()};$staging.Dispose()}
}
){throw 'Formato não suportado pela prévia gráfica local.'}
    if($null -eq $Source.size -or [long]$Source.size -lt 1 -or [long]$Source.size -gt 16777216L){throw 'Imagem fora do limite de 16 MiB da prévia local.'}
    if([IO.Path]::IsPathRooted([string]$Source.path)){throw 'Caminho relativo de imagem inválido.'}
    $root=[string]$Session.initial.('root'+$Side);$identity=[string]$Session.initial.('rootIdentity'+$Side)
    $read=[CentralBC.Comparator.ReadOnlyFiles]::Read([IO.Path]::Combine($root,[string]$Source.path),16777216,$true,$root,$identity,[Threading.CancellationToken]::None)
    if($read.Status -cne 'Observed' -or $read.CaptureStatus -cne 'Captured' -or $read.Size -ne $Source.size -or $read.Sha256 -cne $Source.sha256){throw 'Imagem indisponível ou alterada desde a comparação; prévia recusada.'}
    return ,$read.Bytes
}
# Selective authenticated evidence; missing index is distinct from read failure.
function Get-BcPresentationEvidenceSegment {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][int]$Id,[Parameter(Mandatory)][string]$Key,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    Assert-BcReadablePresentationSession $Session
    if(-not $Session.store.HasSegment($Id,$Key)){return [pscustomobject]@{indexed=$false;key=$Key;value=$null}}
    $json=$Session.store.ReadSegment($Id,$Key,$CancellationToken)
    $CancellationToken.ThrowIfCancellationRequested()
    $value=ConvertFrom-Json -InputObject $json -ErrorAction Stop
    [pscustomobject]@{indexed=$true;key=$Key;value=$value}
}
# Presentation-only annotations on omitted arrays. The canonical record and
# the export projection never receive these properties.
function Add-BcSupplementaryArrayIndex($Session,[int]$Id,$Detail){
    foreach($key in $Session.store.SegmentKeys($Id)){
        if($key -cnotmatch '/(?:independentNodes|inventory/uuidDeclarations|inventory/uuidReferences|xmlStructure/differences|xmlComments/[AB]|history[AB]/records)$'){continue}
        $info=$Session.store.GetArraySegment($Id,$key)
        if($null -eq $info -or $info.RowCount -eq 0){continue}
        $parts=$key.TrimStart('/').Split('/')
        $owner=$Detail
        for($i=0;$i -lt $parts.Length-1;$i++){
            if($null -eq $owner){throw 'Indexed supplementary evidence parent missing.'}
            if($owner -is [array]){$owner=$owner[[int]$parts[$i]]}
            else{$owner=$owner.($parts[$i])}
        }
        if($null -eq $owner){throw 'Indexed supplementary evidence parent missing.'}
        $name=$parts[$parts.Length-1]
        if($null -eq $owner.PSObject.Properties[$name] -or @($owner.$name).Count -ne 0){throw 'Supplementary projection did not omit indexed array.'}
        if($null -eq $owner.PSObject.Properties['bcArraySegments']){$owner|Add-Member -NotePropertyName bcArraySegments -NotePropertyValue @{}}
        $owner.bcArraySegments[$name]=$info
    }
}
function Get-BcEvidenceArrayCount($Owner,[string]$Name,[switch]$NonNull){
    if($null -eq $Owner){return 0}
    $info=$null
    if($Owner.bcArraySegments){$info=$Owner.bcArraySegments[$Name]}
    if($null -ne $info){return [int]$info.RowCount}
    if($NonNull){return @($Owner.$Name|Where-Object {$null -ne $_}).Count}
    return @($Owner.$Name).Count
}
# Parse arrays in the same nested-object context as the canonical Pair.
# Windows PowerShell 5.1 has different top-level array pipeline/wrapper
# semantics; unwrapping after pipeline enumeration does not preserve shape.
function ConvertFrom-BcEvidenceArrayJson {
    param([Parameter(Mandatory)][string]$Json,[int]$ExpectedCount)
    $envelope=ConvertFrom-Json -InputObject ('{"items":'+$Json+'}') -ErrorAction Stop
    if($envelope.items -isnot [array] -or $envelope.items.Length -ne $ExpectedCount){throw 'Indexed evidence array cardinality mismatch.'}
    return ,@($envelope.items)
}
function Get-BcEvidenceArrayItems {
    param($Owner,[string]$Name,$Session,[int]$Id,[int]$Skip=0,[int]$Limit=[int]::MaxValue)
    if($null -eq $Owner -or $Limit -le 0){return}
    $info=$null
    if($Owner.bcArraySegments){$info=$Owner.bcArraySegments[$Name]}
    if($null -eq $info){
        $index=0;$emitted=0
        foreach($item in $Owner.$Name){
            if($index++ -lt $Skip){continue}
            if($emitted -ge $Limit){break}
            $item;$emitted++
        }
        return
    }
    if($null -eq $Session){throw 'Deferred evidence requires an authenticated session.'}
    Assert-BcReadablePresentationSession $Session
    $emitted=0
    for($chunk=[int][Math]::Floor($Skip/256.0);$chunk -lt $info.ChunkCount -and $emitted -lt $Limit;$chunk++){
        $json=$Session.store.ReadArrayChunk($Id,$info.Key,$chunk,[Threading.CancellationToken]::None)
        $expected=[Math]::Min(256,$info.RowCount-$chunk*256)
        $items=ConvertFrom-BcEvidenceArrayJson -Json $json -ExpectedCount $expected
        $json=$null
        $start=[Math]::Max(0,$Skip-$chunk*256)
        for($j=$start;$j -lt $items.Count -and $emitted -lt $Limit;$j++){
            $items[$j];$emitted++
        }
        $items=$null
    }
}
function Get-BcPresentationDetail {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][ValidateRange(1,1000000)][int]$Id,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None,[switch]$OmitRawJson,[switch]$LazyMemberDiff,[switch]$LazySupplementary)
    Assert-BcReadablePresentationSession $Session
    if($LazySupplementary){$LazyMemberDiff=$true}
    if($LazyMemberDiff -and -not $OmitRawJson){throw 'Selective detail requires omission of raw JSON.'}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $json=if($LazySupplementary){$Session.store.ReadDetailProjection($Id,$true,$CancellationToken)}elseif($LazyMemberDiff){$Session.store.ReadMemberDiffProjection($Id,$CancellationToken)}else{$Session.store.Read($Id,$CancellationToken)}
    $readMs=$clock.Elapsed.TotalMilliseconds;$rawChars=$json.Length
    $CancellationToken.ThrowIfCancellationRequested()
    $detail=ConvertFrom-Json -InputObject $json -ErrorAction Stop
    $parseEnd=$clock.Elapsed.TotalMilliseconds
    if($LazySupplementary){Add-BcSupplementaryArrayIndex $Session $Id $detail}
    # WPF can release the raw string as soon as it has parsed the verified record.
    # Its raw tab reads the same sealed record only on explicit access.
    if($OmitRawJson){$json=$null}
    $CancellationToken.ThrowIfCancellationRequested()
    # UI/export projection only: the canonical record retains optional ZIP
    # evidence under exclusiveFile, not a fabricated paired package.
    $packageKey='/package'
    if($null -eq $detail.package -and $detail.exclusiveFile.packagePreview){$detail.package=$detail.exclusiveFile.packagePreview;$packageKey='/exclusiveFile/packagePreview'}
    if($null -eq $detail.workbook -and $detail.exclusiveFile.workbookPreview){$detail.workbook=$detail.exclusiveFile.workbookPreview}
    $sections=New-Object 'System.Collections.Generic.List[object]'
    if($detail.file.LiteralPreview){foreach($section in @(Get-BcLiteralPreviewSections $detail.file.LiteralPreview 0 'Arquivo')){$sections.Add($section)}}
    elseif($null -ne $detail.file -and $null -ne $detail.file.Diff){
        $deferred=if($LazyMemberDiff){$Session.store.GetDiffSegment($Id,'/file/Diff/Rows')}else{$null}
        if($null -ne $deferred -and $deferred.RowCount -gt 0){
            $sections.Add([pscustomobject]@{id=0;label='Arquivo';status=$detail.file.Diff.Status;inlineStatus=$detail.file.Diff.InlineStatus;rows=$null;lazyKey=$deferred.Key;rowCount=$deferred.RowCount;indexedReviewable=$deferred.Reviewable})
        }else{
        $sections.Add([pscustomobject]@{id=0;label='Arquivo';status=$detail.file.Diff.Status;inlineStatus=$detail.file.Diff.InlineStatus;rows=@($detail.file.Diff.Rows)})
        }
    }
    if($detail.exclusiveFile.preview.status -ceq 'Complete'){
        $p=$detail.exclusiveFile.preview;$absent=if($p.side -ceq 'A'){'B'}else{'A'}
        $sections.Add([pscustomobject]@{id=0;label=('Arquivo somente '+$p.side+' — '+$absent+' inexistente');status='Complete';inlineStatus='NotApplicable';rows=@([CentralBC.Comparator.ExactText]::ProjectExclusive([string]$p.text,[string]$p.side,[int]$p.maxLines))})
    }
    $entries=if($LazyMemberDiff){,@(Get-BcPackageDisplayEntries $detail.package '' $packageKey)}else{,@(Get-BcPackageDisplayEntries $detail.package)}
    $entryNumber=0
    foreach($entry in $entries){
        $entryNumber++
        if($entry.literalPreview){foreach($section in @(Get-BcLiteralPreviewSections $entry.literalPreview $entryNumber $entry.path)){$sections.Add($section)}}
        elseif($null -ne $entry.diff){
            $deferred=if($LazyMemberDiff -and $entry.evidenceSegmentKey){$Session.store.GetDiffSegment($Id,($entry.evidenceSegmentKey+'/diff/rows'))}else{$null}
            if($null -ne $deferred -and $deferred.RowCount -gt 0){
                $sections.Add([pscustomobject]@{id=$entryNumber;label=$entry.path;status=$entry.diff.status;inlineStatus=$entry.diff.inlineStatus;rows=$null;lazyKey=$deferred.Key;rowCount=$deferred.RowCount;indexedReviewable=$deferred.Reviewable})
            }else{
                $sections.Add([pscustomobject]@{id=$entryNumber;label=$entry.path;status=$entry.diff.status;inlineStatus=$entry.diff.inlineStatus;rows=@($entry.diff.rows)})
            }
        }elseif($entry.preview.status -ceq 'Complete'){
            $p=$entry.preview;$absent=if($p.side -ceq 'A'){'B'}else{'A'}
            $sections.Add([pscustomobject]@{id=$entryNumber;label=($entry.path+' — somente '+$p.side+'; '+$absent+' inexistente');status='Complete';inlineStatus='NotApplicable';rows=@([CentralBC.Comparator.ExactText]::ProjectExclusive([string]$p.text,[string]$p.side,[int]$p.maxLines))})
        }
    }
    $overview=Get-BcEvidenceOverview $detail -ProjectedEntries $entries
    $view=[pscustomobject]@{id=$Id;sessionId=$Session.id;detail=$detail;json=$json;diffSections=$sections.ToArray();overview=$overview;imageSections=@(Get-BcImagePreviewSections $detail $overview.entries);noTextDiffMessage=(Get-BcNoTextDiffMessage $detail)}
    if($OmitRawJson){$view|Add-Member -NotePropertyName timings -NotePropertyValue ([pscustomobject]@{storeReadMs=$readMs;jsonParseMs=$parseEnd-$readMs;projectionMs=$clock.Elapsed.TotalMilliseconds-$parseEnd;rawUtf16Chars=$rawChars})}
    $view
}


# Hydrate only the active member's diff. Counts from the producer are checked
# before the UI can review or navigate the section.
function Get-BcDeferredMemberDiffRows {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][int]$Id,[Parameter(Mandatory)]$Section,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    Assert-BcReadablePresentationSession $Session
    if(-not $Section.lazyKey){return ,@($Section.rows)}
    $json=$Session.store.ReadSegment($Id,[string]$Section.lazyKey,$CancellationToken)
    $CancellationToken.ThrowIfCancellationRequested()
    $rows=ConvertFrom-BcEvidenceArrayJson -Json $json -ExpectedCount ([int]$Section.rowCount)
    $reviewable=$false
    foreach($line in $rows){if($null -ne $line -and $line.Kind -cne 'Equal'){$reviewable=$true;break}}
    if($reviewable -ne [bool]$Section.indexedReviewable){throw 'Deferred member reviewability mismatch.'}
    return ,$rows
}
# Direct member-diff paging with authenticated chunks and original indices.
function Get-BcDeferredDiffIndexInfo($Session,[int]$Id,$Section){
    if(-not $Section.lazyKey){return $null}
    Assert-BcReadablePresentationSession $Session
    $info=$Session.store.GetArraySegment($Id,[string]$Section.lazyKey)
    if($null -ne $info -and $info.RowCount -ne [int]$Section.rowCount){throw 'Deferred diff index cardinality mismatch.'}
    return $info
}
function Read-BcDeferredDiffChunk($Session,[int]$Id,$Info,[int]$Chunk,[Threading.CancellationToken]$Token){
    $Token.ThrowIfCancellationRequested()
    $json=$Session.store.ReadArrayChunk($Id,$Info.Key,$Chunk,$Token)
    $Token.ThrowIfCancellationRequested()
    return ,(ConvertFrom-BcEvidenceArrayJson -Json $json -ExpectedCount ([Math]::Min(256,$Info.RowCount-$Chunk*256)))
}
function Get-BcDeferredDiffPage {
    param($Session,[int]$Id,$Section,[ValidateRange(0,2000000)][int]$Offset=0,
        [ValidateRange(1,500)][int]$Limit=100,[Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $Token.ThrowIfCancellationRequested()
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info){throw 'Deferred diff has no paged index.'}
    $last=[Math]::Min($info.RowCount,$Offset+$Limit)
    $rows=[Collections.Generic.List[object]]::new()
    for($chunk=[int][Math]::Floor($Offset/256.0);$Offset -lt $last -and $chunk -lt $info.ChunkCount -and $chunk*256 -lt $last;$chunk++){
        $items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token
        for($i=[Math]::Max($Offset,$chunk*256);$i -lt [Math]::Min($last,($chunk+1)*256);$i++){
            $Token.ThrowIfCancellationRequested()
            $rows.Add((ConvertTo-BcDiffDisplayRow $items[$i-$chunk*256] $i))
        }
        $items=$null
    }
    [pscustomobject]@{total=$info.RowCount;offset=$Offset;limit=$Limit;rows=$rows.ToArray()}
}
# Build coordinate/flag arrays by reading authenticated chunks in order.
function New-BcDeferredDiffLayout {
    param($Session,[int]$Id,$Section,[switch]$Fold,[switch]$Split,
        [ValidateRange(0,100)][int]$Context=3,[Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info){throw 'Deferred diff has no paged index.'}
    $builder=[CentralBC.Comparator.DiffLayoutBuilder]::new($info.RowCount,[bool]$Fold,[bool]$Split,$Context)
    for($chunk=0;$chunk -lt $info.ChunkCount;$chunk++){
        $items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token
        foreach($row in $items){
            $Token.ThrowIfCancellationRequested()
            $builder.Add([string]$row.Kind,[int]$row.LineA,[int]$row.LineB,[int]$row.AlignedLine,($row.InlineStatus -ceq 'Complete'))
        }
        $items=$null;$row=$null
    }
    $builder.Finish()
}
function Get-BcDeferredProjectedDiffPage {
    param($Session,[int]$Id,$Section,[CentralBC.Comparator.DiffLayoutIndex]$Layout,
        [switch]$Split,[ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,
        [Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info -or $Layout.OriginalTotal -ne $info.RowCount){throw 'Deferred layout cardinality mismatch.'}
    $items=$null;$current=-1
    $rows=[Collections.Generic.List[object]]::new()
    $end=[Math]::Min($Layout.Count,$Offset+$Limit)
    for($i=$Offset;$i -lt $end;$i++){
        $Token.ThrowIfCancellationRequested()
        $entry=$Layout.Get($i)
        if($entry.kind -ceq 'Context'){
            $display=ConvertTo-BcContextDisplayRow $entry
        }else{
            $pair=[Collections.Generic.List[object]]::new()
            for($j=$entry.start;$j -lt $entry.start+$entry.count;$j++){
                $chunk=[int][Math]::Floor($j/256.0)
                if($chunk -ne $current){$items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token;$current=$chunk}
                $pair.Add((ConvertTo-BcDiffDisplayRow $items[$j-$chunk*256] $j))
            }
            if($entry.kind -ceq 'Aligned'){
                if(-not $Split){throw 'Aligned item in unified layout.'}
                $rows.Add((ConvertTo-BcAlignedDiffDisplayRow ($pair.ToArray()) $entry.start));continue
            }
            $display=$pair[0]
        }
        if($Split){$display=ConvertTo-BcSplitSingleDisplayRow $display}
        $rows.Add($display)
    }
    [pscustomobject]@{total=$Layout.Count;offset=$Offset;limit=$Limit;rows=$rows.ToArray();originalTotal=$info.RowCount}
}
function Find-BcDeferredDiffMatch {
    param($Session,[int]$Id,$Section,[ValidateRange(-1,2000000)][int]$Index=-1,
        [AllowEmptyString()][string]$Query='', [switch]$Change,[switch]$Previous,
        [Threading.CancellationToken]$Token=[Threading.CancellationToken]::None)
    $Token.ThrowIfCancellationRequested()
    $info=Get-BcDeferredDiffIndexInfo $Session $Id $Section
    if($null -eq $info){throw 'Deferred diff has no paged index.'}
    if(-not $Change -and [string]::IsNullOrEmpty($Query)){return -1}
    $i=if($Previous){[Math]::Min($Index-1,$info.RowCount-1)}else{$Index+1}
    $step=if($Previous){-1}else{1}
    $current=-1;$items=$null
    while($i -ge 0 -and $i -lt $info.RowCount){
        $Token.ThrowIfCancellationRequested()
        $chunk=[int][Math]::Floor($i/256.0)
        if($chunk -ne $current){
            $items=$null
            $items=Read-BcDeferredDiffChunk $Session $Id $info $chunk $Token
            $current=$chunk
        }
        $row=$items[$i-$chunk*256]
        if($Change){if($row.Kind -cne 'Equal'){return $i}}
        elseif(([string]$row.Text).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){return $i}
        $i+=$step
    }
    return -1
}
function Get-BcDirectoryPresentationPage {
    param([Parameter(Mandatory)]$Session,[string]$Directory='',
        [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    Assert-BcReadablePresentationSession $Session
    $rows=@($Session.store.DirectoryPage($Directory,$Offset,$Limit))
    [pscustomobject]@{sessionId=$Session.id;directory=$Directory;offset=$Offset;limit=$Limit;rows=$rows;total=$Session.store.DirectoryChildCount($Directory);
        counts=$Session.store.DirectoryCounts($Directory)}
}
function Get-BcNextDifference {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
        [ValidateRange(-1,2000000)][int]$Index=-1,[switch]$Previous)
    if($Previous){
        for($i=[Math]::Min($Index-1,$Rows.Count-1);$i -ge 0;$i--){if($Rows[$i].Kind -cne 'Equal'){return $i}}
    }else{
        for($i=$Index+1;$i -lt $Rows.Count;$i++){if($Rows[$i].Kind -cne 'Equal'){return $i}}
    }
    return -1
}


function Get-BcFolderPresentationPage {
    param([Parameter(Mandatory)]$Session,[string]$Directory='',
        [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    Assert-BcReadablePresentationSession $Session
    [pscustomobject]@{sessionId=$Session.id;directory=$Directory;offset=$Offset;limit=$Limit;
        total=$Session.store.DirectoryFolderCount($Directory);
        rows=@($Session.store.DirectoryFolderPage($Directory,$Offset,$Limit))}
}
function Get-BcEvidenceOverview {
    param([Parameter(Mandatory)]$Detail,[AllowEmptyCollection()][object[]]$ProjectedEntries)
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('Condição: '+(Get-BcFileConditionLabel $Detail.identity.Condition))
    if($null -ne $Detail.file){
        $file=$Detail.file
        $lines.Add('Caminho físico: '+$file.RelativePath)
        $lines.Add('Binário: '+(Get-BcFileConditionLabel $file.BinaryStatus)+' | Conteúdo: '+(Get-BcPresentationLabel $file.ContentKind)+' | Texto: '+(Get-BcPresentationLabel $file.TextStatus))
        $lines.Add('A bytes: '+$file.SizeA+' | SHA-256: '+$file.Sha256A)
        $lines.Add('B bytes: '+$file.SizeB+' | SHA-256: '+$file.Sha256B)
        if($file.FileReview){
            $lines.Add('Prioridade de revisão: '+(Get-BcPresentationLabel $file.FileReview))
            if($file.FileReview -ceq 'ReviewIdeal'){$lines.Add('Somente EOL: conteúdo, codificação e BOM preservados.')}
            else{$lines.Add('Diferença não comprovada como exclusivamente EOL.')}
        }
        if($file.EncodingA -or $file.EncodingB){
            $lines.Add('Codificação A: '+$file.EncodingA+' | BOM: '+$file.BomA)
            $lines.Add('Codificação B: '+$file.EncodingB+' | BOM: '+$file.BomB)
        }
        if($file.Diff){$lines.Add('Diff: '+(Get-BcPresentationLabel $file.Diff.Status)+' | Intralinha: '+(Get-BcInlinePresentationLabel $file.Diff.InlineStatus));if($file.Diff.InlineDiagnostic){$lines.Add($file.Diff.InlineDiagnostic)}}
        if($file.Diagnostic -and $null -eq $Detail.package){$lines.Add('Diagnóstico: '+$file.Diagnostic)}
    }
    if($null -ne $Detail.exclusiveFile){
        $f=$Detail.exclusiveFile
        $lines.Add('Lado exclusivo: '+$f.side+' | '+$f.path+' | '+$f.status)
        $lines.Add('Arquivo inexistente no lado '+$(if($f.side -ceq 'A'){'B'}else{'A'})+'.')
        if($f.preview){
            $lines.Add('Prévia textual: '+(Get-BcPresentationLabel $f.preview.status))
            if($f.preview.status -ceq 'Complete'){$lines.Add('Linhas: '+$f.preview.lineCount+' | Codificação: '+$f.preview.encoding+' | BOM: '+$f.preview.bom)}
            elseif($f.preview.diagnostic){$lines.Add('Limitação complementar: '+$f.preview.diagnostic)}
        }
        if($f.imagePreview){
            $p=$f.imagePreview
            if($p.status -ceq 'Captured'){$lines.Add('Prévia PNG capturada: '+$p.width+' × '+$p.height+' px; somente '+$f.side+'; não é comparação de pixels.')}
            else{$lines.Add('Prévia de imagem indisponível: '+$p.diagnostic)}
        }
        $lines.Add('Bytes: '+$f.size+' | SHA-256: '+$f.sha256)
    }
    if($null -ne $Detail.conflictFile){
        $f=$Detail.conflictFile
        $lines.Add('Conflito arquivo/diretório: arquivo no lado '+$f.side+'; outro lado é diretório.')
        $lines.Add('Bytes: '+$f.size+' | SHA-256: '+$f.sha256+' | '+$f.status)
    }
    if($null -ne $Detail.xmlStructure){
        $lines.Add('XML externo: '+$Detail.xmlStructure.status+' | Diferenças: '+(Get-BcEvidenceArrayCount $Detail.xmlStructure 'differences'))
        if($Detail.xmlStructure.doctypeIgnored){$lines.Add('DOCTYPE externo não resolvido; comparação estrutural sem validação DTD. Original preservado no diff.')}
    }
    if($Detail.workbook){$lines.Add('Excel: '+$Detail.workbook.status+' | Diferenças projetadas: '+@($Detail.workbook.rows).Count+' | '+$Detail.workbook.diagnostic)}
    $entries=@()
    if($null -ne $Detail.package){
        $package=$Detail.package
        $lines.Add('ZIP: '+(Get-BcPresentationLabel $package.packageCondition)+' | '+$package.status)
        $lines.Add('Cobertura dos membros: '+$package.memberCoverage)
        if($package.definitionReview){
            $lines.Add('Revisão da Definition: '+(Get-BcPresentationLabel $package.definitionReview.priority))
            foreach($trigger in @($package.definitionReview.triggers|Where-Object {$null -ne $_})){
                $lines.Add('Gatilho: '+$trigger.path+' | '+(Get-BcPresentationLabel $trigger.condition))
            }
            if($package.definitionReview.diagnostic){$lines.Add([string]$package.definitionReview.diagnostic)}
            $lines.Add('Consulte a aba ZIP para todos os membros divergentes, inclusive os que não definem a prioridade.')
        }
        if($package.packageKindA){$lines.Add('Estrutura ZIP A/B: '+(Get-BcPresentationLabel $package.packageKindA)+' / '+(Get-BcPresentationLabel $package.packageKindB));$lines.Add('Cobertura do diff interno: '+(Get-BcPresentationLabel $package.diffCoverage))}
        if($package.packageCondition -ceq 'PackagingOnly' -and $package.status -ceq 'ObservedInternalBytes'){
            $lines.Add((Get-BcNoTextDiffMessage $Detail))
        }
        foreach($side in @('A','B')){
            $definition=$package.('definition'+$side)
            if($null -ne $definition){
                $lines.Add('Definition '+$side+': '+$definition.status+' | Nome lógico: '+$definition.metadata.name+' | XML: '+$definition.entry)
                if($definition.metadata){$lines.Add('Tipo '+$side+': '+$definition.metadata.modelType+' | Subtipo: '+$definition.metadata.subModelType)}
                if($definition.inventory){
                    $inv=$definition.inventory
                    $lines.Add('Inventário XML '+$side+': '+$inv.status+' | Nós: '+$inv.nodeCount+' | Elementos: '+$inv.elementCount+' | Atributos: '+$inv.attributeCount)
                    $lines.Add('UUID '+$side+': '+(Get-BcEvidenceArrayCount $inv 'uuidDeclarations' -NonNull)+' declarações candidatas | '+(Get-BcEvidenceArrayCount $inv 'uuidReferences' -NonNull)+' referências candidatas')
                    if($inv.diagnostic){$lines.Add([string]$inv.diagnostic)}
                }
                if($definition.diagnostic){$lines.Add('Diagnóstico '+$side+': '+$definition.diagnostic)}
            }
        }
        if($package.xmlStructure){$lines.Add('XML principal: '+$package.xmlStructure.status+' | Diferenças estruturais XML: '+(Get-BcEvidenceArrayCount $package.xmlStructure 'differences'))}
        $entries=if($PSBoundParameters.ContainsKey('ProjectedEntries')){,@($ProjectedEntries)}else{,@(Get-BcPackageDisplayEntries $package)}
        $lines.Add('Entradas ZIP no nível externo: '+@($package.entries|Where-Object {$null -ne $_}).Count)
        $lines.Add('Entradas ZIP exibidas (todos os níveis observados): '+$entries.Count)
        if($package.nestedBudget){
            $budget=$package.nestedBudget
            $lines.Add(('Orçamento cumulativo ZIP: entradas A/B {0}/{1} de {2} por lado; bytes A/B {3}/{4} de {5} por lado; linhas reservadas {6}/{7}; profundidade máxima {8}' -f $budget.reservedEntriesA,$budget.reservedEntriesB,$budget.maxEntriesPerSide,$budget.reservedBytesA,$budget.reservedBytesB,$budget.maxExpandedBytesPerSide,$budget.retainedDiffRows,$budget.maxDiffRows,$budget.maxDepth))
        }
        $entryCounts=@{Equal=0;Different=0;OnlyA=0;OnlyB=0}
        foreach($entry in $entries){
            $kind=[string]$entry.condition
            if($kind -cin @('Equal','Different','OnlyA','OnlyB')){$entryCounts[$kind]++}
        }
        foreach($kind in @('Equal','Different','OnlyA','OnlyB')){
            $lines.Add('Entradas internas - '+(Get-BcPresentationLabel $kind)+': '+$entryCounts[$kind])
        }
        if($package.memberCoverage -cne 'VerifiedAllMembers' -and $package.status -cne 'ObservedInternalBytes'){$lines.Add('Contagens internas são observadas, não comprovam cobertura completa.')}
        elseif($package.status -ceq 'Partial'){$lines.Add('Membros verificados integralmente; análise complementar incompleta.')}
        $lines.Add('Conflitos arquivo/diretório internos: '+@($package.pathConflicts|Where-Object {$null -ne $_}).Count)
        foreach($conflict in @($package.pathConflicts|Where-Object {$null -ne $_}|Select-Object -First 20)){
            $lines.Add($conflict.path+' | A: '+$conflict.kindA+' | B: '+$conflict.kindB)
        }
        if($package.xmlStructure.xmlComments){$lines.Add('Comentários XML observados: A '+(Get-BcEvidenceArrayCount $package.xmlStructure.xmlComments 'A')+' | B '+(Get-BcEvidenceArrayCount $package.xmlStructure.xmlComments 'B'))}
        if($package.diagnostic){$lines.Add('Diagnóstico ZIP: '+$package.diagnostic)}
    }
    [pscustomobject]@{summary=($lines.ToArray() -join [Environment]::NewLine);entries=$entries}
}
# Human-readable view of confirmed history fields, no guessed prior values.
function Format-BcEntryEvidence {
    param([Parameter(Mandatory)]$Entry,$Session,[int]$Id)
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('Entrada: '+$Entry.path+' | '+(Get-BcPresentationLabel $Entry.condition)+' | '+(Get-BcPresentationLabel $Entry.role))
    $lines.Add('A bytes: '+$Entry.sizeA+' | SHA-256: '+$Entry.sha256A)
    $lines.Add('B bytes: '+$Entry.sizeB+' | SHA-256: '+$Entry.sha256B)
    if($Entry.crc32A -or $Entry.crc32B){$lines.Add('CRC-32 verificado A/B: '+$Entry.crc32A+' / '+$Entry.crc32B)}
    $lines.Add('Texto: '+(Get-BcPresentationLabel $Entry.textStatus))
    if($Entry.imagePreview){
        $p=$Entry.imagePreview
        if($p.status -ceq 'Captured'){$lines.Add('Prévia PNG: '+$p.width+' × '+$p.height+' px; somente '+$p.side+'. Consulte Imagem.')}
        else{$lines.Add('Prévia PNG indisponível: '+$p.diagnostic)}
    }
    if($Entry.preview){
        $lines.Add('Prévia unilateral '+$Entry.preview.side+': '+$Entry.preview.status)
        if($Entry.preview.status -ceq 'Complete'){$lines.Add('Linhas: '+$Entry.preview.lineCount+' | Codificação: '+$Entry.preview.encoding+' | BOM: '+$Entry.preview.bom)}
        elseif($Entry.preview.diagnostic){$lines.Add('Limitação complementar: '+$Entry.preview.diagnostic)}
    }
    if($Entry.nestedPackage){
        $nested=$Entry.nestedPackage
        $lines.Add('ZIP aninhado: '+(Get-BcPresentationLabel $nested.packageCondition)+' | '+(Get-BcPresentationLabel $nested.status)+' | '+(Get-BcPresentationLabel $nested.diffCoverage))
        if($nested.diagnostic){$lines.Add('Diagnóstico ZIP interno: '+$nested.diagnostic)}
        if($nested.definitionA -or $nested.definitionB){
            $lines.Add((Get-BcEvidenceOverview ([pscustomobject]@{package=$nested})).summary)
            if($nested.xmlStructure -or $nested.definitionA.inventory -or $nested.definitionB.inventory){$lines.Add((Format-BcXmlEvidence ([pscustomobject]@{package=$nested}) -Session $Session -Id $Id))}
        }
    }
    elseif($Entry.condition -ceq 'Different' -and $Entry.textStatus -ceq 'NotApplicableNestedZip'){$lines.Add('ZIP aninhado: tamanho e SHA-256 do membro verificados; conteúdo interno do ZIP aninhado não inspecionado.')}
    elseif($Entry.condition -ceq 'Different' -and -not $Entry.diff -and -not $Entry.xmlStructure -and -not $Entry.workbook -and $Entry.textStatus -clike 'NotApplicable*'){$lines.Add('Diferença binária interna comprovada; sem leitor de diff detalhado para este formato.')}
    foreach($side in @('A','B')){
        $history=$Entry.('history'+$side)
        if($null -eq $history){continue}
        $recordCount=Get-BcEvidenceArrayCount $history 'records' -NonNull
        $records=@(Get-BcEvidenceArrayItems $history 'records' $Session $Id -Limit 100 | Where-Object {$null -ne $_})
        if($history.status -ceq 'PartialKnownFields'){$lines.Add('Projeção semântica parcial; XML literal integral preservado no JSON, sem inferência de significado.')}
        $lines.Add('Histórico '+$side+': '+$history.status+' | Registros: '+$recordCount)
        if($history.diagnostic){$lines.Add([string]$history.diagnostic)}
        foreach($record in @($records|Select-Object -First 100)){
            $lines.Add(('#{0} | {1} | {2} | {3} | {4}/{5} | {6} | Novo valor: {7}' -f $record.index,$record.timestampLiteral,$record.user,$record.property,$record.parentName,$record.nodeName,$record.nodeType,$record.newValue))
        }
        if($recordCount -gt 100){$lines.Add('Resumo limitado aos primeiros 100 registros; consulte Evidência JSON para todos os campos capturados.')}
    }
    if($null -ne $Entry.xmlStructure){$lines.Add('XML: '+$Entry.xmlStructure.status+' | Diferenças: '+(Get-BcEvidenceArrayCount $Entry.xmlStructure 'differences'));if($Entry.xmlStructure.doctypeIgnored){$lines.Add('DOCTYPE externo não resolvido; comparação estrutural sem validação DTD. Original preservado no diff.')}}
    if($Session -and $Entry.evidenceSegmentKey){
        # This is a compact projection: deferred arrays are intentionally not
        # represented as empty canonical evidence in the displayed JSON.
        $lines.Add('--- Evidência estruturada da entrada (projeção; arrays com bcArraySegments são consultados sob demanda; conteúdo integral na Evidência JSON) ---')
        $lines.Add((ConvertTo-Json -InputObject (Get-BcEntryOverview $Entry) -Depth 100 -WarningAction Stop))
    }else{
        $lines.Add('--- Evidência estruturada da entrada ---')
        $lines.Add((ConvertTo-Json -InputObject (Get-BcEntryOverview $Entry) -Depth 100 -WarningAction Stop))
    }
    $lines.ToArray() -join [Environment]::NewLine
}
function Get-BcEntryOverview {
    param([Parameter(Mandatory)]$Entry)
    $Entry|Select-Object path,role,contentKind,condition,sizeA,sizeB,sha256A,sha256B,crc32A,crc32B,textStatus,
        xmlStructure,historyA,historyB,workbook
}


# Search is a projection of captured literal rows, never a second diff.
function Find-BcDiffLine {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyString()][string]$Query,
          [ValidateRange(-1,2000000)][int]$After=-1)
    if([string]::IsNullOrEmpty($Query)){return -1}
    for($i=$After+1;$i -lt $Rows.Count;$i++){
        if(([string]$Rows[$i].Text).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){return $i}
    }
    return -1
}


# A context projection contains original row indices; it never deletes evidence.
# Context folds only contiguous Equal rows outside the chosen radius.
function Get-BcDiffContextIndex {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [ValidateRange(0,100)][int]$Context=3)
    if($Rows.Count -ge 4096){
        # Member enumeration is bounded to the existing rows; native code projects
        # indices only. Fall back if the shape cannot preserve one kind per row.
        $kinds=@($Rows.Kind)
        if($kinds.Count -eq $Rows.Count){
            [CentralBC.Comparator.DiffContextProjection]::Build([string[]]$kinds,$Context)
            return
        }
    }
    $result=New-Object 'System.Collections.Generic.List[object]'
    $i=0
    while($i -lt $Rows.Count){
        if($Rows[$i].Kind -cne 'Equal'){
            $result.Add([pscustomobject]@{kind='Row';start=$i;count=1});$i++;continue
        }
        $start=$i
        while($i -lt $Rows.Count -and $Rows[$i].Kind -ceq 'Equal'){$i++}
        $end=$i
        $leading=if($start -gt 0){[Math]::Min($Context,$end-$start)}else{0}
        $trailing=if($end -lt $Rows.Count){[Math]::Min($Context,$end-$start-$leading)}else{0}
        for($j=$start;$j -lt $start+$leading;$j++){$result.Add([pscustomobject]@{kind='Row';start=$j;count=1})}
        $hidden=$end-$start-$leading-$trailing
        if($hidden -gt 0){$result.Add([pscustomobject]@{kind='Context';start=$start+$leading;count=$hidden})}
        for($j=$end-$trailing;$j -lt $end;$j++){$result.Add([pscustomobject]@{kind='Row';start=$j;count=1})}
    }
    $result.ToArray()
}
function ConvertTo-BcContextDisplayRow($item){
[pscustomobject]@{index=$item.start;kind='Context';hiddenCount=$item.count;original=$null;
                segments=@([pscustomobject]@{text=("$($item.count) linhas iguais ocultas — desmarque Recolher contexto para mostrar");tone='Equal';changed=$false});
                segmentsA=@([pscustomobject]@{text=("$($item.count) linhas iguais ocultas — desmarque Recolher contexto para mostrar");tone='Equal';changed=$false});segmentsB=@()}
}
function Get-BcDiffContextPage {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
          [ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    $end=[Math]::Min($Index.Count,$Offset+$Limit)
    $page=@(for($i=$Offset;$i -lt $end;$i++){
        $item=$Index[$i]
        if($item.kind -ceq 'Row'){
            ConvertTo-BcDiffDisplayRow $Rows[$item.start] $item.start
        }else{
            ConvertTo-BcContextDisplayRow $item
        }
    })
    [pscustomobject]@{total=$Index.Count;offset=$Offset;limit=$Limit;rows=$page;originalTotal=$Rows.Count}
}
function Get-BcCapturedLineForCopy {
    param([Parameter(Mandatory)]$Row)
    if($Row.kind -ceq 'Context' -or $null -eq $Row.original){throw 'Select a visible captured line.'}
    # Includes the original terminator; clipboard may normalize on paste.
    [string]$Row.original
}

# Split projection: collapse only adjacent, reciprocal, officially aligned rows.
# The unified edit script is unchanged and each original row remains addressable.
function Get-BcSplitIndex {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [AllowEmptyCollection()][object[]]$ContextIndex)
    $folded=$PSBoundParameters.ContainsKey('ContextIndex')
    $length=if($folded){$ContextIndex.Count}else{$Rows.Count}
    # Unfolded mode no longer materializes a second full array of one-row objects.
    for($i=0;$i -lt $length;$i++){
        $entry=if($folded){$ContextIndex[$i]}else{$null}
        $start=if($folded){$entry.start}else{$i}
        if((-not $folded -or $entry.kind -ceq 'Row') -and $i+1 -lt $length){
            $nextIsAdjacent= -not $folded -or ($ContextIndex[$i+1].kind -ceq 'Row' -and $ContextIndex[$i+1].start -eq $start+1)
            if($nextIsAdjacent){
                $x=$Rows[$start];$y=$Rows[$start+1]
                $a=if($x.Kind -ceq 'Remove'){$x}elseif($y.Kind -ceq 'Remove'){$y}
                $b=if($x.Kind -ceq 'Add'){$x}elseif($y.Kind -ceq 'Add'){$y}
                if($null -ne $a -and $null -ne $b -and $a.InlineStatus -ceq 'Complete' -and $b.InlineStatus -ceq 'Complete' -and
                   $null -ne $a.AlignedLine -and $null -ne $b.AlignedLine -and
                   $a.AlignedLine -eq $b.LineB -and $b.AlignedLine -eq $a.LineA){
                    [pscustomobject]@{kind='Aligned';start=$start;count=2}
                    $i++;continue
                }
            }
        }
        if($folded){$entry}else{[pscustomobject]@{kind='Row';start=$start;count=1}}
    }
}
function ConvertTo-BcAlignedDiffDisplayRow($pair,[int]$Index){
$a=if($pair[0].kind -ceq 'Remove'){$pair[0]}else{$pair[1]}
            $b=if($pair[0].kind -ceq 'Add'){$pair[0]}else{$pair[1]}
            [pscustomobject]@{kind='Aligned';index=$Index;lineA=$a.lineA;lineB=$b.lineB;
                textA=$a.textA;textB=$b.textB;endingA=$a.endingA;endingB=$b.endingB;
                segmentsA=$a.segmentsA;segmentsB=$b.segmentsB;originalA=$a.original;originalB=$b.original;
                eolOnly=($a.eolOnly -and $b.eolOnly);toneA=$(if($a.eolOnly -and $b.eolOnly){'Equal'}else{'Remove'});toneB=$(if($a.eolOnly -and $b.eolOnly){'Equal'}else{'Add'})}
}
function ConvertTo-BcSplitSingleDisplayRow($row){
$row|Add-Member -NotePropertyName toneA -NotePropertyValue $(if($row.kind -ceq 'Remove'){'Remove'}else{'Equal'})
            $row|Add-Member -NotePropertyName toneB -NotePropertyValue $(if($row.kind -ceq 'Add'){'Add'}else{'Equal'})
            $row
}
function Get-BcSplitPresentationPage {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
          [ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,
          [AllowEmptyCollection()][object[]]$ProjectedRows,[int]$ProjectedStart=0)
    $end=[Math]::Min($Index.Count,$Offset+$Limit)
    $reuse=$PSBoundParameters.ContainsKey('ProjectedRows')
    if($reuse -and $end -gt $Offset){
        $first=$Index[$Offset].start;$last=$Index[$end-1]
        if($ProjectedStart -ne $first -or $ProjectedRows.Count -ne ($last.start+$last.count-$first)){throw 'Invalid shared diff projection range.'}
    }
    $page=@(for($i=$Offset;$i -lt $end;$i++){
        $item=$Index[$i]
        if($item.kind -ceq 'Aligned'){
            $pair=if($reuse){$ProjectedRows[($item.start-$ProjectedStart)..($item.start-$ProjectedStart+1)]}else{
                ConvertTo-BcDiffDisplayRow $Rows[$item.start] $item.start
                ConvertTo-BcDiffDisplayRow $Rows[$item.start+1] ($item.start+1)
            }
            ConvertTo-BcAlignedDiffDisplayRow $pair $item.start
        }else{
            $row=if($reuse -and $item.kind -ceq 'Row'){
                $source=$ProjectedRows[$item.start-$ProjectedStart]
                if($source.index -ne $item.start){throw 'Shared diff row identity mismatch.'}
                $source.PSObject.Copy()
            }elseif($item.kind -ceq 'Row'){ConvertTo-BcDiffDisplayRow $Rows[$item.start] $item.start}else{(Get-BcDiffContextPage -Rows $Rows -Index @($item) -Limit 1).rows[0]}
            ConvertTo-BcSplitSingleDisplayRow $row
        }
    })
    [pscustomobject]@{total=$Index.Count;offset=$Offset;limit=$Limit;rows=$page;originalTotal=$Rows.Count}
}
function Get-BcSplitCapturedLineForCopy {
    param([Parameter(Mandatory)]$Row,[ValidateSet('A','B')][string]$Side)
    if($Row.kind -ceq 'Aligned'){
        if(-not $Side){throw 'Selecione a coluna A ou B para copiar a linha alinhada.'}
        return [string]$Row.('original'+$Side)
    }
    if(($Row.kind -cin @('Remove','LiteralA') -and $Side -ceq 'B') -or ($Row.kind -cin @('Add','LiteralB') -and $Side -ceq 'A')){
        throw 'A coluna selecionada não contém linha capturada.'
    }
    Get-BcCapturedLineForCopy $Row
}
# Binary search on the ordered, lossless projection (no diff recomputation).
function Find-BcProjectedIndex {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,[int]$OriginalIndex)
    $low=0;$high=$Index.Count-1
    while($low -le $high){
        $mid=$low+[int][Math]::Floor(($high-$low)/2)
        $item=$Index[$mid]
        if($OriginalIndex -lt $item.start){$high=$mid-1}
        elseif($OriginalIndex -ge $item.start+$item.count){$low=$mid+1}
        else{return $mid}
    }
    return -1
}
# Navigate visible changed items without visiting the same aligned row twice.
function Get-BcProjectedDifference {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Index,
          [int]$OriginalIndex=-1,[switch]$Previous)
    if($Index.Count -eq 0){return -1}
    $current=Find-BcProjectedIndex -Index $Index -OriginalIndex $OriginalIndex
    if($Previous){
        for($i=$current-1;$i -ge 0;$i--){if($Index[$i].kind -cne 'Context' -and $Rows[$Index[$i].start].Kind -cne 'Equal'){return $Index[$i].start}}
    }else{
        for($i=$current+1;$i -lt $Index.Count;$i++){if($Index[$i].kind -cne 'Context' -and $Rows[$Index[$i].start].Kind -cne 'Equal'){return $Index[$i].start}}
    }
    return -1
}
function Format-BcXmlEvidence {
    param($Detail,$Session,[int]$Id)
    $structure=$Detail.xmlStructure
    if($null -eq $structure -and $null -ne $Detail.package){$structure=$Detail.package.xmlStructure}
    if($null -eq $structure -and $null -eq $Detail.package){return 'Nenhuma estrutura XML comparada nesta evidência.'}
    $lines=New-Object 'System.Collections.Generic.List[string]'
    if($null -eq $structure){$lines.Add('Sem comparação estrutural: XML principal ausente ou caminho interno distinto. Inventários independentes abaixo, quando disponíveis.')}
    $diffCount=Get-BcEvidenceArrayCount $structure 'differences' -NonNull
    $diff=@(Get-BcEvidenceArrayItems $structure 'differences' $Session $Id -Limit 100 | Where-Object {$null -ne $_})
    if($null -ne $structure){$lines.Add('XML: '+(Get-BcPresentationLabel $structure.status)+' | Alinhamento: '+$structure.alignment+' | Diferenças: '+$diffCount)}
    $lines.Add('Posição ordinal de filhos; não equivale a identidade por UUID.')
    if($structure.diagnostic){$lines.Add([string]$structure.diagnostic)}
    foreach($d in @($diff|Select-Object -First 100)){
        $lines.Add($d.position+' | '+$d.condition)
        foreach($side in @('A','B')){
            $node=$d.$side
            if($null -eq $node){$lines.Add($side+': [ausente]')}
            else{$lines.Add($side+': '+$node.nodeType+' | '+$node.name+' | namespace: '+$node.namespaceUri+' | valor: '+$node.value)}
        }
    }
    if($diffCount -gt 100){$lines.Add('Resumo: primeiros 100 itens. Evidência JSON contem todos os itens capturados.')}
    if($structure.xmlComments){
        foreach($side in @('A','B')){
            $commentCount=Get-BcEvidenceArrayCount $structure.xmlComments $side -NonNull
            $comments=@(Get-BcEvidenceArrayItems $structure.xmlComments $side $Session $Id -Limit 100 | Where-Object {$null -ne $_})
            $lines.Add('Comentários XML '+$side+': '+$commentCount)
            foreach($item in @($comments|Select-Object -First 100)){$lines.Add($item.position+' | '+$item.value)}
            if($commentCount -gt 100){$lines.Add('Resumo: primeiros 100 comentários; demais na evidência JSON.')}
        }
        $lines.Add([string]$structure.xmlComments.limitation)
    }
    if($Detail.package){
        foreach($side in @('A','B')){
            $definition=$Detail.package.('definition'+$side);$inv=$definition.inventory
            if($null -eq $inv){continue}
            $lines.Add('Inventário Definition '+$side+' | '+$definition.entry+' | Tipo: '+$definition.metadata.modelType+' | '+$inv.status)
            if($inv.diagnostic){$lines.Add([string]$inv.diagnostic);continue}
            foreach($kind in @('uuidDeclarations','uuidReferences')){
                $itemCount=Get-BcEvidenceArrayCount $inv $kind -NonNull
                $items=@(Get-BcEvidenceArrayItems $inv $kind $Session $Id -Limit 100 | Where-Object {$null -ne $_})
                $lines.Add($(if($kind -ceq 'uuidDeclarations'){'Declarações candidatas'}else{'Referências candidatas'})+': '+$itemCount)
                foreach($item in @($items|Select-Object -First 100)){
                    $lines.Add($item.position+' | '+$item.name+' | '+$item.value+' | '+$item.resolution+' ('+$item.declarationCount+')')
                }
                if($itemCount -gt 100){$lines.Add('Resumo dos primeiros 100; JSON contém todas as ocorrências capturadas.')}
            }
            if($side -ceq 'B' -and $Detail.package.nodeInventoryPolicy -ceq 'AWithOrdinalDeltaB'){
                $lines.Add('Inventário B integral reconstruível a partir dos nós A e diferenças posicionais verificadas; JSON contém a representação sem duplicação.')
            }
            if($null -ne $definition.independentNodes){
                $nodeCount=Get-BcEvidenceArrayCount $definition 'independentNodes'
                $nodes=@(Get-BcEvidenceArrayItems $definition 'independentNodes' $Session $Id -Limit 100)
                $lines.Add('Nós XML independentes '+$side+': '+$nodeCount)
                foreach($record in @($nodes|Select-Object -First 100)){
                    $node=$record.node
                    $lines.Add($record.position+' | '+$node.nodeType+' | '+$node.name+' | namespace: '+$node.namespaceUri+' | valor: '+$node.value)
                }
                if($nodeCount -gt 100){$lines.Add('Resumo dos primeiros 100 nós; JSON contém todos os nós capturados.')}
            }
            $lines.Add([string]$inv.limitation)
        }
    }
    $lines.ToArray() -join [Environment]::NewLine
}

function Get-BcWorkbookSections($Detail){
    if($Detail.workbook){[pscustomobject]@{label='Arquivo';evidence=$Detail.workbook}}
    foreach($entry in @(Get-BcPackageDisplayEntries $Detail.package|Where-Object {$null -ne $_.workbook})){[pscustomobject]@{label=$entry.path;evidence=$entry.workbook}}
}
function Get-BcWorkbookPropertyLabel([string]$Property){
    switch -CaseSensitive ($Property){
        'Formula' {'Fórmula (expressão)'}
        'FormulaTokensHex' {'Fórmula (tokens BIFF)'}
        'FormulaTokenLength' {'Comprimento dos tokens (BIFF)'}
        'FormulaFlags' {'Flags da fórmula (BIFF)'}
        'FormulaDerived' {'Expressão derivada'}
        'FormulaGroupAnchor' {'Âncora de grupo de fórmula'}
        'FormulaGroupStatus' {'Cobertura do grupo de fórmula'}
        'FormulaGroupRange' {'Intervalo de grupo (BIFF)'}
        'FormulaGroupKind' {'Tipo de grupo (BIFF)'}
        'FormulaGroupRecordStatus' {'Cobertura do registro de grupo (BIFF)'}
        'ArrayGroupAnchor' {'Âncora da matriz (OOXML)'}
        'ArrayGroupRange' {'Intervalo da matriz (OOXML)'}
        'ArrayGroupStatus' {'Cobertura da matriz (OOXML)'}
        'Value' {'Valor / cache'}
        'FormulaCacheKind' {'Tipo de cache'}
        'FormulaCacheRecordHex' {'Registro bruto do cache'}
        'SharedFormulaRecordHex' {'Grupo compartilhado (BIFF)'}
        'ArrayFormulaRecordHex' {'Grupo matricial (BIFF)'}
        'Part SHA-256' {'SHA-256 da parte'}
        'Type' {'Tipo de célula'}
        'StyleIndex' {'Índice de estilo'}
        'AppliedXfXml' {'Estilo XF literal'}
        'AppliedStyleReferences' {'Referências de estilo'}
        default{if($Property.StartsWith('Formula/@')){'Fórmula: '+$Property.Substring(9)}else{$Property}}
    }
}
function Format-BcWorkbookSide($Row,[string]$Side){
    $raw=$Row.$Side;$ctx=$Row.('formula'+$Side)
    # Field presence is defined by the evidence condition, not by host-specific
    # representation of JSON null. Context objects have explicit discriminators.
    if(($Side -ceq 'A' -and $Row.condition -ceq 'OnlyB') -or ($Side -ceq 'B' -and $Row.condition -ceq 'OnlyA')){$raw=$null}
    if($ctx.kind -cnotin @('OOXMLExpression','BIFF8Tokens','OOXMLArrayMember')){
        $literal=$Row.('literal'+$Side)
        if($literal.hasValue -is [bool]){
            $value=if(-not $literal.hasValue){'[não armazenado]'}elseif([string]::IsNullOrEmpty($literal.value)){'[vazio]'}else{[string]$literal.value}
            $lines=@('Fórmula: [ausente]',('Valor literal: '+$value))
            if($literal.type){$lines+=('Tipo de célula: '+$literal.type)}
            if($Row.property -cne 'Value'){$lines+=('Campo comparado: '+$(if($null -eq $raw){'[ausente]'}else{[string]$raw}))}
            return ($lines -join [Environment]::NewLine)
        }
        if($null -eq $raw){return '[ausente]'}
        if($Row.contentLabel){
            $value=if([string]::IsNullOrEmpty([string]$raw)){'[vazio]'}else{[string]$raw}
            if($Row.contentTypeA -cne $Row.contentTypeB){$value+=[Environment]::NewLine+'Tipo lógico: '+$Row.('contentType'+$Side)}
            return $value
        };return [string]$raw
    }
    $expr=if($ctx.kind -ceq 'BIFF8Tokens'){
        if($ctx.decodedExpression){'='+$ctx.decodedExpression+' [expressão derivada dos tokens; não é o texto original]'}
        else{'[expressão não reconstruída]'}
    }
        elseif([string]::IsNullOrEmpty($ctx.expression)){
            if($Row.contentLabel -and $ctx.decodedExpression){'='+$ctx.decodedExpression+' [derivada da âncora]'}else{'[sem expressão própria; ver atributos do grupo]'}
        }
        else{'='+$ctx.expression}
    $cache=if(-not $ctx.hasCache){'[não armazenado]'}elseif([string]::IsNullOrEmpty($ctx.cache)){'[vazio]'}else{[string]$ctx.cache}
    $lines=@(('Fórmula: '+$expr),('Valor em cache (sem recálculo): '+$cache))
    if($ctx.kind -ceq 'BIFF8Tokens'){
        $lines+=('Tokens BIFF (hex): '+$ctx.expression)
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupAnchor)){$lines+=('Âncora BIFF: '+$ctx.groupAnchor+' | Grupo: '+$ctx.formulaType+' | Intervalo: '+$ctx.range)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupStatus)){$lines+=('Cobertura do grupo: '+$ctx.groupStatus)}
    }
    if(-not [string]::IsNullOrEmpty([string]$ctx.cacheKind)){$lines+=('Tipo de cache: '+$ctx.cacheKind)}
    if($ctx.kind -cin @('OOXMLExpression','OOXMLArrayMember')){
        if($ctx.decodedExpression -and -not ($Row.contentLabel -and -not $ctx.expression)){$lines+=('Expressão derivada da âncora (não é o texto original): ='+$ctx.decodedExpression)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.formulaType)){$lines+=('Tipo de fórmula (atributo t): '+$ctx.formulaType)}
        if($null -ne $ctx.sharedIndex -and [string]$ctx.sharedIndex -cne ''){$lines+=('Grupo compartilhado (si): '+$ctx.sharedIndex)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.range)){$lines+=('Intervalo declarado (ref): '+$ctx.range)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupAnchor)){$lines+=('Âncora do grupo: '+$ctx.groupAnchor)}
        if(-not [string]::IsNullOrEmpty([string]$ctx.groupStatus)){
            $groupLabel=switch -CaseSensitive ([string]$ctx.groupStatus){
                'ObservedAnchor' {'Âncora observada'}
                'ObservedArrayAnchor' {'Âncora matricial observada'}
                'ObservedArrayMember' {'Célula armazenada da matriz; sem fórmula própria'}
                'ArrayRangeNotEnumerated' {'Intervalo matricial excede orçamento de associação'}
                'DerivedLocalA1' {'Expressão local derivada'}
                'UnsupportedExpressionOrBounds' {'Expressão ou deslocamento não suportado'}
                'InvalidSharedIndex' {'Índice de grupo inválido'}
                'AmbiguousOrIncomplete' {'Grupo ambíguo ou incompleto'}
                default {'Não interpretado'}
            }
            $lines+=('Cobertura do grupo: '+$groupLabel)
        }
    }
    if($Row.property -cnotin @('Formula','FormulaTokensHex','Value')){$lines+=('Campo comparado: '+$(if($null -eq $raw){'[ausente]'}else{[string]$raw}))}
    return ($lines -join [Environment]::NewLine)
}
function Get-BcWorkbookTechnicalCategory([string]$Property){
    if($Property -cin @('StyleIndex','AppliedXfXml','AppliedStyleReferences','StyleXml','XF','Style')){return 'Style'}
    if($Property -cin @('Sheet','Order','Visibility','Merge','ColumnRange') -or $Property.StartsWith('Row/@',[StringComparison]::Ordinal) -or $Property.StartsWith('Column/@',[StringComparison]::Ordinal)){return 'Structure'}
    if($Property -cin @('Comment','CommentAuthor','ThreadedCommentsXml')){return 'Comments'}
    return 'Internal'
}
function Get-BcWorkbookCategoryChoices($Evidence,[string]$Sheet=''){
    $definitions=@(
        @{Key='Content';Label='Alterações de conteúdo'},@{Key='Values';Label='Valores'},@{Key='Formulas';Label='Fórmulas e referências'},@{Key='Cache';Label='Resultados em cache'},@{Key='Pending';Label='Pendências de interpretação'},
        @{Key='Style';Label='Formatação e estilos'},@{Key='Structure';Label='Estrutura da planilha'},@{Key='Comments';Label='Comentários'},@{Key='Internal';Label='Registros internos do Excel'},@{Key='All';Label='Todas as diferenças técnicas'}
    )
    $counts=@{}
    foreach($choice in $definitions){$counts[$choice.Key]=0}
    foreach($row in $Evidence.rows){if($null -eq $row -or ($Sheet -and $row.sheet -cne $Sheet)){continue};$counts['All']++;$counts[(Get-BcWorkbookTechnicalCategory $row.property)]++}
    foreach($row in $Evidence.contentRows){
        if($null -eq $row -or ($Sheet -and $row.sheet -cne $Sheet)){continue}
        foreach($category in $row.categories){$counts[$category]++}
    }
    foreach($choice in $definitions){
        if($choice.Key -cin @('Content','Values','Formulas','Cache','Pending') -and $Evidence.contentStatus -cne 'Observed'){[pscustomobject]@{Key=$choice.Key;Label=$choice.Label+' (indisponível)';Count=$null};continue}
        [pscustomobject]@{Key=$choice.Key;Label=$choice.Label+' ('+$counts[$choice.Key]+')';Count=$counts[$choice.Key]}
    }
}
function Get-BcWorkbookContentDisplay($Row,[string]$Side,[string]$Display){
    $segments=@();$details=$Display
    if($Row.inline.status -ceq 'Complete' -and $Row.inlineKind -ceq 'Value'){
        $value=[string]$Row.$Side
        if($value.Length){
            $segments=@(Get-BcDisplaySegments -Original $value -BodyLength $value.Length -Spans $Row.inline.$Side -Kind $(if($Side -ceq 'A'){'Remove'}else{'Add'}))
            $details=if($Row.contentTypeA -cne $Row.contentTypeB){'Tipo lógico: '+$Row.('contentType'+$Side)}else{''}
        }
    }elseif($Row.inline.status -ceq 'Complete'){
        $expr=[string]$Row.$Side
        if($expr){
            $segments=@([pscustomobject]@{text='Fórmula: =';changed=$false;tone='Equal'})+@(Get-BcDisplaySegments -Original $expr -BodyLength $expr.Length -Spans $Row.inline.$Side -Kind $(if($Side -ceq 'A'){'Remove'}else{'Add'}))
            $ctx=$Row.('formula'+$Side)
            $origin=if($ctx.kind -ceq 'BIFF8Tokens'){'Derivada dos tokens BIFF'}elseif(-not $ctx.expression -and $ctx.decodedExpression){'Derivada da âncora compartilhada'}else{'Expressão literal armazenada'}
            $lineEnd=$Display.IndexOf([Environment]::NewLine,[StringComparison]::Ordinal)
            $details='Origem: '+$origin
            if($lineEnd -ge 0){$details+=$Display.Substring($lineEnd)}
        }
    }elseif($Row.inline.status -ceq 'Limited'){$details+=[Environment]::NewLine+$(if($Row.inlineKind -ceq 'Value'){'Realce intralinha indisponível; valor integral preservado.'}else{'Realce intralinha indisponível; expressão integral preservada.'})}
    [pscustomobject]@{segments=$segments;details=$details}
}
function ConvertTo-BcWorkbookDisplayRow($row){
    $a=Format-BcWorkbookSide $row A;$b=Format-BcWorkbookSide $row B
    $fa=Get-BcWorkbookContentDisplay $row A $a;$fb=Get-BcWorkbookContentDisplay $row B $b
    [pscustomobject]@{sheet=$row.sheet;cell=$row.cell;property=$row.property;propertyLabel=$(if($row.contentLabel){$row.contentLabel}else{Get-BcWorkbookPropertyLabel $row.property});condition=$row.condition;conditionLabel=(Get-BcPresentationLabel $row.condition);A=$row.A;B=$row.B;displayA=$a;displayB=$b;formulaSegmentsA=$fa.segments;formulaSegmentsB=$fb.segments;displayDetailA=$fa.details;displayDetailB=$fb.details;categories=$row.categories}
}
function Get-BcWorkbookPage {
    param($Evidence,[string]$Sheet,[string]$Query,[int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,[ValidateSet('','Different','OnlyA','OnlyB','Inconclusive')][string]$Condition='',[ValidateSet('All','Content','Values','Formulas','Cache','Pending','Style','Structure','Comments','Internal')][string]$Category='All',[switch]$ExactCell)
    $rows=New-Object 'System.Collections.Generic.List[object]';$total=0
    $projected=$Category -cin @('Content','Values','Formulas','Cache','Pending')
    $source=if($projected){,$Evidence.contentRows}else{,$Evidence.rows}
    # The official workbook rows are dense. Unfiltered export can index a page
    # directly rather than scan the entire workbook again for every HTML page.
    if($Category -ceq 'All' -and -not $Sheet -and -not $Query -and -not $Condition){
        if($null -eq $source){$source=@()}
        $total=$source.Count
        for($i=$Offset;$i -lt [Math]::Min($total,$Offset+$Limit);$i++){
            $rows.Add((ConvertTo-BcWorkbookDisplayRow $source[$i]))
        }
        return [pscustomobject]@{rows=$rows.ToArray();total=$total;offset=$Offset}
    }
    foreach($row in $source){
        if($null -eq $row){continue}
        if($projected){if($row.categories -cnotcontains $Category){continue}}
        elseif($Category -cne 'All' -and (Get-BcWorkbookTechnicalCategory $row.property) -cne $Category){continue}
        if($Sheet -and $row.sheet -cne $Sheet){continue}
        if($Condition -and $row.condition -cne $Condition){continue}
        if($Query -and $ExactCell){if($row.cell -ine $Query.Replace('$','')){continue}}
        elseif($Query){
            $match=$false
            foreach($field in @($row.cell,$row.property,$row.A,$row.B,$row.formulaA.expression,$row.formulaB.expression,$row.formulaA.cache,$row.formulaB.cache,$row.formulaA.decodedExpression,$row.formulaB.decodedExpression,$row.literalA.value,$row.literalB.value)){
                if($null -ne $field -and ([string]$field).IndexOf($Query,[StringComparison]::OrdinalIgnoreCase) -ge 0){$match=$true;break}
            }
            if(-not $match){continue}
        }
        if($total -ge $Offset -and $rows.Count -lt $Limit){
            $rows.Add((ConvertTo-BcWorkbookDisplayRow $row))
        }
        $total++
    }
    [pscustomobject]@{rows=$rows.ToArray();total=$total;offset=$Offset}
}


# Consolidate compact diagnostic rows from the retained session, not source files or JSON payloads.
function Get-BcIncompleteSummary {
    param([Parameter(Mandatory)]$Session)
    Assert-BcReadablePresentationSession $Session
    $labels=[ordered]@{MaxCaptureBytes='Captura do arquivo';MaxZipEntries='Quantidade de membros ZIP';MaxZipEntryBytes='Tamanho de membro ZIP';MaxZipTotalBytes='Expansão acumulada ZIP';MaxNestedZipDepth='Profundidade de ZIP interno';MaxXmlBytes='Tamanho XML';MaxXmlCharacters='Caracteres XML';MaxHistoryXmlCharacters='Caracteres do histórico (leitura sequencial)';MaxXmlNodes='Nós XML';MaxCompactXmlEvidenceBytes='Orçamento de evidência XML compacta';ProcessMemoryExhausted='Memória do processo esgotada';MaxHistoryRecords='Registros de histórico';MaxPackageRows='Linhas de evidência';MaxLines='Linhas de texto';MaxCells='Complexidade do diff textual';ZipIntegrity='Integridade ZIP não comprovada';ZipUnsupported='Formato ZIP não suportado ou rejeitado';TextEncoding='Codificação ou caracteres textuais';XmlDepth='Profundidade XML: proteção fixa';XmlDtd='DTD bloqueado por segurança';SourceConsistency='Consistência da origem';SourceRead='Leitura da origem';XmlSyntax='Sintaxe XML';Unclassified='Causa sem limite comprovado'}
    $bounds=Get-BcPackageLimitBounds
    $bounds.MaxCaptureBytes=268435456;$bounds.MaxLines=1000000;$bounds.MaxCells=32000000
    $parameters=$Session.initial.parameters
    $all=@($Session.incompleteCauseRows | Where-Object {$_})
    $groups=@(foreach($group in @($all|Group-Object Cause)){
        $key=[string]$group.Name
        $effective=$null;$ceiling=$null;$suggested='Não determinado';$configurable='Não comprovado'
        $values=@($group.Group|Where-Object {$null -ne $_.Observed})
        $maxObserved=$null;$lower=$false
        if($values.Count){
            $maxObserved=($values|Measure-Object Observed -Maximum).Maximum
            $lower=@($values|Where-Object {$_.Observed -eq $maxObserved -and $_.LowerBound}).Count -gt 0
        }
        if($key -ceq 'ProcessMemoryExhausted'){$configurable='Não por estes limites';$suggested='Reexecutar em processo novo; reduzir concorrência; verificar memória e evidência'}
        if($key -ceq 'MaxCompactXmlEvidenceBytes'){$configurable='Proteção arquitetural';$suggested='Consultar cardinalidade e memória; não elevar indiscriminadamente'}
        if($key -in @('ZipIntegrity','ZipUnsupported','TextEncoding','XmlDepth','XmlDtd','SourceConsistency','SourceRead','XmlSyntax')){$configurable='Não por estes limites';$suggested='Inspecionar evidência original'}
        if($bounds.ContainsKey($key)){
            $ceiling=[long]$bounds[$key]
            if($key -in @('MaxCaptureBytes','MaxLines','MaxCells')){$effective=$parameters.$key}
            else{$effective=$parameters.packageLimits.$key}
            if($null -ne $effective){
                if($effective -ge $ceiling -or ($null -ne $maxObserved -and $maxObserved -gt $ceiling)){
                    $suggested=if($key -ceq 'MaxCells'){'Otimizar motor; consultar perfil de alinhamento'}elseif($key -cin @('MaxLines','MaxXmlNodes','MaxPackageRows')){'Rever representação/paginação; consultar cardinalidade'}else{'Teto atingido ou insuficiente'}
                    $configurable='Sem margem suficiente'
                }else{
                    $candidate=[long][Math]::Min([double]$ceiling,[Math]::Max([double]$effective*1.5,[double]$maxObserved))
                    $suggested=[string]$candidate
                    if($key -ceq 'MaxZipEntryBytes' -and $candidate -gt $parameters.packageLimits.MaxZipTotalBytes){$suggested+='; elevar MaxZipTotalBytes também'}
                    $configurable='Possível; validar'
                    if($key -ceq 'MaxCells'){$suggested+=' (não garante alinhamento)'}
                    if($key -cin @('MaxLines','MaxXmlNodes','MaxPackageRows')){$suggested+=' (validar memória e evidência)'}
                }
            }
        }
        [pscustomobject]@{Cause=$key;Label=$labels[$key];Files=$group.Count;Parameter=$(if($bounds.ContainsKey($key)){$key}else{'—'});Effective=$(if($null -ne $effective){[string]$effective}else{'—'});Observed=$(if($null -ne $maxObserved){$(if($lower){'≥ '})+[string]$maxObserved}else{'—'});Suggested=$suggested;Configurable=$configurable;Rows=@($group.Group)}
    })
    [pscustomobject]@{UniqueFiles=[int]$Session.incompleteCount;Occurrences=$all.Count;Groups=@($groups|Sort-Object @{Expression='Files';Descending=$true},Cause)}
}

# Explicit technical log for a stable or retained diagnostic session, never a certified comparison or full source payload.
function Export-BcIncompleteDiagnosticLog {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][string]$Directory,$PresentationMetrics)
    Assert-BcReadablePresentationSession $Session
    $summary=Get-BcIncompleteSummary $Session
    $staging=[CentralBC.Comparator.TemporaryWorkspace]::Open($Session.initial.rootA,$Session.initial.rootB,$Directory,$Session.initial.rootIdentityA,$Session.initial.rootIdentityB)
    $writer=$null
    try{
        $writer=[IO.StreamWriter]::new($staging,[Text.UTF8Encoding]::new($true,$true),65536,$true)
        $writer.WriteLine('Central BC | Log técnico de execução | NÃO certifica comparação')
        $writer.WriteLine('Sessão: '+$Session.id+' | UTC: '+[DateTime]::UtcNow.ToString('o'))
        $writer.WriteLine('Contém caminhos relativos e mensagens técnicas; revisar antes de compartilhar.')
        $writer.WriteLine('Runtime: '+(ConvertTo-Json -InputObject $Session.initial.runtimeIdentity -Compress -Depth 10))
        $writer.WriteLine('Host: '+$Session.initial.hostVersion+' | SO: '+[Environment]::OSVersion.VersionString+' | processo 64 bits: '+[Environment]::Is64BitProcess)
        $writer.WriteLine('Estado: '+$Session.status+' | início UTC: '+$Session.initial.startedUtc+' | conclusão UTC: '+$Session.final.finishedUtc)
        $writer.WriteLine('CPU lógica: '+$Session.initial.processorCount+' | memória física disponível no início (bytes; -1 indisponível): '+$Session.initial.availablePhysicalBytes)
        $writer.WriteLine('Itens analisados: '+$Session.observedCount+' | pares revalidados: '+$Session.final.revalidatedPairs+' | arquivos revalidados: '+$Session.final.revalidatedFiles)
        $writer.WriteLine('Contagens: '+(ConvertTo-Json -InputObject $Session.counts -Compress -Depth 4))
        $writer.WriteLine('Limites efetivos: '+(ConvertTo-Json -InputObject $Session.initial.parameters -Compress -Depth 10))
        $writer.WriteLine('Armazenamento: '+$Session.storageMode+' | bytes físicos: '+$Session.payloadBytes+' | bytes lógicos: '+$Session.logicalPayloadBytes+' | quota: '+$Session.maxEvidenceBytes)
        $writer.WriteLine('Workers iniciais: '+$Session.initial.initialWorkerLimit+' | serialização em worker: '+$Session.initial.serializationInWorker)
        $writer.WriteLine('Tempos: '+(ConvertTo-Json -InputObject $Session.final.timings -Compress -Depth 10))
        if($null -ne $PresentationMetrics){$writer.WriteLine('Consulta WPF (tempos de eventos, sem nomes ou conteúdo): '+(ConvertTo-Json -InputObject $PresentationMetrics -Compress -Depth 5))}
        $writer.WriteLine('Arquivos incompletos: '+$summary.UniqueFiles+' | ocorrências: '+$summary.Occurrences)
        $writer.WriteLine('=== Causas consolidadas ===')
        foreach($group in $summary.Groups){$writer.WriteLine((ConvertTo-Json -InputObject ($group|Select-Object Cause,Files,Parameter,Effective,Observed,Suggested,Configurable) -Compress -Depth 4))}
        $writer.WriteLine('=== Diagnósticos por arquivo, sem diff ou conteúdo integral ===')
        foreach($issue in @($Session.allIncompleteDiagnostics|Where-Object {$_})){
            $writer.WriteLine((ConvertTo-Json -InputObject $issue -Compress -Depth 12))
        }
        $notices=@($Session.supplementaryDiagnostics|Where-Object {$_})
        $writer.WriteLine('=== Limitações complementares e avisos (não são incompletudes): '+$notices.Count+' ===')
        foreach($notice in $notices){$writer.WriteLine((ConvertTo-Json -InputObject $notice -Compress -Depth 4))}
        $writer.Flush();$writer.Dispose();$writer=$null
        [CentralBC.Comparator.TemporaryWorkspace]::PublishDiagnosticLog($staging,$Session.initial.rootA,$Session.initial.rootIdentityA,$Session.initial.rootB,$Session.initial.rootIdentityB,$Directory,[Threading.CancellationToken]::None)
    }finally{if($writer){$writer.Dispose()};$staging.Dispose()}
}
