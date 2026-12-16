# Contrato executável da auditoria de utilização. Não abre navegador nem grava relatórios.
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
. (Join-Path $PSScriptRoot '..\..\..\..\..\compartilhado\definitions\leitor-definition.ps1')
. (Join-Path $PSScriptRoot 'motor.ps1')
. (Join-Path $PSScriptRoot '..\..\descoberta.ps1')
. (Join-Path $PSScriptRoot '..\..\..\..\..\compartilhado\configuracao\caminhos.ps1')

function Invoke-MockUsageAudit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][string]$AttributeName,
        [AllowEmptyString()][string]$MockIdentifier='Mock',
        [Parameter(Mandatory)][string[]]$Directories,
        [hashtable]$DirectoryErrors = @{},
        [string[]]$InitialWarnings = @(),
        [switch]$Legacy,
        [string]$Discovery = 'Imediata',
        [DateTimeOffset]$StartedAt = [DateTimeOffset]::Now,
        [Diagnostics.Stopwatch]$RunTimer,
        [ValidateRange(1,512)][int]$HistoryMaxMiB = 128
    )
    $timer = if ($null -ne $RunTimer) { $RunTimer } else { [Diagnostics.Stopwatch]::StartNew() }
    $configurationWarnings = New-Object 'System.Collections.Generic.List[string]'
    foreach ($warning in $InitialWarnings) { $configurationWarnings.Add($warning) }
    if ([string]::IsNullOrWhiteSpace($MockIdentifier)) { $configurationWarnings.Add('mockIdentifier invalido: verificacoes dependentes do identificador estao indeterminadas.') }
    if (-not $Legacy) {
        # Defesa em profundidade para consumo independente: não confiar somente no coordenador.
        $normalized = @(foreach ($directory in $Directories) {
            if (-not (Test-AbsoluteWindowsPath $directory)) { throw "Diretorio do motor deve ser absoluto: $directory" }
            [IO.Path]::GetFullPath($directory)
        })
        $checked = Get-AuditDirectories -Roots $normalized
        $mergedErrors = @{}
        foreach ($key in $DirectoryErrors.Keys) { $mergedErrors[$key] = $DirectoryErrors[$key] }
        foreach ($key in $checked.Errors.Keys) { $mergedErrors[$key] = $checked.Errors[$key] }
        $DirectoryErrors = $mergedErrors
        foreach ($warning in $checked.Warnings) { $configurationWarnings.Add($warning) }
        $Directories = @($checked.Paths)
    }
    $folderResults = New-Object 'System.Collections.Generic.List[object]'
    foreach ($directory in $Directories) {
        $folderStart = [DateTimeOffset]::Now
        $folderTimer = [System.Diagnostics.Stopwatch]::StartNew()
        $folderResultsList = New-Object 'System.Collections.Generic.List[object]'
        $folderError = ''

        try {
            if (-not $Legacy -and $DirectoryErrors.ContainsKey($directory)) {
                throw $DirectoryErrors[$directory]
            }
            if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
                throw ("Diretorio nao encontrado ou inacessivel: {0}" -f $directory)
            }

            $zipFiles = @(Get-ChildItem -LiteralPath $directory -Filter '*.zip' -File -Force |
                Sort-Object -Property FullName)
            if (-not $Legacy) {
                $otherFiles = @(Get-ChildItem -LiteralPath $directory -File -Force | Where-Object { $_.Extension -ine '.zip' })
                if ($otherFiles.Count -gt 0) {
                    $extensions = @($otherFiles | ForEach-Object { if ($_.Extension) { $_.Extension.ToLowerInvariant() } else { '(sem extensao)' } } | Sort-Object -Unique)
                    $configurationWarnings.Add("Arquivos fora da politica ZIP em $directory : $($otherFiles.Count) [$($extensions -join ', ')]")
                }
            }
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
                $zipResult = Get-ZipAnalysis -ZipFile $zipFile -AttributeName $AttributeName -MockIdentifier $MockIdentifier -HistoryMaxMiB $HistoryMaxMiB
                $folderResultsList.Add($zipResult)
                Write-Host ('[{0}] {1}: {2}' -f $EnvironmentName, $zipFile.Name, $zipResult.Status)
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
    elseif (@($folderResults | Where-Object { @($_.Results).Count -eq 0 }).Count -gt 0) { $coverage = 'ZIPs analisados; ha diretorios vazios - revisar cobertura esperada' }

    $timer.Stop()
    $status = if ($incomplete) { 'Parcial' } elseif ($totalFiles -eq 0) { 'SemDados' } else { 'Concluido' }
    New-MockUsagePayload -EnvironmentName $EnvironmentName -AttributeName $AttributeName -FolderResults $folderResults.ToArray() -ConfigurationWarnings $configurationWarnings.ToArray() -StartedAt $StartedAt -FinishedAt ([DateTimeOffset]::Now) -Elapsed $timer.Elapsed -Discovery $Discovery -Coverage $coverage -ExecutionStatus $status
}

