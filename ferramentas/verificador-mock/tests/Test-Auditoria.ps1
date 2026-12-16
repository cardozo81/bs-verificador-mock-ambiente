[CmdletBinding()]
param()
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$rt = 'ferramentas\verificador-mock\runtime'
$files = @(
    "$rt\verificar-mock.ps1",
    "$rt\motores\utilizacao\motor.ps1",
    "$rt\motores\json-validation.ps1",
    "$rt\diagnosticar-comentario.ps1",
    "$rt\motores\utilizacao\auditoria.ps1",
    "$rt\motores\endpoints\motor.ps1",
    "$rt\motores\endpoints\auditoria.ps1",
    "$rt\coordenacao.ps1",
    "$rt\descoberta.ps1",
    "$rt\apresentacao\relatorio.ps1",
    "$rt\apresentacao\relatorio.template.html",
    "$rt\apresentacao\relatorio.redesign.template.html",
    "$rt\remediacao.ps1",
    'compartilhado\definitions\leitor-definition.ps1',
    'compartilhado\definitions\comentarios.ps1',
        'compartilhado\configuracao\caminhos.ps1',
    'configuracoes\ambientes.example.psd1',
    'configuracoes\migrar-config-legada.ps1',
    'runtime\verificar-mock.ps1',
    'iniciar.ps1'
)
function Assert-True { param([bool]$Condition,[string]$Message) if (-not $Condition) { throw $Message } }
function Assert-Equal { param($Actual,$Expected,[string]$Message) if ($Actual -cne $Expected) { throw "$Message; esperado=$Expected; obtido=$Actual" } }
function Assert-Throws { param([scriptblock]$Action,[string]$Message) $threw=$false; try { & $Action | Out-Null } catch { $threw=$true }; Assert-True $threw $Message }
foreach ($relative in $files) {
    if ($relative -notmatch '\.ps(d1|1)$') { continue }
    $tokens=$null; $errors=$null
    [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repo $relative),[ref]$tokens,[ref]$errors) | Out-Null
    Assert-Equal $errors.Count 0 "Parse: $relative"
}
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
. (Join-Path $repo 'compartilhado\configuracao\caminhos.ps1')
. (Join-Path $repo 'compartilhado\definitions\leitor-definition.ps1')
. (Join-Path $repo "$rt\motores\utilizacao\motor.ps1")
. (Join-Path $repo "$rt\descoberta.ps1")

