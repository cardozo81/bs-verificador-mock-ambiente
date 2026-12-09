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
