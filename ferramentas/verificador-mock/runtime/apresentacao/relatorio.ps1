# Renderização pura: consome contrato de dados; sem regras de auditoria.
function New-HtmlReport {
    param([System.Collections.IDictionary]$Payload,[string]$ManualHref,[switch]$Redesign)
    $view = [ordered]@{}
    foreach ($key in $Payload.Keys) { $view[$key] = $Payload[$key] }
    $view['manualHref'] = $ManualHref
    if ($view['engine'] -eq 'composicao' -and $null -ne $view['usage']) {
        $usageView=[ordered]@{}
        foreach ($key in $view['usage'].Keys) { $usageView[$key]=$view['usage'][$key] }
        $usageView['manualHref']=$ManualHref
        $view['usage']=$usageView
    }
    $json = ConvertTo-Json -InputObject $view -Depth 20 -Compress
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($json))
    $templateName = if ($Redesign) { 'relatorio.redesign.template.html' } else { 'relatorio.template.html' }
    $templatePath = Join-Path $PSScriptRoot $templateName
    $template = [System.IO.File]::ReadAllText($templatePath, [System.Text.Encoding]::UTF8)
    return $template.Replace('__REPORT_DATA_BASE64__', $encoded)
}


# Gravação exclusiva: a existência do nome é decidida pelo sistema de arquivos,
# não por uma verificação Test-Path separada da abertura.
function Save-HtmlReport {
    param([string]$Directory,[string]$Stem,[string]$Html)
    Assert-SafeReportDirectory -Directory $Directory
    $encoding = New-Object Text.UTF8Encoding($true)
    $bytes = $encoding.GetBytes($Html)
    $preamble = $encoding.GetPreamble()
    for ($suffix = 0; ; $suffix++) {
        $name = if ($suffix -eq 0) { $Stem + '.html' } else { '{0}-{1}.html' -f $Stem,$suffix }
        $path = Join-Path $Directory $name
        try {
            $stream = [IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        } catch [IO.IOException] {
            # Windows: ERROR_FILE_EXISTS (80) ou ERROR_ALREADY_EXISTS (183).
            $code = $_.Exception.HResult -band 0xffff
            if ($code -in @(80,183)) { continue }
            throw
        }
        try {
            try {
                $stream.Write($preamble,0,$preamble.Length)
                $stream.Write($bytes,0,$bytes.Length)
            } finally { $stream.Dispose() }
        } catch {
            # Remover somente o arquivo que esta execução criou, se possível.
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            throw
        }
        return $path
    }
}


# Verifica ancestrais existentes antes de criar diretórios de saída.
# Não seguir junctions/symlinks conhecidos para gravar relatórios.
function Assert-SafeReportDirectory {
    param([string]$Directory)
    $current = [IO.Path]::GetFullPath($Directory)
    while ($current) {
        try {
            $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop
        } catch [System.Management.Automation.ItemNotFoundException] {
            $item = $null
        }
        if ($null -ne $item) {
            if (-not $item.PSIsContainer) { throw "Caminho de relatorio nao e diretorio: $current" }
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Reparse point na saida de relatorios: $current"
            }
        }
        $parent = [IO.Directory]::GetParent($current)
        $current = if ($null -ne $parent) { $parent.FullName } else { $null }
    }
}
