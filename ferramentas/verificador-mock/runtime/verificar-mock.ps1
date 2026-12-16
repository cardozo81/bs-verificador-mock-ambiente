[CmdletBinding()]
param(
    [string]$Environment,
    [ValidateSet('Utilizacao','Endpoints','Ambos')][string]$Scope = 'Utilizacao',
    [ValidateSet('Imediata','Recursiva')][string]$Discovery = 'Imediata',
    [switch]$Legacy,
    [switch]$NoOpen,
    [switch]$ValidatePathsOnly,
    [ValidateRange(1,512)][int]$HistoryMaxMiB = 128
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$scriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectDirectory = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $scriptDirectory))
$configPath = Join-Path $projectDirectory 'runtime\config.json'
$reportRoot = Join-Path $scriptDirectory 'relatorios'
if ($Legacy) { $reportRoot = Join-Path $projectDirectory 'runtime\relatorios' }
$runStartedAt = [DateTimeOffset]::Now
$runTimer = [Diagnostics.Stopwatch]::StartNew()

. (Join-Path $projectDirectory 'compartilhado\configuracao\caminhos.ps1')
. (Join-Path $scriptDirectory 'descoberta.ps1')

try {
    if ($PSVersionTable.PSVersion -lt [Version]'5.1') {
        throw 'Requer Windows PowerShell 5.1 ou PowerShell 7+.'
    }

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    if (-not $Legacy -and -not $PSBoundParameters.ContainsKey('Scope') -and [string]::IsNullOrWhiteSpace($Environment) -and -not $ValidatePathsOnly) {
        Write-Host 'Escopos: 1. Utilizacao  2. Endpoints  3. Ambos'
        $scopeChoice=Read-Host 'Informe o numero ou nome do escopo (Enter: Utilizacao)'
        switch ($scopeChoice) {
            { $_ -in @('','1','Utilizacao') } { $Scope='Utilizacao' }
            { $_ -in @('2','Endpoints') } { $Scope='Endpoints' }
            { $_ -in @('3','Ambos') } { $Scope='Ambos' }
            default { throw 'Escopo nao reconhecido.' }
        }
    }
    if ($Legacy -and $Scope -ne 'Utilizacao') { throw 'Modo legado permite somente Utilizacao.' }
    if ($Scope -eq 'Utilizacao') { . (Join-Path $scriptDirectory 'motores\utilizacao\auditoria.ps1') }
    else { . (Join-Path $scriptDirectory 'coordenacao.ps1') }
    if ($Legacy -and $Discovery -ne 'Imediata') { throw 'Modo legado permite somente descoberta imediata.' }
    if (-not $Legacy) {
        $config = Get-SharedMockConfiguration -ProjectDirectory $projectDirectory -Scope $Scope
        # Parametro explicito prevalece; validar somente o valor persistente efetivamente utilizado.
        if ($Scope -ne 'Endpoints' -and -not $PSBoundParameters.ContainsKey('HistoryMaxMiB')) {
            $configuredLimit = $config.historyMaxMiB
            if (($configuredLimit -isnot [int] -and $configuredLimit -isnot [long]) -or $configuredLimit -lt 1 -or $configuredLimit -gt 512) {
                throw 'historyMaxMiB em config.psd1 deve ser um inteiro de 1 a 512 MiB.'
            }
            $HistoryMaxMiB = [int]$configuredLimit
        }
    }
    else {
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw ("Arquivo de configuracao nao encontrado: {0}" -f $configPath)
    }

    $configText = [System.IO.File]::ReadAllText($configPath, [System.Text.Encoding]::UTF8)
    $config = ConvertFrom-Json -InputObject $configText
    if ($null -eq $config -or [string]::IsNullOrEmpty([string]$config.attributeName)) {
        throw 'config.json precisa definir attributeName como texto nao vazio.'
    }
    if ($null -eq $config.environments) {
        throw 'config.json precisa definir o objeto environments.'
    }

    $environmentProperties = @($config.environments.PSObject.Properties)
    if ($environmentProperties.Count -eq 0) {
        throw 'Nenhum ambiente foi configurado em config.json.'
    }

    $seenEnvironmentNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($property in $environmentProperties) {
        if (-not $seenEnvironmentNames.Add($property.Name)) {
            throw ("Nome de ambiente duplicado (case-insensitive): {0}" -f $property.Name)
        }
        if ($null -eq $property.Value -or $null -eq $property.Value.directories) {
            throw ("O ambiente '{0}' precisa definir directories como uma lista." -f $property.Name)
        }
        if ($property.Value.directories -is [string]) {
            throw ("directories do ambiente '{0}' precisa ser uma lista JSON, nao uma string." -f $property.Name)
        }
        foreach ($directory in $property.Value.directories) {
            if ([string]::IsNullOrWhiteSpace([string]$directory)) {
                throw ("O ambiente '{0}' contem um caminho vazio em directories." -f $property.Name)
            }
            if (-not [System.IO.Path]::IsPathRooted([string]$directory)) {
                throw ("O caminho '{0}' do ambiente '{1}' deve ser absoluto." -f $directory, $property.Name)
            }
        }
    }

    }
    $environmentProperties = @($config.environments.PSObject.Properties)
    if (-not $Legacy) { $environmentProperties = @($environmentProperties | Sort-Object Name) }
    if ($environmentProperties.Count -eq 0) { throw 'Nenhum ambiente configurado.' }
    Write-Host 'Autoverificacao concluida: PowerShell e ZIP/XML estao disponiveis.'
    Write-Host 'Nenhum recurso externo e necessario; nenhum download sera feito.'
    Write-Host ''
    Write-Host 'Ambientes configurados:'
    for ($index = 0; $index -lt $environmentProperties.Count; $index++) {
        Write-Host ('  {0}. {1}' -f ($index + 1), $environmentProperties[$index].Name)
    }

    $selection = $Environment
    if ([string]::IsNullOrWhiteSpace($selection)) { $selection = Read-Host 'Informe o numero ou nome do ambiente' }
    $selectedEnvironment = $null
    $selectedIndex = 0
    if ([int]::TryParse($selection, [ref]$selectedIndex) -and
        $selectedIndex -ge 1 -and $selectedIndex -le $environmentProperties.Count) {
        $selectedEnvironment = $environmentProperties[$selectedIndex - 1]
    }
    else {
        foreach ($property in $environmentProperties) {
            if ([StringComparer]::OrdinalIgnoreCase.Equals($property.Name, $selection)) {
                $selectedEnvironment = $property
                break
            }
        }
    }
    if ($null -eq $selectedEnvironment) {
        throw ("Ambiente '{0}' nao reconhecido. Nenhum diretorio foi analisado." -f $selection)
    }

    if ($Legacy) {
        $configuredDirectories = @($selectedEnvironment.Value.directories | ForEach-Object { [string]$_ })
    } else {
        $configuredDirectories = @(Get-MockEnvironmentGroup -Config $config -Environment $selectedEnvironment.Name -EnvironmentData $selectedEnvironment.Value -Group 'definitions')
    }
    if ($configuredDirectories.Count -eq 0) {
        throw ("O ambiente '{0}' nao possui diretorios configurados." -f $selectedEnvironment.Name)
    }

    $configurationWarnings = New-Object 'System.Collections.Generic.List[string]'
    $uniqueDirectories = New-Object 'System.Collections.Generic.List[string]'
    $seenDirectories = @{}
    foreach ($directory in $configuredDirectories) {
        $fullPath = [System.IO.Path]::GetFullPath($directory)
        $key = $fullPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
        if ($seenDirectories.ContainsKey($key)) {
            $configurationWarnings.Add(("Diretorio duplicado ignorado: {0}" -f $fullPath))
            continue
        }
        $seenDirectories[$key] = $true
        $uniqueDirectories.Add($fullPath)
    }

    $roots = $uniqueDirectories.ToArray()
    $discoveryErrors = @{}
    if (-not $Legacy -and ($Scope -ne 'Endpoints' -or $ValidatePathsOnly)) {
        $discovered = Get-AuditDirectories -Roots $roots -Recursive:($Discovery -eq 'Recursiva' -or ($ValidatePathsOnly -and $Scope -ne 'Utilizacao'))
        $uniqueDirectories = $discovered.Paths
        foreach ($warning in $discovered.Warnings) { $configurationWarnings.Add($warning) }
        $discoveryErrors = $discovered.Errors
    }
    if ($ValidatePathsOnly) {
        $invalid = $false
        if (-not $Legacy) {
            foreach ($warning in $configurationWarnings) { Write-Warning $warning }
            $totalZip = 0
            foreach ($path in $uniqueDirectories) {
                $diagnostic = Get-AuditPathDiagnostic -Path $path -DiscoveryErrors $discoveryErrors
                $totalZip += $diagnostic.ZipCount
                $line = '[{0}] {1} | ZIPs elegiveis: {2} | {3}' -f $diagnostic.Status, $diagnostic.Path, $diagnostic.ZipCount, $diagnostic.Detail
                if ($diagnostic.IsError) { Write-Warning $line; $invalid = $true }
                elseif ($diagnostic.Status -ne 'OK') { Write-Warning $line }
                else { Write-Host $line }
            }
            Write-Host ('ZIPs elegiveis encontrados: {0} (sem leitura de conteudo)' -f $totalZip)
            if ($totalZip -eq 0) { Write-Warning 'Sem ZIP elegivel; nao ha evidencia de aderencia.' }
            Write-Host 'Revise os caminhos efetivos, unidade, compartilhamento e permissoes no inventario local. Nenhum caminho foi alterado.'
            if ($invalid) { exit 2 }
            exit 0
        }
        foreach ($path in $uniqueDirectories) {
            if ((-not $Legacy -and $discoveryErrors.ContainsKey($path)) -or -not (Test-Path -LiteralPath $path -PathType Container)) {
                Write-Warning "Inacessivel ou fora do escopo seguro: $path"
                $invalid = $true
            } else { Write-Host "Diretorio: $path" }
        }
        if ($invalid) { exit 2 }
        exit 0
    }
    $safeEnvironmentName = [System.Text.RegularExpressions.Regex]::Replace(
        [string]$selectedEnvironment.Name,
        '[^A-Za-z0-9._-]',
        '_'
    )
    if ([string]::IsNullOrWhiteSpace($safeEnvironmentName) -or
        $safeEnvironmentName -eq '.' -or $safeEnvironmentName -eq '..') {
        $safeEnvironmentName = 'ENV'
    }
    $reportDirectory = Join-Path $reportRoot $safeEnvironmentName
    . (Join-Path $scriptDirectory 'apresentacao\relatorio.ps1')
    Assert-SafeReportDirectory -Directory $reportDirectory
    New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null
    Assert-SafeReportDirectory -Directory $reportDirectory

    $writeProbe = Join-Path $reportDirectory ('.write-check-' + [Guid]::NewGuid().ToString('N'))
    $probeStream = [IO.File]::Open($writeProbe,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $probeStream.Dispose() }
    finally { Remove-Item -LiteralPath $writeProbe -Force }
    Write-Host ('Pasta de relatorios pronta: {0}' -f $reportDirectory)

    $engineErrors = @{}
    if (-not $Legacy) { $engineErrors = $discoveryErrors }
    if ($Scope -eq 'Utilizacao') {
        $usageIdentifier = 'Mock'
        if (-not $Legacy) { $usageIdentifier = $config.mockIdentifier }
        elseif ($null -ne $config.PSObject.Properties['mockIdentifier']) {
            if ($config.mockIdentifier -isnot [string] -or [string]::IsNullOrWhiteSpace($config.mockIdentifier)) { throw 'mockIdentifier deve ser texto nao vazio.' }
            $usageIdentifier = $config.mockIdentifier
        }
        $result = Invoke-MockUsageAudit -MockIdentifier $usageIdentifier -EnvironmentName $selectedEnvironment.Name -AttributeName ([string]$config.attributeName) -Directories @($uniqueDirectories) -DirectoryErrors $engineErrors -InitialWarnings $configurationWarnings.ToArray() -Legacy:$Legacy -Discovery $Discovery -StartedAt $runStartedAt -RunTimer $runTimer -HistoryMaxMiB $HistoryMaxMiB
    } else {
        $compositionConfig=@{attributeName=$config.attributeName; mockIdentifier=$config.mockIdentifier}
        $result=Invoke-MockAuditComposition -Scope $Scope -EnvironmentName $selectedEnvironment.Name -Roots $roots -UsageDirectories @($uniqueDirectories) -Config $compositionConfig -DirectoryErrors $engineErrors -InitialWarnings $configurationWarnings.ToArray() -Discovery $Discovery -StartedAt $runStartedAt -HistoryMaxMiB $HistoryMaxMiB
    }
    # Uma única camada consultiva para o resultado; falha não invalida a auditoria.
    try {
        . (Join-Path $scriptDirectory 'remediacao.ps1')
        $suggestionIdentifier = if ($Scope -eq 'Utilizacao') { [string]$usageIdentifier } else { [string]$config.mockIdentifier }
        Add-BcMockSuggestions -Payload $result -MockIdentifier $suggestionIdentifier
    } catch {
        Write-Warning ('Sugestões de adequação indisponíveis: '+$_.Exception.Message)
        $result['suggestionError']='Não foi possível concluir a geração de sugestões. Consulte a orientação original do motor.'
    }
    $manualHref = '../../../../../manuais/utilizacao-mocks/index.html'
    if ($Legacy) { $manualHref = '../../../manuais/utilizacao-mocks/index.html' }
    # Desativação temporária durante homologação. Preservar código e template
    # do layout anterior até autorização explícita de higienização definitiva.
    # Para reativar a geração paralela, alterar somente esta chave interna.
    $generatePreviousReport = $false
    $htmlRedesign = New-HtmlReport -Payload $result -ManualHref $manualHref -Redesign

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    if ($generatePreviousReport) {
        $html = New-HtmlReport -Payload $result -ManualHref $manualHref
        $reportStem = 'relatorio-mock-{0}-{1}' -f $safeEnvironmentName, $timestamp
        $reportPath = Save-HtmlReport -Directory $reportDirectory -Stem $reportStem -Html $html
    }
    $redesignStem = 'auditoria-mocks-redesign-{0}-{1}' -f $safeEnvironmentName, $timestamp
    $redesignPath = Save-HtmlReport -Directory $reportDirectory -Stem $redesignStem -Html $htmlRedesign

    if ($Scope -eq 'Utilizacao') {
    $finalCounts = $result.counts
    Write-Host ''
    Write-Host ('Definitions lidas: {0}; mock ativo: {1}; mock inativo: {2}; sem atributo: {3}; erros: {4}' -f
        $finalCounts.DefinitionsRead,
        $finalCounts.Active,
        $finalCounts.Inactive,
        $finalCounts.WithoutAttribute,
        ($finalCounts.Errors + $result.directoryErrors))
    } else {
        Write-Host ('Escopo: {0}; situacao: {1}' -f $Scope,$result.executionStatus)
        foreach ($failure in $result.failures) { Write-Warning ('{0}: {1}' -f $failure.engine,$failure.message) }
    }
    if ($generatePreviousReport) { Write-Host ('Relatório de auditoria salvo em: {0}' -f $reportPath) }
    Write-Host ('Relatório redesenhado (homologação) salvo em: {0}' -f $redesignPath)
    if (-not $NoOpen) {
        Start-Process -FilePath $redesignPath
        Write-Host 'Relatório redesenhado aberto no navegador padrão.'
    }

    if ($Scope -ne 'Utilizacao') { exit $result.exitCode }
    $hasErrors = ($finalCounts.Errors -gt 0) -or
        ($result.directoryErrors -gt 0)
    if ($hasErrors) {
        exit 2
    }
    exit 0
}
catch {
    Write-Error $_.Exception.Message
    exit 1
}