function New-MockUsagePayload {
    param(
        [string]$EnvironmentName,[string]$AttributeName,[object[]]$FolderResults,
        [string[]]$ConfigurationWarnings,[DateTimeOffset]$StartedAt,[DateTimeOffset]$FinishedAt,
        [TimeSpan]$Elapsed,[string]$Discovery,[string]$Coverage,[string]$ExecutionStatus
    )
    $allResults = New-Object 'System.Collections.Generic.List[object]'
    $folders = @(foreach ($folder in $FolderResults) {
        $definitions = @(foreach ($result in $folder.Results) {
            $allResults.Add($result)
            $explanation = ''
            $invalidValue = $false
            if ($result.AttributeFound -and $result.IsActive -and [string]::IsNullOrEmpty($result.Error)) {
                $explanation = Get-DefaultValueExplanation -Value $result.DefaultValue -ContainsWhitespace $result.ContainsWhitespace -VisibleValue $result.VisibleValue
                $invalidValue = -not (Test-ValidMockDefaultValue -Value $result.DefaultValue)
            }
            $invokers = @(foreach ($invoker in $result.HttpInvokers) {
                [ordered]@{
                    id = $invoker.Id
                    brick = $invoker.BrickName
                    related = $invoker.RelatedToAttribute
                    directMock = $invoker.DirectMockConfigurationError
                    localCompliant = $invoker.DirectEndpointCompliant
                    critical = $invoker.CriticalConfigurationError
                    reasons = @($invoker.CriticalConfigurationReasons)
                    minorReasons = @($invoker.MinorConfigurationReasons)
                    configurationClassification = $invoker.ConfigurationClassification
                    commentClassification = $invoker.CommentClassification
                    comment = $invoker.CommentCheck
                    mockClassification = $invoker.MockClassification
                    identifierUnknown = $invoker.IdentifierUnknown
                    service = $invoker.ServiceText
                    serviceMarked = Get-ServiceTextHtml -ServiceText $invoker.ServiceText -HighlightEmptyRawValue $invoker.CriticalConfigurationError
                }
            })
            [ordered]@{
                name = $result.DefinitionName
                zip = $result.ZipPath
                zipName = $result.ZipName
                modelType = $result.ModelType
                structuralWarnings = @($result.StructuralWarnings)
                read = $result.DefinitionRead
                found = $result.AttributeFound
                attributeNameStatus = $result.AttributeNameStatus
                attributeNameFound = $result.AttributeNameFound
                attributeComment = $result.AttributeComment
                inputType = $result.AttributeInputType
                inputTypeStatus = $result.AttributeInputTypeStatus
                status = Get-StatusText $result
                error = $result.Error
                value = $result.DefaultValue
                visibleValue = $result.VisibleValue
                whitespace = $result.ContainsWhitespace
                invalidValue = $invalidValue
                explanation = $explanation
                historyUser = $result.HistoryUser
                historyTimestamp = $result.HistoryTimestamp
                historyStatus = $result.HistoryStatus
                historyMismatch = $result.HistoryMismatch
                locationErrors = @($result.AttributeLocationErrors)
                counts = Get-ResultCounts -Results @($result)
                invokers = $invokers
            }
        })
        [ordered]@{
            path = $folder.Path
            start = Format-DirectoryDateTime $folder.StartedAt
            finish = Format-DirectoryDateTime $folder.FinishedAt
            duration = Format-Duration $folder.Elapsed
            error = $folder.Error
            counts = Get-ResultCounts -Results $folder.Results
            definitions = $definitions
        }
    })
    $payload = [ordered]@{
        contractVersion = 1
        engine = 'utilizacao'
        executionStatus = $ExecutionStatus
        scope = 'Utilizacao'
        discovery = $Discovery
        coverage = $Coverage
        documentationVersion = '0.3'
        environment = $EnvironmentName
        attribute = $AttributeName
        start = Format-DirectoryDateTime $StartedAt
        finish = Format-DirectoryDateTime $FinishedAt
        duration = Format-Duration $Elapsed
        warnings = @($ConfigurationWarnings)
        directoryErrors = @($FolderResults | Where-Object { -not [string]::IsNullOrEmpty($_.Error) }).Count
        counts = Get-ResultCounts -Results $allResults.ToArray()
        folders = $folders
    }

    return $payload
}