function New-AttributeXml {
    param([string]$Value)
    '<ProductPolicyAttribute name="Mock"><InputType>HiddenField</InputType><DefaultValue>' + [Security.SecurityElement]::Escape($Value) + '</DefaultValue></ProductPolicyAttribute>'
}
function New-InvokerXml {
    param([string]$Id,[string]$Url)
    '<ProductPolicyAttribute name="' + $Id + '" type="ServiceDelegate"><ProductBackendInfo name="Skye.ServiceDelegate"><Info>HTTPInvokerServiceDelegate</Info></ProductBackendInfo><ProductBackendInfo name="Skye.httpInvoker.url"><Info>' + [Security.SecurityElement]::Escape($Url) + '</Info></ProductBackendInfo></ProductPolicyAttribute>'
}
function New-Fixture {
    param([string]$Directory,[string]$Name,[string]$Body,[switch]$Raw)
    $file=Join-Path $Directory ($Name+'.zip')
    $archive=[IO.Compression.ZipFile]::Open($file,[IO.Compression.ZipArchiveMode]::Create)
    try {
        $entry=$archive.CreateEntry('Definition_fixture.xml')
        $writer=New-Object IO.StreamWriter($entry.Open(),[Text.Encoding]::UTF8)
        try {
            if ($Raw) { $writer.Write($Body) }
            else { $writer.Write('<Product name="'+$Name+'">'+$Body+'</Product>') }
        } finally { $writer.Dispose() }
    } finally { $archive.Dispose() }
    Get-Item -LiteralPath $file
}
function Read-Payload {
    param([string]$File)
    $html=[IO.File]::ReadAllText($File)
    $m=[regex]::Match($html,'id="report-data">([A-Za-z0-9+/=]+)</script>')
    Assert-True $m.Success 'Payload Base64 ausente'
    Assert-True ($html.Contains('Diagnóstico e correção')) 'Diagnóstico e correção ausente'
    [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($m.Groups[1].Value)) | ConvertFrom-Json
}
$temp=Join-Path ([IO.Path]::GetTempPath()) ('bc-fixtures-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    $data=Join-Path $temp 'dados com espaço'
    $child=Join-Path $data 'filho'
    $empty=Join-Path $data 'vazio'
    New-Item -ItemType Directory -Path $data,$child,$empty | Out-Null
    $filesByName=@{}
    foreach($case in @(
        @{Name='Inativo';Value='';Status='Mock inativo'},
        @{Name='Global';Value='ALL';Status='Mock ativo'},
        @{Name='Zero';Value='0';Status='Mock ativo'},
        @{Name='Um';Value='1';Status='Mock ativo'},
        @{Name='Numero';Value='2.5';Status='Mock ativo'},
        @{Name='Invalido';Value='all';Status='Mock ativo'},
        @{Name='Whitespace';Value=' ';Status='Mock ativo'}
    )) {
        $f=New-Fixture $data $case.Name (New-AttributeXml $case.Value)
        $result=Get-ZipAnalysis -ZipFile $f -AttributeName 'Mock'
        Assert-Equal $result.Status $case.Status $case.Name
        Assert-Equal $result.DefaultValue $case.Value $case.Name
        $filesByName[$case.Name]=$f
    }
    foreach($typeCase in @(
        @{Name='InputTypeCase';Type='hIDDENfIELD';State='Aderente'},
        @{Name='InputTypeCritical';Type='TextField';State='Critico'},
        @{Name='InputTypeUnknown';Type='';State='Indeterminado'},
        @{Name='InputTypeSpacing';Type='HiddenField ';State='Critico'}
    )) {
        $xml='<ProductPolicyAttribute name="mock"><UUID>synthetic-attribute-id</UUID><InputType>'+$typeCase.Type+'</InputType><DefaultValue></DefaultValue></ProductPolicyAttribute>'
        $typeResult=Get-ZipAnalysis (New-Fixture $data $typeCase.Name $xml) 'Mock'
        Assert-Equal $typeResult.AttributeInputType $typeCase.Type 'Input type literal'
        Assert-Equal $typeResult.AttributeInputTypeStatus $typeCase.State 'Input type classification'
        Assert-Equal $typeResult.Status 'Mock inativo' 'Input type independent of activation'
        $typeCounts=Get-ResultCounts @($typeResult)
        Assert-Equal $typeCounts.AttributeInputTypeCritical ([int]($typeCase.State -eq 'Critico')) 'Input type critical count'
        Assert-Equal $typeCounts.AttributeInputTypeUnknown ([int]($typeCase.State -eq 'Indeterminado')) 'Input type unknown count'
    }
    Assert-Equal (Get-ZipAnalysis $filesByName['Global'] 'Mock').AttributeInputType 'HiddenField' 'Canonical XML InputType'
    Assert-Equal (Get-ZipAnalysis $filesByName['Global'] 'Mock').AttributeInputTypeStatus 'Aderente' 'Canonical HiddenField'
    foreach($structuralCase in @(
        @{Name='InputTypeMissing';Xml='<ProductPolicyAttribute name="Mock"><DefaultValue/></ProductPolicyAttribute>'},
        @{Name='InputTypeLegacyAttributeOnly';Xml='<ProductPolicyAttribute name="Mock" inputType="HiddenField"><DefaultValue/></ProductPolicyAttribute>'},
        @{Name='InputTypeDuplicate';Xml='<ProductPolicyAttribute name="Mock"><InputType>HiddenField</InputType><InputType>TextField</InputType><DefaultValue/></ProductPolicyAttribute>'},
        @{Name='InputTypeNested';Xml='<ProductPolicyAttribute name="Mock"><Other><InputType>HiddenField</InputType></Other><DefaultValue/></ProductPolicyAttribute>'}
    )) {
        $structuralResult=Get-ZipAnalysis (New-Fixture $data $structuralCase.Name $structuralCase.Xml) 'Mock'
        Assert-Equal $structuralResult.AttributeInputTypeStatus 'Indeterminado' 'InputType requires one direct child'
        Assert-Equal $structuralResult.AttributeInputType '' 'No inferred InputType'
    }
    Assert-True (Test-ValidMockDefaultValue 'ALL') 'ALL válido'
    foreach($v in @('','0','01','001','100','123456789012345678901234567890')) { Assert-True (Test-ValidMockDefaultValue $v) "D07 valid: $v" }
    foreach($v in @('+1','-0','-1','2.5','1.0','1,5','1e2','1+2','1-2','1*2','1/2',' 1','1 ',([string][char]0x0661),("1"+[char]10))) { Assert-True (-not (Test-ValidMockDefaultValue $v)) "D07 invalid: $v" }
    Assert-True (-not (Test-ValidMockDefaultValue 'all')) 'all inválido'
    Assert-True (-not (Test-ValidMockDefaultValue ' ')) 'Espaço inválido'
    $f=New-Fixture $data 'Ausente' ''
    Assert-Equal (Get-ZipAnalysis $f 'Mock').Status 'Sem atributo' 'Atributo ausente'
    $f=New-Fixture $data 'Duplicado' ((New-AttributeXml '')+(New-AttributeXml 'ALL'))
    Assert-True (-not [string]::IsNullOrEmpty((Get-ZipAnalysis $f 'Mock').Error)) 'Atributo duplicado'
    $f=New-Fixture $data 'Interno' ('<ProductBrick name="Child">'+(New-AttributeXml '')+'</ProductBrick>')
    Assert-Equal @( (Get-ZipAnalysis $f 'Mock').AttributeLocationErrors ).Count 1 'Atributo interno'
    $url="%if(Invoker.Mock->rawValue=='ALL' OR Invoker.Mock->rawValue=='1','http://localhost:8443/apis/demo_mock','%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['demo']}')"
    $body=(New-AttributeXml '1')+(New-InvokerXml 'Valido' $url)+(New-InvokerXml 'Invalido' $url.Replace('ALL','all'))+(New-InvokerXml 'Direto' 'http://localhost:8443/apis/demo_mock')+(New-InvokerXml 'Local' 'http://localhost:8443/apis/demo')+(New-InvokerXml 'NaoRelacionado' 'https://example.invalid/service')
    $f=New-Fixture $data 'Invoker' $body
    $inv=@((Get-ZipAnalysis $f 'Mock').HttpInvokers)
    Assert-Equal $inv.Count 5 'HTTPInvokers'
    Assert-True ($inv[0].RelatedToAttribute -and -not $inv[0].CriticalConfigurationError) 'IF válido'
    Assert-True $inv[1].CriticalConfigurationError 'IF inválido'
    Assert-True $inv[2].DirectMockConfigurationError 'Mock direto'
    Assert-True $inv[3].DirectEndpointCompliant 'Local aderente'
    Assert-True (-not $inv[4].RelatedToAttribute) 'Não relacionado'
    Assert-Equal $inv[0].CommentClassification 'Indeterminado' 'D22 unknown source must not be reported absent'
    Assert-Equal $inv[4].CommentClassification 'NaoAplicavel' 'D22 conventional not applicable'
    foreach($case in @(
        @{text='';state='DesvioLeve';valid=0;invalid=0},
        @{text='Texto livre {observacao}';state='DesvioLeve';valid=0;invalid=0},
        @{text='codstatus 200 {"nome":"Cliente"} codstatus 500 {"erro":"Cliente"}';state='Aderente';valid=2;invalid=0},
        @{text='codstatus 200 {"nome":"Cliente"} codstatus 500 {"erro":"Cliente",}';state='Critico';valid=1;invalid=1},
        @{text='codstatus 500 {"id":%{variavelSkye},"url":"https://localhost/api",/*ok*/"a":[1,2]}';state='Aderente';valid=1;invalid=0},
        @{text='{"a":1} {"b":%{unknown syntax}}';state='Indeterminado';valid=1;invalid=0}
    )){
        $comment=Get-BcMockCommentCheck -Text $case.text -EvidenceState Present
        Assert-Equal $comment.classification $case.state 'D22 content classification'
        Assert-Equal $comment.validCount $case.valid 'D22 valid blocks'
        Assert-Equal $comment.invalidCount $case.invalid 'D22 invalid blocks'
        Assert-Equal $comment.original $case.text 'D22 literal original'
    }
    Assert-Equal $inv[0].MockClassification 'Indeterminado' 'Unknown comment prevents overall adherence'
    Assert-Equal $inv[1].MockClassification 'Critico' 'Critical configuration dominates unknown comment'
    Assert-Equal $inv[4].MockClassification 'NaoAplicavel' 'Conventional invoker is not a mock'
    Assert-Equal $inv[0].CommentCheck.evidenceState 'Unknown' 'Unknown evidence explicitly transported'
    Assert-Equal (Get-BcMockSeverity @('Aderente','DesvioLeve')) 'DesvioLeve' 'Minor comment or configuration is retained'
    Assert-Equal (Get-BcMockSeverity @('Indeterminado','Critico')) 'Critico' 'Critical dominates indeterminate'
    $counts=Get-ResultCounts @((Get-ZipAnalysis $f 'Mock'))
    Assert-Equal ($counts.HttpInvokerCommentUnknown+$counts.HttpInvokerCommentNotApplicable+$counts.HttpInvokerCommentCritical+$counts.HttpInvokerCommentMinor+$counts.HttpInvokerCommentAdherent) $counts.HttpInvokers 'D22 comment counts reconcile'
    Assert-Equal ($counts.HttpInvokerMockUnknown+$counts.HttpInvokerMockNotApplicable+$counts.HttpInvokerMockCritical+$counts.HttpInvokerMockMinor+$counts.HttpInvokerMockAdherent) $counts.HttpInvokers 'Overall classification counts reconcile'
    $fence=[string][char]96+[char]96+[char]96
    $cases=@(
        @{text=($fence+"jsonc"+[char]10+"codstatus 500"+[char]10+'{"x":1,/*ok*/"y":2}'+[char]10+$fence);state='Aderente';valid=1;invalid=0;unknown=0},
        @{text=($fence+"json"+[char]10+'[tru]'+[char]10+$fence);state='Critico';valid=0;invalid=1;unknown=0},
        @{text=($fence+"json"+[char]10+'{"x":1'+[char]10+$fence+[char]10+$fence+"json"+[char]10+'{"y":2}'+[char]10+$fence);state='Critico';valid=1;invalid=1;unknown=0},
        @{text='{"x":%{unknown syntax},} {"y":1}';state='Critico';valid=1;invalid=1;unknown=0},
        @{text='{"x":%{unknown syntax}} {"y":1}';state='Indeterminado';valid=1;invalid=0;unknown=1},
        @{text='texto [rotulo] {observacao} e {"url":"https://host/a","x":"[]{}"}';state='Aderente';valid=1;invalid=0;unknown=0}
    )
    foreach($case in $cases){
        $check=Get-BcMockCommentCheck -Text $case.text -EvidenceState Present
        Assert-Equal $check.classification $case.state 'D22 independent candidate classification'
        Assert-Equal $check.validCount $case.valid 'D22 independent valid candidates'
        Assert-Equal $check.invalidCount $case.invalid 'D22 independent invalid candidates'
        Assert-Equal $check.unknownCount $case.unknown 'D22 independent unknown candidates'
        Assert-Equal $check.blockCount ($check.validCount+$check.invalidCount+$check.unknownCount) 'D22 block count reconciles'
        foreach($block in $check.blocks){Assert-True ($block.offset -ge 0 -and $block.length -gt 0 -and $block.offset+$block.length -le $case.text.Length) 'D22 offsets point to original'}
    }
    Assert-Equal (Get-BcMockCommentCheck -EvidenceState Missing).classification 'DesvioLeve' 'Proven absent comment'
    Assert-Equal (Get-BcMockCommentCheck -EvidenceState Unknown).classification 'Indeterminado' 'Unknown is not absence'
    $conventionalComment=Get-BcMockCommentCheck -Text '{"x":1,}' -EvidenceState Present -Applicable $false
    Assert-Equal $conventionalComment.classification 'NaoAplicavel' 'Conventional content is not penalized'
    Assert-Equal $conventionalComment.original '{"x":1,}' 'Conventional original remains available'
    Assert-Equal $conventionalComment.evidenceState 'Present' 'Evidence independent from applicability'
    Assert-Equal $conventionalComment.invalidCount 0 'Conventional content not audited'
    $minorReasons=@()
    $inverted=$url.Replace("'ALL'","'01'").Replace("'1'","'ALL'")
    $errors=@(Get-HttpInvokerCriticalConfigurationReasons $inverted 'Invoker' 'Mock' -MinorReasons ([ref]$minorReasons))
    Assert-Equal $errors.Count 0 'D10 inverted is functional'
    Assert-True ($minorReasons.Count -ge 1 -and @($minorReasons | Where-Object {$_ -like '*preceder*'}).Count -eq 1) 'D10 inverted is minor'
    $minorReasons=@()
    $customUrl=$url.Replace('Invoker.Mock','Invoker.Control').Replace('demo_mock','demo_A+B')
    $errors=@(Get-HttpInvokerCriticalConfigurationReasons $customUrl 'Invoker' 'Control' -MockIdentifier 'A+B' -MinorReasons ([ref]$minorReasons))
    Assert-Equal $errors.Count 0 'Custom independent literal identifiers'
    Assert-Equal $minorReasons.Count 0 'Custom canonical capitalization'
    $errors=@(Get-HttpInvokerCriticalConfigurationReasons ($customUrl.Replace('Control','control').Replace('A+B','a+b')) 'Invoker' 'Control' -MockIdentifier 'A+B' -MinorReasons ([ref]$minorReasons))
    Assert-Equal $errors.Count 0 'Capitalization differences are not critical'
    Assert-Equal $minorReasons.Count 2 'Independent capitalization findings'
    $customResult=Get-ZipAnalysis $f 'Mock' -MockIdentifier 'Other'
    Assert-True $customResult.HttpInvokers[0].CriticalConfigurationError 'Missing configured endpoint identifier is critical'
    Assert-True (-not $customResult.HttpInvokers[2].DirectMockConfigurationError) 'Old literal must not trigger custom direct mock detection'
    foreach($v in @('+1','-0','2.5','1e2','all')){
        $minorReasons=@()
        $errors=@(Get-HttpInvokerCriticalConfigurationReasons ($url.Replace("'1'","'$v'")) 'Invoker' 'Mock' -MinorReasons ([ref]$minorReasons))
        Assert-True ($errors.Count -gt 0 -and $minorReasons.Count -eq 0) "D10 invalid: $v"
    }
    $f=New-Fixture $data 'XmlInvalido' '<Product' -Raw
    Assert-True (-not [string]::IsNullOrEmpty((Get-ZipAnalysis $f 'Mock').Error)) 'XML inválido'
    [IO.File]::WriteAllText((Join-Path $data 'ZipInvalido.zip'),'not a zip')
    Assert-True (-not [string]::IsNullOrEmpty((Get-ZipAnalysis (Get-Item (Join-Path $data 'ZipInvalido.zip')) 'Mock').Error)) 'ZIP inválido'
    Assert-True (-not (Test-AbsoluteWindowsPath 'C:\dir:stream')) 'ADS rejeitado'
    Assert-True (-not (Test-AbsoluteWindowsPath 'C:\dir*')) 'Wildcard rejeitado'
    $null=New-Fixture $child 'Inativo' (New-AttributeXml '1')
    $null=New-Fixture $data 'UUID' '<ProductPolicyAttribute name="Mock"><DefinitionValueRelation><DefinitionValueUUID>u1</DefinitionValueUUID></DefinitionValueRelation></ProductPolicyAttribute><ProductValue><UUID>u1</UUID><Value>ALL</Value></ProductValue>'
    Assert-Equal (Get-ZipAnalysis (Get-Item (Join-Path $data 'UUID.zip')) 'Mock').DefaultValue 'ALL' 'UUID resolvido'
    $f=New-Fixture $data 'UUIDAusente' '<ProductPolicyAttribute name="Mock"><DefinitionValueRelation><DefinitionValueUUID>missing</DefinitionValueUUID></DefinitionValueRelation></ProductPolicyAttribute>'
    Assert-True (-not [string]::IsNullOrEmpty((Get-ZipAnalysis $f 'Mock').Error)) 'UUID ausente'
    $f=New-Fixture $data 'DTD' '<!DOCTYPE Product [<!ENTITY ex "ALL">]><Product name="DTD"><ProductPolicyAttribute name="Mock"><DefaultValue>&ex;</DefaultValue></ProductPolicyAttribute></Product>' -Raw
    Assert-True (-not [string]::IsNullOrEmpty((Get-ZipAnalysis $f 'Mock').Error)) 'DTD proibido'
    $attack='</script><img src=x onerror=alert(1)>'
    $f=New-Fixture $data 'Injecao' ((New-AttributeXml $attack)+(New-InvokerXml 'Injecao' $attack)+(New-InvokerXml 'Marcado' ("Injecao.Mock->rawValue==''"+$attack)))
    Assert-Equal (Get-ZipAnalysis $f 'Mock').DefaultValue $attack 'Texto preservado'
    $f=New-Fixture $data 'Historico' (New-AttributeXml 'ALL')
    $archive=[IO.Compression.ZipFile]::Open($f.FullName,[IO.Compression.ZipArchiveMode]::Update)
    try {
        $writer=New-Object IO.StreamWriter($archive.CreateEntry('Editor/History.log').Open(),[Text.Encoding]::UTF8)
        try {$writer.Write('<History><Entry Prop="DefaultValue" Timestamp="2026-01-01T10:00:00Z" User="FixtureA" NewStr="ALL"><Node Name="Mock" Type="Attribute"><Parent Name="Historico"/></Node></Entry><Entry Prop="DefaultValue" Timestamp="2026-01-02T10:00:00Z" User="FixtureB" NewStr="1"><Node Name="Mock" Type="Attribute"><Parent Name="Historico"/></Node></Entry><Entry Prop="DefaultValue" Timestamp="2026-01-03T10:00:00Z" User="UnrelatedAttribute" NewStr="ALL"><Node Name="Other" Type="Attribute"><Parent Name="Historico"/></Node></Entry><Entry Prop="DefaultValue" Timestamp="2026-01-04T10:00:00Z" User="UnrelatedBrick" NewStr="ALL"><Node Name="Mock" Type="Attribute"><Parent Name="OtherBrick"/></Node></Entry><Entry Prop="Description" Timestamp="2026-01-05T10:00:00Z" User="UnrelatedProperty" NewStr="ALL"><Node Name="Mock" Type="Attribute"><Parent Name="Historico"/></Node></Entry></History>')} finally {$writer.Dispose()}
    } finally {$archive.Dispose()}
    $history=Get-ZipAnalysis $f 'Mock'
    Assert-Equal $history.HistoryUser 'FixtureB' 'Histórico mais recente do DefaultValue de Mock, não de outros nós'
    Assert-Equal $history.HistoryTimestamp '2026-01-02T10:00:00Z' 'Timestamp do DefaultValue de Mock'
    Assert-True $history.HistoryMismatch 'Divergência histórica'
    # Large history regression outside the baseline fixture directory.
    $largeHistoryDir=Join-Path $temp 'large-history'
    New-Item -ItemType Directory -Path $largeHistoryDir -Force | Out-Null
    $largeHistory=New-Fixture $largeHistoryDir 'HistoricoGrande' (New-AttributeXml 'ALL')
    $archive=[IO.Compression.ZipFile]::Open($largeHistory.FullName,[IO.Compression.ZipArchiveMode]::Update)
    try {
        $writer=New-Object IO.StreamWriter($archive.CreateEntry('Editor/History.log').Open(),[Text.Encoding]::UTF8)
        try {
            $writer.Write('<History>')
            $chunk=' '*1048576
            for($i=0;$i -lt 33;$i++){$writer.Write($chunk)}
            $writer.Write('<Entry Prop="DefaultValue" Timestamp="2026-01-02T10:00:00Z" User="FixtureLarge" NewStr="ALL"><Node Name="Mock" Type="Attribute"><Parent Name="HistoricoGrande"/></Node></Entry></History>')
        } finally {$writer.Dispose()}
    } finally {$archive.Dispose()}
    $limited=Get-ZipAnalysis $largeHistory 'Mock' -HistoryMaxMiB 32
    Assert-True ($limited.HistoryStatus -like '*32 MiB*HistoryMaxMiB*' -and $limited.IsActive -and $limited.DefinitionRead) 'History limit is isolated and actionable'
    $expanded=Get-ZipAnalysis $largeHistory 'Mock' -HistoryMaxMiB 64
    Assert-Equal $expanded.HistoryUser 'FixtureLarge' 'History above 32 MiB with optional limit'
    Assert-Equal $expanded.HistoryStatus 'Historico consultado' 'Large history fully parsed'
    [IO.File]::WriteAllText((Join-Path $data 'ignorado.txt'),'fixture')
    # Comparação funcional com o snapshot original: executar somente funções extraídas por AST, sem entrada interativa.
    $baselineLines = @(& git -C $repo show 'f088e18861d5c25d94ea2291c1854aa6d5893e6b:runtime/verificar-mock.ps1')
    Assert-Equal $LASTEXITCODE 0 'Baseline Git disponível'
    $baselineText = ($baselineLines -join [Environment]::NewLine).TrimStart([char]0xFEFF)
    $baselineTokens=$null; $baselineErrors=$null
    $baselineAst=[System.Management.Automation.Language.Parser]::ParseInput($baselineText,[ref]$baselineTokens,[ref]$baselineErrors)
    if ($baselineErrors.Count -gt 0) { $baselineErrors | ForEach-Object { Write-Host $_.Message } }
    Assert-Equal $baselineErrors.Count 0 'Parse baseline'
    $baselineFunctions=@($baselineAst.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })
    Assert-True ($baselineFunctions.Count -gt 0) 'Funções baseline'
    $baselineBlock=[scriptblock]::Create(($baselineFunctions | ForEach-Object {$_.Extent.Text}) -join [Environment]::NewLine)
    $allFixtures=@(Get-ChildItem -LiteralPath $data -Filter '*.zip' -File)
    foreach($fixture in $allFixtures) {
        $currentResult=Get-ZipAnalysis $fixture 'Mock'
        $baselineResult=& { . $baselineBlock; Get-ZipAnalysis $fixture 'Mock' }
        foreach($property in @('ZipName','ModelType','StructuralWarnings','AttributeInputType','AttributeInputTypeStatus','AttributeNameStatus','AttributeNameFound','AttributeComment')){$currentResult.PSObject.Properties.Remove($property)}
        # Explicitly project only approved additive fields; preserve historical equality for all others.
        foreach($invoker in $currentResult.HttpInvokers){$invoker.PSObject.Properties.Remove('MinorConfigurationReasons');$invoker.PSObject.Properties.Remove('CommentClassification');$invoker.PSObject.Properties.Remove('IdentifierUnknown');$invoker.PSObject.Properties.Remove('ConfigurationClassification');$invoker.PSObject.Properties.Remove('CommentCheck');$invoker.PSObject.Properties.Remove('MockClassification')}
        foreach($invoker in $baselineResult.HttpInvokers){
            $invoker.CriticalConfigurationReasons=@($invoker.CriticalConfigurationReasons | ForEach-Object { $_.Replace('um número maior ou igual a 0.','um inteiro não negativo (dígitos de 0 a 9).').Replace('Service inicia com localhost e contém "mock", indicando mock direto sem roteamento pelo attributeName.',"Service inicia com localhost e contém o identificador 'Mock', indicando mock direto sem roteamento pelo attributeName.").Replace("O endpoint local após /apis/ deve conter 'mock'.","O endpoint local após /apis/ deve conter 'Mock'.") })
        }
        if(-not $currentResult.DefinitionRead -and -not $baselineResult.DefinitionRead){Assert-Equal $currentResult.DefinitionName '' 'Unread identity must not be inferred';$baselineResult.DefinitionName=''}
        Assert-Equal (ConvertTo-Json $currentResult -Depth 12 -Compress) (ConvertTo-Json $baselineResult -Depth 12 -Compress) "Equivalência baseline: $($fixture.Name)"
    }
    # Real storage schema, entirely synthetic identities and content; outside baseline directories.
    $commentDir=Join-Path $temp 'comment-storage'
    New-Item -ItemType Directory -Path $commentDir | Out-Null
    $id1='11111111-1111-4111-8111-111111111111'
    $id2='22222222-2222-4222-8222-222222222222'
    $id3='33333333-3333-4333-8333-333333333333'
    $id4='44444444-4444-4444-8444-444444444444'
    $id5='55555555-5555-4555-8555-555555555555'
    $id6='66666666-6666-4666-8666-666666666666'
    $commentBody=(New-AttributeXml '').Replace('<InputType>',('<UUID>'+$id1+'</UUID><InputType>'))+
        (New-InvokerXml 'Repeat' ($url.Replace('Invoker.Mock','CommentStorage.Mock')))
    # Add UUID by replacing the opening tag; names and types do not identify ownership.
    $commentBody=$commentBody.Replace('name="Repeat" type="ServiceDelegate">',('name="Repeat" type="ServiceDelegate"><UUID>'+$id2+'</UUID>'))
    $commentBody+='<ProductBrick name="Other">'+(New-InvokerXml 'Repeat' 'https://example.invalid/ordinary').Replace('name="Repeat" type="ServiceDelegate">',('name="Repeat" type="ServiceDelegate"><UUID>'+$id3+'</UUID>'))+'</ProductBrick>'
    $commentBody+='<ProductPolicyAttribute name="Generic" type="Unrelated"><UUID>'+$id4+'</UUID></ProductPolicyAttribute><ProductPolicyAttribute name="Absent"><UUID>'+$id5+'</UUID></ProductPolicyAttribute><ArbitraryElement><UUID>'+$id6+'</UUID></ArbitraryElement>'
    $commentZip=New-Fixture $commentDir 'CommentStorage' $commentBody
    $commentXml='<Comments><Comment Uuid="'+$id1+'"><Content>control text</Content></Comment><Comment Uuid="'+$id2+'"><Content>note&#10;{"x":1}</Content></Comment><Comment Uuid="'+$id3+'"><Content>ordinary text</Content></Comment><Comment Uuid="'+$id4+'"><Content><![CDATA[{"x":1,}]]></Content></Comment><Comment Uuid="'+$id6+'"><Content/></Comment></Comments>'
    function Add-CommentFixtureEntry([string]$Path,[string]$Content,[string]$EntryName='Editor/Comments.xml'){
        $z=[IO.Compression.ZipFile]::Open($Path,[IO.Compression.ZipArchiveMode]::Update)
        try{$e=$z.CreateEntry($EntryName);$w=New-Object IO.StreamWriter($e.Open(),[Text.Encoding]::UTF8);try{$w.Write($Content)}finally{$w.Dispose()}}finally{$z.Dispose()}
    }
    Add-CommentFixtureEntry $commentZip.FullName $commentXml
    $commentResult=Get-ZipAnalysis (Get-Item $commentZip.FullName) 'Mock'
    Assert-Equal $commentResult.Error '' 'Comment storage read'
    Assert-Equal $commentResult.AttributeComment.original 'control text' 'Control comment available independently of D22'
    Assert-Equal $commentResult.AttributeComment.classification 'NaoAplicavel' 'No new D22 obligation on control'
    Assert-Equal $commentResult.HttpInvokers[0].CommentClassification 'Aderente' 'Real association yields valid block'
    Assert-Equal $commentResult.HttpInvokers[0].CommentCheck.original ("note"+[char]10+'{"x":1}') 'Original text and newline'
    Assert-Equal $commentResult.HttpInvokers[1].CommentCheck.original 'ordinary text' 'Repeated name has independent UUID'
    Assert-Equal $commentResult.HttpInvokers[1].CommentClassification 'NaoAplicavel' 'Conventional text available'
    $z=[IO.Compression.ZipFile]::OpenRead($commentZip.FullName)
    try{
        $p=Read-BcDefinitionPackage -Path $commentZip.FullName -Archive $z
        $idx=New-BcDefinitionCommentIndex -Archive $z -Document $p.document
        $generic=$p.document.SelectSingleNode('//*[@name="Generic"]')
        Assert-Equal (Get-BcDefinitionAttributeComment $generic $idx).original '{"x":1,}' 'Generic attribute type'
        Assert-Equal (Get-BcDefinitionAttributeComment ($p.document.SelectSingleNode('//*[@name="Absent"]')) $idx).state 'Missing' 'Proven missing record'
        $other=Get-BcDefinitionAttributeComment ($p.document.SelectSingleNode('//ArbitraryElement')) $idx
        Assert-Equal $other.state 'Present' 'No hardcoded owner element type'
        Assert-Equal $other.original '' 'Empty present content'
    }finally{$z.Dispose()}
    # Duplicate UUID record and duplicate owner cannot be resolved by name or ordering.
    $dupeZip=New-Fixture $commentDir 'DuplicateOwner' ('<Any><UUID>'+$id1+'</UUID></Any><Other><UUID>'+$id1+'</UUID></Other><Third><UUID>'+$id2+'</UUID></Third>')
    Add-CommentFixtureEntry $dupeZip.FullName ('<Comments><Comment Uuid="'+$id1+'"><Content>one</Content></Comment><Comment Uuid="'+$id2+'"><Content>two</Content></Comment><Comment Uuid="'+$id2+'"><Content>three</Content></Comment></Comments>')
    $z=[IO.Compression.ZipFile]::OpenRead($dupeZip.FullName)
    try{
        $p=Read-BcDefinitionPackage -Path $dupeZip.FullName -Archive $z
        $idx=New-BcDefinitionCommentIndex -Archive $z -Document $p.document
        Assert-Equal (Get-BcDefinitionAttributeComment ($p.document.SelectSingleNode('//Any')) $idx).reason 'AttributeUuidAmbiguous' 'Duplicate owner'
        Assert-Equal (Get-BcDefinitionAttributeComment ($p.document.SelectSingleNode('//Third')) $idx).reason 'DuplicateCommentUuid' 'Duplicate record'
    }finally{$z.Dispose()}
    # Controlled synthetic probe. SyntheticField is a fixture, not a Canvas storage mapping.
    $probeBeforeDir=Join-Path $temp 'probe-before'
    $probeAfterDir=Join-Path $temp 'probe-after'
    $probeAmbiguousDir=Join-Path $temp 'probe-ambiguous'
    New-Item -ItemType Directory -Path $probeBeforeDir,$probeAfterDir,$probeAmbiguousDir | Out-Null
    $marker='BC_D22_synthetic_12345678'
    $synthetic=New-InvokerXml 'SameName' 'https://example.invalid/a'
    $marked=$synthetic.Replace('</ProductPolicyAttribute>',('<SyntheticField>'+ $marker + ' PRIVATE_FIXTURE_TEXT</SyntheticField></ProductPolicyAttribute>'))
    $beforeProbe=New-Fixture $probeBeforeDir 'Probe' ($synthetic+'<ProductBrick name="Other">'+$synthetic+'</ProductBrick>')
    $afterProbe=New-Fixture $probeAfterDir 'Probe' ($synthetic+'<ProductBrick name="Other">'+$marked+'</ProductBrick>')
    $ambiguousProbe=New-Fixture $probeAmbiguousDir 'Probe' ($marked+'<ProductBrick name="Other">'+$marked+'</ProductBrick>')
    $archive=[IO.Compression.ZipFile]::Open($afterProbe.FullName,[IO.Compression.ZipArchiveMode]::Update)
    try{
        $writer=New-Object IO.StreamWriter($archive.CreateEntry('Editor/History.log').Open(),[Text.Encoding]::UTF8)
        try{$writer.Write('<History><Entry NewStr="'+$marker+'"/></History>')}finally{$writer.Dispose()}
    }finally{$archive.Dispose()}
    $probeScript=Join-Path $repo "$rt\diagnosticar-comentario.ps1"
    $hashBefore=(Get-FileHash -LiteralPath $beforeProbe.FullName).Hash
    $hashAfter=(Get-FileHash -LiteralPath $afterProbe.FullName).Hash
    $probe=& $probeScript -Before $beforeProbe.FullName -After $afterProbe.FullName -Marker $marker
    Assert-Equal $probe.status 'DirectStructuralCandidate' 'D22 direct owner candidate, not schema assertion'
    Assert-Equal @($probe.afterCandidates | Where-Object {-not $_.history}).Count 1 'Only one source marker candidate'
    Assert-Equal @($probe.afterCandidates | Where-Object {$_.history}).Count 1 'History separate'
    $candidate=@($probe.afterCandidates | Where-Object {-not $_.history})[0]
    Assert-True ($candidate.ownerPath -like '*ProductBrick*' -and $candidate.path -like '*SyntheticField*') 'Repeated name resolved by structural path, not by name'
    $probeJson=ConvertTo-Json $probe -Depth 10 -Compress
    Assert-True (-not $probeJson.Contains($marker) -and -not $probeJson.Contains('PRIVATE_FIXTURE_TEXT')) 'Probe excludes marker and comment values'
    Assert-Equal (Get-FileHash -LiteralPath $beforeProbe.FullName).Hash $hashBefore 'Probe preserves before ZIP'
    Assert-Equal (Get-FileHash -LiteralPath $afterProbe.FullName).Hash $hashAfter 'Probe preserves after ZIP'
    $ambiguous=& $probeScript -Before $beforeProbe.FullName -After $ambiguousProbe.FullName -Marker $marker
    Assert-Equal $ambiguous.status 'AssociationUnresolved' 'Multiple structural matches are not guessed'
    $already=& $probeScript -Before $afterProbe.FullName -After $afterProbe.FullName -Marker $marker
    Assert-Equal $already.status 'MarkerAlreadyPresent' 'Marker must be newly inserted'
    $identityDir=Join-Path $temp 'identity'
    New-Item -ItemType Directory -Path $identityDir -Force | Out-Null
    $identity=New-Fixture $identityDir 'Physical' '<Product name="Logical" modelType="api"><ProductPolicyAttribute name="Mock"><DefaultValue>ALL</DefaultValue></ProductPolicyAttribute></Product>' -Raw
    $identityResult=Get-ZipAnalysis $identity 'Mock'
    Assert-True $identityResult.DefinitionRead 'Mismatched names must be audited'
    Assert-Equal $identityResult.DefinitionName 'Logical' 'XML identity'
    Assert-Equal $identityResult.ZipName 'Physical.zip' 'Physical identity'
    Assert-Equal $identityResult.ModelType 'api' 'Declared type'
    $resolved=@(Resolve-EnvironmentGroup @{baseDirectory=$data;definitions=@('filho',$empty)} 'definitions')
    Assert-Equal $resolved.Count 2 'Lista mista'
    Assert-Equal $resolved[0] $child 'Caminho relativo'
    Assert-Equal $resolved[1] $empty 'Caminho absoluto'
    Assert-Equal @(Resolve-EnvironmentGroup @{definitions=@($data)} 'definitions').Count 1 'Base opcional'
    Assert-True (Test-AbsoluteWindowsPath '\\servidor\share\definition') 'UNC sintático'
    Assert-True (-not (Test-AbsoluteWindowsPath 'C:definition')) 'Relativo à unidade'
    Assert-Throws { Resolve-EnvironmentGroup @{baseDirectory=$data;definitions=@('..\fora')} 'definitions' } 'Escape da base'
    Assert-Throws { Resolve-EnvironmentGroup @{definitions=@('filho')} 'definitions' } 'Sem base'
    Assert-Throws { Resolve-EnvironmentGroup @{definitions='texto'} 'definitions' } 'Grupo não é lista'
    $discovery=Get-AuditDirectories -Roots @($data,$child) -Recursive
    Assert-Equal $discovery.Paths.Count 3 'Diretórios deduplicados'
    Assert-Equal $discovery.Errors.Count 0 'Discovery'
    Assert-Equal (Get-AuditDirectories -Roots @((Join-Path $data 'inexistente'))).Errors.Count 1 'Cobertura parcial'

    # Diagnostico por metadados: sem abrir ZIPs nem alterar configuracao.
    $diagEmpty=Get-AuditPathDiagnostic -Path $empty
    Assert-Equal $diagEmpty.Status 'Vazio' 'Diretorio vazio'
    Assert-True (-not $diagEmpty.IsError) 'Vazio e aviso'
    $diagNoZip=Join-Path $temp 'sem ZIP com espaços e acentos'
    New-Item -ItemType Directory -Path $diagNoZip | Out-Null
    $diagFile=Join-Path $diagNoZip 'texto.txt'
    [IO.File]::WriteAllText($diagFile,'fixture')
    Assert-Equal (Get-AuditPathDiagnostic -Path $diagNoZip).Status 'SemZip' 'Diretorio sem ZIP'
    $diagMissing=Join-Path $temp 'inexistente'
    $missingDiscovery=Get-AuditDirectories -Roots @($diagMissing)
    $missing=Get-AuditPathDiagnostic -Path $diagMissing -DiscoveryErrors $missingDiscovery.Errors
    Assert-Equal $missing.Status 'Inexistente' 'Caminho inexistente'
    Assert-True $missing.IsError 'Inexistente e erro'
    $fileDiscovery=Get-AuditDirectories -Roots @($diagFile)
    Assert-Equal (Get-AuditPathDiagnostic -Path $diagFile -DiscoveryErrors $fileDiscovery.Errors).Status 'NaoDiretorio' 'Arquivo nao e diretorio'
    $diagData=Get-AuditPathDiagnostic -Path $data
    Assert-True ($diagData.ZipCount -gt 0) 'ZIPs elegiveis por metadados'
    Assert-Equal $diagData.Status 'OK' 'ZIP presente, inclusive ZIP invalido ainda nao aberto'

    # Motor isolado, sem HTML, com cobertura sem dados e erros de descoberta.
    . (Join-Path $repo "$rt\motores\utilizacao\auditoria.ps1")
    $isolated=Invoke-MockUsageAudit -EnvironmentName TESTE -AttributeName Mock -Directories @($empty)
    Assert-Equal $isolated.executionStatus 'SemDados' 'Sem dados nao significa aderencia'
    Assert-Equal $isolated.counts.ZipFiles 0 'Motor isolado'
    Assert-Throws { Invoke-MockUsageAudit -EnvironmentName TESTE -AttributeName Mock -Directories @('relativo') } 'Motor exige caminho absoluto'
    $outside=Join-Path $temp 'fora-do-escopo'
    $junction=Join-Path $data 'junction'
    New-Item -ItemType Directory -Path $outside | Out-Null
    $null=New-Fixture $outside 'Externo' (New-AttributeXml 'ALL')
    New-Item -ItemType Junction -Path $junction -Target $outside | Out-Null
    try {
        $protected=Get-AuditDirectories -Roots @($data) -Recursive
        Assert-True ($protected.Errors.ContainsKey($junction)) 'Junction excluida'
        Assert-Equal (Get-AuditPathDiagnostic -Path $junction -DiscoveryErrors $protected.Errors).Status 'ReparsePoint' 'Diagnostico bloqueia junction'
        $directDiagnostic=Get-AuditPathDiagnostic -Path $junction
        Assert-Equal $directDiagnostic.Status 'ReparsePoint' 'Diagnostico independente bloqueia junction'
        Assert-Equal $directDiagnostic.ZipCount 0 'Nenhum ZIP externo enumerado'
        . (Join-Path $repo "$rt\apresentacao\relatorio.ps1")
        Assert-Throws { Assert-SafeReportDirectory -Directory $junction } 'Bloqueia junction na saida'
        Assert-Throws { Assert-SafeReportDirectory -Directory (Join-Path $junction 'novo') } 'Bloqueia ancestral junction na saida'
        Assert-Throws { Save-HtmlReport -Directory $junction -Stem 'nao-gravar' -Html 'fixture' } 'Gravacao isolada bloqueia junction'
        Assert-True (-not (Test-Path (Join-Path $outside 'nao-gravar.html'))) 'Nenhum relatorio externo criado'
        Assert-True (-not ($protected.Paths -contains $outside)) 'Nao atravessar junction'
        $partial=Invoke-MockUsageAudit -EnvironmentName TESTE -AttributeName Mock -Directories @($junction) -DirectoryErrors $protected.Errors
        Assert-Equal $partial.executionStatus 'Parcial' 'Junction causa cobertura parcial'
        Assert-Equal $partial.counts.ZipFiles 0 'Nenhum ZIP externo analisado'
        $direct=Invoke-MockUsageAudit -EnvironmentName TESTE -AttributeName Mock -Directories @($junction)
        Assert-Equal $direct.executionStatus 'Parcial' 'Motor isolado bloqueia junction'
        Assert-Equal $direct.counts.ZipFiles 0 'Nenhum ZIP externo sem coordenador'
    } finally {
        [IO.Directory]::Delete($junction)
    }
    $overrideConfig=[pscustomobject]@{directoryOverrides=@{TESTE=@{definitions=@($empty)}}}
    $overridden=@(Get-MockEnvironmentGroup -Config $overrideConfig -Environment TESTE -EnvironmentData @{definitions=@($data)} -Group definitions)
    Assert-Equal $overridden.Count 1 'Override substitui integralmente'
    Assert-Equal $overridden[0] $empty 'Override efetivo'

    # Execução de integração: copiar somente código, nunca configuração/relatório real.
    $sandbox=Join-Path $temp 'projeto'
    foreach ($relative in $files) {
        $destination=Join-Path $sandbox $relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $repo $relative) -Destination $destination
    }
    $quoted=$data.Replace("'","''")
    $config="@{ environments = @{ TESTE = @{ baseDirectory = '$quoted'; definitions = @('.') } } }"
    $legacy=@{attributeName='Mock';environments=@{TESTE=@{directories=@($data)}}} | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText((Join-Path $sandbox 'runtime\config.json'),$legacy,[Text.Encoding]::UTF8)
    $legacyPath=Join-Path $sandbox 'runtime\config.json'
    $migratePath=Join-Path $sandbox 'configuracoes\migrar-config-legada.ps1'
    $legacyBefore=[IO.File]::ReadAllText($legacyPath)
    & $migratePath -SourceJson $legacyPath -WhatIf
    Assert-True (-not (Test-Path (Join-Path $sandbox 'configuracoes\ambientes.psd1'))) 'WhatIf sem escrita'
    & $migratePath -SourceJson $legacyPath
    $migrated=Import-PowerShellDataFile -LiteralPath (Join-Path $sandbox 'configuracoes\ambientes.psd1')
    Assert-Equal $migrated.environments.TESTE.definitions[0] $data 'Migracao literal'
    Assert-Equal ([IO.File]::ReadAllText($legacyPath)) $legacyBefore 'JSON preservado'
    $migratedBefore=[IO.File]::ReadAllText((Join-Path $sandbox 'configuracoes\ambientes.psd1'))
    Assert-Throws { & $migratePath -SourceJson $legacyPath } 'Nao sobrescrever migracao existente'
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $sandbox 'configuracoes\ambientes.psd1'))) $migratedBefore 'PSD1 preservado'
    # Substitui somente o inventario sintético do teste para verificar base relativa.
    [IO.File]::WriteAllText((Join-Path $sandbox 'configuracoes\ambientes.psd1'),$config,[Text.Encoding]::UTF8)
    $entry=Join-Path $sandbox "$rt\verificar-mock.ps1"
    $shell=(Get-Process -Id $PID).Path
    & $shell -NoProfile -NonInteractive -File $entry -Environment TESTE -ValidatePathsOnly
    Assert-Equal $LASTEXITCODE 0 'Validação de caminhos'
    Assert-True (-not (Test-Path (Join-Path $sandbox "$rt\relatorios"))) 'Validacao nao gera relatorio'
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $sandbox 'configuracoes\ambientes.psd1'))) $config 'Validacao preserva inventario'
    & $shell -NoProfile -NonInteractive -File $entry -Environment TESTE -NoOpen
    Assert-Equal $LASTEXITCODE 2 'Código de saída novo'
    $newReports=@(Get-ChildItem -LiteralPath (Join-Path $sandbox "$rt\relatorios\TESTE") -Filter '*.html')
    Assert-Equal $newReports.Count 1 'Somente o redesign'
    Assert-True ($newReports[0].Name -match '^auditoria-mocks-redesign-TESTE-\d{8}-\d{6}(?:-\d+)?\.html$') 'Nome do redesign'
    $new=Read-Payload $newReports[0].FullName
    Assert-True (-not $new.PSObject.Properties['suggestionError']) 'Camada consultiva executada'
    Assert-Equal $new.contractVersion 1 'Contrato'
    Assert-Equal $new.executionStatus 'Parcial' 'Cobertura parcial'
    Assert-True (@($new.warnings | Where-Object { $_ -like '*politica ZIP*' }).Count -gt 0) 'Extensões ignoradas'
    Assert-True (-not ([IO.File]::ReadAllText($newReports[0].FullName).Contains($attack))) 'Sem injeção literal no HTML'
    Assert-Equal (@($new.folders[0].definitions | Where-Object {$_.name -eq 'Injecao'})[0].value) $attack 'Payload preservado'
    & $shell -NoProfile -NonInteractive -File $entry -Environment TESTE -Legacy -NoOpen
    Assert-Equal $LASTEXITCODE 2 'Código de saída legado'
    $oldReports=@(Get-ChildItem -LiteralPath (Join-Path $sandbox 'runtime\relatorios\TESTE') -Filter '*.html')
    Assert-Equal $oldReports.Count 1 'Somente o redesign no modo legado'
    Assert-True ($oldReports[0].Name -match '^auditoria-mocks-redesign-TESTE-\d{8}-\d{6}(?:-\d+)?\.html$') 'Modo legado usa o redesign'
    $legacyResult=Read-Payload $oldReports[0].FullName
    Assert-Equal (ConvertTo-Json $new.counts -Compress) (ConvertTo-Json $legacyResult.counts -Compress) 'Contagens equivalentes'
    Assert-Equal (ConvertTo-Json $new.folders[0].definitions -Depth 12 -Compress) (ConvertTo-Json $legacyResult.folders[0].definitions -Depth 12 -Compress) 'Definitions equivalentes'
    & $shell -NoProfile -NonInteractive -File $entry -Environment TESTE -Discovery Recursiva -NoOpen
    Assert-Equal $LASTEXITCODE 2 'Código de saída recursivo'
    $all=@(Get-ChildItem -LiteralPath (Join-Path $sandbox "$rt\relatorios\TESTE") -Filter '*.html')
    Assert-Equal $all.Count 2 'Relatórios históricos preservados, um por execução'
    Assert-True (@($all | Where-Object Name -notlike 'auditoria-mocks-redesign-*').Count -eq 0) 'Nenhum layout anterior gerado'
    $recursive=@(foreach($report in $all){$p=Read-Payload $report.FullName;if($p.discovery -eq 'Recursiva'){$p}})
    Assert-Equal $recursive.Count 1 'Relatório recursivo'
    Assert-Equal $recursive[0].folders.Count 3 'Cobertura recursiva'
    # A gravação com nome já ocupado nunca substitui relatório anterior.
    . (Join-Path $repo "$rt\apresentacao\relatorio.ps1")
    $collisionDir=Join-Path $temp 'colisoes'
    New-Item -ItemType Directory -Path $collisionDir | Out-Null
    $first=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'primeiro'
    $second=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'segundo'
    $third=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'terceiro'
    Assert-Equal (Split-Path -Leaf $first) 'relatorio-teste.html' 'Nome inicial'
    Assert-Equal (Split-Path -Leaf $second) 'relatorio-teste-1.html' 'Primeira colisao'
    Assert-Equal (Split-Path -Leaf $third) 'relatorio-teste-2.html' 'Segunda colisao'
    Assert-Equal ([IO.File]::ReadAllText($first)) 'primeiro' 'Historico intacto'
    Assert-Equal ([IO.File]::ReadAllText($second)) 'segundo' 'Segundo relatorio intacto'
    Assert-Equal ([IO.File]::ReadAllText($third)) 'terceiro' 'Terceiro relatorio intacto'
    if ($env:BC_TEST_REPORT) {
        # Publicar o HTML efetivamente gerado; manter o layout anterior somente
        # como fixture de regressão do navegador, fora da execução do programa.
        [IO.File]::Copy($newReports[0].FullName,($env:BC_TEST_REPORT+'.redesign.html'),$false)
        $encoded=[regex]::Match([IO.File]::ReadAllText($newReports[0].FullName),'id="report-data">([A-Za-z0-9+/=]+)</script>').Groups[1].Value
        Assert-True (-not [string]::IsNullOrEmpty($encoded)) 'Payload para regressão do layout anterior'
        $previousTemplate=[IO.File]::ReadAllText((Join-Path $repo "$rt\apresentacao\relatorio.template.html"),[Text.Encoding]::UTF8)
        [IO.File]::WriteAllText($env:BC_TEST_REPORT,$previousTemplate.Replace('__REPORT_DATA_BASE64__',$encoded),[Text.Encoding]::UTF8)
        . (Join-Path $repo "$rt\apresentacao\relatorio.ps1")
        $emptyReport=New-HtmlReport -Payload $isolated
        [IO.File]::WriteAllText(($env:BC_TEST_REPORT+'.sem-dados.html'),$emptyReport,[Text.Encoding]::UTF8)
        $emptyRedesign=New-HtmlReport -Payload $isolated -Redesign
        [IO.File]::WriteAllText(($env:BC_TEST_REPORT+'.sem-dados.redesign.html'),$emptyRedesign,[Text.Encoding]::UTF8)
    }
    # Configuracao persistente e precedencia real no entry point, sem alterar fixtures anteriores.
    $historyRoot=$largeHistoryDir.Replace("'","''")
    $historyInventory=Join-Path $sandbox 'configuracoes\ambientes.psd1'
    [IO.File]::WriteAllText($historyInventory,"@{environments=@{HISTORY=@{definitions=@('$historyRoot')}}}",[Text.Encoding]::UTF8)
    $historyConfig=Join-Path $sandbox "$rt\config.psd1"
    $historyReports=Join-Path $sandbox "$rt\relatorios\HISTORY"
    foreach($case in @(
        @{settings="@{attributeName='Mock';mockIdentifier='mock'}"; scope='Utilizacao'; cli=@(); user='FixtureLarge'; limited=$false; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Utilizacao'; cli=@(); user=''; limited=$true; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Utilizacao'; cli=@('-HistoryMaxMiB','64'); user='FixtureLarge'; limited=$false; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Ambos'; cli=@(); user=''; limited=$true; exit=2},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB='invalid'}"; scope='Ambos'; cli=@('-HistoryMaxMiB','64'); user='FixtureLarge'; limited=$false; exit=2}
    )){
        [IO.File]::WriteAllText($historyConfig,$case.settings,[Text.Encoding]::UTF8)
        $before=@()
        if(Test-Path -LiteralPath $historyReports){$before=@(Get-ChildItem -LiteralPath $historyReports -Filter '*.html' | ForEach-Object {$_.FullName})}
        $extra=$case.cli
        & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope $case.scope -NoOpen @extra
        Assert-Equal $LASTEXITCODE $case.exit 'History configuration entry exit'
        $added=@(Get-ChildItem -LiteralPath $historyReports -Filter '*.html' | Where-Object {$_.FullName -notin $before})
        Assert-Equal $added.Count 1 'One new history report'
        Assert-True ($added[0].Name -like 'auditoria-mocks-redesign-*') 'History uses redesign only'
        $payload=Read-Payload $added[0].FullName
        $usage=if($case.scope -eq 'Ambos'){$payload.usage}else{$payload}
        $historyDef=$usage.folders[0].definitions[0]
        Assert-Equal ([string]$historyDef.historyUser) $case.user 'Effective history limit and precedence'
        Assert-Equal ($historyDef.historyStatus -like '*32 MiB*HistoryMaxMiB*') $case.limited 'Effective history warning'
        Assert-Equal ([IO.File]::ReadAllText($historyConfig)) $case.settings 'Persistent settings preserved'
    }
    foreach($invalid in @('0','513','1.5',"'64'",'$true','$null')){
        [IO.File]::WriteAllText($historyConfig,"@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=$invalid}",[Text.Encoding]::UTF8)
        & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope Utilizacao -ValidatePathsOnly
        Assert-Equal $LASTEXITCODE 1 "Reject invalid configured history limit: $invalid"
    }
    & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope Endpoints -ValidatePathsOnly
    Assert-Equal $LASTEXITCODE 0 'Endpoints ignores history configuration'
    Assert-Equal @(Get-ChildItem -LiteralPath $historyReports -Filter '*.html').Count 5 'Validation does not generate reports'
    Write-Host 'PASS: parse, fixtures, caminhos, discovery, payload do relatório e equivalência baseline/legado/novo; migração segura; configuração do histórico.'
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}

