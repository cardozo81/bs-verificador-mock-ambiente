# Structural reader, contract v1. No business rules.
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Read-BcDefinitionXmlEntry {
    param([IO.Compression.ZipArchiveEntry]$Entry,[long]$MaxCharacters=33554432,[long]$MaxBytes=33554432)
    if ($MaxBytes -gt 0 -and $Entry.Length -gt $MaxBytes) { throw 'Entry exceeds byte limit.' }
    $stream=$Entry.Open()
    $reader=$null
    try {
        $settings=New-Object Xml.XmlReaderSettings
        $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver=$null
        $settings.MaxCharactersInDocument=$MaxCharacters
        $reader=[Xml.XmlReader]::Create($stream,$settings)
        $xml=New-Object Xml.XmlDocument
        $xml.XmlResolver=$null
        $xml.PreserveWhitespace=$true
        $xml.Load($reader)
        return ,$xml
    } finally {
        if ($null -ne $reader) { $reader.Dispose() }
        $stream.Dispose()
    }
}
function Get-BcPackageEntry {
    param([IO.Compression.ZipArchive]$Archive,[string]$InternalPath)
    $matches=@($Archive.Entries | Where-Object { $_.FullName -ieq $InternalPath })
    if ($matches.Count -gt 1) { throw 'Ambiguous package entry.' }
    if ($matches.Count -eq 1 -and $matches[0].FullName -ceq $InternalPath) { return $matches[0] }
}
function Read-BcDefinitionPackage {
    param([Parameter(Mandatory)][string]$Path,[long]$MaxCharacters=33554432,[long]$MaxBytes=33554432)
    $result=[ordered]@{
        contractVersion=1
        source=[ordered]@{fileName=[IO.Path]::GetFileName($Path);filePath=$Path}
        package=[ordered]@{entries=@();definitionEntry=$null}
        definition=[ordered]@{name=$null;modelType=$null;subModelType=$null;skyeEditorVersion=$null;lastChanged=$null;metadata=@()}
        document=$null
        diagnostics=[ordered]@{status='Failed';warnings=@();errors=@()}
    }
    $archive=$null
    try {
        $archive=[IO.Compression.ZipFile]::OpenRead($Path)
        $result.package.entries=@(foreach($entry in $archive.Entries){
            [pscustomobject]@{path=$entry.FullName;length=$entry.Length;compressedLength=$entry.CompressedLength}
        })
        $matches=@($archive.Entries | Where-Object { $_.FullName -match '^Definition_[^/\\]+\.xml$' })
        if($matches.Count -ne 1){throw 'Expected exactly one root Definition_*.xml.'}
        $result.package.definitionEntry=$matches[0].FullName
        $xml=Read-BcDefinitionXmlEntry -Entry $matches[0] -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes
        $root=$xml.DocumentElement
        if($null -eq $root -or $root.PSBase.Name -cne 'Product'){throw 'Unrecognized root element.'}
        $result.document=$xml
        foreach($key in @('name','modelType','subModelType','skyeEditorVersion','lastChanged')){
            if($root.HasAttribute($key)){$result.definition[$key]=$root.GetAttribute($key)}
        }
        $result.definition.metadata=@(foreach($a in $root.Attributes){
            [pscustomobject]@{name=$a.Name;namespaceUri=$a.NamespaceURI;value=$a.Value}
        })
        foreach($key in @('name','modelType')){
            if([string]::IsNullOrWhiteSpace($result.definition[$key])){$result.diagnostics.warnings+= "Missing or empty Product/@$key"}
        }
        $result.diagnostics.status='Read'
    } catch {
        $result.diagnostics.errors+= $_.Exception.Message
    } finally {
        if($null -ne $archive){$archive.Dispose()}
    }
    return $result
}
function Get-BcDefinitionNodes {
    param($Package,[Parameter(Mandatory)][string]$XPath)
    if($null -eq $Package.document){throw 'Definition XML unavailable.'}
    $Package.document.SelectNodes($XPath)
}
function Read-BcComplementaryBytes {
    param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][string]$InternalPath,[ValidateRange(1,33554432)][int]$MaxBytes=33554432)
    if($InternalPath -match '(^[/\\]|\\|:|(?:^|/)\.\.?(?:/|$)|/$)'){throw 'Invalid internal path.'}
    $archive=[IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $entry=Get-BcPackageEntry -Archive $archive -InternalPath $InternalPath
        if($null -eq $entry){return $null}
        if($entry.Length -gt $MaxBytes){throw 'Entry exceeds byte limit.'}
        $stream=$entry.Open()
        $memory=New-Object IO.MemoryStream
        try {
            $buffer=New-Object byte[] 8192
            while(($read=$stream.Read($buffer,0,$buffer.Length)) -gt 0){
                if($memory.Length+$read -gt $MaxBytes){throw 'Entry exceeds byte limit.'}
                $memory.Write($buffer,0,$read)
            }
            return ,($memory.ToArray())
        } finally {$memory.Dispose();$stream.Dispose()}
    } finally {$archive.Dispose()}
}
