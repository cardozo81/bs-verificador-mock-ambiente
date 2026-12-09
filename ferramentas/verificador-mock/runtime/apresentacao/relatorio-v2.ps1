# Camada de apresentação V2. Não lê ZIP/XML nem altera os resultados.
function New-HtmlReportV2 {
    param(
        [string]$EnvironmentName,
        [string]$AttributeName,
        [object[]]$FolderResults,
        [string[]]$ConfigurationWarnings,
        [DateTimeOffset]$StartedAt,
        [DateTimeOffset]$FinishedAt,
        [TimeSpan]$Elapsed,
        [string]$Discovery,
        [string]$Coverage,
        [string]$ManualHref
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
                    service = $invoker.ServiceText
                    serviceMarked = Get-ServiceTextHtml -ServiceText $invoker.ServiceText -HighlightEmptyRawValue $invoker.CriticalConfigurationError
                }
            })
            [ordered]@{
                name = $result.DefinitionName
                zip = $result.ZipPath
                read = $result.DefinitionRead
                found = $result.AttributeFound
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
        scope = 'Utilizacao'
        discovery = $Discovery
        coverage = $Coverage
        manualHref = $ManualHref
        documentationVersion = '0.1'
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

    # Base64 impede que qualquer dado coletado encerre a tag script ou injete HTML.
    # O navegador recupera os bytes UTF-8, sem ajustes ortográficos nos dados.
    $json = ConvertTo-Json -InputObject $payload -Depth 12 -Compress
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($json))
    $templatePath = Join-Path $PSScriptRoot 'relatorio-v2.template.html'
    $template = [System.IO.File]::ReadAllText($templatePath, [System.Text.Encoding]::UTF8)
    return $template.Replace('__REPORT_DATA_BASE64__', $encoded)
}
