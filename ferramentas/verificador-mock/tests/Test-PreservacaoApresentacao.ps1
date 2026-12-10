$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$repo = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$baseline = '17fc3ad56b324d102a933fc82172765eec04ff93'
$temp = Join-Path ([IO.Path]::GetTempPath()) ('bc-presentation-' + [Guid]::NewGuid().ToString('N'))
$old = Join-Path $temp 'baseline'
$worktreeCreated = $false
function Assert-Presentation($condition, [string]$message) { if (-not $condition) { throw $message } }
function New-SyntheticZip([string]$path, [string]$xml) {
    $zip = [IO.Compression.ZipFile]::Open($path, [IO.Compression.ZipArchiveMode]::Create)
    try {
        $entry = $zip.CreateEntry('Definition_synthetic.xml')
        $writer = New-Object IO.StreamWriter($entry.Open(), [Text.Encoding]::UTF8)
        try { $writer.Write($xml) } finally { $writer.Dispose() }
    } finally { $zip.Dispose() }
}
function Remove-RunTiming($value) {
    if ($null -eq $value) { return }
    if ($value -is [System.Collections.IList]) {
        foreach ($item in $value) { Remove-RunTiming $item }
    } elseif ($value -is [System.Management.Automation.PSCustomObject]) {
        foreach ($name in @('start','finish','duration')) { $value.PSObject.Properties.Remove($name) }
        foreach ($prop in @($value.PSObject.Properties)) { Remove-RunTiming $prop.Value }
    }
}
try {
    New-Item -ItemType Directory -Path $temp | Out-Null
    git -C $repo worktree add --detach $old $baseline
    Assert-Presentation ($LASTEXITCODE -eq 0) 'Cannot create baseline worktree'
    $worktreeCreated = $true
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $definitions = Join-Path $temp 'definitions'
    $api = Join-Path $definitions 'API'
    New-Item -ItemType Directory -Path $api -Force | Out-Null
    New-SyntheticZip (Join-Path $definitions 'Usage.zip') '<Product name="Usage" modelType="generic"><ProductPolicyAttribute name="Mock"><DefaultValue>ALL</DefaultValue></ProductPolicyAttribute></Product>'
    New-SyntheticZip (Join-Path $api 'Physical.zip') '<Product name="MockLogical" modelType="api"><ProductPolicyAttribute name="MockOperation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/mock/test</Info></ProductBackendInfo></ProductPolicyAttribute><ProductPolicyAttribute name="Operation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/real</Info></ProductBackendInfo></ProductPolicyAttribute></Product>'
    New-SyntheticZip (Join-Path $api 'Conventional.zip') '<Product name="Conventional" modelType="api"><ProductPolicyAttribute name="Operation" type="RESTEndpoint"><ProductBackendInfo name="Skye.restEndpoint.servicePath"><Info>/real</Info></ProductBackendInfo></ProductPolicyAttribute></Product>'
    $runner = Join-Path $temp 'run.ps1'
    $runnerSource = @'
param([string]$Repo, [string]$Definitions, [string]$OutputDirectory)
$ErrorActionPreference = 'Stop'
$runtime = Join-Path $Repo 'ferramentas\verificador-mock\runtime'
. (Join-Path $runtime 'motores\utilizacao\auditoria.ps1')
. (Join-Path $runtime 'coordenacao.ps1')
. (Join-Path $runtime 'apresentacao\relatorio.ps1')
$directories = @($Definitions, (Join-Path $Definitions 'API'))
$config = @{attributeName='Mock'; mockIdentifier='mock'}
foreach ($scope in @('Utilizacao','Endpoints','Ambos')) {
    if ($scope -eq 'Utilizacao') {
        $payload = Invoke-MockUsageAudit -EnvironmentName SYNTHETIC -AttributeName Mock -Directories $directories
        if ($payload.executionStatus -ne 'Concluido') { throw 'Usage fixture did not complete' }
    } else {
        $payload = Invoke-MockAuditComposition -Scope $scope -EnvironmentName SYNTHETIC -Roots @($Definitions) -UsageDirectories $directories -Config $config
        if ($payload.executionStatus -ne 'Concluido' -or $payload.endpoints.counts.endpointsFound -ne 3) { throw 'Endpoint fixture did not complete' }
    }
    $html = New-HtmlReport -Payload $payload -ManualHref ''
    $match = [regex]::Match($html, '<script type="application/octet-stream" id="report-data">([A-Za-z0-9+/=]+)</script>')
    if (-not $match.Success) { throw 'Missing embedded payload' }
    $json = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($match.Groups[1].Value))
    [IO.File]::WriteAllText((Join-Path $OutputDirectory ($scope+'.json')), $json, [Text.Encoding]::UTF8)
}
'@
    [IO.File]::WriteAllText($runner, $runnerSource, [Text.Encoding]::UTF8)
    $left = Join-Path $temp 'left'
    $right = Join-Path $temp 'right'
    New-Item -ItemType Directory -Path $left,$right | Out-Null
    $exe = (Get-Process -Id $PID).Path
    & $exe -NoProfile -ExecutionPolicy Bypass -File $runner -Repo $old -Definitions $definitions -OutputDirectory $left
    Assert-Presentation ($LASTEXITCODE -eq 0) 'Baseline execution failed'
    & $exe -NoProfile -ExecutionPolicy Bypass -File $runner -Repo $repo -Definitions $definitions -OutputDirectory $right
    Assert-Presentation ($LASTEXITCODE -eq 0) 'Candidate execution failed'
    foreach ($scope in @('Utilizacao','Endpoints','Ambos')) {
        $a = Get-Content -LiteralPath (Join-Path $left ($scope+'.json')) -Raw | ConvertFrom-Json
        $b = Get-Content -LiteralPath (Join-Path $right ($scope+'.json')) -Raw | ConvertFrom-Json
        Remove-RunTiming $a
        Remove-RunTiming $b
        Assert-Presentation ((ConvertTo-Json -InputObject $a -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $b -Depth 100 -Compress)) ('Analytical payload changed: '+$scope)
        Write-Host ('PASS identical baseline/candidate analytical payload: '+$scope)
    }
    foreach ($path in @('configuracoes\ambientes','ferramentas\verificador-mock\runtime\config')) {
        $source = Join-Path $repo ($path+'.example.psd1')
        $target = Join-Path $temp ($path+'.psd1')
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
        if (-not (Test-Path -LiteralPath $target)) { Copy-Item -LiteralPath $source -Destination $target }
        $null = Import-PowerShellDataFile -LiteralPath $target
        [IO.File]::AppendAllText($target, ([Environment]::NewLine+'# synthetic user setting'))
        $hash = (Get-FileHash -LiteralPath $target).Hash
        if (-not (Test-Path -LiteralPath $target)) { Copy-Item -LiteralPath $source -Destination $target }
        Assert-Presentation ((Get-FileHash -LiteralPath $target).Hash -eq $hash) ('Local configuration overwritten: '+$path)
        Write-Host ('PASS PSD1 import and non-overwriting creation: '+$path)
    }
} finally {
    if ($worktreeCreated) { git -C $repo worktree remove --force $old }
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
