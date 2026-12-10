# Enumerar diretórios, não executar análises nem seguir reparse points.
function Get-AuditDirectories {
    param([string[]]$Roots,[switch]$Recursive)
    $queue = New-Object 'System.Collections.Generic.Queue[string]'
    $paths = New-Object 'System.Collections.Generic.List[string]'
    $warnings = New-Object 'System.Collections.Generic.List[string]'
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $errors = @{}
    foreach ($root in $Roots) { $queue.Enqueue($root) }
    while ($queue.Count -gt 0) {
        $path = $queue.Dequeue()
        $key = $path.TrimEnd([char[]]@('\','/'))
        if (-not $seen.Add($key)) { $warnings.Add("Diretorio sobreposto ignorado: $path"); continue }
        $paths.Add($path)
        try {
            $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
            if (-not $item.PSIsContainer) { throw 'Nao e um diretorio.' }
            # Também bloquear ancestrais que sejam junctions/symlinks.
            $ancestor = $item
            while ($null -ne $ancestor) {
                if ($ancestor.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point ignorado: $($ancestor.FullName)" }
                $ancestor = $ancestor.Parent
            }
            if ($Recursive) {
                foreach ($child in @(Get-ChildItem -LiteralPath $path -Directory -Force -ErrorAction Stop | Sort-Object FullName)) {
                    $queue.Enqueue($child.FullName)
                }
            }
        } catch {
            $errors[$path] = "Cobertura parcial: $($_.Exception.Message)"
        }
    }
    [pscustomobject]@{ Paths=$paths; Warnings=$warnings.ToArray(); Errors=$errors }
}


# Diagnostico exclusivo da validacao: enumera metadados, nunca abre ZIP/XML.
function Get-AuditPathDiagnostic {
    param([string]$Path,[hashtable]$DiscoveryErrors = @{})
    $status = 'OK'
    $detail = ''
    $zipCount = 0
    try {
        # Defesa independente: não confiar na presença de erros da descoberta.
        $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if (-not $item.PSIsContainer) { $status = 'NaoDiretorio'; $detail = 'O caminho aponta para um arquivo.' }
        else {
            $ancestor = $item
            while ($null -ne $ancestor) {
                if ($ancestor.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                    $status = 'ReparsePoint'
                    $detail = "Reparse point ignorado: $($ancestor.FullName)"
                    break
                }
                $ancestor = $ancestor.Parent
            }
        }
        if ($status -eq 'OK' -and $DiscoveryErrors.ContainsKey($Path)) {
            $detail = [string]$DiscoveryErrors[$Path]
            $status = 'DescobertaFalhou'
        }
        if ($status -eq 'OK') {
            $entries = @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop)
            $zips = @($entries | Where-Object { -not $_.PSIsContainer -and $_.Extension -ieq '.zip' })
            $zipCount = @($zips | Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) }).Count
            if ($zips.Count -gt $zipCount) { $status = 'ZipReparsePoint'; $detail = 'Ha ZIP em reparse point; nao sera analisado.' }
            elseif ($entries.Count -eq 0) { $status = 'Vazio'; $detail = 'Diretorio sem arquivos ou subpastas.' }
            elseif ($zipCount -eq 0) { $status = 'SemZip'; $detail = 'Nenhum ZIP no nivel imediato deste diretorio.' }
        }
    } catch {
        $detail = $_.Exception.Message
        $category = $_.CategoryInfo.Category
        if ($category -eq 'PermissionDenied' -or $_.Exception -is [UnauthorizedAccessException]) { $status = 'AcessoNegado' }
        elseif ($_.Exception -is [System.Management.Automation.DriveNotFoundException]) { $status = 'UnidadeIndisponivel' }
        elseif ($Path.StartsWith('\\') -and $category -in @('ObjectNotFound','ResourceUnavailable','OpenError','ReadError')) { $status = 'UNCInacessivelOuInexistente' }
        elseif ($category -eq 'ObjectNotFound') { $status = 'Inexistente' }
        else { $status = 'FalhaAcesso' }
    }
    [pscustomobject]@{
        Path = $Path
        Status = $status
        ZipCount = $zipCount
        Detail = $detail
        IsError = $status -notin @('OK','Vazio','SemZip')
    }
}
