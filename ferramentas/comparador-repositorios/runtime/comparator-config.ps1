# Optional literal PSD1, following the existing local config.psd1 convention.
# Only numeric budgets; no roots, auto-export, execution, or persistent session.
# Shared validation for direct internal calls and the literal PSD1 resolver.
function Get-BcPackageLimitDefaults {
    @{MaxNestedZipDepth=3;MaxZipEntries=2000;MaxZipEntryBytes=67108864;MaxZipTotalBytes=268435456;MaxXmlBytes=67108864;MaxXmlCharacters=67108864;MaxHistoryXmlCharacters=67108864;MaxXmlNodes=250000;MaxHistoryRecords=50000;MaxPackageRows=400000}
}
function Get-BcPackageLimitBounds {
    @{MaxNestedZipDepth=6;MaxZipEntries=10000;MaxZipEntryBytes=268435456;MaxZipTotalBytes=1073741824;MaxXmlBytes=268435456;MaxXmlCharacters=134217728;MaxHistoryXmlCharacters=268435456;MaxXmlNodes=1000000;MaxHistoryRecords=100000;MaxPackageRows=1000000}
}
function Resolve-BcPackageLimits {
    param([System.Collections.IDictionary]$Overrides=@{})
    $effective=Get-BcPackageLimitDefaults;$bounds=Get-BcPackageLimitBounds
    foreach($key in $Overrides.Keys){
        if(-not $bounds.ContainsKey($key)){throw ('Limite de analise desconhecido: '+$key)}
        $value=$Overrides[$key]
        if(($value -isnot [int] -and $value -isnot [long]) -or $value -lt 1 -or $value -gt $bounds[$key]){throw ('Limite invalido: '+$key+' (maximo '+$bounds[$key]+')')}
        $effective[$key]=[int]$value
    }
    # Absence inherits the effective XML character budget, preserving old config behavior.
    if(-not $Overrides.Contains('MaxHistoryXmlCharacters')){$effective.MaxHistoryXmlCharacters=$effective.MaxXmlCharacters}
    if($effective.MaxZipEntryBytes -gt $effective.MaxZipTotalBytes){throw 'MaxZipEntryBytes nao pode exceder MaxZipTotalBytes.'}
    return $effective
}
function Get-BcComparatorLimits {
    param([string]$Path=(Join-Path $PSScriptRoot 'config.psd1'),[System.Collections.IDictionary]$Overrides=@{})
    $limits=@{MaxEntries=100000;MaxCaptureBytes=67108864;MaxLines=250000;MaxCells=8000000;MaxWorkers=4;SerializationMode='Coordinator';IsolationMode='InProcess'}
    $bounds=@{MaxEntries=1000000;MaxCaptureBytes=268435456;MaxLines=1000000;MaxCells=32000000;MaxWorkers=8;MaxEvidenceBytes=[long]8589934592;MaxExportBytes=[long]8589934592;MaxExportEntries=1000000}
    $packageBounds=Get-BcPackageLimitBounds
    foreach($key in $packageBounds.Keys){$bounds[$key]=$packageBounds[$key]}
    $config=@{}
    if(Test-Path -LiteralPath $Path){
        if(-not (Test-Path -LiteralPath $Path -PathType Leaf)){throw 'config.psd1 deve ser arquivo literal.'}
        $config=Import-PowerShellDataFile -LiteralPath $Path -ErrorAction Stop
        if($config -isnot [hashtable]){throw 'Configuracao deve ser tabela PSD1.'}
    }
    # Serialization placement is an execution policy, not an evidence transformation.
    if($config.ContainsKey('SerializationMode')){
        if($config.SerializationMode -isnot [string] -or $config.SerializationMode -cnotin @('Coordinator','Workers')){throw 'SerializationMode invalido: use Coordinator ou Workers.'}
        $limits.SerializationMode=$config.SerializationMode;$config.Remove('SerializationMode')
    }
    if($Overrides.Keys -contains 'SerializationMode'){
        if($Overrides.SerializationMode -isnot [string] -or $Overrides.SerializationMode -cnotin @('Coordinator','Workers')){throw 'SerializationMode invalido.'}
        $limits.SerializationMode=$Overrides.SerializationMode
    }
    if($config.ContainsKey('IsolationMode')){
        if($config.IsolationMode -isnot [string] -or $config.IsolationMode -cnotin @('InProcess','IsolatedZip','RetryZip')){throw 'IsolationMode invalido: use InProcess, IsolatedZip ou RetryZip.'}
        $limits.IsolationMode=$config.IsolationMode;$config.Remove('IsolationMode')
    }
    if($Overrides.Keys -contains 'IsolationMode'){
        if($Overrides.IsolationMode -isnot [string] -or $Overrides.IsolationMode -cnotin @('InProcess','IsolatedZip','RetryZip')){throw 'IsolationMode invalido.'}
        $limits.IsolationMode=$Overrides.IsolationMode
    }
    foreach($key in $config.Keys){
        if(-not $bounds.ContainsKey($key)){throw ('Configuracao desconhecida: '+$key)}
        $value=$config[$key]
        if(($value -isnot [int] -and $value -isnot [long]) -or $value -lt 1 -or $value -gt $bounds[$key]){throw ('Limite invalido: '+$key)}
        $limits[$key]=$value
    }
    foreach($key in $bounds.Keys){if($Overrides.Keys -contains $key){$limits[$key]=$Overrides[$key]}}
    $package=@{}
    foreach($key in $packageBounds.Keys){if($limits.ContainsKey($key)){$package[$key]=$limits[$key];$limits.Remove($key)}}
    $limits.PackageLimits=Resolve-BcPackageLimits $package
    $export=@{MaxUncompressedBytes=[long]1073741824;MaxEntries=100000}
    if($limits.ContainsKey('MaxExportBytes')){$export.MaxUncompressedBytes=[long]$limits.MaxExportBytes;$limits.Remove('MaxExportBytes')}
    if($limits.ContainsKey('MaxExportEntries')){$export.MaxEntries=[int]$limits.MaxExportEntries;$limits.Remove('MaxExportEntries')}
    $limits.ExportLimits=$export
    $limits
}
