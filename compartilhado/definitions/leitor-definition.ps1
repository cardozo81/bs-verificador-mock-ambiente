# Structural reader, contract v1. No business rules.
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Copy-BcEntryToMemory {
    param([IO.Compression.ZipArchiveEntry]$Entry,[long]$MaxBytes)
    if($MaxBytes -lt 1){throw 'Positive byte limit required.'}
    if($Entry.Length -gt $MaxBytes){throw 'Entry exceeds byte limit.'}
    $source=$Entry.Open()
    $memory=$null
    try {
        $memory=New-Object IO.MemoryStream
        $buffer=New-Object byte[] 8192
        while(($read=$source.Read($buffer,0,$buffer.Length)) -gt 0){
            if($memory.Length+$read -gt $MaxBytes){throw 'Entry exceeds byte limit.'}
            $memory.Write($buffer,0,$read)
        }
        $memory.Position=0
        return ,$memory
    } catch {
        if($null -ne $memory){$memory.Dispose()}
        throw
    } finally {$source.Dispose()}
}
function Test-BcInternalPath {
    param([string]$InternalPath)
    return (-not [string]::IsNullOrWhiteSpace($InternalPath) -and $InternalPath -notmatch '(^[/\\]|\\|:|(?:^|/)\.\.?(?:/|$)|//|[\x00-\x1f])')
}
function Read-BcDefinitionXmlEntry {
    param([IO.Compression.ZipArchiveEntry]$Entry,[long]$MaxCharacters=33554432,[long]$MaxBytes=33554432)
    if ($MaxBytes -gt 0 -and $Entry.Length -gt $MaxBytes) { throw 'Entry exceeds byte limit.' }
    $stream=if($MaxBytes -gt 0){Copy-BcEntryToMemory -Entry $Entry -MaxBytes $MaxBytes}else{$Entry.Open()}
    try{return ,(Read-BcDefinitionXmlStream -Stream $stream -MaxCharacters $MaxCharacters)}finally{$stream.Dispose()}
}
# Shared secure XML parser; stream ownership remains with caller.
function Read-BcDefinitionXmlStream {
    param([Parameter(Mandatory)][IO.Stream]$Stream,[long]$MaxCharacters=33554432)
    $reader=$null
    try {
        $settings=New-Object Xml.XmlReaderSettings
        $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver=$null
        $settings.MaxCharactersInDocument=$MaxCharacters
        $reader=[Xml.XmlReader]::Create($Stream,$settings)
        $xml=New-Object Xml.XmlDocument
        $xml.XmlResolver=$null
        $xml.PreserveWhitespace=$true
        $xml.Load($reader)
        return ,$xml
    } finally {
        if ($null -ne $reader) { $reader.Dispose() }
    }
}
# Only callers with already captured bytes may use this entry point. No I/O.
function Read-BcDefinitionXmlBytes {
    param([Parameter(Mandatory)][AllowEmptyCollection()][byte[]]$Bytes,[long]$MaxCharacters=33554432,[long]$MaxBytes=33554432)
    if($MaxBytes -lt 1 -or $Bytes.LongLength -gt $MaxBytes){throw 'Entry exceeds byte limit.'}
    $stream=[IO.MemoryStream]::new($Bytes,$false)
    try{return ,(Read-BcDefinitionXmlStream -Stream $stream -MaxCharacters $MaxCharacters)}finally{$stream.Dispose()}
}
function Get-BcPackageEntry {
    param([IO.Compression.ZipArchive]$Archive,[string]$InternalPath)
    if(-not (Test-BcInternalPath $InternalPath) -or $InternalPath.EndsWith('/')){throw 'Invalid internal path.'}
    $matches=@($Archive.Entries | Where-Object { [string]::Equals($_.FullName,$InternalPath,[StringComparison]::OrdinalIgnoreCase) })
    if ($matches.Count -gt 1) { throw 'Ambiguous package entry.' }
    if ($matches.Count -eq 1 -and $matches[0].FullName -ceq $InternalPath) { return $matches[0] }
}
function Read-BcDefinitionPackage {
    param([Parameter(Mandatory)][string]$Path,[long]$MaxCharacters=33554432,[long]$MaxBytes=33554432,[IO.Compression.ZipArchive]$Archive,[switch]$AllowQualifiedProduct,[switch]$LegacyDiagnostics,[byte[]]$VerifiedMainBytes,[string]$VerifiedMainPath)
    $result=[ordered]@{
        contractVersion=1
        source=[ordered]@{fileName=[IO.Path]::GetFileName($Path);filePath=$Path}
        package=[ordered]@{entries=@();definitionEntry=$null}
        definition=[ordered]@{name=$null;modelType=$null;subModelType=$null;skyeEditorVersion=$null;lastChanged=$null;metadata=@()}
        document=$null
        diagnostics=[ordered]@{status='Failed';warnings=@();errors=@()}
    }
    $ownsArchive=$null -eq $Archive
    try {
        if($ownsArchive){$archive=[IO.Compression.ZipFile]::OpenRead($Path)}
        $result.package.entries=@(foreach($entry in $archive.Entries){
            [pscustomobject]@{path=$entry.FullName;length=$entry.Length;compressedLength=$entry.CompressedLength}
        })
        $seen=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach($entry in $archive.Entries){
            if(-not (Test-BcInternalPath $entry.FullName)){$result.diagnostics.warnings+='Anomalous internal path: '+$entry.FullName}
            if(-not $seen.Add($entry.FullName)){$result.diagnostics.warnings+='Ambiguous internal path: '+$entry.FullName}
        }
        $matches=@($archive.Entries | Where-Object { $_.FullName -match '^Definition_[^/\\]+\.xml$' })
        if($matches.Count -ne 1){if($LegacyDiagnostics){throw ('Esperada exatamente uma Definition_*.xml na raiz do ZIP; encontradas: {0}.' -f $matches.Count)};throw 'Expected exactly one root Definition_*.xml.'}
        if(-not (Test-BcInternalPath $matches[0].FullName)){throw 'Invalid main XML internal path.'}
        $result.package.definitionEntry=$matches[0].FullName
        if($PSBoundParameters.ContainsKey('VerifiedMainBytes') -or $PSBoundParameters.ContainsKey('VerifiedMainPath')){
            # Caller supplies bytes already verified against this immutable archive.
            # Legacy callers never enter this branch; exact path and length are required.
            if($ownsArchive -or $null -eq $VerifiedMainBytes -or
                -not [string]::Equals($VerifiedMainPath,$matches[0].FullName,[StringComparison]::Ordinal) -or
                $VerifiedMainBytes.LongLength -ne $matches[0].Length){throw 'Verified main XML identity or length mismatch.'}
            $xml=Read-BcDefinitionXmlBytes -Bytes $VerifiedMainBytes -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes
        }else{$xml=Read-BcDefinitionXmlEntry -Entry $matches[0] -MaxCharacters $MaxCharacters -MaxBytes $MaxBytes}
        $root=$xml.DocumentElement
        if($null -eq $root -or (-not $AllowQualifiedProduct -and $root.PSBase.Name -cne 'Product') -or ($AllowQualifiedProduct -and $root.LocalName -ne 'Product')){if($LegacyDiagnostics){throw 'A raiz da definicao XML nao e Product.'};throw 'Unrecognized root element.'}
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
        if($ownsArchive -and $null -ne $archive){$archive.Dispose()}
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
    if(-not (Test-BcInternalPath $InternalPath) -or $InternalPath.EndsWith('/')){throw 'Invalid internal path.'}
    $archive=[IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $entry=Get-BcPackageEntry -Archive $archive -InternalPath $InternalPath
        if($null -eq $entry){return $null}
        $memory=Copy-BcEntryToMemory -Entry $entry -MaxBytes $MaxBytes
        try {return ,($memory.ToArray())} finally {$memory.Dispose()}
    } finally {$archive.Dispose()}
}

# Generic literal reference lookup; semantic interpretation belongs to callers.
function Find-BcDefinitionReferences {
    param($Package,[Parameter(Mandatory)][string]$XPath,[Parameter(Mandatory)][AllowEmptyString()][string]$Value,[string]$AttributeName)
    $matches=@(foreach($node in (Get-BcDefinitionNodes -Package $Package -XPath $XPath)){
        if($AttributeName){
            if($node -isnot [Xml.XmlElement] -or -not $node.HasAttribute($AttributeName)){continue}
            $candidate=$node.GetAttribute($AttributeName)
        }else{$candidate=$node.InnerText}
        if([string]::Equals($candidate,$Value,[StringComparison]::Ordinal)){ $node }
    })
    $status=if($matches.Count -eq 0){'Missing'}elseif($matches.Count -eq 1){'Unique'}else{'Ambiguous'}
    [pscustomobject]@{status=$status;matches=$matches}
}

# Structural comment association, independent of the consumer's business policy.
. (Join-Path $PSScriptRoot 'comentarios.ps1')
