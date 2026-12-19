# Scope policy only: no source reads, archive opens, configuration persistence or WPF dependency.
# Keep the catalogue distinct from technical ContentPolicy and specialized engines.
function Get-BcScanFormatCatalog {
    [ordered]@{
        'Business Canvas'=@('skye','zip-definition')
        'Arquivos compactados (não Business Canvas)'=@('zip-generic','rar','7z','tar','gz','tgz')
        'Imagens'=@('png','jpg','jpeg','webp','avif','svg','gif','bmp','ico','tiff','tif','heic')
        'Estilização'=@('css','scss','sass','less')
        'Scripts e código-fonte'=@('js','mjs','cjs','ts','jsx','tsx','ps1','psm1','py','sh','bat','cmd','cs','java')
        'Fontes tipográficas'=@('woff','woff2','ttf','otf','eot')
        'Documentos'=@('pdf','doc','docx','odt','rtf')
        'Texto e registros'=@('txt','log','md','rst')
        'Dados estruturados'=@('json','jsonc','xml','yaml','yml','toml')
        'Planilhas e dados tabulares'=@('xls','xlsx','xlsm','xlsb','ods','csv','tsv')
        'Páginas e marcação'=@('html','htm','xhtml')
        'Configurações'=@('ini','cfg','conf','config','properties','env','psd1')
        'Apresentações'=@('ppt','pptx','odp')
        'Áudio e vídeo'=@('mp3','wav','ogg','mp4','webm','avi','mov')
        'Binários e executáveis'=@('exe','dll','msi','bin','so','dat')
        'Outros formatos'=@('@other')
        'Sem extensão'=@('@none')
    }
}
function Get-BcScanFormatLabel([string]$Key) {
    switch($Key){
        'zip-definition'{'ZIP — Definitions'}
        'zip-generic'{'ZIP — demais arquivos compactados'}
        '@other'{'Outros formatos'}
        '@none'{'Sem extensão'}
        default{$Key.ToUpperInvariant()}
    }
}
function Get-BcScanComponentCatalog {
    [ordered]@{
        Main='XML principal — Definition_*.xml'
        Comments='Comentários — Editor/Comments.xml'
        History='Histórico — Editor/History.log'
        Other='Demais componentes internos'
    }
}
function New-BcScanScopeDraft {
    @{
        FormatOperator='All'; FormatKeys=@(); ExtraExtensions=@()
        ComponentOperator='All'; ComponentKeys=@(); VersionMode='All'
        ReviewVersion='Consider'; ReviewEol='Consider'
        CommentOperator='All'; CommentText=''; CommentSide='Both'
        UserOperator='All'; UserText=''; AttributeOperator='All'; AttributeText=''
        HistoryTextOperator='All'; HistoryText=''; PeriodOperator='All'
        DateFrom=''; DateTo=''; HistorySide='Both'; HistoryRecords='All'
    }
}
function ConvertTo-BcScanExtensions {
    param([AllowNull()][AllowEmptyCollection()][string[]]$Values)
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($value in $Values){
        foreach($token in ($value -split '[;,\s]+')){
            if([string]::IsNullOrWhiteSpace($token)){continue}
            $s=$token.Trim().ToLowerInvariant()
            if($s.StartsWith('*.')){$s=$s.Substring(2)}elseif($s.StartsWith('.')){$s=$s.Substring(1)}
            # Literal suffixes only; no path, wildcard, regex or empty segment.
            if($s -notmatch '^[\p{L}\p{Nd}_+-]+(?:\.[\p{L}\p{Nd}_+-]+)*$'){throw ('Extensão adicional inválida: '+$token)}
            if($seen.Add($s)){$s}
        }
    }
}
function Test-BcScanOperatorMatch([string]$Operator,[bool]$Matched) {
    switch($Operator){
        'All'{return $true}
        'Only'{return $Matched}
        'Except'{return (-not $Matched)}
        default{throw 'Operador de escopo inválido.'}
    }
}
function Get-BcScanOperatorLabel([string]$Operator) {
    switch($Operator){'All'{'Tudo'} 'Only'{'Apenas'} 'Except'{'Exceto'} default{throw 'Operador inválido.'}}
}
function Test-BcScanDefinitionApplicable($Scope) {
    if($Scope.FormatOperator -eq 'All'){return $true}
    $skye=($Scope.FormatKeys -contains 'skye' -or $Scope.ExtraExtensions -contains 'skye')
    $zip=($Scope.FormatKeys -contains 'zip-definition' -or $Scope.ExtraExtensions -contains 'zip')
    $compound=@($Scope.ExtraExtensions|Where-Object{$null -ne $_ -and ($_.EndsWith('.zip',[StringComparison]::OrdinalIgnoreCase) -or $_.EndsWith('.skye',[StringComparison]::OrdinalIgnoreCase))}).Count -gt 0
    if($Scope.FormatOperator -eq 'Only'){return ($skye -or $zip -or $compound)}
    return (-not $skye -or -not $zip)
}
function Test-BcScanComponentApplicable($Scope,[string]$Key) {
    if(-not (Test-BcScanDefinitionApplicable $Scope)){return $false}
    Test-BcScanOperatorMatch $Scope.ComponentOperator ($Scope.ComponentKeys -contains $Key)
}
function ConvertTo-BcScanDate([string]$Value,[string]$Label) {
    $date=[DateTime]::MinValue
    if(-not [DateTime]::TryParseExact(([string]$Value).Trim(),[string[]]@('d/M/yyyy','dd/MM/yyyy','yyyy-MM-dd'),[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)){throw ('Data inválida ('+$Label+'). Use dd/mm/aaaa ou aaaa-mm-dd.')}
    $date.Date
}
function Resolve-BcScanScope {
    param([AllowNull()][Collections.IDictionary]$Draft)
    $scope=New-BcScanScopeDraft
    if($null -ne $Draft){
        foreach($key in $Draft.Keys){
            if(-not $scope.ContainsKey($key)){throw ('Campo de escopo desconhecido: '+$key)}
            $scope[$key]=$Draft[$key]
        }
    }
    foreach($key in @('ReviewVersion','ReviewEol')){if($scope[$key] -cnotin @('Consider','Disregard')){throw ('Política de revisão inválida: '+$key)}}
    $catalog=Get-BcScanFormatCatalog
    $known=@(foreach($category in $catalog.Keys){$catalog[$category]})
    if($scope.FormatOperator -notin @('All','Only','Except')){throw 'Operador de formatos inválido.'}
    $scope.FormatOperator=@('All','Only','Except') -ieq $scope.FormatOperator | Select-Object -First 1
    if($scope.FormatOperator -eq 'All'){$scope.FormatKeys=@();$scope.ExtraExtensions=@()}
    else{
        $scope.FormatKeys=@($scope.FormatKeys | ForEach-Object {if($_ -notin $known){throw ('Formato inválido: '+$_)};([string]$_).ToLowerInvariant()} | Select-Object -Unique)
        $scope.ExtraExtensions=@(ConvertTo-BcScanExtensions $scope.ExtraExtensions)
        if($scope.FormatKeys.Count+$scope.ExtraExtensions.Count -eq 0){throw 'Selecione ao menos um formato ou extensão adicional.'}
        # Reject exclusion of the entire known and unknown universe, including both structural ZIP types.
        if($scope.FormatOperator -eq 'Except'){
            $remaining=@($known|Where-Object{$_ -notin $scope.FormatKeys -and -not ($_ -notin @('zip-definition','zip-generic','@other','@none') -and $_ -in $scope.ExtraExtensions) -and -not ($_ -in @('zip-definition','zip-generic') -and 'zip' -in $scope.ExtraExtensions)})
            if($remaining.Count -eq 0){throw 'A configuração exclui todos os formatos.'}
        }
    }
    if(-not (Test-BcScanDefinitionApplicable $scope)){
        $defaults=New-BcScanScopeDraft
        foreach($key in $defaults.Keys){if($key -notin @('FormatOperator','FormatKeys','ExtraExtensions','ReviewEol')){$scope[$key]=$defaults[$key]}}
        return $scope
    }
    $components=Get-BcScanComponentCatalog
    if($scope.ComponentOperator -notin @('All','Only','Except')){throw 'Operador de componentes inválido.'}
    if($scope.ComponentOperator -eq 'All'){$scope.ComponentKeys=@()}
    else{
        $scope.ComponentKeys=@($scope.ComponentKeys|ForEach-Object{
            if(-not $components.Contains($_)){throw ('Componente inválido: '+$_)}
            foreach($canonical in $components.Keys){if($canonical -eq $_){$canonical;break}}
        }|Select-Object -Unique)
        if($scope.ComponentKeys.Count -eq 0){throw 'Selecione ao menos um componente.'}
        if($scope.ComponentOperator -eq 'Except' -and $scope.ComponentKeys.Count -eq $components.Count){throw 'A configuração exclui todos os componentes.'}
    }
    if(-not (Test-BcScanComponentApplicable $scope 'Main')){$scope.VersionMode='All';$scope.ReviewVersion='Consider'}
    elseif($scope.VersionMode -notin @('All','Changed','OnlyVersion','ExceptChanged','ExceptOnlyVersion','NoCounterpart')){throw 'Critério de versão inválido.'}
    if(-not (Test-BcScanComponentApplicable $scope 'Comments')){$scope.CommentOperator='All'}
    if(-not (Test-BcScanComponentApplicable $scope 'History')){
        foreach($key in @('UserOperator','AttributeOperator','HistoryTextOperator','PeriodOperator')){$scope[$key]='All'}
        $scope.HistorySide='Both';$scope.HistoryRecords='All'
    }
    foreach($pair in @(@('CommentOperator','CommentText'),@('UserOperator','UserText'),@('AttributeOperator','AttributeText'),@('HistoryTextOperator','HistoryText'))){
        $op=$pair[0];$field=$pair[1]
        if($scope[$op] -notin @('All','Only','Except')){throw ('Operador inválido: '+$op)}
        if($scope[$op] -eq 'All'){$scope[$field]=''}
        elseif([string]::IsNullOrWhiteSpace([string]$scope[$field])){throw ('Informe o texto do critério: '+$field)}
        else{$scope[$field]=([string]$scope[$field]).Trim()}
    }
    if($scope.CommentOperator -eq 'All'){$scope.CommentSide='Both'}
    elseif($scope.CommentSide -notin @('A','B','Both')){throw 'Lado de comentários inválido.'}
    if($scope.PeriodOperator -notin @('All','Only','Except')){throw 'Operador de período inválido.'}
    if($scope.PeriodOperator -eq 'All'){$scope.DateFrom='';$scope.DateTo=''}
    else{
        $from=ConvertTo-BcScanDate $scope.DateFrom 'inicial'
        $to=ConvertTo-BcScanDate $scope.DateTo 'final'
        if($from -gt $to){throw 'A data inicial não pode ser posterior à final.'}
        $scope.DateFrom=$from.ToString('dd/MM/yyyy',[Globalization.CultureInfo]::InvariantCulture)
        $scope.DateTo=$to.ToString('dd/MM/yyyy',[Globalization.CultureInfo]::InvariantCulture)
    }
    if($scope.HistorySide -notin @('A','B','Both')){throw 'Lado de histórico inválido.'}
    if($scope.HistoryRecords -notin @('All','Different')){throw 'Abrangência de histórico inválida.'}
    # The input contract accepts these enumerations case-insensitively.
    # Canonicalize once before consumers perform ordinal comparisons or bind UI.
    foreach($key in @('ComponentOperator','CommentOperator','UserOperator','AttributeOperator','HistoryTextOperator','PeriodOperator')){
        $scope[$key]=@('All','Only','Except') -ieq $scope[$key] | Select-Object -First 1
    }
    $scope.VersionMode=@('All','Changed','OnlyVersion','ExceptChanged','ExceptOnlyVersion','NoCounterpart') -ieq $scope.VersionMode | Select-Object -First 1
    foreach($key in @('CommentSide','HistorySide')){$scope[$key]=@('A','B','Both') -ieq $scope[$key] | Select-Object -First 1}
    $scope.HistoryRecords=@('All','Different') -ieq $scope.HistoryRecords | Select-Object -First 1
    return $scope
}
function Test-BcScanScopeComplete($Scope) {
    return ($null -eq $Scope -or ($Scope.FormatOperator -eq 'All' -and $Scope.ComponentOperator -eq 'All' -and
        $Scope.VersionMode -eq 'All' -and $Scope.CommentOperator -eq 'All' -and $Scope.UserOperator -eq 'All' -and
        $Scope.AttributeOperator -eq 'All' -and $Scope.HistoryTextOperator -eq 'All' -and $Scope.PeriodOperator -eq 'All' -and
        $Scope.HistorySide -eq 'Both' -and $Scope.HistoryRecords -eq 'All' -and $Scope.ReviewVersion -ne 'Disregard' -and $Scope.ReviewEol -ne 'Disregard'))
}
function New-BcScanFormatPolicy($Scope) {
    # Construct once per scan, never enumerate the catalogue for each file.
    $known=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $catalog=Get-BcScanFormatCatalog
    $special=@('zip-definition','zip-generic','@other','@none')
    foreach($category in $catalog.Keys){foreach($key in $catalog[$category]){if($key -notin $special){[void]$known.Add($key)}}}
    [void]$known.Add('zip')
    $selected=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($key in $Scope.FormatKeys){if($key -notin $special){[void]$selected.Add($key)}}
    foreach($key in $Scope.ExtraExtensions){[void]$selected.Add($key)}
    $definition=$selected.Contains('zip') -or 'zip-definition' -in $Scope.FormatKeys
    $generic=$selected.Contains('zip') -or 'zip-generic' -in $Scope.FormatKeys
    [pscustomobject]@{Operator=$Scope.FormatOperator;Known=$known;Selected=$selected;Definition=$definition;Generic=$generic;Other=('@other' -in $Scope.FormatKeys);None=('@none' -in $Scope.FormatKeys);Compound=@($Scope.ExtraExtensions|Where-Object{$null -ne $_ -and $_.Contains('.')})}
}
function Get-BcScanFileDecision {
    param($Policy,[string]$Path,[ValidateSet('NotInspected','Definition','Generic','Indeterminate')][string]$ZipClass='NotInspected')
    if($Policy.Operator -eq 'All'){return 'Included'}
    $name=($Path -split '[\\/]')[-1]
    $dot=$name.LastIndexOf('.')
    $extension=if($dot -ge 0 -and $dot -lt ($name.Length-1)){$name.Substring($dot+1)}else{''}
    $compoundMatch=$false
    foreach($suffix in $Policy.Compound){if($name.EndsWith('.'+$suffix,[StringComparison]::OrdinalIgnoreCase)){$compoundMatch=$true;break}}
    if($extension -eq 'zip'){
        if($compoundMatch){$match=$true}
        elseif($Policy.Definition -ne $Policy.Generic){
            if($ZipClass -eq 'NotInspected'){return 'NeedsClassification'}
            if($ZipClass -eq 'Indeterminate'){return 'Indeterminate'}
            $match=if($ZipClass -eq 'Definition'){$Policy.Definition}else{$Policy.Generic}
        }else{$match=$Policy.Definition}
    }else{
        $match=$compoundMatch -or $Policy.Selected.Contains($extension)
        if(-not $match){
            if(-not $extension){$match=$Policy.None}
            elseif(-not $Policy.Known.Contains($extension)){$match=$Policy.Other}
        }
    }
    if(Test-BcScanOperatorMatch $Policy.Operator $match){'Included'}else{'Excluded'}
}
function Get-BcScanPairDecision {
    # Call only after nominal pairing. Never filter each inventory independently.
    param([string[]]$Decisions)
    if('Indeterminate' -in $Decisions){return 'Indeterminate'}
    if('NeedsClassification' -in $Decisions){return 'NeedsClassification'}
    if('Included' -in $Decisions){return 'Included'}
    return 'Excluded'
}
function Get-BcScanScopeSummary($Scope) {
    if(Test-BcScanScopeComplete $Scope){return 'Comparação completa'}
    $parts=[Collections.Generic.List[string]]::new()
    if($Scope.FormatOperator -ne 'All'){
        $names=@(foreach($key in $Scope.FormatKeys){Get-BcScanFormatLabel $key})
        $names+=@($Scope.ExtraExtensions|ForEach-Object{'.'+$_})
        $parts.Add((Get-BcScanOperatorLabel $Scope.FormatOperator)+': '+($names -join ', '))
    }else{$parts.Add('Todos os formatos')}
    if($Scope.ComponentOperator -ne 'All'){
        $components=Get-BcScanComponentCatalog
        $parts.Add('Definitions — '+(Get-BcScanOperatorLabel $Scope.ComponentOperator)+': '+(@($Scope.ComponentKeys|ForEach-Object{$components[$_]}) -join ', '))
    }
    if($Scope.VersionMode -ne 'All'){
        $versionLabels=@{NoCounterpart='Definitions sem contraparte (versão disponível)';Changed='Apenas alteração da versão';OnlyVersion='Apenas alteração exclusiva da versão';ExceptChanged='Exceto alteração da versão';ExceptOnlyVersion='Exceto alteração exclusiva da versão'}
        $parts.Add($versionLabels[$Scope.VersionMode])
    }
    foreach($criterion in @(@('CommentOperator','CommentText','Comentários'),@('UserOperator','UserText','Usuário'),@('AttributeOperator','AttributeText','Atributo'),@('HistoryTextOperator','HistoryText','Texto do histórico'))){
        if($Scope[$criterion[0]] -ne 'All'){$parts.Add($criterion[2]+': '+(Get-BcScanOperatorLabel $Scope[$criterion[0]])+' '+$Scope[$criterion[1]])}
    }
    if($Scope.CommentOperator -ne 'All'){$parts.Add('Lado dos comentários: '+@{A='A';B='B';Both='A e B'}[$Scope.CommentSide])}
    if($Scope.PeriodOperator -ne 'All'){$parts.Add('Período: '+(Get-BcScanOperatorLabel $Scope.PeriodOperator)+' '+$Scope.DateFrom+' a '+$Scope.DateTo)}
    if($Scope.HistorySide -ne 'Both'){$parts.Add('Histórico: lado '+$Scope.HistorySide)}
    if($Scope.HistoryRecords -eq 'Different'){$parts.Add('Somente registros históricos divergentes')}
    if($Scope.ReviewVersion -ceq 'Disregard'){$parts.Add('Revisão: desconsiderar somente alteração do valor da versão do editor')}
    if($Scope.ReviewEol -ceq 'Disregard'){$parts.Add('Revisão: desconsiderar somente convenção EOL')}
    if($Scope.ComponentOperator -ne 'All'){$parts.Add('Cobertura limitada aos componentes selecionados')}
    'Personalizado · '+($parts -join ' · ')
}

# Consume the validated package index already produced by Open-BcComparisonPackage.
# Do not open a ZIP or classify an unverified index here. This policy is scoped
# to selection; it does not replace Get-BcComparisonDefinition.
function Get-BcScanDefinitionZipClass {
    param($Package,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    $CancellationToken.ThrowIfCancellationRequested()
    if($null -eq $Package -or $null -eq $Package.index -or $null -eq $Package.paths){return 'Indeterminate'}
    $mainCount=0
    foreach($name in $Package.index.Keys){
        $CancellationToken.ThrowIfCancellationRequested()
        if($name -match '^Definition_[^/\\]+\.xml$' -and $Package.paths.ContainsKey($name) -and $Package.paths[$name].kind -ceq 'File'){$mainCount++}
    }
    if($mainCount -gt 1){return 'Indeterminate'}
    $editor=$Package.paths.ContainsKey('Editor') -and $Package.paths['Editor'].kind -ceq 'Directory'
    if($mainCount -eq 1 -and $editor){'Definition'}else{'Generic'}
}
function Get-BcScanZipPairSelection {
    param($Scope,[string]$Path,$Left,$Right,[string]$ExclusiveSide,[Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    $policy=New-BcScanFormatPolicy $Scope
    $classA=if($ExclusiveSide -ceq 'B'){'Absent'}else{Get-BcScanDefinitionZipClass $Left $CancellationToken}
    $classB=if($ExclusiveSide -ceq 'A'){'Absent'}else{Get-BcScanDefinitionZipClass $Right $CancellationToken}
    $decisions=@(
        if($classA -ne 'Absent'){Get-BcScanFileDecision $policy $Path $classA}
        if($classB -ne 'Absent'){Get-BcScanFileDecision $policy $Path $classB}
    )
    [pscustomobject]@{classA=$classA;classB=$classB;decision=(Get-BcScanPairDecision $decisions)}
}
function Get-BcScanComponentKey([string]$Path){
    if($Path -match '^Definition_[^/\\]+\.xml$'){return 'Main'}
    if($Path -ceq 'Editor/History.log'){return 'History'}
    if($Path -ceq 'Editor/Comments.xml' -or $Path -match '^Editor/Comment(?:\.(?:txt|xml|log))?$'){return 'Comments'}
    'Other'
}
function Test-BcScanSelectedComponent($Scope,[string]$Path){
    Test-BcScanOperatorMatch $Scope.ComponentOperator ($Scope.ComponentKeys -contains (Get-BcScanComponentKey $Path))
}

function Test-BcScanHistoryActive($Scope){
    return ($null -ne $Scope -and ($Scope.UserOperator -ne 'All' -or $Scope.AttributeOperator -ne 'All' -or $Scope.HistoryTextOperator -ne 'All' -or $Scope.PeriodOperator -ne 'All' -or $Scope.HistorySide -ne 'Both' -or $Scope.HistoryRecords -ne 'All'))
}
function Test-BcScanInvestigationActive($Scope){
    return ($null -ne $Scope -and ($Scope.VersionMode -ne 'All' -or $Scope.CommentOperator -ne 'All' -or (Test-BcScanHistoryActive $Scope)))
}

function Get-BcScanCoverageKind($Scope){
    if(Test-BcScanInvestigationActive $Scope){return 'SelectedInvestigation'}
    if($Scope.ComponentOperator -ne 'All'){return 'SelectedComponents'}
    if($Scope.FormatOperator -eq 'All'){return 'FullWithReviewPolicy'}
    'SelectedFormats'
}
