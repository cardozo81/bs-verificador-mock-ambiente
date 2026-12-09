[CmdletBinding()]
param(
    [string]$Environment,
    [ValidateSet('Utilizacao','Endpoints','Ambos')][string]$Scope = 'Utilizacao',
    [ValidateSet('Imediata','Recursiva')][string]$Discovery = 'Imediata',
    [switch]$Legacy,
    [switch]$NoOpen,
    [switch]$ValidatePathsOnly
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$scriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectDirectory = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $scriptDirectory))
$configPath = Join-Path $projectDirectory 'runtime\config.json'
$reportRoot = Join-Path $scriptDirectory 'relatorios'
if ($Legacy) { $reportRoot = Join-Path $projectDirectory 'runtime\relatorios' }
$runStartedAt = [DateTimeOffset]::Now
$runTimer = [System.Diagnostics.Stopwatch]::StartNew()

. (Join-Path $scriptDirectory 'motores\utilizacao\motor.ps1')
. (Join-Path $projectDirectory 'compartilhado\configuracao\caminhos.ps1')
. (Join-Path $scriptDirectory 'descoberta.ps1')

try {
    if ($PSVersionTable.PSVersion -lt [Version]'5.1') {
        throw 'Requer Windows PowerShell 5.1 ou PowerShell 7+.'
    }

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    if ($Scope -ne 'Utilizacao') { throw 'A auditoria da configuracao dos endpoints ainda nao esta disponivel.' }
    if ($Legacy -and $Discovery -ne 'Imediata') { throw 'Modo legado permite somente descoberta imediata.' }
    if (-not $Legacy) {
        $config = Get-SharedMockConfiguration -ProjectDirectory $projectDirectory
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

    if (-not $Legacy) {
        $discovered = Get-AuditDirectories -Roots $uniqueDirectories.ToArray() -Recursive:($Discovery -eq 'Recursiva')
        $uniqueDirectories = $discovered.Paths
        foreach ($warning in $discovered.Warnings) { $configurationWarnings.Add($warning) }
        $discoveryErrors = $discovered.Errors
    }
    if ($ValidatePathsOnly) {
        $invalid = $false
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
    New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null

    $writeProbe = Join-Path $reportDirectory ('.write-check-' + [Guid]::NewGuid().ToString('N'))
    try {
        [System.IO.File]::WriteAllText($writeProbe, '')
    }
    finally {
        if (Test-Path -LiteralPath $writeProbe) {
            Remove-Item -LiteralPath $writeProbe -Force
        }
    }
    Write-Host ('Pasta de relatorios pronta: {0}' -f $reportDirectory)

    $folderResults = New-Object 'System.Collections.Generic.List[object]'
    foreach ($directory in $uniqueDirectories) {
        $folderStart = [DateTimeOffset]::Now
        $folderTimer = [System.Diagnostics.Stopwatch]::StartNew()
        $folderResultsList = New-Object 'System.Collections.Generic.List[object]'
        $folderError = ''

        try {
            if (-not $Legacy -and $discoveryErrors.ContainsKey($directory)) {
                throw $discoveryErrors[$directory]
            }
            if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
                throw ("Diretorio nao encontrado ou inacessivel: {0}" -f $directory)
            }

            $zipFiles = @(Get-ChildItem -LiteralPath $directory -Filter '*.zip' -File -Force |
                Sort-Object -Property FullName)
            if (-not $Legacy) {
                if ($zipFiles.Count -eq 0) { $configurationWarnings.Add("Nenhum ZIP no diretorio: $directory") }
                $skipped = @($zipFiles | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint })
                if ($skipped.Count -gt 0) {
                    $folderError = "Cobertura parcial: $($skipped.Count) ZIP(s) em reparse point ignorado(s)."
                    Write-Warning $folderError
                }
                $zipFiles = @($zipFiles | Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) })
            }
            foreach ($zipFile in $zipFiles) {
                $zipResult = Get-ZipAnalysis -ZipFile $zipFile -AttributeName ([string]$config.attributeName)
                $folderResultsList.Add($zipResult)
                Write-Host ('[{0}] {1}: {2}' -f $selectedEnvironment.Name, $zipFile.Name, $zipResult.Status)
            }
        }
        catch {
            $folderError = $_.Exception.Message
            Write-Warning $folderError
        }
        finally {
            $folderTimer.Stop()
        }

        $folderResults.Add([pscustomobject]@{
            Path = $directory
            StartedAt = $folderStart
            FinishedAt = [DateTimeOffset]::Now
            Elapsed = $folderTimer.Elapsed
            Error = $folderError
            Results = $folderResultsList.ToArray()
        })
    }

    $totalFiles = 0
    $coverage = 'Arquivos analisados no escopo selecionado'
    $incomplete = $false
    foreach ($folder in $folderResults) {
        $totalFiles += @($folder.Results).Count
        if (-not [string]::IsNullOrEmpty($folder.Error) -or @($folder.Results | Where-Object { -not [string]::IsNullOrEmpty($_.Error) }).Count -gt 0) { $incomplete = $true }
    }
    if ($incomplete) { $coverage = 'Parcial - erros de leitura ou diretorio' }
    elseif ($totalFiles -eq 0) { $coverage = 'Nenhum ZIP analisado - sem evidencia de aderencia' }
    $manualHref = '../../../../../manuais/utilizacao-mocks/index.html'
    if ($Legacy) { $manualHref = '../../../manuais/utilizacao-mocks/index.html' }
    $runTimer.Stop()
    $runFinishedAt = [DateTimeOffset]::Now
    # Única apresentação dos resultados em memória.
    . (Join-Path $scriptDirectory 'apresentacao\relatorio-v2.ps1')
    $htmlV2 = New-HtmlReportV2 `
        -EnvironmentName $selectedEnvironment.Name `
        -AttributeName ([string]$config.attributeName) `
        -FolderResults $folderResults.ToArray() `
        -ConfigurationWarnings $configurationWarnings.ToArray() `
        -StartedAt $runStartedAt `
        -FinishedAt $runFinishedAt `
        -Elapsed $runTimer.Elapsed `
        -Discovery $Discovery `
        -Coverage $coverage `
        -ManualHref $manualHref

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $reportStemV2 = 'relatorio-mock-{0}-{1}-v2' -f $safeEnvironmentName, $timestamp
    $reportPathV2 = Join-Path $reportDirectory ($reportStemV2 + '.html')
    $suffixV2 = 1
    while (Test-Path -LiteralPath $reportPathV2) {
        $reportPathV2 = Join-Path $reportDirectory ('{0}-{1}.html' -f $reportStemV2, $suffixV2)
        $suffixV2++
    }
    [System.IO.File]::WriteAllText($reportPathV2, $htmlV2, [System.Text.Encoding]::UTF8)

    $allFileResults = New-Object 'System.Collections.Generic.List[object]'
    foreach ($folder in $folderResults) {
        foreach ($result in $folder.Results) {
            $allFileResults.Add($result)
        }
    }
    $finalCounts = Get-ResultCounts -Results $allFileResults.ToArray()
    Write-Host ''
    Write-Host ('Definitions lidas: {0}; mock ativo: {1}; mock inativo: {2}; sem atributo: {3}; erros: {4}' -f
        $finalCounts.DefinitionsRead,
        $finalCounts.Active,
        $finalCounts.Inactive,
        $finalCounts.WithoutAttribute,
        ($finalCounts.Errors + @($folderResults | Where-Object { -not [string]::IsNullOrEmpty($_.Error) }).Count))
    Write-Host ('Relatório V2 salvo em: {0}' -f $reportPathV2)
    if (-not $NoOpen) {
        Start-Process -FilePath $reportPathV2
        Write-Host 'Relatório V2 aberto no navegador padrão.'
    }

    $hasErrors = ($finalCounts.Errors -gt 0) -or
        (@($folderResults | Where-Object { -not [string]::IsNullOrEmpty($_.Error) }).Count -gt 0)
    if ($hasErrors) {
        exit 2
    }
    exit 0
}
catch {
    Write-Error $_.Exception.Message
    exit 1
}