# O último processo filho termina com código 2 por design (fixtures inválidas).
# As asserções passaram; não propagar o código esperado ao runner de CI.
exit 0
) 'Nome do redesign'
    $new=Read-Payload $newReports[0].FullName
    Assert-True (-not $new.PSObject.Properties['suggestionError']) 'Camada consultiva executada'
    Assert-Equal $new.contractVersion 1 'Contrato'
    Assert-Equal $new.executionStatus 'Parcial' 'Cobertura parcial'
    Assert-True (@($new.warnings | Where-Object { $_ -like '*politica ZIP*' }).Count -gt 0) 'Extensões ignoradas'
    Assert-True (-not ([IO.File]::ReadAllText($newReports[0].FullName).Contains($attack))) 'Sem injeção literal no HTML'
    Assert-Equal (@($new.folders[0].definitions | Where-Object {$_.name -eq 'Injecao'})[0].value) $attack 'Payload preservado'
    & $shell -NoProfile -NonInteractive -File $entry -Environment TESTE -Legacy -NoOpen
    Assert-Equal $LASTEXITCODE 2 'Código de saída legado'
    $oldReports=@(Get-ChildItem -LiteralPath (Join-Path $sandbox 'runtime\relatorios\TESTE') -Filter '*.html')
    Assert-Equal $oldReports.Count 2 'Dois relatórios legado'
    $oldReports=@($oldReports | Where-Object Name -like 'relatorio-mock-*')
    Assert-True ($oldReports[0].Name -notmatch '-v[12](?:-\d+)?\.html$') 'Modo legado gera relatorio primario'
    $legacyResult=Read-Payload $oldReports[0].FullName
    Assert-Equal (ConvertTo-Json $new.counts -Compress) (ConvertTo-Json $legacyResult.counts -Compress) 'Contagens equivalentes'
    Assert-Equal (ConvertTo-Json $new.folders[0].definitions -Depth 12 -Compress) (ConvertTo-Json $legacyResult.folders[0].definitions -Depth 12 -Compress) 'Definitions equivalentes'
    & $shell -NoProfile -NonInteractive -File $entry -Environment TESTE -Discovery Recursiva -NoOpen
    Assert-Equal $LASTEXITCODE 2 'Código de saída recursivo'
    $all=@(Get-ChildItem -LiteralPath (Join-Path $sandbox "$rt\relatorios\TESTE") -Filter '*.html')
    Assert-Equal $all.Count 4 'Relatórios históricos preservados'
    $all=@($all | Where-Object Name -like 'relatorio-mock-*')
    $recursive=@(foreach($report in $all){$p=Read-Payload $report.FullName;if($p.discovery -eq 'Recursiva'){$p}})
    Assert-Equal $recursive.Count 1 'Relatório recursivo'
    Assert-Equal $recursive[0].folders.Count 3 'Cobertura recursiva'
    # A gravação com nome já ocupado nunca substitui relatório anterior.
    . (Join-Path $repo "$rt\apresentacao\relatorio.ps1")
    $collisionDir=Join-Path $temp 'colisoes'
    New-Item -ItemType Directory -Path $collisionDir | Out-Null
    $first=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'primeiro'
    $second=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'segundo'
    $third=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'terceiro'
    Assert-Equal (Split-Path -Leaf $first) 'relatorio-teste.html' 'Nome inicial'
    Assert-Equal (Split-Path -Leaf $second) 'relatorio-teste-1.html' 'Primeira colisao'
    Assert-Equal (Split-Path -Leaf $third) 'relatorio-teste-2.html' 'Segunda colisao'
    Assert-Equal ([IO.File]::ReadAllText($first)) 'primeiro' 'Historico intacto'
    Assert-Equal ([IO.File]::ReadAllText($second)) 'segundo' 'Segundo relatorio intacto'
    Assert-Equal ([IO.File]::ReadAllText($third)) 'terceiro' 'Terceiro relatorio intacto'
    if ($env:BC_TEST_REPORT) {
        [IO.File]::Copy($newReports[0].FullName,$env:BC_TEST_REPORT,$false)
        . (Join-Path $repo "$rt\apresentacao\relatorio.ps1")
        $emptyReport=New-HtmlReport -Payload $isolated
        [IO.File]::WriteAllText(($env:BC_TEST_REPORT+'.sem-dados.html'),$emptyReport,[Text.Encoding]::UTF8)
    }
    # Configuracao persistente e precedencia real no entry point, sem alterar fixtures anteriores.
    $historyRoot=$largeHistoryDir.Replace("'","''")
    $historyInventory=Join-Path $sandbox 'configuracoes\ambientes.psd1'
    [IO.File]::WriteAllText($historyInventory,"@{environments=@{HISTORY=@{definitions=@('$historyRoot')}}}",[Text.Encoding]::UTF8)
    $historyConfig=Join-Path $sandbox "$rt\config.psd1"
    $historyReports=Join-Path $sandbox "$rt\relatorios\HISTORY"
    foreach($case in @(
        @{settings="@{attributeName='Mock';mockIdentifier='mock'}"; scope='Utilizacao'; cli=@(); user='FixtureLarge'; limited=$false; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Utilizacao'; cli=@(); user=''; limited=$true; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Utilizacao'; cli=@('-HistoryMaxMiB','64'); user='FixtureLarge'; limited=$false; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Ambos'; cli=@(); user=''; limited=$true; exit=2},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB='invalid'}"; scope='Ambos'; cli=@('-HistoryMaxMiB','64'); user='FixtureLarge'; limited=$false; exit=2}
    )){
        [IO.File]::WriteAllText($historyConfig,$case.settings,[Text.Encoding]::UTF8)
        $before=@()
        if(Test-Path -LiteralPath $historyReports){$before=@(Get-ChildItem -LiteralPath $historyReports -Filter '*.html' | ForEach-Object {$_.FullName})}
        $extra=$case.cli
        & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope $case.scope -NoOpen @extra
        Assert-Equal $LASTEXITCODE $case.exit 'History configuration entry exit'
        $added=@(Get-ChildItem -LiteralPath $historyReports -Filter '*.html' | Where-Object {$_.FullName -notin $before})
        Assert-Equal $added.Count 2 'Two new history reports'
        $added=@($added | Where-Object Name -like 'relatorio-mock-*')
        $payload=Read-Payload $added[0].FullName
        $usage=if($case.scope -eq 'Ambos'){$payload.usage}else{$payload}
        $historyDef=$usage.folders[0].definitions[0]
        Assert-Equal ([string]$historyDef.historyUser) $case.user 'Effective history limit and precedence'
        Assert-Equal ($historyDef.historyStatus -like '*32 MiB*HistoryMaxMiB*') $case.limited 'Effective history warning'
        Assert-Equal ([IO.File]::ReadAllText($historyConfig)) $case.settings 'Persistent settings preserved'
    }
    foreach($invalid in @('0','513','1.5',"'64'",'$true','$null')){
        [IO.File]::WriteAllText($historyConfig,"@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=$invalid}",[Text.Encoding]::UTF8)
        & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope Utilizacao -ValidatePathsOnly
        Assert-Equal $LASTEXITCODE 1 "Reject invalid configured history limit: $invalid"
    }
    & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope Endpoints -ValidatePathsOnly
    Assert-Equal $LASTEXITCODE 0 'Endpoints ignores history configuration'
    Assert-Equal @(Get-ChildItem -LiteralPath $historyReports -Filter '*.html').Count 10 'Validation does not generate reports'
    Write-Host 'PASS: parse, fixtures, caminhos, discovery, payload do relatório e equivalência baseline/legado/novo; migração segura; configuração do histórico.'
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}

