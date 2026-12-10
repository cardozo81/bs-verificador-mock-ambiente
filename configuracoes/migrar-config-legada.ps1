[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$SourceJson,
    [string]$ProjectDirectory = (Split-Path -Parent $PSScriptRoot)
)
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\compartilhado\configuracao\caminhos.ps1')

function Quote-DataLiteral {
    param([string]$Value)
    if ($Value -match '[\x00-\x1F]') { throw 'Texto contem caractere de controle.' }
    return "'" + $Value.Replace("'","''") + "'"
}
$source = Get-Item -LiteralPath $SourceJson -Force
if ($source.PSIsContainer) { throw 'A origem deve ser um arquivo JSON.' }
$legacy = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($source.FullName,[Text.Encoding]::UTF8))
if ($null -eq $legacy -or $legacy.attributeName -isnot [string] -or [string]::IsNullOrWhiteSpace($legacy.attributeName)) { throw 'attributeName invalido.' }
if ($null -eq $legacy.environments -or $legacy.environments -isnot [pscustomobject]) { throw 'environments invalido.' }
$names = @($legacy.environments.PSObject.Properties)
if ($names.Count -eq 0) { throw 'Nenhum ambiente encontrado.' }
$seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$lines = New-Object 'System.Collections.Generic.List[string]'
$lines.Add('@{')
$lines.Add('    environments = @{')
foreach ($property in $names) {
    $name = $property.Name
    if ($name -notmatch '^[A-Za-z0-9_-]+$' -or -not $seen.Add($name)) { throw "Nome de ambiente invalido ou duplicado: $name" }
    if ($null -eq $property.Value -or $property.Value.directories -isnot [array]) { throw "directories deve ser lista: $name" }
    $lines.Add(('        {0} = @{{' -f (Quote-DataLiteral $name)))
    $lines.Add('            definitions = @(')
    foreach ($path in $property.Value.directories) {
        if ($path -isnot [string] -or -not (Test-AbsoluteWindowsPath $path)) { throw "Caminho absoluto invalido no ambiente $name." }
        $null = [IO.Path]::GetFullPath($path)
        $lines.Add(('                {0}' -f (Quote-DataLiteral $path)))
    }
    $lines.Add('            )')
    $lines.Add('        }')
}
$lines.Add('    }')
$lines.Add('}')
$inventory = $lines -join [Environment]::NewLine
$tool = "@{ attributeName = $(Quote-DataLiteral $legacy.attributeName) }"
$destinations = @(
    (Join-Path $ProjectDirectory 'configuracoes\ambientes.psd1'),
    (Join-Path $ProjectDirectory 'ferramentas\verificador-mock\runtime\config.psd1')
)
foreach ($destination in $destinations) {
    if (Test-Path -LiteralPath $destination) { throw "Destino existente; nenhuma configuracao foi sobrescrita: $destination" }
    if (-not (Test-Path -LiteralPath (Split-Path -Parent $destination) -PathType Container)) { throw "Pasta de destino inexistente: $destination" }
}
if (-not $PSCmdlet.ShouldProcess($ProjectDirectory,'Criar inventario e configuracao PSD1 sem sobrescrever')) { return }
# Criação exclusiva: nunca truncar arquivos existentes, mesmo se outro processo os criar.
$created = New-Object 'System.Collections.Generic.List[string]'
try {
    $texts = @($inventory,$tool)
    for ($i=0; $i -lt $destinations.Count; $i++) {
        $destination = $destinations[$i]
        $stream = [IO.File]::Open($destination,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $created.Add($destination)
        try {
            $encoding = New-Object Text.UTF8Encoding($true)
            $preamble = $encoding.GetPreamble()
            $bytes = $encoding.GetBytes($texts[$i] + [Environment]::NewLine)
            $stream.Write($preamble,0,$preamble.Length)
            $stream.Write($bytes,0,$bytes.Length)
        } finally { $stream.Dispose() }
        $null = Import-PowerShellDataFile -LiteralPath $destination
    }
} catch {
    foreach ($destination in $created) { Remove-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue }
    throw
}
Write-Host 'Migracao concluida. Origem JSON preservada. Revise os grupos e valide os caminhos antes de auditar.'
