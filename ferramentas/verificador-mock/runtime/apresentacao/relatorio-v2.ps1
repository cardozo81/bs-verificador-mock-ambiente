# Renderização pura: consome contrato de dados; sem regras de auditoria.
function New-HtmlReportV2 {
    param([System.Collections.IDictionary]$Payload,[string]$ManualHref)
    $view = [ordered]@{}
    foreach ($key in $Payload.Keys) { $view[$key] = $Payload[$key] }
    $view['manualHref'] = $ManualHref
    $json = ConvertTo-Json -InputObject $view -Depth 12 -Compress
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($json))
    $templatePath = Join-Path $PSScriptRoot 'relatorio-v2.template.html'
    $template = [System.IO.File]::ReadAllText($templatePath, [System.Text.Encoding]::UTF8)
    return $template.Replace('__REPORT_DATA_BASE64__', $encoded)
}