# O último processo filho termina com código 2 por design (fixtures inválidas).
# As asserções passaram; não propagar o código esperado ao runner de CI.
exit 0
) 'Modo legado usa o redesign'
    $legacyResult=Read-Payload $oldReports[0].FullName
    Assert-Equal (ConvertTo-Json $new.counts -Compress) (ConvertTo-Json $legacyResult.counts -Compress) 'Contagens equivalentes'
    Assert-Equal (ConvertTo-Json $new.folders[0].definitions -Depth 12 -Compress) (ConvertTo-Json $legacyResult.folders[0].definitions -Depth 12 -Compress) 'Definitions equivalentes'
    & $shell -NoProfile -NonInteractive -File $entry -Environment TESTE -Discovery Recursiva -NoOpen
    Assert-Equal $LASTEXITCODE 2 'Código de saída recursivo'
    $all=@(Get-ChildItem -LiteralPath (Join-Path $sandbox "$rt\relatorios\TESTE") -Filter '*.html')
    Assert-Equal $all.Count 4 'Relatórios históricos preservados'
    $all=@($all | Where-Object Name -like 'relatorio-mock-*')
    $recursive=@(foreach($report in $all){$p=Read-Payload $report.FullName;if($p.discovery -eq 'Recursiva'){$p}})
    Assert-Equal $recursive.Count 1 'Relatório recursivo'
    Assert-Equal $recursive[0].folders.Count 3 'Cobertura recursiva'
    # A gravação com nome já ocupado nunca substitui relatório anterior.
    . (Join-Path $repo "$rt\apresentacao\relatorio.ps1")
    $collisionDir=Join-Path $temp 'colisoes'
    New-Item -ItemType Directory -Path $collisionDir | Out-Null
    $first=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'primeiro'
    $second=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'segundo'
    $third=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'terceiro'
    Assert-Equal (Split-Path -Leaf $first) 'relatorio-teste.html' 'Nome inicial'
    Assert-Equal (Split-Path -Leaf $second) 'relatorio-teste-1.html' 'Primeira colisao'
    Assert-Equal (Split-Path -Leaf $third) 'relatorio-teste-2.html' 'Segunda colisao'
    Assert-Equal ([IO.File]::ReadAllText($first)) 'primeiro' 'Historico intacto'
    Assert-Equal ([IO.File]::ReadAllText($second)) 'segundo' 'Segundo relatorio intacto'
    Assert-Equal ([IO.File]::ReadAllText($third)) 'terceiro' 'Terceiro relatorio intacto'
    if ($env:BC_TEST_REPORT) {
        [IO.File]::Copy($newReports[0].FullName,$env:BC_TEST_REPORT,$false)
        . (Join-Path $repo "$rt\apresentacao\relatorio.ps1")
        $emptyReport=New-HtmlReport -Payload $isolated
        [IO.File]::WriteAllText(($env:BC_TEST_REPORT+'.sem-dados.html'),$emptyReport,[Text.Encoding]::UTF8)
    }
    # Configuracao persistente e precedencia real no entry point, sem alterar fixtures anteriores.
    $historyRoot=$largeHistoryDir.Replace("'","''")
    $historyInventory=Join-Path $sandbox 'configuracoes\ambientes.psd1'
    [IO.File]::WriteAllText($historyInventory,"@{environments=@{HISTORY=@{definitions=@('$historyRoot')}}}",[Text.Encoding]::UTF8)
    $historyConfig=Join-Path $sandbox "$rt\config.psd1"
    $historyReports=Join-Path $sandbox "$rt\relatorios\HISTORY"
    foreach($case in @(
        @{settings="@{attributeName='Mock';mockIdentifier='mock'}"; scope='Utilizacao'; cli=@(); user='FixtureLarge'; limited=$false; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Utilizacao'; cli=@(); user=''; limited=$true; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Utilizacao'; cli=@('-HistoryMaxMiB','64'); user='FixtureLarge'; limited=$false; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Ambos'; cli=@(); user=''; limited=$true; exit=2},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB='invalid'}"; scope='Ambos'; cli=@('-HistoryMaxMiB','64'); user='FixtureLarge'; limited=$false; exit=2}
    )){
        [IO.File]::WriteAllText($historyConfig,$case.settings,[Text.Encoding]::UTF8)
        $before=@()
        if(Test-Path -LiteralPath $historyReports){$before=@(Get-ChildItem -LiteralPath $historyReports -Filter '*.html' | ForEach-Object {$_.FullName})}
        $extra=$case.cli
        & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope $case.scope -NoOpen @extra
        Assert-Equal $LASTEXITCODE $case.exit 'History configuration entry exit'
        $added=@(Get-ChildItem -LiteralPath $historyReports -Filter '*.html' | Where-Object {$_.FullName -notin $before})
        Assert-Equal $added.Count 2 'Two new history reports'
        $added=@($added | Where-Object Name -like 'relatorio-mock-*')
        $payload=Read-Payload $added[0].FullName
        $usage=if($case.scope -eq 'Ambos'){$payload.usage}else{$payload}
        $historyDef=$usage.folders[0].definitions[0]
        Assert-Equal ([string]$historyDef.historyUser) $case.user 'Effective history limit and precedence'
        Assert-Equal ($historyDef.historyStatus -like '*32 MiB*HistoryMaxMiB*') $case.limited 'Effective history warning'
        Assert-Equal ([IO.File]::ReadAllText($historyConfig)) $case.settings 'Persistent settings preserved'
    }
    foreach($invalid in @('0','513','1.5',"'64'",'$true','$null')){
        [IO.File]::WriteAllText($historyConfig,"@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=$invalid}",[Text.Encoding]::UTF8)
        & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope Utilizacao -ValidatePathsOnly
        Assert-Equal $LASTEXITCODE 1 "Reject invalid configured history limit: $invalid"
    }
    & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope Endpoints -ValidatePathsOnly
    Assert-Equal $LASTEXITCODE 0 'Endpoints ignores history configuration'
    Assert-Equal @(Get-ChildItem -LiteralPath $historyReports -Filter '*.html').Count 10 'Validation does not generate reports'
    Write-Host 'PASS: parse, fixtures, caminhos, discovery, payload do relatório e equivalência baseline/legado/novo; migração segura; configuração do histórico.'
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}

