# Dados literais; nunca executar a configuração como script.
function Test-AbsoluteWindowsPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path) -or $Path -match '[*?"<>|\x00-\x1F]') { return $false }
    if ($Path -match '^[A-Za-z]:' -and $Path.Substring(2).Contains(':')) { return $false }
    if ($Path -notmatch '^[A-Za-z]:' -and $Path.Contains(':')) { return $false }
    return ($Path -match '^[A-Za-z]:[\\/]' -or $Path -match '^\\\\[^\\/:?*]+\\[^\\/:?*]+(?:\\|$)') -and $Path -notmatch '^\\\\[?.]\\'
}

function Resolve-EnvironmentGroup {
    param([hashtable]$EnvironmentData, [string]$Group)
    if (-not $EnvironmentData.ContainsKey($Group) -or $EnvironmentData[$Group] -isnot [array] -or $EnvironmentData[$Group].Count -eq 0) {
        throw "O grupo '$Group' deve ser uma lista nao vazia."
    }
    $base = ''
    if ($EnvironmentData.ContainsKey('baseDirectory')) {
        if ($EnvironmentData.baseDirectory -isnot [string] -or -not (Test-AbsoluteWindowsPath $EnvironmentData.baseDirectory)) { throw 'baseDirectory deve ser absoluto.' }
        if ($EnvironmentData.baseDirectory -match '[*?"<>|]' -or $EnvironmentData.baseDirectory -match '[\x00-\x1F]') { throw 'baseDirectory contem caracteres invalidos.' }
        $base = [IO.Path]::GetFullPath($EnvironmentData.baseDirectory).TrimEnd([char[]]@('\','/'))
    }
    foreach ($path in $EnvironmentData[$Group]) {
        if ($path -isnot [string] -or [string]::IsNullOrWhiteSpace($path)) { throw "Caminho invalido em '$Group'." }
        if ($path -match '[*?"<>|]' -or $path -match '[\x00-\x1F]') { throw "Caracteres invalidos em caminho: $path" }
        if (Test-AbsoluteWindowsPath $path) { [IO.Path]::GetFullPath($path); continue }
        if ([IO.Path]::IsPathRooted($path) -or $path.Contains(':') -or -not $base) { throw "Caminho relativo sem base ou invalido: $path" }
        $full = [IO.Path]::GetFullPath($base + '\' + $path)
        $prefix = $base + '\'
        if (-not ($full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or $full.TrimEnd([char[]]@('\','/')).Equals($base,[StringComparison]::OrdinalIgnoreCase))) {
            throw "Caminho relativo fora da base: $path"
        }
        $full
    }
}

function Get-SharedMockConfiguration {
    param([string]$ProjectDirectory,[ValidateSet('Utilizacao','Endpoints','Ambos')][string]$Scope='Utilizacao')
    $file = Join-Path $ProjectDirectory 'configuracoes\ambientes.psd1'
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Crie $file a partir de ambientes.example.psd1." }
    $inventory = Import-PowerShellDataFile -LiteralPath $file
    if ($inventory.environments -isnot [hashtable] -or $inventory.environments.Count -eq 0) { throw 'environments deve ser uma tabela nao vazia.' }
    $toolPath = Join-Path $ProjectDirectory 'ferramentas\verificador-mock\runtime\config.psd1'
    $attribute = 'Mock'
    $identifier = 'Mock'
    $historyLimit = 128
    $overrides = @{}
    if (Test-Path -LiteralPath $toolPath -PathType Leaf) {
        $tool = Import-PowerShellDataFile -LiteralPath $toolPath
        if ($Scope -ne 'Endpoints') {
            $attribute = $null
            if ($tool.ContainsKey('attributeName')) { $attribute = $tool.attributeName }
            if ($Scope -eq 'Utilizacao' -and ($attribute -isnot [string] -or [string]::IsNullOrWhiteSpace($attribute))) { throw 'attributeName deve ser texto nao vazio.' }
        }
        if ($Scope -ne 'Endpoints' -and $tool.ContainsKey('historyMaxMiB')) { $historyLimit = $tool.historyMaxMiB }
        if ($tool.ContainsKey('mockIdentifier')) { $identifier = $tool.mockIdentifier }
        if ($Scope -eq 'Utilizacao' -and ($identifier -isnot [string] -or [string]::IsNullOrWhiteSpace($identifier))) { throw 'mockIdentifier deve ser texto nao vazio.' }
        if ($tool.ContainsKey('directoryOverrides')) {
            if ($tool.directoryOverrides -isnot [hashtable]) { throw 'directoryOverrides deve ser uma tabela.' }
            $overrides = $tool.directoryOverrides
        }
    }
    foreach ($name in $inventory.environments.Keys) {
        if ($name -isnot [string] -or $name -notmatch '^[A-Za-z0-9_-]+$') { throw 'Nome de ambiente invalido.' }
        if ($inventory.environments[$name] -isnot [hashtable]) { throw "Ambiente invalido: $name" }
    }
    [pscustomobject]@{ attributeName = $attribute; mockIdentifier = $identifier; historyMaxMiB = $historyLimit; environments = [pscustomobject]$inventory.environments; directoryOverrides = $overrides }
}

# Substitui somente o grupo escolhido; nunca concatena listas implicitamente.
function Get-MockEnvironmentGroup {
    param([object]$Config,[string]$Environment,[hashtable]$EnvironmentData,[string]$Group)
    $effective = $EnvironmentData.Clone()
    if ($Config.directoryOverrides.ContainsKey($Environment)) {
        $override = $Config.directoryOverrides[$Environment]
        if ($override -isnot [hashtable]) { throw "Override invalido para $Environment." }
        if ($override.ContainsKey($Group)) { $effective[$Group] = $override[$Group] }
    }
    Resolve-EnvironmentGroup -EnvironmentData $effective -Group $Group
}
