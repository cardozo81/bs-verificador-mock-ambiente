# Optional literal PSD1, following the existing local config.psd1 convention.
# Only numeric budgets; no roots, auto-export, execution, or persistent session.
function Get-BcComparatorLimits {
    param([string]$Path=(Join-Path $PSScriptRoot 'config.psd1'),[System.Collections.IDictionary]$Overrides=@{})
    $limits=@{MaxEntries=100000;MaxCaptureBytes=33554432;MaxLines=100000;MaxCells=4000000;MaxWorkers=4}
    $bounds=@{MaxEntries=1000000;MaxCaptureBytes=134217728;MaxLines=1000000;MaxCells=16000000;MaxWorkers=8;MaxEvidenceBytes=[long]8589934592}
    $config=@{}
    if(Test-Path -LiteralPath $Path){
        if(-not (Test-Path -LiteralPath $Path -PathType Leaf)){throw 'config.psd1 deve ser arquivo literal.'}
        $config=Import-PowerShellDataFile -LiteralPath $Path -ErrorAction Stop
        if($config -isnot [hashtable]){throw 'Configuracao deve ser tabela PSD1.'}
    }
    foreach($key in $config.Keys){
        if(-not $bounds.ContainsKey($key)){throw ('Configuracao desconhecida: '+$key)}
        $value=$config[$key]
        if(($value -isnot [int] -and $value -isnot [long]) -or $value -lt 1 -or $value -gt $bounds[$key]){throw ('Limite invalido: '+$key)}
        $limits[$key]=$value
    }
    foreach($key in $bounds.Keys){if($Overrides.Keys -contains $key){$limits[$key]=$Overrides[$key]}}
    $limits
}
