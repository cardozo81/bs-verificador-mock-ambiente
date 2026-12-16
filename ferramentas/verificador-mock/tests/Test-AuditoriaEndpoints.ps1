$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot '..\runtime\motores\endpoints\auditoria.ps1')
function Assert-EndpointTest($Condition,[string]$Message) { if (-not $Condition) { throw $Message } }
function New-EndpointFixture([string]$Path,[string]$Xml) {
    $zip=[IO.Compression.ZipFile]::Open($Path,[IO.Compression.ZipArchiveMode]::Create)
    try {
        $entry=$zip.CreateEntry('Definition_synthetic.xml')
        $writer=New-Object IO.StreamWriter($entry.Open(),[Text.Encoding]::UTF8)
        try { $writer.Write($Xml) } finally { $writer.Dispose() }
    } finally { $zip.Dispose() }
}
$temporary=Join-Path ([IO.Path]::GetTempPath()) ('bc-endpoint-'+[Guid]::NewGuid().ToString('N'))
try {
    $definitions=Join-Path $temporary 'definitions'
    $api=Join-Path $definitions 'API\sub'
    $outside=Join-Path $definitions 'APIBackup'
    New-Item -ItemType Directory -Path $api,$outside -Force | Out-Null
    $attributes=@(1..7 | ForEach-Object { '<ProductPolicyAttribute type="RESTEndpoint" name="MockSyntheticOperation'+$_+'"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/MockSyntheticOperation'+$_+'</Info></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.httpMethod"><Info>post</Info></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.contentType"><Info>json</Info></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.serviceAction"><Info>create</Info></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.responseBody"><Info>{"value":1}</Info></ProductBackendInfo></ProductPolicyAttribute>' })
    $attributes += '<ProductPolicyAttribute type="RESTEndpoint" name="OperationMock"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/operation</Info></ProductBackendInfo></ProductPolicyAttribute>'
    New-EndpointFixture (Join-Path $api 'UnrelatedZipName.zip') ('<Product name="MockSynthetic" modelType="api">'+($attributes -join '')+'</Product>')
    $result=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($definitions)
    Assert-EndpointTest ($result.counts.endpointsFound -eq 8) ('Expected eight endpoints: '+($result | ConvertTo-Json -Depth 12 -Compress))
    Assert-EndpointTest ($result.counts.adherentEndpoints -eq 7) 'Expected seven adherent endpoints'
    Assert-EndpointTest ($result.counts.commentUnknown -eq 8 -and $result.counts.mockUnknown -eq 7 -and $result.counts.mockCritical -eq 1) 'Unknown comments independent from configuration severity'
    Assert-EndpointTest (($result.counts.commentCritical+$result.counts.commentMinor+$result.counts.commentUnknown+$result.counts.commentAdherent+$result.counts.commentNotApplicable) -eq $result.counts.endpointsFound) 'Comment counts reconcile'
    Assert-EndpointTest (($result.counts.mockCritical+$result.counts.mockMinor+$result.counts.mockUnknown+$result.counts.mockAdherent+$result.counts.mockNotApplicable) -eq $result.counts.endpointsFound) 'Overall mock counts reconcile'
    $epCheck=$result.folders | ForEach-Object {$_.definitions} | ForEach-Object {$_.endpoints} | Select-Object -First 1
    Assert-EndpointTest ($epCheck.comment.evidenceState -eq 'Unknown' -and $null -eq $epCheck.comment.original) 'Never infer comment from responseBody'
    $verified=Get-BcMockCommentCheck -Text "codstatus 200 {`"x`":1}" -EvidenceState Present
    Assert-EndpointTest ($verified.classification -eq 'Aderente') 'Shared classifier accepts independent JSON block'
    Assert-EndpointTest ($result.counts.criticalEndpoints -eq 1) 'Expected one critical endpoint'
    Assert-EndpointTest ($result.counts.minorFindings -eq 1 -and $result.counts.criticalFindings -eq 1) 'Preserve independent findings'
    New-EndpointFixture (Join-Path $outside 'outside.zip') '<Product name="MockOutside" modelType="generic"/>'
    New-EndpointFixture (Join-Path $api 'missing.zip') '<Product name="MockMissing"/>'
    New-EndpointFixture (Join-Path $api 'nonapi.zip') '<Product name="NonApi" modelType="generic"/>'
    New-EndpointFixture (Join-Path $api 'dtd.zip') '<!DOCTYPE Product [<!ENTITY test "x">]><Product name="MockDTD" modelType="api"/>'
    $result=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($definitions,$api)
    Assert-EndpointTest ($result.counts.scopeErrors -eq 1) 'Expected scope error'
    Assert-EndpointTest ($result.counts.endpointsFound -eq 8) 'Overlapping roots must not duplicate endpoints'
    Assert-EndpointTest ($result.executionStatus -eq 'Parcial') 'Missing type and DTD must not certify coverage'
    Assert-EndpointTest ($result.counts.readErrors -eq 1) 'DTD must be rejected'
    Assert-EndpointTest ((Get-EndpointNameCheck 'A+Btest' 'a+b' 'P' 'X').classification -eq 'DesvioLeve') 'Literal case mismatch'
    Assert-EndpointTest ((Get-EndpointNameCheck '/test/mock' 'Mock' 'P' 'X' -Route).classification -eq 'DesvioLeve') 'Route prefix'
    foreach($case in @(
        @{value='MockLife';state='Aderente'},@{value='mockLife';state='DesvioLeve'},@{value='LifeMock';state='DesvioLeve'},@{value='Mock';state='DesvioLeve'}
    )){Assert-EndpointTest ((Get-EndpointNameCheck $case.value 'Mock' 'P' 'X').classification -eq $case.state) ('D01: '+$case.value)}
    foreach($case in @(
        @{value='MockLifeGet';state='Aderente'},@{value='MockTravelGet';state='DesvioLeve'},@{value='MockLife';state='DesvioLeve'},@{value='Get';state='Critico'}
    )){Assert-EndpointTest ((Get-EndpointNameCheck $case.value 'Mock' 'P' 'X' -ExpectedPrefix 'MockLife').classification -eq $case.state) ('D02: '+$case.value)}
    foreach($case in @(
        @{value='/MockLifeGet';state='Aderente'},@{value='MockLifeGet';state='Aderente'},@{value='/mockLifeGet';state='DesvioLeve'},@{value='/MockLifeOther';state='DesvioLeve'},@{value='/Get';state='Critico'},@{value='';state='Critico'}
    )){Assert-EndpointTest ((Get-EndpointNameCheck $case.value 'Mock' 'P' 'X' -Route -ExpectedName 'MockLifeGet').classification -eq $case.state) ('D03: '+$case.value)}
    $failed=$false
    try { Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($definitions) -MockIdentifier ' ' | Out-Null } catch { $failed=$true }
    Assert-EndpointTest $failed 'Blank identifier must fail'
    foreach ($case in @(
        @{ text='{"n":123456789012345678901,"n":2}'; format='JSON' },
        @{ text='[1,{"x":true},null]'; format='JSON' },
        @{ text='{"x":1,}'; format='JSONInvalido' },
        @{ text='[1,]'; format='JSONInvalido' },
        @{ text='{"id":%{variavelSkye}}'; format='JSON' },
        @{ text='{"id":%{unknown syntax}}'; format='JSONIndeterminado' },
        @{ text='{"id":%{unknown syntax},}'; format='JSONInvalido' },
        @{ text='{"id":%{unknown syntax} "y":true}'; format='JSONInvalido' },
        @{ text='{"id":%{unknown syntax},"y":tru}'; format='JSONInvalido' },
        @{ text='{"id": "%{variavel}"}'; format='JSON' },
        @{ text='{"id":%{SkyeConfigurationProperty[''Basic'']}}'; format='JSON' },
        @{ text='{"id":1} {"id":2}'; format='JSONInvalido' },
        @{ text='{"id":%{variavelSkye},}'; format='JSONInvalido' },
        @{ text='{"id" %{variavelSkye}}'; format='JSONInvalido' },
        @{ text='{"id":%{variavelSkye} "ativo":true}'; format='JSONInvalido' },
        @{ text='{"id":%{variavelSkye},"ativo":tru}'; format='JSONInvalido' },
        @{ text='[%{variavelSkye}]'; format='JSONInvalido' },
        @{ text='{"url":"https://localhost/api","x":"/* literal */"}'; format='JSON' },
        @{ text="{//comment"+[char]10+'"x":1,/*ok*/"y":[true]}'; format='JSON' },
        @{ text='{"x":1,/*bad*/}'; format='JSONInvalido' },
        @{ text='{"x":1 /* open'; format='JSONInvalido' },
        @{ text='{"x":1} /* end */ '; format='JSON' },
        @{ text=('[1,'+[char]0x00A0+'2]'); format='JSONInvalido' },
        @{ text=('{"x":1}'+[char]0x00A0); format='JSONInvalido' },
        @{ text=(" `t[1,`r`n2] "); format='JSON' },
        @{ text='<a> mixed <b/> text </a>'; format='XML' },
        @{ text='<a>'; format='XMLInvalido' },
        @{ text='<!DOCTYPE a SYSTEM "file:///invalid"><a/>'; format='XMLInvalido' },
        @{ text='plain text'; format='Texto' }
    )) {
        $property=[ordered]@{ state='Presente'; value=$case.text }
        Assert-EndpointTest ((Get-EndpointBodyFormat $property) -eq $case.format) ('Body detection: '+$case.text)
        Assert-EndpointTest ($property.value -ceq $case.text) 'Original body must remain unchanged'
    }
    New-EndpointFixture (Join-Path $api 'ambiguous.zip') '<Product name="NoIdentifier" modelType="api"><ProductPolicyAttribute name="MockEndpoint" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/mock</Info></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/other</Info></ProductBackendInfo></ProductPolicyAttribute></Product>'
    $ambiguous=Get-EndpointDefinitionResult (Join-Path $api 'ambiguous.zip') 'Mock'
    Assert-EndpointTest ($ambiguous.nameCheck.rule -eq 'EMC-001' -and $ambiguous.nameCheck.classification -eq 'Critico' -and $ambiguous.classification -eq 'Critico') 'Internal evidence triggers EMC-001 even with ambiguous path'
    Assert-EndpointTest ($ambiguous.endpoints[0].properties.servicePath.state -eq 'Duplicado') 'Duplicate property'
    Assert-EndpointTest ($ambiguous.endpoints[0].classification -eq 'Indeterminado') 'Ambiguous path cannot be adherent'
    # Isolated matrix: no interference with integrated fixture counts.
    $matrix=Join-Path $temporary 'matrix\definition\API'
    New-Item -ItemType Directory -Path $matrix -Force | Out-Null
    New-EndpointFixture (Join-Path $matrix 'custom.zip') '<Product name="A+BDomain" modelType="API"><ProductPolicyAttribute name="OperationA+B" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/a+b/test</Info></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.httpMethod"><Info>get</Info></ProductBackendInfo></ProductPolicyAttribute><ProductPolicyAttribute name="Ignored" type="ServiceDelegate"/></Product>'
    $custom=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($matrix) -MockIdentifier 'a+b'
    Assert-EndpointTest ($custom.counts.endpointsFound -eq 1 -and $custom.counts.minorEndpoints -eq 1) 'Custom literal identifier and supported type'
    Assert-EndpointTest ($custom.counts.criticalFindings -eq 0 -and $custom.counts.minorFindings -eq 3) 'Informational GET is not a violation'
    Assert-EndpointTest (@($custom.warnings | Where-Object { $_ -like '*Limited scope*' }).Count -eq 1) 'Root inside API must disclose coverage limit'
    $empty=Join-Path $temporary 'matrix-empty\definitions\API'
    New-Item -ItemType Directory -Path $empty -Force | Out-Null
    New-EndpointFixture (Join-Path $empty 'empty.zip') '<Product name="MockEmpty" modelType="api"/>'
    $emptyResult=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($empty)
    Assert-EndpointTest ($emptyResult.executionStatus -eq 'SemDados' -and $emptyResult.counts.eligibleDefinitions -eq 1 -and $emptyResult.counts.auditedDefinitions -eq 0) 'API without RESTEndpoints is not an audited API'
    # Full eligibility matrix and independent naming/property checks.
    $matrixRoot=Join-Path $temporary 'matrix-full\definitions'
    $inside=Join-Path $matrixRoot 'API'
    $other=Join-Path $matrixRoot 'API_Test'
    New-Item -ItemType Directory -Path $inside,$other -Force | Out-Null
    $cases=@(
        @{dir=$inside;name='MockInside';type='api';eligible=$true;scope=$false},
        @{dir=$inside;name='Inside';type='api';eligible=$true;scope=$false},
        @{dir=$other;name='MockOutsideApi';type='api';eligible=$true;scope=$true},
        @{dir=$other;name='OutsideApi';type='api';eligible=$true;scope=$false},
        @{dir=$inside;name='MockGeneric';type='generic';eligible=$false;scope=$false},
        @{dir=$other;name='MockOutsideGeneric';type='generic';eligible=$false;scope=$true},
        @{dir=$other;name='OutsideGeneric';type='generic';eligible=$false;scope=$false}
    )
    foreach($case in $cases){
        $file=Join-Path $case.dir ($case.name+'.zip')
        New-EndpointFixture $file ('<Product name="'+$case.name+'" modelType="'+$case.type+'"><ProductPolicyAttribute name="OperationMock" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/operation/mock</Info></ProductBackendInfo></ProductPolicyAttribute></Product>')
        $actual=Get-EndpointDefinitionResult $file 'Mock'
        Assert-EndpointTest ($actual.eligible -eq $case.eligible) ('Eligibility: '+$case.name)
        Assert-EndpointTest ((@($actual.findings | Where-Object {$_.rule -eq 'EMC-007'}).Count -gt 0) -eq $case.scope) ('Scope: '+$case.name)
        if($case.scope){Assert-EndpointTest ($actual.classification -eq 'Critico') 'EMC-007 severity retained'}
        if($case.eligible){
            Assert-EndpointTest ($actual.endpoints.Count -eq 1) 'API endpoint inspected'
            if($case.name.StartsWith('Mock',[StringComparison]::OrdinalIgnoreCase)){
                Assert-EndpointTest ($actual.purpose -eq 'MockDeclarado' -and $actual.endpoints[0].nameCheck.rule -eq 'EMC-004' -and $actual.endpoints[0].pathCheck.rule -eq 'EMC-006') 'Independent prefix findings for declared mock'
            }else{
                Assert-EndpointTest ($actual.purpose -eq 'PossivelInconsistencia' -and $actual.nameCheck.rule -eq 'EMC-001' -and $actual.nameCheck.classification -eq 'Critico' -and $actual.classification -eq 'Critico' -and @($actual.findings | Where-Object {$_.rule -eq 'EMC-001'}).Count -eq 1) 'Undeclared mock evidence is one critical Definition finding'
                Assert-EndpointTest ($actual.evidence.Count -eq 2 -and $actual.endpoints[0].findings.Count -eq 0 -and $actual.endpoints[0].classification -eq 'NaoAplicavel') 'Both evidence values retained without imposing mock prefix rules'
            }
        }else{Assert-EndpointTest ($actual.endpoints.Count -eq 0) 'Ineligible API must not be audited internally'}
    }
    $rootApi=Join-Path $matrixRoot 'root.zip'
    New-EndpointFixture $rootApi '<Product name="MockRoot" modelType="API"><ProductPolicyAttribute name="MockOperation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/mock</Info></ProductBackendInfo></ProductPolicyAttribute></Product>'
    $rootResult=Get-EndpointDefinitionResult $rootApi 'Mock'
    Assert-EndpointTest ($rootResult.eligible -and $rootResult.endpoints.Count -eq 1 -and $rootResult.classification -eq 'Critico' -and $rootResult.zipName -eq 'root.zip') 'Root API, independent EMC-007 and physical name'
    $missingName=Join-Path $inside 'missing-name.zip'
    New-EndpointFixture $missingName '<Product modelType="api"/>'
    $missingIdentity=Get-EndpointDefinitionResult $missingName 'Mock'
    Assert-EndpointTest ($missingIdentity.eligible -and $missingIdentity.nameCheck.classification -eq 'Indeterminado' -and $missingIdentity.status -eq 'Parcial') 'Missing identity is not certified'
    $unnamedGeneric=Join-Path $other 'unnamed-generic.zip'
    New-EndpointFixture $unnamedGeneric '<Product modelType="generic"/>'
    $unknown=Get-EndpointDefinitionResult $unnamedGeneric 'Mock'
    Assert-EndpointTest (-not $unknown.eligible -and $unknown.status -eq 'Parcial' -and @($unknown.warnings | Where-Object {$_ -like 'EMC-008:*name*'}).Count -eq 1) 'Unknown non-api identity prevents complete coverage'
    $propertyFile=Join-Path $inside 'properties.zip'
    New-EndpointFixture $propertyFile '<Product name="DomainMock" modelType="api"><ProductPolicyAttribute name="Operation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info/></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.responseBody"><Info><unknown/></Info></ProductBackendInfo></ProductPolicyAttribute><ProductPolicyAttribute name="MockSecond" type="RESTEndpoint"/></Product>'
    $propertyResult=Get-EndpointDefinitionResult $propertyFile 'Mock'
    Assert-EndpointTest ($propertyResult.nameCheck.rule -eq 'EMC-002' -and $propertyResult.findings.Count -eq 1) 'Definition finding is not multiplied'
    Assert-EndpointTest ($propertyResult.endpoints[0].nameCheck.rule -eq 'EMC-003' -and $propertyResult.endpoints[0].pathCheck.rule -eq 'EMC-005') 'Missing identifiers'
    Assert-EndpointTest ($propertyResult.endpoints[0].properties.servicePath.state -eq 'Vazio' -and $propertyResult.endpoints[0].properties.responseBody.state -eq 'EstruturaDesconhecida' -and $propertyResult.endpoints[1].properties.servicePath.state -eq 'Ausente') 'Property states'
    Assert-EndpointTest ($propertyResult.endpoints[0].classification -eq 'Critico' -and $propertyResult.classification -eq 'Critico') 'Critical severity precedence'
    # Conventional API: physical filename and response body must not influence purpose.
    $conventional=Join-Path $inside 'MockPhysicalOnly.zip'
    New-EndpointFixture $conventional '<Product name="Conventional" modelType="api"><ProductPolicyAttribute name="Operation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/operation</Info></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.responseBody"><Info>mock</Info></ProductBackendInfo></ProductPolicyAttribute></Product>'
    $ordinary=Get-EndpointDefinitionResult $conventional 'Mock'
    Assert-EndpointTest ($ordinary.purpose -eq 'ApiConvencional' -and $ordinary.classification -eq 'NaoAplicavel' -and $ordinary.evidence.Count -eq 0 -and $ordinary.findings.Count -eq 0 -and $ordinary.endpoints[0].classification -eq 'NaoAplicavel') 'Conventional API is not mock compliant or noncompliant'
    Assert-EndpointTest ($ordinary.endpoints[0].commentClassification -eq 'NaoAplicavel' -and $ordinary.endpoints[0].comment.evidenceState -eq 'Unknown') 'Conventional attribute not penalized; evidence independently unknown'
    Assert-EndpointTest ($propertyResult.endpoints[0].nameCheck.classification -eq 'Critico' -and $propertyResult.endpoints[0].pathCheck.classification -eq 'Critico') 'Independent name and path severities'
    $commentFixture=Join-Path $inside 'comment-storage.zip'
    $id1='77777777-7777-4777-8777-777777777777'
    $id2='88888888-8888-4888-8888-888888888888'
    New-EndpointFixture $commentFixture ('<Product name="MockSyntheticComments" modelType="api"><ProductPolicyAttribute name="MockSyntheticCommentsOperation" type="RESTEndpoint"><UUID>'+$id1+'</UUID><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/MockSyntheticCommentsOperation</Info></ProductBackendInfo></ProductPolicyAttribute><ProductPolicyAttribute name="MockSyntheticCommentsOperation" type="RESTEndpoint"><UUID>'+$id2+'</UUID><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/MockSyntheticCommentsOperation</Info></ProductBackendInfo></ProductPolicyAttribute></Product>')
    $z=[IO.Compression.ZipFile]::Open($commentFixture,[IO.Compression.ZipArchiveMode]::Update)
    try{$e=$z.CreateEntry('Editor/Comments.xml');$w=New-Object IO.StreamWriter($e.Open(),[Text.Encoding]::UTF8);try{$w.Write('<Comments><Comment Uuid="'+$id1+'"><Content>sample&#10;{"n":42}</Content></Comment></Comments>')}finally{$w.Dispose()}}finally{$z.Dispose()}
    $commentResult=Get-EndpointDefinitionResult $commentFixture 'Mock'
    Assert-EndpointTest ($commentResult.error -eq '' -and $commentResult.endpoints.Count -eq 2) 'Actual ZIP comment integration'
    Assert-EndpointTest ($commentResult.endpoints[0].commentClassification -eq 'Aderente' -and $commentResult.endpoints[0].comment.original -ceq ("sample"+[char]10+'{"n":42}')) 'Comment attached by UUID'
    Assert-EndpointTest ($commentResult.endpoints[1].commentClassification -eq 'DesvioLeve' -and $commentResult.endpoints[1].comment.evidenceState -eq 'Missing') 'Repeated name does not inherit comment'
    Remove-Item -LiteralPath $commentFixture
    # Purpose matrix in a separate root, including repeated endpoint names.
    $purposeRoot=Join-Path $temporary 'purpose-matrix\definitions\API'
    New-Item -ItemType Directory -Path $purposeRoot -Force | Out-Null
    $casesPurpose=@(
        @{name='Ordinary';endpoint='Operation';route='/operation';purpose='ApiConvencional';severity='NaoAplicavel';evidence=0},
        @{name='NameEvidence';endpoint='MockOperation';route='/operation';purpose='PossivelInconsistencia';severity='Critico';evidence=1},
        @{name='PathEvidence';endpoint='Operation';route='/mock';purpose='PossivelInconsistencia';severity='Critico';evidence=1},
        @{name='BothEvidence';endpoint='MockOperation';route='/mock';purpose='PossivelInconsistencia';severity='Critico';evidence=2},
        @{name='MockGood';endpoint='MockGoodOperation';route='/MockGoodOperation';purpose='MockDeclarado';severity='Aderente';evidence=2},
        @{name='MockMinor';endpoint='Operation';route='/mock';purpose='MockDeclarado';severity='Critico';evidence=1},
        @{name='MockCritical';endpoint='MockCriticalOperation';route='/operation';purpose='MockDeclarado';severity='Critico';evidence=1},
        @{name='MockBoth';endpoint='Operation';route='/operation';purpose='MockDeclarado';severity='Critico';evidence=0}
    )
    foreach($case in $casesPurpose){
        $file=Join-Path $purposeRoot ($case.name+'.zip')
        New-EndpointFixture $file ('<Product name="'+$case.name+'" modelType="api"><ProductPolicyAttribute name="'+$case.endpoint+'" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>'+$case.route+'</Info></ProductBackendInfo></ProductPolicyAttribute></Product>')
        $actual=Get-EndpointDefinitionResult $file 'Mock'
        Assert-EndpointTest ($actual.purpose -eq $case.purpose -and $actual.classification -eq $case.severity -and $actual.evidence.Count -eq $case.evidence) ('Purpose matrix: '+$case.name)
    }
    $mixed=Join-Path $purposeRoot 'mixed.zip'
    New-EndpointFixture $mixed '<Product name="MockMixed" modelType="api"><ProductPolicyAttribute name="MockMixedRepeated" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/MockMixedRepeated</Info></ProductBackendInfo></ProductPolicyAttribute><ProductPolicyAttribute name="MockMixedRepeated" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/real</Info></ProductBackendInfo></ProductPolicyAttribute></Product>'
    $mixedResult=Get-EndpointDefinitionResult $mixed 'Mock'
    Assert-EndpointTest ($mixedResult.classification -eq 'Critico' -and $mixedResult.endpoints[0].classification -eq 'Aderente' -and $mixedResult.endpoints[1].classification -eq 'Critico') 'Mixed severity and independent endpoint results'
    Assert-EndpointTest ($mixedResult.endpoints[0].endpointIndex -eq 1 -and $mixedResult.endpoints[1].endpointIndex -eq 2 -and @($mixedResult.evidence | Where-Object {$_.endpointIndex -eq 2}).Count -eq 1) 'Repeated names preserve occurrence identity'
    $purposeAudit=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($purposeRoot)
    $pc=$purposeAudit.counts
    Assert-EndpointTest ($pc.zipsFound -eq 9 -and $pc.definitionsRead -eq 9 -and $pc.apisIdentified -eq 9) 'Purpose matrix coverage'
    Assert-EndpointTest ($pc.conventionalApis -eq 1 -and $pc.declaredMocks -eq 5 -and $pc.possibleInconsistencies -eq 3 -and $pc.undeterminedPurpose -eq 0) 'Purpose counts reconcile'
    Assert-EndpointTest ($pc.endpointsFound -eq 10 -and $pc.mockEndpoints -eq 6 -and $pc.notApplicableEndpoints -eq 4) 'Endpoint applicability counts reconcile'
    Assert-EndpointTest (($pc.adherentEndpoints+$pc.minorEndpoints+$pc.criticalEndpoints+$pc.undeterminedEndpoints+$pc.notApplicableEndpoints) -eq $pc.endpointsFound) 'Endpoint classification totals reconcile'
    Assert-EndpointTest ($pc.adherentEndpoints -eq 2 -and $pc.minorEndpoints -eq 0 -and $pc.criticalEndpoints -eq 4 -and $pc.minorFindings -eq 1 -and $pc.criticalFindings -eq 8) 'Independent findings and severity counts'
    # Residual structural cases; keep outside the reconciliation fixture root.
    $edgeRoot=Join-Path $temporary 'purpose-edge\definitions\API'
    New-Item -ItemType Directory -Path $edgeRoot -Force | Out-Null
    $edgeCases=@(
        @{file='empty-conventional';xml='<Product name="Ordinary" modelType="api"/>';purpose='Indeterminada';classification='Indeterminado';status='SemDados'},
        @{file='generic';xml='<Product name="Generic" modelType="generic"/>';purpose='NaoAplicavel';classification='NaoAplicavel';status='ForaEscopo'},
        @{file='missing-name';xml='<Product name="Ordinary" modelType="api"><ProductPolicyAttribute type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/real</Info></ProductBackendInfo></ProductPolicyAttribute></Product>';purpose='Indeterminada';classification='Indeterminado';status='Parcial'},
        @{file='missing-path';xml='<Product name="Ordinary" modelType="api"><ProductPolicyAttribute name="Operation" type="RESTEndpoint"/></Product>';purpose='Indeterminada';classification='Indeterminado';status='Parcial'},
        @{file='blank-path';xml='<Product name="Ordinary" modelType="api"><ProductPolicyAttribute name="Operation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info xml:space="preserve">   </Info></ProductBackendInfo></ProductPolicyAttribute></Product>';purpose='Indeterminada';classification='Indeterminado';status='Parcial'},
        @{file='duplicate-path';xml='<Product name="Ordinary" modelType="api"><ProductPolicyAttribute name="Operation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/mock</Info></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/real</Info></ProductBackendInfo></ProductPolicyAttribute></Product>';purpose='Indeterminada';classification='Indeterminado';status='Parcial'},
        @{file='declared-ambiguous';xml='<Product name="MockAmbiguous" modelType="api"><ProductPolicyAttribute name="Operation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info><unknown/></Info></ProductBackendInfo></ProductPolicyAttribute></Product>';purpose='MockDeclarado';classification='Critico';status='Parcial'},
        @{file='declared-ambiguous-valid-name';xml='<Product name="MockAmbiguous" modelType="api"><ProductPolicyAttribute name="MockAmbiguousOperation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info><unknown/></Info></ProductBackendInfo></ProductPolicyAttribute></Product>';purpose='MockDeclarado';classification='Indeterminado';status='Parcial'},
        @{file='unknown-identity';xml='<Product modelType="api"><ProductPolicyAttribute name="MockOperation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/mock</Info></ProductBackendInfo></ProductPolicyAttribute></Product>';purpose='Indeterminada';classification='Indeterminado';status='Parcial'}
    )
    foreach($case in $edgeCases){
        $file=Join-Path $edgeRoot ($case.file+'.zip')
        New-EndpointFixture $file $case.xml
        $before=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        $actual=Get-EndpointDefinitionResult $file 'Mock'
        Assert-EndpointTest ($actual.purpose -eq $case.purpose -and $actual.classification -eq $case.classification -and $actual.status -eq $case.status) ('Residual structure: '+$case.file)
        Assert-EndpointTest ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -eq $before) ('Original preserved: '+$case.file)
        if($case.file -in @('missing-name','missing-path','blank-path','duplicate-path','declared-ambiguous','declared-ambiguous-valid-name')){
            Assert-EndpointTest (@($actual.warnings | Where-Object {$_ -like 'EMC-008: RESTEndpoint #1*'}).Count -eq 1) ('Structural warning: '+$case.file)
        }
        if($case.file -eq 'duplicate-path'){Assert-EndpointTest ($actual.evidence.Count -eq 0 -and $actual.endpoints[0].properties.servicePath.state -eq 'Duplicado') 'Ambiguous route is not unambiguous evidence'}
        if($case.file -eq 'unknown-identity'){Assert-EndpointTest ($actual.evidence.Count -eq 2 -and $actual.findings.Count -eq 0) 'Unknown identity preserves evidence without guessing declaration'}
    }
    # A compressed fixture exceeding the declared uncompressed XML limit.
    $largeZip=Join-Path $inside 'oversize.zip'
    New-EndpointFixture $largeZip ('<Product name="MockOversize" modelType="api">'+('x'*33554432)+'</Product>')
    $oversize=Get-EndpointDefinitionResult $largeZip 'Mock'
    Assert-EndpointTest (-not $oversize.read -and $oversize.status -eq 'Parcial' -and $oversize.error -like '*32 MiB*') 'Reject oversized uncompressed XML'
    # Independent hostile archive fixtures; never access real paths or network.
    $security=Join-Path $temporary 'security\definitions\API'
    New-Item -ItemType Directory -Path $security -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $security 'broken.zip'),'not a zip')
    New-EndpointFixture (Join-Path $security 'malformed.zip') '<Product name="MockBroken" modelType="api">'
    New-EndpointFixture (Join-Path $security 'xxe.zip') '<!DOCTYPE Product [<!ENTITY ext SYSTEM "file:///nonexistent-synthetic.txt">]><Product name="MockXXE" modelType="api">&ext;</Product>'
    foreach($name in @('missingxml','multiplexml')){
        $archive=[IO.Compression.ZipFile]::Open((Join-Path $security ($name+'.zip')),[IO.Compression.ZipArchiveMode]::Create)
        try {
            if($name -eq 'missingxml'){$null=$archive.CreateEntry('other.txt')}
            else{$null=$archive.CreateEntry('Definition_one.xml');$null=$archive.CreateEntry('Definition_two.xml')}
        } finally {$archive.Dispose()}
    }
    $before=@(Get-ChildItem -LiteralPath $security -File | Sort-Object Name | Get-FileHash -Algorithm SHA256 | ForEach-Object {$_.Hash})
    $sec=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($security)
    Assert-EndpointTest ($sec.counts.zipsFound -eq 5 -and $sec.counts.readErrors -eq 5 -and $sec.counts.definitionsRead -eq 0) 'Reject five hostile archive fixtures'
    Assert-EndpointTest ($sec.executionStatus -eq 'Parcial' -and $sec.coverage.partial) 'Security failures are partial coverage'
    $after=@(Get-ChildItem -LiteralPath $security -File | Sort-Object Name | Get-FileHash -Algorithm SHA256 | ForEach-Object {$_.Hash})
    Assert-EndpointTest (($before -join ',') -ceq ($after -join ',')) 'Audit preserves original ZIP hashes'
    # Junctions are local synthetic objects; remove only the link, never its target.
    $safeRoot=Join-Path $temporary 'paths\definitions'
    $safeApi=Join-Path $safeRoot 'API'
    $target=Join-Path $temporary 'outside-target'
    New-Item -ItemType Directory -Path $safeApi,$target -Force | Out-Null
    New-EndpointFixture (Join-Path $target 'sentinel.zip') '<Product name="MockOutsideTarget" modelType="api"/>'
    $junction=Join-Path $safeApi 'junction'
    New-Item -ItemType Junction -Path $junction -Target $target | Out-Null
    try {
        $discovery=Get-AuditDirectories -Roots @($safeRoot) -Recursive
        Assert-EndpointTest ($discovery.Errors.ContainsKey($junction)) 'Junction is a discovery error'
        Assert-EndpointTest ((Get-AuditPathDiagnostic -Path $junction).Status -eq 'ReparsePoint') 'Junction diagnostic'
        $safe=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($safeRoot)
        Assert-EndpointTest ($safe.counts.zipsFound -eq 0 -and $safe.coverage.partial) 'Never audit junction target'
        $direct=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($junction)
        Assert-EndpointTest ($direct.counts.zipsFound -eq 0 -and $direct.coverage.partial) 'Reject directly configured junction'
    } finally { [IO.Directory]::Delete($junction) }
    Assert-EndpointTest (Test-Path -LiteralPath (Join-Path $target 'sentinel.zip')) 'Junction target preserved'
    # A file symlink must not be read even when its target is a valid ZIP.
    $zipLink=Join-Path $safeApi 'linked.zip'
    New-Item -ItemType SymbolicLink -Path $zipLink -Target (Join-Path $target 'sentinel.zip') | Out-Null
    try {
        $zipDiagnostic=Get-AuditPathDiagnostic -Path $safeApi
        Assert-EndpointTest ($zipDiagnostic.Status -eq 'ZipReparsePoint' -and $zipDiagnostic.ZipCount -eq 0) 'File reparse point diagnostic'
        $linked=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($safeRoot)
        Assert-EndpointTest ($linked.counts.zipsFound -eq 1 -and $linked.counts.readErrors -eq 1 -and $linked.counts.definitionsRead -eq 0 -and $linked.coverage.partial) 'ZIP link is not audited'
    } finally { [IO.File]::Delete($zipLink) }
    Assert-EndpointTest (Test-Path -LiteralPath (Join-Path $target 'sentinel.zip')) 'ZIP link target preserved'
    # Reproduce a real access denial on a disposable directory, without touching external ACLs.
    $denied=Join-Path $safeApi 'denied'
    New-Item -ItemType Directory -Path $denied | Out-Null
    New-EndpointFixture (Join-Path $denied 'sentinel.zip') '<Product name="MockDenied" modelType="api"/>'
    $originalAcl=Get-Acl -LiteralPath $denied
    $acl=Get-Acl -LiteralPath $denied
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User
    $rule=New-Object Security.AccessControl.FileSystemAccessRule($sid,[Security.AccessControl.FileSystemRights]::ListDirectory,[Security.AccessControl.AccessControlType]::Deny)
    $acl.AddAccessRule($rule)
    try {
        Set-Acl -LiteralPath $denied -AclObject $acl
        $diagnostic=Get-AuditPathDiagnostic -Path $denied
        Assert-EndpointTest ($diagnostic.Status -eq 'AcessoNegado' -and $diagnostic.ZipCount -eq 0 -and $diagnostic.IsError) 'Denied directory diagnostic'
        $deniedAudit=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($denied)
        Assert-EndpointTest ($deniedAudit.executionStatus -eq 'Parcial' -and $deniedAudit.coverage.partial -and $deniedAudit.counts.zipsFound -eq 0 -and $deniedAudit.directoryErrors -eq 1) 'Access denial never certifies coverage'
    } finally { Set-Acl -LiteralPath $denied -AclObject $originalAcl }
    Assert-EndpointTest (Test-Path -LiteralPath (Join-Path $denied 'sentinel.zip')) 'Restore disposable ACL; preserve fixture'
    $missingDir=Join-Path $safeRoot 'missing'
    $missingAudit=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($missingDir)
    Assert-EndpointTest ($missingAudit.coverage.partial -and $missingAudit.directoryErrors -eq 1) 'Missing root is partial coverage'
    Assert-EndpointTest ((Get-AuditPathDiagnostic -Path $missingDir).IsError) 'Missing root diagnostic'
    Assert-EndpointTest (Test-AbsoluteWindowsPath '\\synthetic-server\share\definitions') 'UNC syntax only; never contact a host'
    Assert-EndpointTest (-not (Test-AbsoluteWindowsPath '\\?\C:\definitions')) 'Reject device paths'
    $resolved=@(Resolve-EnvironmentGroup -EnvironmentData @{baseDirectory=$safeRoot;definitions=@('API',$safeApi)} -Group definitions)
    Assert-EndpointTest ($resolved.Count -eq 2 -and $resolved[0] -ieq $resolved[1]) 'Relative and absolute roots resolve consistently'
    $rejected=$false
    try { Resolve-EnvironmentGroup -EnvironmentData @{baseDirectory=$safeRoot;definitions=@('..\outside')} -Group definitions | Out-Null } catch {$rejected=$true}
    Assert-EndpointTest $rejected 'Reject relative traversal outside base'
    # Reference workload is synthetic, not a guaranteed production capacity.
    $perfRoot=Join-Path $temporary 'performance\definitions\API'
    New-Item -ItemType Directory -Path $perfRoot -Force | Out-Null
    foreach($i in 1..200){
        $perfAttributes=@(1..10 | ForEach-Object { '<ProductPolicyAttribute type="RESTEndpoint" name="MockPerf'+$i+'Operation'+$_+'"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/MockPerf'+$i+'Operation'+$_+'</Info></ProductBackendInfo></ProductPolicyAttribute>' })
        New-EndpointFixture (Join-Path $perfRoot ('perf'+$i+'.zip')) ('<Product name="MockPerf'+$i+'" modelType="api">'+($perfAttributes -join '')+'</Product>')
    }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $perf=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($perfRoot)
    $clock.Stop()
    Assert-EndpointTest ($perf.counts.definitionsRead -eq 200 -and $perf.counts.endpointsFound -eq 2000 -and $perf.counts.adherentEndpoints -eq 2000 -and $perf.executionStatus -eq 'Concluido') 'Reference workload counts'
    Write-Host ("PERF audit: 200 definitions, 2000 endpoints, elapsedMs="+$clock.ElapsedMilliseconds)
    . (Join-Path $PSScriptRoot '..\runtime\apresentacao\relatorio.ps1')
    $perfPayload=[ordered]@{contractVersion=1;engine='composicao';scope='Endpoints';environment='SYNTHETIC';executionStatus='Concluido';exitCode=0;start=$perf.start;finish=$perf.finish;duration=$perf.duration;usage=$null;endpoints=$perf;failures=@()}
    $clock.Restart()
    $perfHtml=New-HtmlReport -Payload $perfPayload -ManualHref ''
    $clock.Stop()
    $perfBytes=[Text.Encoding]::UTF8.GetByteCount($perfHtml)
    Assert-EndpointTest ($perfBytes -gt 0 -and $perfHtml -match 'id="report-data">[A-Za-z0-9+/=]+</script>') 'Reference workload HTML'
    Write-Host ("PERF HTML: elapsedMs="+$clock.ElapsedMilliseconds+" bytes="+$perfBytes)
    if($env:BC_TEST_ENDPOINT_REPORT){
        [IO.File]::WriteAllText(($env:BC_TEST_ENDPOINT_REPORT+'.performance.html'),$perfHtml,[Text.Encoding]::UTF8)
    }

    New-EndpointFixture (Join-Path $definitions 'UsageSynthetic.zip') '<Product name="UsageSynthetic" modelType="generic"/>'
    # The integrated homologation artifact must expose an API outside the organizational folder.
    New-EndpointFixture (Join-Path $definitions 'PhysicalOutside.zip') '<Product name="MockLogicalOutside" modelType="API"><ProductPolicyAttribute name="MockLogicalOutsideOperation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/MockLogicalOutsideOperation</Info></ProductBackendInfo></ProductPolicyAttribute></Product>'
    New-EndpointFixture (Join-Path $definitions 'UnknownIdentity.zip') '<Product modelType="api"/>'
    # Exercise the real entry in a synthetic copy, without local configuration.
    $repo=Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
    $sandbox=Join-Path $temporary 'project'
    $runtime='ferramentas\verificador-mock\runtime'
    foreach($relative in @(
        "$runtime\verificar-mock.ps1","$runtime\coordenacao.ps1","$runtime\descoberta.ps1",
        "$runtime\motores\utilizacao\motor.ps1","$runtime\motores\utilizacao\auditoria.ps1","$runtime\motores\json-validation.ps1",
        "$runtime\motores\endpoints\motor.ps1","$runtime\motores\endpoints\auditoria.ps1",
        "$runtime\apresentacao\relatorio.ps1","$runtime\apresentacao\relatorio.template.html",
        "$runtime\apresentacao\relatorio.redesign.template.html","$runtime\remediacao.ps1",
        'compartilhado\definitions\leitor-definition.ps1',
        'compartilhado\definitions\comentarios.ps1',
        'compartilhado\configuracao\caminhos.ps1'
    )){
        $destination=Join-Path $sandbox $relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $repo $relative) -Destination $destination
    }
    New-Item -ItemType Directory -Path (Join-Path $sandbox 'configuracoes') | Out-Null
    $inventory=Join-Path $sandbox 'configuracoes\ambientes.psd1'
    $quoted=$definitions.Replace("'","''")
    [IO.File]::WriteAllText($inventory,"@{environments=@{SYNTHETIC=@{definitions=@('$quoted')}}}",[Text.Encoding]::UTF8)
    $shell=(Get-Process -Id $PID).Path
    $entry=Join-Path $sandbox "$runtime\verificar-mock.ps1"
    $out=Join-Path $sandbox "$runtime\relatorios\SYNTHETIC"
    & $shell -NoProfile -NonInteractive -File $entry -Environment SYNTHETIC -Scope Endpoints -ValidatePathsOnly
    Assert-EndpointTest ($LASTEXITCODE -eq 0 -and -not (Test-Path $out)) 'Endpoint path check is metadata only'
    function Get-NewOfficialReport {
        param([string]$Directory,[string[]]$Before)
        $added=@(Get-ChildItem -LiteralPath $Directory -Filter '*.html' | Where-Object {$_.FullName -notin $Before})
        Assert-EndpointTest ($added.Count -eq 1) 'Exactly one report per execution'
        Assert-EndpointTest ($added[0].Name -like 'auditoria-mocks-redesign-*') 'Official report filename'
        $html=[IO.File]::ReadAllText($added[0].FullName)
        Assert-EndpointTest ($html.Contains('id="dw"')) 'Official report includes detail modal'
        return $added[0]
    }
    foreach($scope in @('Endpoints','Ambos')){
        $before=@()
        if(Test-Path -LiteralPath $out){$before=@(Get-ChildItem -LiteralPath $out -Filter '*.html' | ForEach-Object {$_.FullName})}
        & $shell -NoProfile -NonInteractive -File $entry -Environment SYNTHETIC -Scope $scope -NoOpen
        Assert-EndpointTest ($LASTEXITCODE -eq 2) ('Partial exit code: '+$scope)
        $reports=@(Get-ChildItem -LiteralPath $out -Filter '*.html')
        Assert-EndpointTest (@($reports | Where-Object Name -notlike 'auditoria-mocks-redesign-*').Count -eq 0) 'Only redesigned reports emitted'
        $latest=Get-NewOfficialReport -Directory $out -Before $before
        $reportText=[IO.File]::ReadAllText($latest.FullName)
        $match=[regex]::Match($reportText,'id="report-data">([A-Za-z0-9+/=]+)</script>')
        Assert-EndpointTest $match.Success 'Embedded safe payload'
        $payload=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($match.Groups[1].Value)) | ConvertFrom-Json
        Assert-EndpointTest (-not $payload.PSObject.Properties['suggestionError']) 'Consultative layer completed'
        Assert-EndpointTest ($payload.scope -eq $scope -and $payload.endpoints.counts.endpointsFound -eq 10) 'Scope contract'
        $allDefinitions=@(foreach($folder in $payload.endpoints.folders){$folder.definitions})
        $external=@($allDefinitions | Where-Object {$_.zipName -eq 'PhysicalOutside.zip'})[0]
        Assert-EndpointTest ($external.name -ceq 'MockLogicalOutside' -and $external.modelType -ceq 'API' -and $external.eligible -and $external.endpoints.Count -eq 1 -and $external.classification -eq 'Critico') 'Artifact external API identity and severity'
        $unknown=@($allDefinitions | Where-Object {$_.zipName -eq 'UnknownIdentity.zip'})[0]
        Assert-EndpointTest ($unknown.name -eq '' -and $unknown.status -eq 'Parcial') 'Artifact unknown identity'
        if($scope -eq 'Ambos'){Assert-EndpointTest ($null -ne $payload.usage -and $reports.Count -eq 2) 'Both motors, one redesign per run'}
        else{Assert-EndpointTest ($null -eq $payload.usage -and $reports.Count -eq 1) 'Endpoints only, one redesign'}
        if($env:BC_TEST_ENDPOINT_REPORT){
            $fixturePath=if($scope -eq 'Ambos'){$env:BC_TEST_ENDPOINT_REPORT}else{$env:BC_TEST_ENDPOINT_REPORT+'.endpoints.html'}
            # A fixture anterior existe somente para regressão em CI.
            $redesignFixture=if($scope -eq 'Ambos'){$env:BC_TEST_ENDPOINT_REPORT+'.redesign.html'}else{$env:BC_TEST_ENDPOINT_REPORT+'.endpoints.redesign.html'}
            Copy-Item -LiteralPath $latest.FullName -Destination $redesignFixture
            $previousTemplate=[IO.File]::ReadAllText((Join-Path $repo "$runtime\apresentacao\relatorio.template.html"),[Text.Encoding]::UTF8)
            [IO.File]::WriteAllText($fixturePath,$previousTemplate.Replace('__REPORT_DATA_BASE64__',$match.Groups[1].Value),[Text.Encoding]::UTF8)
        }
    }
    # Verify a shared inventory override through the actual entry, not just helper functions.
    $historical=@(Get-ChildItem -LiteralPath $out -Filter '*.html' | ForEach-Object { @{path=$_.FullName;hash=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash} })
    $inventoryBefore=(Get-FileHash -LiteralPath $inventory -Algorithm SHA256).Hash
    $settings=Join-Path $sandbox "$runtime\config.psd1"
    $quotedOverride=$matrix.Replace("'","''")
    [IO.File]::WriteAllText($settings,"@{attributeName=' ';mockIdentifier='a+b';directoryOverrides=@{SYNTHETIC=@{definitions=@('$quotedOverride')}}}",[Text.Encoding]::UTF8)
    $settingsBefore=(Get-FileHash -LiteralPath $settings -Algorithm SHA256).Hash
    $before=@(Get-ChildItem -LiteralPath $out -Filter '*.html' | ForEach-Object {$_.FullName})
    & $shell -NoProfile -NonInteractive -File $entry -Environment SYNTHETIC -Scope Endpoints -NoOpen
    Assert-EndpointTest ($LASTEXITCODE -eq 0) 'Endpoints ignores unrelated attribute and honors override'
    $latest=Get-NewOfficialReport -Directory $out -Before $before
    $match=[regex]::Match([IO.File]::ReadAllText($latest.FullName),'id="report-data">([A-Za-z0-9+/=]+)</script>')
    Assert-EndpointTest $match.Success 'Override report payload'
    $overridePayload=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($match.Groups[1].Value)) | ConvertFrom-Json
    Assert-EndpointTest ($overridePayload.endpoints.mockIdentifier -eq 'a+b' -and $overridePayload.endpoints.counts.endpointsFound -eq 1 -and $overridePayload.endpoints.counts.minorEndpoints -eq 1) 'Override selects only intended root and identifier'
    Assert-EndpointTest ((Get-FileHash -LiteralPath $inventory -Algorithm SHA256).Hash -eq $inventoryBefore -and (Get-FileHash -LiteralPath $settings -Algorithm SHA256).Hash -eq $settingsBefore) 'Configuration files preserved'
    foreach($previous in $historical){Assert-EndpointTest ((Get-FileHash -LiteralPath $previous.path -Algorithm SHA256).Hash -eq $previous.hash) 'Previous report preserved'}
    $settings=Join-Path $sandbox "$runtime\config.psd1"
    [IO.File]::WriteAllText($settings,"@{attributeName='Mock';mockIdentifier=' '}",[Text.Encoding]::UTF8)
    $before=@(Get-ChildItem -LiteralPath $out -Filter '*.html' | ForEach-Object {$_.FullName})
    & $shell -NoProfile -NonInteractive -File $entry -Environment SYNTHETIC -Scope Ambos -NoOpen
    Assert-EndpointTest ($LASTEXITCODE -eq 2) 'Isolated configuration failure must not stop usage'
    # Verify the actual composition payload, not only the exit code.
    $latest=Get-NewOfficialReport -Directory $out -Before $before
    $match=[regex]::Match([IO.File]::ReadAllText($latest.FullName),'id="report-data">([A-Za-z0-9+/=]+)</script>')
    Assert-EndpointTest $match.Success 'Partial report payload'
    $payload=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($match.Groups[1].Value)) | ConvertFrom-Json
    Assert-EndpointTest ($null -ne $payload.usage -and $null -eq $payload.endpoints -and @($payload.failures).Count -eq 1 -and $payload.failures[0].engine -eq 'endpoints') 'Usage survives endpoint failure'
    # Exercise the opposite direction directly through the coordinator.
    . (Join-Path $sandbox "$runtime\coordenacao.ps1")
    $reverse=Invoke-MockAuditComposition -Scope Ambos -EnvironmentName SYNTHETIC -Roots @($definitions) -UsageDirectories @($definitions) -Config @{attributeName=' ';mockIdentifier='mock'}
    Assert-EndpointTest ($reverse.exitCode -eq 2 -and $null -eq $reverse.usage -and $null -ne $reverse.endpoints -and $reverse.endpoints.counts.endpointsFound -eq 10) 'Endpoints survive usage failure'
    Assert-EndpointTest (@($reverse.failures).Count -eq 1 -and $reverse.failures[0].engine -eq 'utilizacao') 'Usage failure is isolated and identified'
    Write-Host 'Synthetic endpoint tests passed.'
} finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Recurse -Force } }

# Child exit code 2 is expected for partial fixtures; all assertions passed.
exit 0
