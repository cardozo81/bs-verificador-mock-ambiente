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
    $attributes=@(1..7 | ForEach-Object { '<ProductPolicyAttribute type="RESTEndpoint" name="MockOperation'+$_+'"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/mock/operation'+$_+'</Info></ProductBackendInfo><ProductBackendInfo name="Skye.restEndpoint.responseBody"><Info>{"value":1}</Info></ProductBackendInfo></ProductPolicyAttribute>' })
    $attributes += '<ProductPolicyAttribute type="RESTEndpoint" name="OperationMock"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/operation</Info></ProductBackendInfo></ProductPolicyAttribute>'
    New-EndpointFixture (Join-Path $api 'UnrelatedZipName.zip') ('<Product name="MockSynthetic" modelType="api">'+($attributes -join '')+'</Product>')
    $result=Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($definitions)
    Assert-EndpointTest ($result.counts.endpointsFound -eq 8) ('Expected eight endpoints: '+($result | ConvertTo-Json -Depth 12 -Compress))
    Assert-EndpointTest ($result.counts.adherentEndpoints -eq 7) 'Expected seven adherent endpoints'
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
    Assert-EndpointTest ((Get-EndpointNameCheck 'A+Btest' 'a+b' 'P' 'X').classification -eq 'Aderente') 'Literal case insensitive matching'
    Assert-EndpointTest ((Get-EndpointNameCheck '/test/mock' 'mock' 'P' 'X' -Route).classification -eq 'DesvioLeve') 'Route prefix'
    $failed=$false
    try { Invoke-MockEndpointAudit -EnvironmentName SYNTHETIC -Directories @($definitions) -MockIdentifier ' ' | Out-Null } catch { $failed=$true }
    Assert-EndpointTest $failed 'Blank identifier must fail'
    foreach ($case in @(
        @{ text='{"n":123456789012345678901,"n":2}'; format='JSON' },
        @{ text='[1,{"x":true},null]'; format='JSON' },
        @{ text='{"x":1,}'; format='JSONInvalido' },
        @{ text='[1,]'; format='JSONInvalido' },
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
    $ambiguous=Get-EndpointDefinitionResult (Join-Path $api 'ambiguous.zip') 'mock'
    Assert-EndpointTest ($ambiguous.nameCheck.rule -eq 'EMC-001') 'Definition name must be checked even without mock'
    Assert-EndpointTest ($ambiguous.endpoints[0].properties.servicePath.state -eq 'Duplicado') 'Duplicate property'
    Assert-EndpointTest ($ambiguous.endpoints[0].classification -eq 'Indeterminado') 'Ambiguous path cannot be adherent'
    Write-Host 'Synthetic endpoint tests passed.'
} finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Recurse -Force } }