# O último processo filho termina com código 2 por design (fixtures inválidas).
# As asserções passaram; não propagar o código esperado ao runner de CI.
exit 0
) 'Nome do redesign'
    $new=Read-Payload $newReports[0].FullName
    Assert-True (-not $new.PSObject.Properties['suggestionError']) 'Camada consultiva executada'
    Assert-Equal $new.contractVersion 1 'Contrato'
    Assert-Equal $new.executionStatus 'Parcial' 'Cobertura parcial'
    Assert-True (@($new.warnings | Where-Object { $_ -like '*politica ZIP*' }).Count -gt 0) 'Extensões ignoradas'
    Assert-True (-not ([IO.File]::ReadAllText($newReports[0].FullName).Contains($attack))) 'Sem injeção literal no HTML'
    Assert-Equal (@($new.folders[0].definitions | Where-Object {$_.name -eq 'Injecao'})[0].value) $attack 'Payload preservado'
    & $shell -NoProfile -NonInteractive -File $entry -Environment TESTE -Legacy -NoOpen
    Assert-Equal $LASTEXITCODE 2 'Código de saída legado'
    $oldReports=@(Get-ChildItem -LiteralPath (Join-Path $sandbox 'runtime\relatorios\TESTE') -Filter '*.html')
    Assert-Equal $oldReports.Count 2 'Dois relatórios legado'
    $oldReports=@($oldReports | Where-Object Name -like 'relatorio-mock-*')
    Assert-True ($oldReports[0].Name -notmatch '-v[12](?:-\d+)?\.html$') 'Modo legado gera relatorio primario'
    $legacyResult=Read-Payload $oldReports[0].FullName
    Assert-Equal (ConvertTo-Json $new.counts -Compress) (ConvertTo-Json $legacyResult.counts -Compress) 'Contagens equivalentes'
    Assert-Equal (ConvertTo-Json $new.folders[0].definitions -Depth 12 -Compress) (ConvertTo-Json $legacyResult.folders[0].definitions -Depth 12 -Compress) 'Definitions equivalentes'
    & $shell -NoProfile -NonInteractive -File $entry -Environment TESTE -Discovery Recursiva -NoOpen
    Assert-Equal $LASTEXITCODE 2 'Código de saída recursivo'
    $all=@(Get-ChildItem -LiteralPath (Join-Path $sandbox "$rt\relatorios\TESTE") -Filter '*.html')
    Assert-Equal $all.Count 4 'Relatórios históricos preservados'
    $all=@($all | Where-Object Name -like 'relatorio-mock-*')
    $recursive=@(foreach($report in $all){$p=Read-Payload $report.FullName;if($p.discovery -eq 'Recursiva'){$p}})
    Assert-Equal $recursive.Count 1 'Relatório recursivo'
    Assert-Equal $recursive[0].folders.Count 3 'Cobertura recursiva'
    # A gravação com nome já ocupado nunca substitui relatório anterior.
    . (Join-Path $repo "$rt\apresentacao\relatorio.ps1")
    $collisionDir=Join-Path $temp 'colisoes'
    New-Item -ItemType Directory -Path $collisionDir | Out-Null
    $first=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'primeiro'
    $second=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'segundo'
    $third=Save-HtmlReport -Directory $collisionDir -Stem 'relatorio-teste' -Html 'terceiro'
    Assert-Equal (Split-Path -Leaf $first) 'relatorio-teste.html' 'Nome inicial'
    Assert-Equal (Split-Path -Leaf $second) 'relatorio-teste-1.html' 'Primeira colisao'
    Assert-Equal (Split-Path -Leaf $third) 'relatorio-teste-2.html' 'Segunda colisao'
    Assert-Equal ([IO.File]::ReadAllText($first)) 'primeiro' 'Historico intacto'
    Assert-Equal ([IO.File]::ReadAllText($second)) 'segundo' 'Segundo relatorio intacto'
    Assert-Equal ([IO.File]::ReadAllText($third)) 'terceiro' 'Terceiro relatorio intacto'
    if ($env:BC_TEST_REPORT) {
        [IO.File]::Copy($newReports[0].FullName,$env:BC_TEST_REPORT,$false)
        . (Join-Path $repo "$rt\apresentacao\relatorio.ps1")
        $emptyReport=New-HtmlReport -Payload $isolated
        [IO.File]::WriteAllText(($env:BC_TEST_REPORT+'.sem-dados.html'),$emptyReport,[Text.Encoding]::UTF8)
    }
    # Configuracao persistente e precedencia real no entry point, sem alterar fixtures anteriores.
    $historyRoot=$largeHistoryDir.Replace("'","''")
    $historyInventory=Join-Path $sandbox 'configuracoes\ambientes.psd1'
    [IO.File]::WriteAllText($historyInventory,"@{environments=@{HISTORY=@{definitions=@('$historyRoot')}}}",[Text.Encoding]::UTF8)
    $historyConfig=Join-Path $sandbox "$rt\config.psd1"
    $historyReports=Join-Path $sandbox "$rt\relatorios\HISTORY"
    foreach($case in @(
        @{settings="@{attributeName='Mock';mockIdentifier='mock'}"; scope='Utilizacao'; cli=@(); user='FixtureLarge'; limited=$false; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Utilizacao'; cli=@(); user=''; limited=$true; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Utilizacao'; cli=@('-HistoryMaxMiB','64'); user='FixtureLarge'; limited=$false; exit=0},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=32}"; scope='Ambos'; cli=@(); user=''; limited=$true; exit=2},
        @{settings="@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB='invalid'}"; scope='Ambos'; cli=@('-HistoryMaxMiB','64'); user='FixtureLarge'; limited=$false; exit=2}
    )){
        [IO.File]::WriteAllText($historyConfig,$case.settings,[Text.Encoding]::UTF8)
        $before=@()
        if(Test-Path -LiteralPath $historyReports){$before=@(Get-ChildItem -LiteralPath $historyReports -Filter '*.html' | ForEach-Object {$_.FullName})}
        $extra=$case.cli
        & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope $case.scope -NoOpen @extra
        Assert-Equal $LASTEXITCODE $case.exit 'History configuration entry exit'
        $added=@(Get-ChildItem -LiteralPath $historyReports -Filter '*.html' | Where-Object {$_.FullName -notin $before})
        Assert-Equal $added.Count 2 'Two new history reports'
        $added=@($added | Where-Object Name -like 'relatorio-mock-*')
        $payload=Read-Payload $added[0].FullName
        $usage=if($case.scope -eq 'Ambos'){$payload.usage}else{$payload}
        $historyDef=$usage.folders[0].definitions[0]
        Assert-Equal ([string]$historyDef.historyUser) $case.user 'Effective history limit and precedence'
        Assert-Equal ($historyDef.historyStatus -like '*32 MiB*HistoryMaxMiB*') $case.limited 'Effective history warning'
        Assert-Equal ([IO.File]::ReadAllText($historyConfig)) $case.settings 'Persistent settings preserved'
    }
    foreach($invalid in @('0','513','1.5',"'64'",'$true','$null')){
        [IO.File]::WriteAllText($historyConfig,"@{attributeName='Mock';mockIdentifier='mock';historyMaxMiB=$invalid}",[Text.Encoding]::UTF8)
        & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope Utilizacao -ValidatePathsOnly
        Assert-Equal $LASTEXITCODE 1 "Reject invalid configured history limit: $invalid"
    }
    & $shell -NoProfile -NonInteractive -File $entry -Environment HISTORY -Scope Endpoints -ValidatePathsOnly
    Assert-Equal $LASTEXITCODE 0 'Endpoints ignores history configuration'
    Assert-Equal @(Get-ChildItem -LiteralPath $historyReports -Filter '*.html').Count 10 'Validation does not generate reports'
    Write-Host 'PASS: parse, fixtures, caminhos, discovery, payload do relatório e equivalência baseline/legado/novo; migração segura; configuração do histórico.'
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force
}

# O último processo filho termina com código 2 por design (fixtures inválidas).
# As asserções passaram; não propagar o código esperado ao runner de CI.
exit 0
