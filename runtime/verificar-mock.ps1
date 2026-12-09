[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$scriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $scriptDirectory 'config.json'
$runStartedAt = [DateTimeOffset]::Now
$runTimer = [System.Diagnostics.Stopwatch]::StartNew()

function Get-HtmlEncoded {
    param([AllowNull()][object]$Value)

    if ($null -eq $Value) {
        return ''
    }

    return [System.Net.WebUtility]::HtmlEncode([string]$Value)
}

function Get-ServiceTextHtml {
    param(
        [AllowNull()][string]$ServiceText,
        [bool]$HighlightEmptyRawValue
    )

    if ($null -eq $ServiceText -or -not $HighlightEmptyRawValue) {
        return Get-HtmlEncoded $ServiceText
    }

    $quote = [string][char]39
    $patternText = '(?<prefix>->rawValue==)' + $quote +
        '(?<value>[^' + $quote + ']*)' + $quote
    $emptyRawValueMatches = [System.Text.RegularExpressions.Regex]::Matches(
        $ServiceText,
        $patternText,
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor
            [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
    )
    if ($emptyRawValueMatches.Count -eq 0) {
        return Get-HtmlEncoded $ServiceText
    }

    $builder = New-Object System.Text.StringBuilder
    $position = 0
    foreach ($match in $emptyRawValueMatches) {
        [void]$builder.Append((Get-HtmlEncoded $ServiceText.Substring(
            $position,
            $match.Index - $position
        )))
        [void]$builder.Append((Get-HtmlEncoded $match.Groups['prefix'].Value))
        $rawValue = $match.Groups['value'].Value
        $visibleRawValue = ConvertTo-VisibleWhitespace -Value $rawValue
        if ([string]::IsNullOrEmpty($rawValue)) {
            $visibleRawValue = '[EMPTY]'
        }
        if ([string]::Equals($rawValue, $visibleRawValue, [System.StringComparison]::Ordinal)) {
            [void]$builder.Append((Get-HtmlEncoded (
                $quote + $match.Groups['value'].Value + $quote
            )))
        }
        else {
            [void]$builder.Append('&#39;<mark class="invalid-value-highlight">')
            [void]$builder.Append((Get-HtmlEncoded $visibleRawValue))
            [void]$builder.Append('</mark>&#39;')
        }
        $position = $match.Index + $match.Length
    }

    [void]$builder.Append((Get-HtmlEncoded $ServiceText.Substring($position)))
    return $builder.ToString()
}

function Test-NonNegativeNumber {
    param([AllowNull()][string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return $false
    }

    if (-not [System.Text.RegularExpressions.Regex]::IsMatch(
            $Value,
            '^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$',
            [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
        )) {
        return $false
    }

    $number = 0.0
    $parsed = [double]::TryParse(
        $Value,
        [System.Globalization.NumberStyles]::Float,
        [System.Globalization.CultureInfo]::InvariantCulture,
        [ref]$number
    )
    return $parsed -and $number -ge 0
}

function Test-ValidMockDefaultValue {
    param([AllowNull()][string]$Value)

    return ($Value -ceq 'ALL') -or (Test-NonNegativeNumber -Value $Value)
}

function Get-DefaultValueExplanation {
    param(
        [AllowNull()][string]$Value,
        [bool]$ContainsWhitespace,
        [string]$VisibleValue
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    if ($Value -ceq 'ALL') {
        return 'Ativo para todos os mocks.'
    }

    if ($ContainsWhitespace) {
        return 'Default value inválido para ativar mock: contém espaços em branco (' +
            $VisibleValue + '). Use ALL (maiúsculo) ou um número >= 0.'
    }

    if (Test-NonNegativeNumber -Value $Value) {
        return 'Ativo quando o atributo tiver o valor ' + $Value + '.'
    }

    if ([string]::Equals($Value, 'ALL', [System.StringComparison]::OrdinalIgnoreCase)) {
        return "Default value inválido: use 'ALL' em maiúsculas."
    }

    $number = 0.0
    $parsedNumber = [double]::TryParse(
        $Value,
        [System.Globalization.NumberStyles]::Float,
        [System.Globalization.CultureInfo]::InvariantCulture,
        [ref]$number
    )
    if ($parsedNumber -and $number -lt 0) {
        return 'Default value inválido para ativar mock: número negativo. Use ALL (maiúsculo) ou um número >= 0.'
    }

    return 'Default value inválido para ativar mock: use ALL (maiúsculo) ou um número >= 0.'
}

function Get-HttpInvokerCriticalConfigurationReasons {
    param(
        [string]$ServiceText,
        [string]$ProductName,
        [string]$AttributeName
    )

    $reasons = New-Object 'System.Collections.Generic.List[string]'
    $quote = [string][char]39
    $attributeReference = '(?i:' + [System.Text.RegularExpressions.Regex]::Escape($ProductName) +
        ')\.(?i:' + [System.Text.RegularExpressions.Regex]::Escape($AttributeName) +
        ')->rawValue'
    $patternText = '^%if\(\s*' + $attributeReference + '==' + $quote +
        '(?<condition1>[^' + $quote + ']*)' + $quote + '\s+OR\s+' +
        $attributeReference + '==' + $quote + '(?<condition2>[^' + $quote + ']*)' +
        $quote + '\s*,\s*' + $quote +
        'http://localhost:8443/apis/(?<mockEndpoint>[^' + $quote + ']+)' +
        $quote + '\s*,\s*' + $quote +
        '%\{SkyeConfigurationProperty\[' + $quote + 'Basic' + $quote + '\]\}' +
        '%\{SkyeConfigurationProperty\[' + $quote + '(?<configurationProperty>[^' +
        $quote + ']+)' + $quote + '\]\}' + $quote + '\s*\)$'
    $match = [System.Text.RegularExpressions.Regex]::Match(
        $ServiceText,
        $patternText,
        [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
    )

    if (-not $match.Success) {
        $reasons.Add('O service não segue a sintaxe obrigatória.')
    }
    else {
        $conditionValues = @(
            $match.Groups['condition1'].Value
            $match.Groups['condition2'].Value
        )
        $allCount = 0
        $validNumberCount = 0
        foreach ($condition in $conditionValues) {
            if ($condition -ceq 'ALL') {
                $allCount++
                continue
            }

            if (Test-NonNegativeNumber -Value $condition) {
                $validNumberCount++
            }
        }

        if ($allCount -ne 1 -or $validNumberCount -ne 1) {
            $reasons.Add("As condições devem comparar 'ALL' (em maiúsculas) e um número maior ou igual a 0.")
        }

        $mockEndpoint = $match.Groups['mockEndpoint'].Value
        if ($mockEndpoint.IndexOf('mock', [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
            $reasons.Add("O endpoint local após /apis/ deve conter 'mock'.")
        }
    }

    return $reasons.ToArray()
}

function Format-DateTimeOffset {
    param([AllowNull()][object]$Value)

    if ($null -eq $Value) {
        return '-'
    }

    return ([DateTimeOffset]$Value).ToString(
        'yyyy-MM-dd HH:mm:ss.fff zzz',
        [System.Globalization.CultureInfo]::InvariantCulture
    )
}

function Format-DirectoryDateTime {
    param([DateTimeOffset]$Value)

    return $Value.ToString(
        'dd/MM/yyyy HH:mm:ss',
        [System.Globalization.CultureInfo]::InvariantCulture
    )
}

function Format-Duration {
    param([TimeSpan]$Duration)

    return $Duration.ToString('d\.hh\:mm\:ss\.fff')
}

function ConvertTo-VisibleWhitespace {
    param([AllowNull()][string]$Value)

    if ($null -eq $Value) {
        return ''
    }

    $builder = New-Object System.Text.StringBuilder
    $index = 0
    while ($index -lt $Value.Length) {
        $character = $Value[$index]
        $characterLength = 1
        $codePoint = [int]$character
        if ([char]::IsHighSurrogate($character) -and
            $index + 1 -lt $Value.Length -and
            [char]::IsLowSurrogate($Value[$index + 1])) {
            $codePoint = [char]::ConvertToUtf32($Value, $index)
            $characterLength = 2
        }

        if ($codePoint -eq 32) {
            [void]$builder.Append('[SPACE]')
        }
        elseif ($codePoint -eq 9 -or $codePoint -eq 10 -or
            $codePoint -eq 13 -or $codePoint -eq 0x034F -or
            ($codePoint -ge 0xFE00 -and $codePoint -le 0xFE0F) -or
            ($codePoint -ge 0xE0100 -and $codePoint -le 0xE01EF)) {
            [void]$builder.Append(('[U+{0:X4}]' -f $codePoint))
        }
        else {
            $category = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($Value, $index)
            $isNonVisual = [char]::IsWhiteSpace($character) -or
                $category -eq [System.Globalization.UnicodeCategory]::Control -or
                $category -eq [System.Globalization.UnicodeCategory]::Format -or
                $category -eq [System.Globalization.UnicodeCategory]::LineSeparator -or
                $category -eq [System.Globalization.UnicodeCategory]::ParagraphSeparator -or
                $category -eq [System.Globalization.UnicodeCategory]::OtherNotAssigned -or
                $category -eq [System.Globalization.UnicodeCategory]::Surrogate
            if ($isNonVisual) {
                [void]$builder.Append(('[U+{0:X4}]' -f $codePoint))
            }
            else {
                [void]$builder.Append($Value.Substring($index, $characterLength))
            }
        }
        $index += $characterLength
    }

    return $builder.ToString()
}

function Read-ZipXmlEntry {
    param([System.IO.Compression.ZipArchiveEntry]$Entry)

    $stream = $Entry.Open()
    $xmlReader = $null
    try {
        $settings = New-Object System.Xml.XmlReaderSettings
        $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver = $null
        $settings.CloseInput = $true

        $xmlReader = [System.Xml.XmlReader]::Create($stream, $settings)
        $document = New-Object System.Xml.XmlDocument
        $document.XmlResolver = $null
        $document.PreserveWhitespace = $true
        $document.Load($xmlReader)
        return $document
    }
    finally {
        if ($null -ne $xmlReader) {
            $xmlReader.Dispose()
        }
        else {
            $stream.Dispose()
        }
    }
}

function Get-DefaultValueFromAttribute {
    param(
        [System.Xml.XmlNode]$AttributeNode,
        [System.Xml.XmlDocument]$DefinitionDocument
    )

    $explicitValues = $AttributeNode.SelectNodes("./*[local-name()='DefaultValue']")
    if ($explicitValues.Count -gt 1) {
        throw 'O atributo contem mais de um elemento DefaultValue.'
    }
    if ($explicitValues.Count -eq 1) {
        return [string]$explicitValues.Item(0).InnerText
    }

    $relations = $AttributeNode.SelectNodes("./*[local-name()='DefinitionValueRelation']")
    if ($relations.Count -eq 0) {
        return ''
    }

    $resolvedValues = New-Object 'System.Collections.Generic.List[string]'
    foreach ($relation in $relations) {
        $uuidNode = $relation.SelectSingleNode("./*[local-name()='DefinitionValueUUID']")
        if ($null -eq $uuidNode -or [string]::IsNullOrEmpty($uuidNode.InnerText)) {
            throw 'Uma DefinitionValueRelation nao possui DefinitionValueUUID.'
        }

        $matches = New-Object 'System.Collections.Generic.List[System.Xml.XmlNode]'
        foreach ($productValue in $DefinitionDocument.SelectNodes("//*[local-name()='ProductValue']")) {
            $productValueUuid = $productValue.SelectSingleNode("./*[local-name()='UUID']")
            if ($null -ne $productValueUuid -and
                [StringComparer]::Ordinal.Equals($productValueUuid.InnerText, $uuidNode.InnerText)) {
                $matches.Add($productValue)
            }
        }

        if ($matches.Count -ne 1) {
            throw ("A referencia de valor '{0}' foi resolvida para {1} ProductValue(s)." -f
                $uuidNode.InnerText, $matches.Count)
        }

        $valueNode = $matches[0].SelectSingleNode("./*[local-name()='Value']")
        if ($null -eq $valueNode) {
            throw ("O ProductValue '{0}' nao contem elemento Value." -f $uuidNode.InnerText)
        }

        $resolvedValues.Add([string]$valueNode.InnerText)
    }

    $firstValue = $resolvedValues[0]
    foreach ($resolvedValue in $resolvedValues) {
        if (-not [StringComparer]::Ordinal.Equals($firstValue, $resolvedValue)) {
            throw 'As referencias do atributo apontam para valores padrao diferentes.'
        }
    }

    return $firstValue
}

function Get-HistoryAudit {
    param(
        [System.IO.Compression.ZipArchive]$Archive,
        [string]$AttributeName,
        [string]$ProductName,
        [string]$CurrentValue
    )

    $historyEntry = $Archive.GetEntry('Editor/History.log')
    if ($null -eq $historyEntry) {
        return [pscustomobject]@{
            User = ''
            Timestamp = ''
            Status = 'Historico ausente'
            Mismatch = $false
        }
    }

    $historyDocument = Read-ZipXmlEntry -Entry $historyEntry
    $candidateChanges = New-Object 'System.Collections.Generic.List[object]'
    $nameComparer = [StringComparer]::OrdinalIgnoreCase

    foreach ($entry in $historyDocument.SelectNodes("//*[local-name()='Entry']")) {
        if (-not [StringComparer]::Ordinal.Equals($entry.GetAttribute('Prop'), 'DefaultValue')) {
            continue
        }

        $node = $entry.SelectSingleNode("./*[local-name()='Node']")
        if ($null -eq $node -or -not $nameComparer.Equals($node.GetAttribute('Name'), $AttributeName)) {
            continue
        }
        if (-not [StringComparer]::Ordinal.Equals($node.GetAttribute('Type'), 'Attribute')) {
            continue
        }

        $parent = $node.SelectSingleNode("./*[local-name()='Parent']")
        if ($null -eq $parent -or
            -not [StringComparer]::Ordinal.Equals($parent.GetAttribute('Name'), $ProductName)) {
            continue
        }

        $timestampText = $entry.GetAttribute('Timestamp')
        try {
            $timestamp = [DateTimeOffset]::Parse(
                $timestampText,
                [System.Globalization.CultureInfo]::InvariantCulture,
                [System.Globalization.DateTimeStyles]::RoundtripKind
            )
        }
        catch {
            continue
        }

        $candidateChanges.Add([pscustomobject]@{
            Timestamp = $timestamp
            TimestampText = $timestampText
            User = $entry.GetAttribute('User')
            NewValue = $entry.GetAttribute('NewStr')
        })
    }

    if ($candidateChanges.Count -eq 0) {
        return [pscustomobject]@{
            User = ''
            Timestamp = ''
            Status = 'Alteracao de DefaultValue nao encontrada'
            Mismatch = $false
        }
    }

    $latestChange = $candidateChanges |
        Sort-Object -Property Timestamp -Descending |
        Select-Object -First 1
    $mismatch = -not [StringComparer]::Ordinal.Equals(
        [string]$latestChange.NewValue,
        $CurrentValue
    )

    $status = 'Historico consultado'
    if ($mismatch) {
        $status = 'Divergencia: historico diferente da definicao atual'
    }

    return [pscustomobject]@{
        User = [string]$latestChange.User
        Timestamp = [string]$latestChange.TimestampText
        Status = $status
        Mismatch = $mismatch
    }
}

function Get-HttpInvokers {
    param(
        [System.Xml.XmlDocument]$DefinitionDocument,
        [System.Xml.XmlNode]$ProductRoot,
        [string]$ProductName,
        [string]$AttributeName
    )

    $patternText = '(?<![\p{L}\p{N}_])' +
        [System.Text.RegularExpressions.Regex]::Escape($ProductName) + '\.' +
        [System.Text.RegularExpressions.Regex]::Escape($AttributeName) + '(?=->)'
    $regexOptions = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    $regexOptions = $regexOptions -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
    $referencePattern = [System.Text.RegularExpressions.Regex]::new($patternText, $regexOptions)
    $propertyNameComparer = [StringComparer]::OrdinalIgnoreCase
    $httpInvokers = New-Object 'System.Collections.Generic.List[object]'

    foreach ($attributeNode in $DefinitionDocument.SelectNodes("//*[local-name()='ProductPolicyAttribute']")) {
        if (-not [StringComparer]::OrdinalIgnoreCase.Equals(
            $attributeNode.GetAttribute('type'),
            'ServiceDelegate'
        )) {
            continue
        }

        $delegateType = ''
        $serviceText = ''
        $servicePropertyFound = $false
        foreach ($backendInfo in $attributeNode.SelectNodes("./*[local-name()='ProductBackendInfo']")) {
            $infoNode = $backendInfo.SelectSingleNode("./*[local-name()='Info']")
            $infoValue = ''
            if ($null -ne $infoNode) {
                $infoValue = [string]$infoNode.InnerText
            }

            if ($propertyNameComparer.Equals($backendInfo.GetAttribute('name'), 'Skye.ServiceDelegate')) {
                $delegateType = $infoValue
            }
            elseif ($propertyNameComparer.Equals($backendInfo.GetAttribute('name'), 'Skye.httpInvoker.url')) {
                $servicePropertyFound = $true
                $serviceText = $infoValue
            }
        }

        if (-not [StringComparer]::OrdinalIgnoreCase.Equals(
            $delegateType,
            'HTTPInvokerServiceDelegate'
        )) {
            continue
        }

        $brickName = ''
        $ancestor = $attributeNode.ParentNode
        while ($null -ne $ancestor -and $ancestor -ne $ProductRoot) {
            if ($ancestor.LocalName -eq 'ProductBrick') {
                $brickName = $ancestor.GetAttribute('name')
                break
            }
            $ancestor = $ancestor.ParentNode
        }

        $relatedToAttribute = $referencePattern.IsMatch($serviceText)
        $startsWithLocalhost = [System.Text.RegularExpressions.Regex]::IsMatch(
            $serviceText,
            '^https?://localhost(?::\d+)?(?:[/?#]|$)',
            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor
                [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
        )
        $serviceContainsMock = $serviceText.IndexOf(
            'mock',
            [System.StringComparison]::OrdinalIgnoreCase
        ) -ge 0
        $directMockConfigurationError = $startsWithLocalhost -and
            $serviceContainsMock
        $criticalReasons = @()
        if ($relatedToAttribute) {
            $criticalReasons += @(
                Get-HttpInvokerCriticalConfigurationReasons `
                    -ServiceText $serviceText `
                    -ProductName $ProductName `
                    -AttributeName $AttributeName
            )
        }
        if ($directMockConfigurationError) {
            $criticalReasons += 'Service inicia com localhost e contém "mock", indicando mock direto sem roteamento pelo attributeName.'
        }
        $directEndpointCompliant = $startsWithLocalhost -and
            -not $serviceContainsMock -and
            $criticalReasons.Count -eq 0

        $httpInvokers.Add([pscustomobject]@{
            Id = $attributeNode.GetAttribute('name')
            BrickName = $brickName
            ServiceProperty = 'Skye.httpInvoker.url'
            ServicePropertyFound = $servicePropertyFound
            ServiceText = $serviceText
            RelatedToAttribute = $relatedToAttribute
            DirectMockConfigurationError = $directMockConfigurationError
            DirectEndpointCompliant = $directEndpointCompliant
            CriticalConfigurationError = ($criticalReasons.Count -gt 0)
            CriticalConfigurationReasons = $criticalReasons
        })
    }

    return $httpInvokers.ToArray()
}

function New-ZipResult {
    param([string]$ZipPath)

    return [pscustomobject]@{
        ZipPath = $ZipPath
        DefinitionName = [System.IO.Path]::GetFileNameWithoutExtension($ZipPath)
        DefinitionRead = $false
        AttributeFound = $false
        DefaultValue = ''
        IsActive = $false
        ContainsWhitespace = $false
        VisibleValue = ''
        Status = 'Nao analisado'
        Error = ''
        AttributeLocationErrors = @()
        HistoryUser = ''
        HistoryTimestamp = ''
        HistoryStatus = 'Nao consultado'
        HistoryMismatch = $false
        HttpInvokers = @()
    }
}

function Get-AttributeLocationErrors {
    param(
        [System.Xml.XmlDocument]$DefinitionDocument,
        [System.Xml.XmlNode]$ProductRoot,
        [string]$ProductName,
        [string]$AttributeName
    )

    $errors = New-Object 'System.Collections.Generic.List[object]'
    foreach ($attributeNode in $DefinitionDocument.SelectNodes("//*[local-name()='ProductPolicyAttribute']")) {
        if (-not [StringComparer]::OrdinalIgnoreCase.Equals(
            $attributeNode.GetAttribute('name'),
            $AttributeName
        )) {
            continue
        }

        $ancestor = $attributeNode.ParentNode
        while ($null -ne $ancestor -and $ancestor -ne $ProductRoot) {
            if ($ancestor.LocalName -eq 'ProductBrick') {
                $brickName = $ancestor.GetAttribute('name')
                $errors.Add([pscustomobject]@{
                    BrickName = $brickName
                    Message = ("O atributo '{0}' foi encontrado na brick '{1}'. Ele só pode existir na brick root '{2}'." -f
                        $AttributeName, $brickName, $ProductName)
                })
                break
            }
            $ancestor = $ancestor.ParentNode
        }
    }

    return $errors.ToArray()
}

function Get-ZipAnalysis {
    param(
        [System.IO.FileInfo]$ZipFile,
        [string]$AttributeName
    )

    $result = New-ZipResult -ZipPath $ZipFile.FullName
    $archive = $null
    try {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($ZipFile.FullName)
        $definitionEntries = @(
            $archive.Entries | Where-Object {
                $_.FullName -match '^Definition_[^/\\]+\.xml$'
            }
        )

        if ($definitionEntries.Count -ne 1) {
            throw ("Esperada exatamente uma Definition_*.xml na raiz do ZIP; encontradas: {0}." -f
                $definitionEntries.Count)
        }

        $definitionDocument = Read-ZipXmlEntry -Entry $definitionEntries[0]
        $root = $definitionDocument.DocumentElement
        if ($null -eq $root -or $root.LocalName -ne 'Product') {
            throw 'A raiz da definicao XML nao e Product.'
        }

        $productName = $root.GetAttribute('name')
        if (-not [StringComparer]::Ordinal.Equals($productName, $result.DefinitionName)) {
            throw ("Nome da raiz '{0}' nao corresponde ao ZIP '{1}'." -f
                $productName, $result.DefinitionName)
        }

        $result.DefinitionRead = $true
        $result.AttributeLocationErrors = @(
            Get-AttributeLocationErrors `
                -DefinitionDocument $definitionDocument `
                -ProductRoot $root `
                -ProductName $productName `
                -AttributeName $AttributeName
        )
        $result.HttpInvokers = @(
            Get-HttpInvokers `
                -DefinitionDocument $definitionDocument `
                -ProductRoot $root `
                -ProductName $productName `
                -AttributeName $AttributeName
        )
        $nameComparer = [StringComparer]::OrdinalIgnoreCase
        $matches = New-Object 'System.Collections.Generic.List[System.Xml.XmlNode]'
        foreach ($child in $root.ChildNodes) {
            if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element -and
                $child.LocalName -eq 'ProductPolicyAttribute' -and
                $nameComparer.Equals($child.GetAttribute('name'), $AttributeName)) {
                $matches.Add($child)
            }
        }

        if ($matches.Count -eq 0) {
            $result.Status = 'Sem atributo'
            return $result
        }
        if ($matches.Count -gt 1) {
            throw ("Encontrados {0} atributos correspondentes na raiz do produto." -f $matches.Count)
        }

        $result.AttributeFound = $true
        $result.DefaultValue = Get-DefaultValueFromAttribute `
            -AttributeNode $matches[0] `
            -DefinitionDocument $definitionDocument
        $result.IsActive = ($result.DefaultValue.Length -gt 0)
        $result.ContainsWhitespace = $false
        foreach ($character in $result.DefaultValue.ToCharArray()) {
            if ([char]::IsWhiteSpace($character)) {
                $result.ContainsWhitespace = $true
                break
            }
        }
        $result.VisibleValue = ConvertTo-VisibleWhitespace -Value $result.DefaultValue

        if ($result.IsActive) {
            $result.Status = 'Mock ativo'
            try {
                $audit = Get-HistoryAudit `
                    -Archive $archive `
                    -AttributeName $AttributeName `
                    -ProductName $productName `
                    -CurrentValue $result.DefaultValue
                $result.HistoryUser = $audit.User
                $result.HistoryTimestamp = $audit.Timestamp
                $result.HistoryStatus = $audit.Status
                $result.HistoryMismatch = $audit.Mismatch
            }
            catch {
                $result.HistoryStatus = 'Erro ao consultar historico: ' + $_.Exception.Message
            }
        }
        else {
            $result.Status = 'Mock inativo'
            $result.HistoryStatus = 'Nao consultado: valor vazio'
        }
    }
    catch {
        $result.Error = $_.Exception.Message
        $result.Status = 'Erro de leitura'
    }
    finally {
        if ($null -ne $archive) {
            $archive.Dispose()
        }
    }

    return $result
}

function Get-ResultCounts {
    param([object[]]$Results)

    $read = @($Results | Where-Object { $_.DefinitionRead }).Count
    $withoutAttribute = @($Results | Where-Object {
        $_.DefinitionRead -and -not $_.AttributeFound -and
        [string]::IsNullOrEmpty($_.Error)
    }).Count
    $withAttribute = @($Results | Where-Object {
        $_.DefinitionRead -and $_.AttributeFound
    }).Count
    $active = @($Results | Where-Object {
        $_.DefinitionRead -and $_.AttributeFound -and $_.IsActive -and
        [string]::IsNullOrEmpty($_.Error)
    }).Count
    $inactive = @($Results | Where-Object {
        $_.DefinitionRead -and $_.AttributeFound -and -not $_.IsActive -and
        [string]::IsNullOrEmpty($_.Error)
    }).Count
    $errors = @($Results | Where-Object {
        -not $_.DefinitionRead -or -not [string]::IsNullOrEmpty($_.Error)
    }).Count
    $historyWarnings = @($Results | Where-Object {
        $_.HistoryMismatch -or $_.HistoryStatus -like 'Erro ao consultar historico:*'
    }).Count
    $httpInvokers = New-Object 'System.Collections.Generic.List[object]'
    foreach ($result in $Results) {
        foreach ($httpInvoker in $result.HttpInvokers) {
            $httpInvokers.Add($httpInvoker)
        }
    }
    $httpInvokerRelated = @($httpInvokers | Where-Object { $_.RelatedToAttribute }).Count
    $httpInvokerUnrelated = @($httpInvokers | Where-Object { -not $_.RelatedToAttribute }).Count
    $httpInvokerDirectMockErrors = @(
        $httpInvokers | Where-Object { $_.DirectMockConfigurationError }
    ).Count
    $httpInvokerDirectEndpointCompliant = @(
        $httpInvokers | Where-Object { $_.DirectEndpointCompliant }
    ).Count
    $httpInvokerCriticalConfigurationErrors = @(
        $httpInvokers | Where-Object { $_.CriticalConfigurationError }
    ).Count
    $attributeLocationsOutsideRoot = 0
    foreach ($result in $Results) {
        $attributeLocationsOutsideRoot += $result.AttributeLocationErrors.Count
    }

    return [pscustomobject]@{
        ZipFiles = $Results.Count
        DefinitionsRead = $read
        WithoutAttribute = $withoutAttribute
        WithAttribute = $withAttribute
        Active = $active
        Inactive = $inactive
        Errors = $errors
        HistoryWarnings = $historyWarnings
        HttpInvokers = $httpInvokers.Count
        HttpInvokersRelated = $httpInvokerRelated
        HttpInvokersUnrelated = $httpInvokerUnrelated
        HttpInvokerDirectMockErrors = $httpInvokerDirectMockErrors
        HttpInvokerDirectEndpointCompliant = $httpInvokerDirectEndpointCompliant
        HttpInvokerCriticalConfigurationErrors = $httpInvokerCriticalConfigurationErrors
        AttributeLocationsOutsideRoot = $attributeLocationsOutsideRoot
    }
}

function Get-StatusText {
    param([object]$Result)

    if (-not $Result.DefinitionRead -or -not [string]::IsNullOrEmpty($Result.Error)) {
        return 'Erro de leitura'
    }
    return [string]$Result.Status
}

function New-HtmlReport {
    param(
        [string]$EnvironmentName,
        [string]$AttributeName,
        [object[]]$FolderResults,
        [string[]]$ConfigurationWarnings,
        [DateTimeOffset]$StartedAt,
        [DateTimeOffset]$FinishedAt,
        [TimeSpan]$Elapsed
    )

    $allResults = New-Object 'System.Collections.Generic.List[object]'
    foreach ($folder in $FolderResults) {
        foreach ($result in $folder.Results) {
            $allResults.Add($result)
        }
    }
    $totalCounts = Get-ResultCounts -Results $allResults.ToArray()
    $directoryErrorCount = @(
        $FolderResults | Where-Object { -not [string]::IsNullOrEmpty($_.Error) }
    ).Count
    $activeSummaryClass = ''
    if ($totalCounts.Active -gt 0) {
        $activeSummaryClass = ' class="critical-row"'
    }
    $builder = New-Object System.Text.StringBuilder

    [void]$builder.AppendLine('<!doctype html>')
    [void]$builder.AppendLine('<html lang="pt-BR"><head><meta charset="utf-8">')
    [void]$builder.AppendLine('<title>Relat&oacute;rio de mock por ambiente</title>')
    [void]$builder.AppendLine('<style>')
    [void]$builder.AppendLine('body{font-family:Segoe UI,Arial,sans-serif;font-size:14px;margin:24px;color:#222}')
    [void]$builder.AppendLine('h1,h2,h3{color:#163b65}table{border-collapse:collapse;width:100%;margin:12px 0 24px;background:#fff}')
    [void]$builder.AppendLine('th,td{border:1px solid #bbb;padding:7px;text-align:left;vertical-align:top;color:#163b65}')
    [void]$builder.AppendLine('th{background:#e8eef5}td{background:#fff}details{border:1px solid #bbb;margin:8px 0;padding:8px}')
    [void]$builder.AppendLine('summary{cursor:pointer;font-weight:600}.directory-summary{color:#163b65;font-size:16px}.active,.direct-mock-critical{border-left:5px solid #c00000;background:#fff3f3}')
    [void]$builder.AppendLine('.inactive{border-left:5px solid #999}.error{border-left:5px solid #d97706}')
    [void]$builder.AppendLine('code,pre{font-family:Consolas,monospace;white-space:pre-wrap;overflow-wrap:anywhere}')
    [void]$builder.AppendLine('.muted{color:#555}.warning{color:#8a4b00}.error-text,.critical-row{color:#c00000}')
    [void]$builder.AppendLine('.critical-row{font-weight:600}.active-number{color:#c00000;font-weight:700}')
    [void]$builder.AppendLine('.direct-mock-critical-row,.critical-config,.critical-config-row{border-left:6px solid #8a0000;background:#fff;color:#8a0000;font-weight:700}')
    [void]$builder.AppendLine('.compliant-config-row{border-left:6px solid #4f9d69}')
    [void]$builder.AppendLine('mark.invalid-value-highlight{background:#fff0a6;color:#163b65;font-weight:700;padding:0 2px}')
    [void]$builder.AppendLine('caption{text-align:left;font-weight:700;color:#163b65;padding:8px}')
    [void]$builder.AppendLine('.filter-controls{display:flex;gap:12px;align-items:center;flex-wrap:wrap;margin:10px 0 16px}')
    [void]$builder.AppendLine('.filter-controls label{display:inline-flex;gap:4px;align-items:center}.filter-controls button{padding:6px 10px;cursor:pointer}.filter-controls input[type=search]{min-width:260px;padding:6px}.definition-group[hidden],.definition-entry[hidden],.httpinvoker-row[hidden]{display:none}')
    [void]$builder.AppendLine('.httpinvoker-table td,.httpinvoker-table th,.httpinvoker-table mark.invalid-value-highlight{font-weight:400}')
    [void]$builder.AppendLine('</style></head><body>')
    [void]$builder.AppendLine('<h1>Relat&oacute;rio de verifica&ccedil;&atilde;o de mock</h1>')
    [void]$builder.AppendLine('<table><tbody>')
    [void]$builder.AppendLine('<tr><th>Ambiente</th><td>' + (Get-HtmlEncoded $EnvironmentName) + '</td></tr>')
    [void]$builder.AppendLine('<tr><th>ID do atributo</th><td>' + (Get-HtmlEncoded $AttributeName) + ' (compara&ccedil;&atilde;o exata, case-insensitive)</td></tr>')
    [void]$builder.AppendLine('<tr><th>In&iacute;cio da execu&ccedil;&atilde;o</th><td>' + (Get-HtmlEncoded (Format-DirectoryDateTime $StartedAt)) + '</td></tr>')
    [void]$builder.AppendLine('<tr><th>Fim da an&aacute;lise</th><td>' + (Get-HtmlEncoded (Format-DirectoryDateTime $FinishedAt)) + '</td></tr>')
    [void]$builder.AppendLine('<tr><th>Dura&ccedil;&atilde;o total</th><td>' + (Get-HtmlEncoded (Format-Duration $Elapsed)) + '</td></tr>')
    [void]$builder.AppendLine('</tbody></table>')

    [void]$builder.AppendLine('<h2>Diret&oacute;rios varridos</h2><ul>')
    foreach ($folder in $FolderResults) {
        [void]$builder.AppendLine('<li><code>' + (Get-HtmlEncoded $folder.Path) + '</code></li>')
    }
    [void]$builder.AppendLine('</ul>')

    if ($ConfigurationWarnings.Count -gt 0) {
        [void]$builder.AppendLine('<h2>Avisos de configura&ccedil;&atilde;o</h2><ul>')
        foreach ($warning in $ConfigurationWarnings) {
            [void]$builder.AppendLine('<li class="warning">' + (Get-HtmlEncoded $warning) + '</li>')
        }
        [void]$builder.AppendLine('</ul>')
    }

    [void]$builder.AppendLine('<h2>Resumo do ambiente</h2>')
    [void]$builder.AppendLine('<table><thead><tr><th>M&eacute;trica</th><th>Total</th></tr></thead><tbody>')
    [void]$builder.AppendLine('<tr><td>ZIPs encontrados</td><td>' + $totalCounts.ZipFiles + '</td></tr>')
    [void]$builder.AppendLine('<tr><td>Sem atributo</td><td>' + $totalCounts.WithoutAttribute + '</td></tr>')
    [void]$builder.AppendLine('<tr><td>Com atributo</td><td>' + $totalCounts.WithAttribute + '</td></tr>')
    [void]$builder.AppendLine('<tr' + $activeSummaryClass + '><td>Mock ativo (default value n&atilde;o vazio)</td><td>' + $totalCounts.Active + '</td></tr>')
    [void]$builder.AppendLine('<tr><td>Mock inativo (default value vazio)</td><td>' + $totalCounts.Inactive + '</td></tr>')
    [void]$builder.AppendLine('<tr class="error-text"><td>Erros de leitura</td><td>' + $totalCounts.Errors + '</td></tr>')
    [void]$builder.AppendLine('<tr class="error-text"><td>Diret&oacute;rios com erro</td><td>' + $directoryErrorCount + '</td></tr>')
    [void]$builder.AppendLine('<tr><td>Avisos de hist&oacute;rico</td><td>' + $totalCounts.HistoryWarnings + '</td></tr>')
    [void]$builder.AppendLine('<tr><td>HTTPInvokers encontrados</td><td>' + $totalCounts.HttpInvokers + '</td></tr>')
    [void]$builder.AppendLine('<tr><td>HTTPInvokers relacionados ao atributo</td><td>' + $totalCounts.HttpInvokersRelated + '</td></tr>')
    [void]$builder.AppendLine('<tr><td>HTTPInvokers sem rela&ccedil;&atilde;o com o atributo</td><td>' + $totalCounts.HttpInvokersUnrelated + '</td></tr>')
    $directMockSummaryClass = ''
    if ($totalCounts.HttpInvokerDirectMockErrors -gt 0) {
        $directMockSummaryClass = ' class="direct-mock-critical-row"'
    }
    [void]$builder.AppendLine('<tr' + $directMockSummaryClass + '><td>Mock direto cr&iacute;tico (service inicia com localhost, cont&eacute;m "mock" e n&atilde;o roteia pelo attributeName)</td><td>' + $totalCounts.HttpInvokerDirectMockErrors + '</td></tr>')
    [void]$builder.AppendLine('<tr><td>Endpoint local direto aderente (service inicia com localhost e n&atilde;o cont&eacute;m "mock")</td><td>' + $totalCounts.HttpInvokerDirectEndpointCompliant + '</td></tr>')
    $criticalConfigurationSummaryClass = ''
    if ($totalCounts.HttpInvokerCriticalConfigurationErrors -gt 0) {
        $criticalConfigurationSummaryClass = ' class="critical-config-row"'
    }
    [void]$builder.AppendLine('<tr' + $criticalConfigurationSummaryClass + '><td>Erros cr&iacute;ticos de configura&ccedil;&atilde;o dos HTTPInvokers</td><td>' + $totalCounts.HttpInvokerCriticalConfigurationErrors + '</td></tr>')
    [void]$builder.AppendLine('<tr' + $(if ($totalCounts.AttributeLocationsOutsideRoot -gt 0) { ' class="critical-config-row"' } else { '' }) + '><td>AttributeName encontrado fora da brick root</td><td>' + $totalCounts.AttributeLocationsOutsideRoot + '</td></tr>')
    [void]$builder.AppendLine('</tbody></table>')

    $attributeLocationIssues = New-Object 'System.Collections.Generic.List[object]'
    foreach ($folder in $FolderResults) {
        foreach ($result in $folder.Results) {
            foreach ($locationError in $result.AttributeLocationErrors) {
                $attributeLocationIssues.Add([pscustomobject]@{
                    DefinitionName = $result.DefinitionName
                    ZipPath = $result.ZipPath
                    BrickName = $locationError.BrickName
                    Message = $locationError.Message
                })
            }
        }
    }
    if ($attributeLocationIssues.Count -gt 0) {
        [void]$builder.AppendLine('<h2 class="error-text">Erros cr&iacute;ticos: attributeName fora da brick root</h2>')
        [void]$builder.AppendLine('<table><thead><tr><th>Definition</th><th>Arquivo ZIP</th><th>Brick encontrada</th><th>Erro cr&iacute;tico de configura&ccedil;&atilde;o</th></tr></thead><tbody>')
        foreach ($issue in $attributeLocationIssues) {
            [void]$builder.AppendLine('<tr class="critical-config-row"><td>' + (Get-HtmlEncoded $issue.DefinitionName) + '</td><td><code>' + (Get-HtmlEncoded $issue.ZipPath) + '</code></td><td>' + (Get-HtmlEncoded $issue.BrickName) + '</td><td>' + (Get-HtmlEncoded $issue.Message) + '</td></tr>')
        }
        [void]$builder.AppendLine('</tbody></table>')
    }

    [void]$builder.AppendLine('<h2>Resumo por diret&oacute;rio</h2>')
    [void]$builder.AppendLine('<table><thead><tr><th>Diret&oacute;rio</th><th>In&iacute;cio</th><th>Fim</th><th>Dura&ccedil;&atilde;o</th><th>ZIPs</th><th>Defini&ccedil;&otilde;es lidas</th><th>Sem atributo</th><th>Com atributo</th><th>Mock ativo</th><th>Mock inativo</th><th>HTTPInvokers</th><th>Relacionados</th><th>Sem rela&ccedil;&atilde;o</th><th>Mock direto cr&iacute;tico</th><th>Endpoint local aderente</th><th>Erros cr&iacute;ticos</th><th>Erros</th><th>Erro do diret&oacute;rio</th></tr></thead><tbody>')
    foreach ($folder in $FolderResults) {
        $counts = Get-ResultCounts -Results $folder.Results
        $activeNumber = [string]$counts.Active
        if ($counts.Active -gt 0) {
            $activeNumber = '<strong class="active-number">' + $counts.Active + '</strong>'
        }
        [void]$builder.AppendLine('<tr>')
        [void]$builder.AppendLine('<td><code>' + (Get-HtmlEncoded $folder.Path) + '</code></td>')
        [void]$builder.AppendLine('<td>' + (Get-HtmlEncoded (Format-DirectoryDateTime $folder.StartedAt)) + '</td>')
        [void]$builder.AppendLine('<td>' + (Get-HtmlEncoded (Format-DirectoryDateTime $folder.FinishedAt)) + '</td>')
        [void]$builder.AppendLine('<td>' + (Get-HtmlEncoded (Format-Duration $folder.Elapsed)) + '</td>')
        [void]$builder.AppendLine('<td>' + $counts.ZipFiles + '</td><td>' + $counts.DefinitionsRead + '</td>')
        [void]$builder.AppendLine('<td>' + $counts.WithoutAttribute + '</td><td>' + $counts.WithAttribute + '</td>')
        [void]$builder.AppendLine('<td>' + $activeNumber + '</td><td>' + $counts.Inactive + '</td>')
        [void]$builder.AppendLine('<td>' + $counts.HttpInvokers + '</td><td>' + $counts.HttpInvokersRelated + '</td>')
        [void]$builder.AppendLine('<td>' + $counts.HttpInvokersUnrelated + '</td>')
        $folderDirectMockCount = [string]$counts.HttpInvokerDirectMockErrors
        if ($counts.HttpInvokerDirectMockErrors -gt 0) {
            $folderDirectMockCount = '<strong class="direct-mock-critical-row">' + $counts.HttpInvokerDirectMockErrors + '</strong>'
        }
        $folderDirectCompliantCount = [string]$counts.HttpInvokerDirectEndpointCompliant
        $folderCriticalCount = [string]$counts.HttpInvokerCriticalConfigurationErrors
        if ($counts.HttpInvokerCriticalConfigurationErrors -gt 0) {
            $folderCriticalCount = '<strong class="critical-config-row">' + $counts.HttpInvokerCriticalConfigurationErrors + '</strong>'
        }
        [void]$builder.AppendLine('<td>' + $folderDirectMockCount + '</td><td>' + $folderDirectCompliantCount + '</td><td>' + $folderCriticalCount + '</td><td>' + $counts.Errors + '</td>')
        [void]$builder.AppendLine('<td class="error-text">' + (Get-HtmlEncoded $folder.Error) + '</td>')
        [void]$builder.AppendLine('</tr>')
    }
    [void]$builder.AppendLine('</tbody></table>')

    [void]$builder.AppendLine('<h2>Defini&ccedil;&otilde;es analisadas</h2>')
    [void]$builder.AppendLine('<div class="filter-controls">')
    [void]$builder.AppendLine('<label for="definition-search">Pesquisar definition</label><input id="definition-search" type="search" placeholder="Digite o nome da definition" oninput="applyDefinitionFilters()">')
    [void]$builder.AppendLine('<label><input id="filter-active" type="checkbox" onchange="applyDefinitionFilters()"> Mock ativo</label>')
    [void]$builder.AppendLine('<label><input id="filter-direct-compliant" type="checkbox" onchange="applyDefinitionFilters()"> Endpoint local aderente (HTTPInvoker sem erro)</label>')
    [void]$builder.AppendLine('<label><input id="filter-httpinvoker-valid" type="checkbox" onchange="applyDefinitionFilters()"> HTTPInvokers sem erro cr&iacute;tico</label>')
    [void]$builder.AppendLine('<label><input id="filter-httpinvoker-critical" type="checkbox" checked onchange="applyDefinitionFilters()"> HTTPInvokers cr&iacute;ticos</label>')
    [void]$builder.AppendLine('<button type="button" onclick="showAllDefinitions()">Limpar filtros e exibir todas</button>')
    [void]$builder.AppendLine('<span id="definition-filter-status" class="muted" aria-live="polite">Filtros de linha e de mock ativo podem ser combinados.</span>')
    [void]$builder.AppendLine('</div>')
    foreach ($folder in $FolderResults) {
        [void]$builder.AppendLine('<details class="definition-group" open><summary class="directory-summary"><code>' + (Get-HtmlEncoded $folder.Path) + '</code></summary>')
        if ($folder.Results.Count -eq 0) {
            [void]$builder.AppendLine('<p class="muted">Nenhum arquivo ZIP encontrado neste diret&oacute;rio.</p>')
        }

        foreach ($result in $folder.Results) {
            $directMockCount = @(
                $result.HttpInvokers | Where-Object { $_.DirectMockConfigurationError }
            ).Count
            $hasDirectMockError = $directMockCount -gt 0
            $directEndpointCompliantCount = @(
                $result.HttpInvokers | Where-Object { $_.DirectEndpointCompliant }
            ).Count
            $criticalConfigurationErrorCount = @(
                $result.HttpInvokers | Where-Object { $_.CriticalConfigurationError }
            ).Count
            $hasCriticalConfigurationError = $criticalConfigurationErrorCount -gt 0
            $attributeLocationErrorCount = $result.AttributeLocationErrors.Count
            $hasAttributeLocationError = $attributeLocationErrorCount -gt 0
            $className = 'inactive'
            if (-not $result.DefinitionRead -or -not [string]::IsNullOrEmpty($result.Error)) {
                $className = 'error'
            }
            elseif ($result.IsActive) {
                $className = 'active'
            }
            if ($hasDirectMockError) {
                $className += ' direct-mock-critical'
            }
            if ($hasCriticalConfigurationError -or $hasAttributeLocationError) {
                $className += ' critical-config'
            }
            $openAttribute = ''
            if (($result.DefinitionRead -and $result.AttributeFound -and $result.IsActive -and
                    [string]::IsNullOrEmpty($result.Error)) -or $hasDirectMockError -or
                $hasCriticalConfigurationError -or $hasAttributeLocationError) {
                $openAttribute = ' open'
            }
            $summaryValue = '-'
            if ($result.AttributeFound) {
                if (-not [string]::IsNullOrEmpty($result.Error)) {
                    $summaryValue = '(nao resolvido)'
                }
                else {
                    $summaryValue = $result.VisibleValue
                    if ([string]::IsNullOrEmpty($summaryValue)) {
                        $summaryValue = '[UNDEFINED]'
                    }
                }
            }
            $summary = '{0} - {1} - valor: {2}' -f `
                $result.DefinitionName, (Get-StatusText $result), $summaryValue
            $summaryHtml = Get-HtmlEncoded $summary
            if ($result.AttributeFound -and [string]::IsNullOrEmpty($result.Error) -and
                -not $result.IsActive) {
                $summaryPrefix = '{0} - {1} - valor: ' -f `
                    $result.DefinitionName, (Get-StatusText $result)
                $summaryHtml = (Get-HtmlEncoded $summaryPrefix) + '<em>[UNDEFINED]</em>'
            }
            $relatedInvokerCount = @($result.HttpInvokers | Where-Object { $_.RelatedToAttribute }).Count
            $unrelatedInvokerCount = @($result.HttpInvokers | Where-Object { -not $_.RelatedToAttribute }).Count
            $summaryHttpInvokers = ' - HTTPInvokers: {0} (relacionados: {1}; sem rela&ccedil;&atilde;o: {2}; mock direto cr&iacute;tico: {3}; endpoint local aderente: {4}; erros cr&iacute;ticos: {5})' -f `
                $result.HttpInvokers.Count, $relatedInvokerCount, $unrelatedInvokerCount, $directMockCount, $directEndpointCompliantCount, $criticalConfigurationErrorCount
            if ($hasAttributeLocationError) {
                $summaryHttpInvokers += ' - erro cr&iacute;tico: attributeName fora da brick root (' +
                    $attributeLocationErrorCount + ')'
            }
            [void]$builder.AppendLine('<details class="definition-entry ' + $className + '" data-definition-name="' + (Get-HtmlEncoded $result.DefinitionName) + '"' + $openAttribute + '>')
            [void]$builder.AppendLine('<summary>' + $summaryHtml + $summaryHttpInvokers + '</summary>')
            [void]$builder.AppendLine('<table class="definition-details"><caption>Arquivo ZIP: <code>' + (Get-HtmlEncoded $result.ZipPath) + '</code></caption><tbody>')
            [void]$builder.AppendLine('<tr><th>Defini&ccedil;&atilde;o</th><td>' + (Get-HtmlEncoded $result.DefinitionName) + '</td></tr>')
            [void]$builder.AppendLine('<tr><th>Atributo encontrado</th><td>' + $(if ($result.AttributeFound) { 'Sim' } else { 'N&atilde;o' }) + '</td></tr>')
            foreach ($locationError in $result.AttributeLocationErrors) {
                [void]$builder.AppendLine('<tr class="critical-config-row"><th>Erro cr&iacute;tico de configura&ccedil;&atilde;o</th><td>' + (Get-HtmlEncoded $locationError.Message) + '</td></tr>')
            }
            $statusText = Get-StatusText $result
            $statusHtml = Get-HtmlEncoded $statusText
            if ($statusText -eq 'Mock ativo') {
                $statusHtml = '<strong class="active-number">' + $statusHtml + '</strong>'
            }
            [void]$builder.AppendLine('<tr><th>Status</th><td>' + $statusHtml + '</td></tr>')

            if ($result.AttributeFound) {
                if ([string]::IsNullOrEmpty($result.Error)) {
                    $defaultValueDisplay = $result.VisibleValue
                    if ([string]::IsNullOrEmpty($result.DefaultValue)) {
                        $defaultValueHtml = '<em>[UNDEFINED]</em>'
                    }
                    else {
                        $defaultValueHtml = Get-HtmlEncoded $defaultValueDisplay
                        if (-not (Test-ValidMockDefaultValue -Value $result.DefaultValue)) {
                            $defaultValueHtml = '<mark class="invalid-value-highlight">' + $defaultValueHtml + '</mark>'
                        }
                    }
                    [void]$builder.AppendLine('<tr><th>Default value (marcadores vis&iacute;veis)</th><td><code>' + $defaultValueHtml + '</code></td></tr>')
                    [void]$builder.AppendLine('<tr><th>Cont&eacute;m whitespace</th><td>' + $(if ($result.ContainsWhitespace) { 'Sim' } else { 'N&atilde;o' }) + '</td></tr>')
                    [void]$builder.AppendLine('<tr><th>Default value original</th><td><pre>' + (Get-HtmlEncoded $result.DefaultValue) + '</pre></td></tr>')
                    if ($result.IsActive) {
                        $defaultValueExplanation = Get-DefaultValueExplanation `
                            -Value $result.DefaultValue `
                            -ContainsWhitespace $result.ContainsWhitespace `
                            -VisibleValue $result.VisibleValue
                        [void]$builder.AppendLine('<tr><th>Interpreta&ccedil;&atilde;o do default value</th><td class="error-text">' + (Get-HtmlEncoded $defaultValueExplanation) + '</td></tr>')
                    }
                }
                else {
                    [void]$builder.AppendLine('<tr><th>Default value</th><td>N&atilde;o foi poss&iacute;vel resolver</td></tr>')
                }

                if ($result.IsActive -and [string]::IsNullOrEmpty($result.Error)) {
                    $historyUserDisplay = 'N&atilde;o dispon&iacute;vel'
                    if ($result.HistoryUser) {
                        $historyUserDisplay = Get-HtmlEncoded $result.HistoryUser
                    }
                    $historyTimestampDisplay = 'N&atilde;o dispon&iacute;vel'
                    if ($result.HistoryTimestamp) {
                        $historyTimestampDisplay = Get-HtmlEncoded $result.HistoryTimestamp
                    }
                    [void]$builder.AppendLine('<tr><th>Usu&aacute;rio da &uacute;ltima altera&ccedil;&atilde;o</th><td>' + $historyUserDisplay + '</td></tr>')
                    [void]$builder.AppendLine('<tr><th>Data/hora da &uacute;ltima altera&ccedil;&atilde;o</th><td>' + $historyTimestampDisplay + '</td></tr>')
                }
            }

            if (-not [string]::IsNullOrEmpty($result.Error)) {
                [void]$builder.AppendLine('<tr><th>Erro</th><td class="error-text">' + (Get-HtmlEncoded $result.Error) + '</td></tr>')
            }
            [void]$builder.AppendLine('</tbody></table>')

            [void]$builder.AppendLine('<h4>HTTPInvokers da defini&ccedil;&atilde;o</h4>')
            if (-not $result.DefinitionRead) {
                [void]$builder.AppendLine('<p class="muted">N&atilde;o foi poss&iacute;vel verificar os HTTPInvokers desta defini&ccedil;&atilde;o.</p>')
            }
            elseif ($result.HttpInvokers.Count -eq 0) {
                [void]$builder.AppendLine('<p class="muted">Nenhum HTTPInvoker encontrado nesta defini&ccedil;&atilde;o.</p>')
            }
            else {
                [void]$builder.AppendLine('<p class="muted">HTTPInvoker relacionado ao atributo: o service deve seguir a sintaxe obrigat&oacute;ria. Service iniciado diretamente por localhost e contendo "mock" &eacute; mock direto cr&iacute;tico; se n&atilde;o contiver "mock", o endpoint direto &eacute; aderente.</p>')
                [void]$builder.AppendLine('<table class="httpinvoker-table"><thead><tr><th>ID do HTTPInvoker</th><th>Brick</th><th>Rela&ccedil;&atilde;o com ' + (Get-HtmlEncoded $AttributeName) + '</th><th>Classifica&ccedil;&atilde;o do endpoint local</th><th>Erro cr&iacute;tico de configura&ccedil;&atilde;o</th><th>Texto de service</th></tr></thead><tbody>')
                foreach ($invoker in $result.HttpInvokers) {
                    $rowClass = 'compliant-config-row'
                    $directEndpointLabel = '-'
                    $endpointCompliantInvokerClass = ''
                    if ($invoker.DirectMockConfigurationError) {
                        $rowClass = 'direct-mock-critical-row'
                        $directEndpointLabel = 'Mock direto cr&iacute;tico (sem roteamento por attributeName)'
                    }
                    elseif ($invoker.DirectEndpointCompliant) {
                        $directEndpointLabel = 'Aderente: destino localhost sem "mock"'
                        $endpointCompliantInvokerClass = ' httpinvoker-endpoint-compliant-row'
                    }
                    $criticalConfigurationLabel = 'N&atilde;o'
                    if ($invoker.CriticalConfigurationError) {
                        $rowClass = 'critical-config-row'
                        $criticalConfigurationLabel = Get-HtmlEncoded (
                            [string]::Join('; ', $invoker.CriticalConfigurationReasons)
                        )
                    }
                    $criticalInvokerClass = ''
                    if ($invoker.CriticalConfigurationError -or $invoker.DirectMockConfigurationError) {
                        $criticalInvokerClass = ' httpinvoker-critical-row'
                    }
                    $validInvokerClass = ''
                    if (-not ($invoker.CriticalConfigurationError -or $invoker.DirectMockConfigurationError)) {
                        $validInvokerClass = ' httpinvoker-valid-row'
                    }
                    $relationshipLabel = 'N&atilde;o'
                    if ($invoker.RelatedToAttribute) {
                        $relationshipLabel = 'Sim'
                    }
                    $serviceText = $invoker.ServiceText
                    if ([string]::IsNullOrEmpty($serviceText)) {
                        $serviceText = '(vazio)'
                    }
                    $serviceTextHtml = Get-ServiceTextHtml `
                        -ServiceText $serviceText `
                        -HighlightEmptyRawValue $invoker.CriticalConfigurationError
                    [void]$builder.AppendLine('<tr class="httpinvoker-row ' + $rowClass + $criticalInvokerClass + $validInvokerClass + $endpointCompliantInvokerClass + '"><td>' + (Get-HtmlEncoded $invoker.Id) + '</td>')
                    [void]$builder.AppendLine('<td>' + (Get-HtmlEncoded $invoker.BrickName) + '</td>')
                    [void]$builder.AppendLine('<td>' + $relationshipLabel + '</td><td>' + $directEndpointLabel + '</td>')
                    [void]$builder.AppendLine('<td>' + $criticalConfigurationLabel + '</td>')
                    [void]$builder.AppendLine('<td><pre>' + $serviceTextHtml + '</pre></td></tr>')
                }
                [void]$builder.AppendLine('</tbody></table>')
            }
            [void]$builder.AppendLine('</details>')
        }
        [void]$builder.AppendLine('</details>')
    }

    [void]$builder.AppendLine('<p class="muted">O status de mock ativo &eacute; definido pelo default value do atributo na defini&ccedil;&atilde;o; n&atilde;o representa a identifica&ccedil;&atilde;o de endpoints individuais.</p>')
    [void]$builder.AppendLine('<script>')
    [void]$builder.AppendLine('function applyDefinitionFilters(){')
    [void]$builder.AppendLine('  var searchTerm=document.getElementById("definition-search").value.trim().toLowerCase();')
    [void]$builder.AppendLine('  var includeActive=document.getElementById("filter-active").checked;')
    [void]$builder.AppendLine('  var includeDirectCompliant=document.getElementById("filter-direct-compliant").checked;')
    [void]$builder.AppendLine('  var includeValidInvokers=document.getElementById("filter-httpinvoker-valid").checked;')
    [void]$builder.AppendLine('  var onlyCriticalInvokers=document.getElementById("filter-httpinvoker-critical").checked;')
    [void]$builder.AppendLine('  var hasDefinitionFilter=includeActive;')
    [void]$builder.AppendLine('  var hasInvokerRowFilter=includeDirectCompliant||includeValidInvokers||onlyCriticalInvokers;')
    [void]$builder.AppendLine('  var hasAnyFilter=hasDefinitionFilter||hasInvokerRowFilter||searchTerm.length>0;')
    [void]$builder.AppendLine('  var groups=document.querySelectorAll(".definition-group");')
    [void]$builder.AppendLine('  for(var i=0;i<groups.length;i++){')
    [void]$builder.AppendLine('    var entries=groups[i].querySelectorAll(".definition-entry");var hasVisibleDefinition=false;')
    [void]$builder.AppendLine('    for(var j=0;j<entries.length;j++){')
    [void]$builder.AppendLine('      var definitionName=(entries[j].getAttribute("data-definition-name")||"").toLowerCase();var matchesSearch=!searchTerm||definitionName.indexOf(searchTerm)!==-1;')
    [void]$builder.AppendLine('      var rows=entries[j].querySelectorAll(".httpinvoker-row");var hasMatchingInvoker=false;')
    [void]$builder.AppendLine('      for(var k=0;k<rows.length;k++){var isCritical=rows[k].classList.contains("httpinvoker-critical-row");var isValid=rows[k].classList.contains("httpinvoker-valid-row");var isEndpointCompliant=rows[k].classList.contains("httpinvoker-endpoint-compliant-row");var matchesRow=(onlyCriticalInvokers&&isCritical)||(includeValidInvokers&&isValid)||(includeDirectCompliant&&isEndpointCompliant);if(matchesRow){hasMatchingInvoker=true;}rows[k].hidden=hasInvokerRowFilter&&!matchesRow;}')
    [void]$builder.AppendLine('      var matchesDefinition=includeActive&&entries[j].classList.contains("active");')
    [void]$builder.AppendLine('      var keep=matchesSearch&&(!hasDefinitionFilter||matchesDefinition)&&(!hasInvokerRowFilter||hasMatchingInvoker);entries[j].hidden=!keep;')
    [void]$builder.AppendLine('      if(keep){hasVisibleDefinition=true;if(hasDefinitionFilter||hasInvokerRowFilter||searchTerm){entries[j].open=true;}}')
    [void]$builder.AppendLine('    }')
    [void]$builder.AppendLine('    groups[i].hidden=hasAnyFilter&&!hasVisibleDefinition;if(searchTerm&&hasVisibleDefinition){groups[i].open=true;}')
    [void]$builder.AppendLine('  }')
    [void]$builder.AppendLine('  var selected=[];')
    [void]$builder.AppendLine('  if(includeActive){selected.push("mock ativo");}')
    [void]$builder.AppendLine('  var selectedRows=[];')
    [void]$builder.AppendLine('  if(includeDirectCompliant){selectedRows.push("endpoints locais aderentes sem erros");}')
    [void]$builder.AppendLine('  if(includeValidInvokers){selectedRows.push("HTTPInvokers sem erro cr\u00edtico");}')
    [void]$builder.AppendLine('  if(onlyCriticalInvokers){selectedRows.push("HTTPInvokers cr\u00edticos");}')
    [void]$builder.AppendLine('  var filterStatus="Exibindo todas as defini\u00e7\u00f5es.";')
    [void]$builder.AppendLine('  if(hasDefinitionFilter){filterStatus="Filtros de definition selecionados (qualquer crit\u00e9rio): "+selected.join(", ")+".";}')
    [void]$builder.AppendLine('  if(hasInvokerRowFilter){filterStatus="Exibindo linhas: "+selectedRows.join(" ou ")+(hasDefinitionFilter?" e limitando às definitions com mock ativo":"")+", sem depender do status do mock para classificar as linhas.";}')
    [void]$builder.AppendLine('  if(searchTerm){filterStatus+=(filterStatus?" ":"")+"Pesquisa por definition: "+searchTerm+".";}')
    [void]$builder.AppendLine('  document.getElementById("definition-filter-status").textContent=filterStatus;')
    [void]$builder.AppendLine('}')
    [void]$builder.AppendLine('function showAllDefinitions(){')
    [void]$builder.AppendLine('  document.getElementById("definition-search").value="";')
    [void]$builder.AppendLine('  document.getElementById("filter-active").checked=false;')
    [void]$builder.AppendLine('  document.getElementById("filter-direct-compliant").checked=false;')
    [void]$builder.AppendLine('  document.getElementById("filter-httpinvoker-valid").checked=false;')
    [void]$builder.AppendLine('  document.getElementById("filter-httpinvoker-critical").checked=false;')
    [void]$builder.AppendLine('  applyDefinitionFilters();')
    [void]$builder.AppendLine('}')
    [void]$builder.AppendLine('applyDefinitionFilters();')
    [void]$builder.AppendLine('</script>')
    [void]$builder.AppendLine('</body></html>')
    return $builder.ToString()
}

try {
    if ($PSVersionTable.PSVersion -lt [Version]'5.1') {
        throw 'Requer Windows PowerShell 5.1 ou PowerShell 7+.'
    }

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw ("Arquivo de configuracao nao encontrado: {0}" -f $configPath)
    }

    $configText = [System.IO.File]::ReadAllText($configPath, [System.Text.Encoding]::UTF8)
    $config = ConvertFrom-Json -InputObject $configText
    if ($null -eq $config -or [string]::IsNullOrEmpty([string]$config.attributeName)) {
        throw 'config.json precisa definir attributeName como texto nao vazio.'
    }
    if ($null -eq $config.environments) {
        throw 'config.json precisa definir o objeto environments.'
    }

    $environmentProperties = @($config.environments.PSObject.Properties)
    if ($environmentProperties.Count -eq 0) {
        throw 'Nenhum ambiente foi configurado em config.json.'
    }

    $seenEnvironmentNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($property in $environmentProperties) {
        if (-not $seenEnvironmentNames.Add($property.Name)) {
            throw ("Nome de ambiente duplicado (case-insensitive): {0}" -f $property.Name)
        }
        if ($null -eq $property.Value -or $null -eq $property.Value.directories) {
            throw ("O ambiente '{0}' precisa definir directories como uma lista." -f $property.Name)
        }
        if ($property.Value.directories -is [string]) {
            throw ("directories do ambiente '{0}' precisa ser uma lista JSON, nao uma string." -f $property.Name)
        }
        foreach ($directory in $property.Value.directories) {
            if ([string]::IsNullOrWhiteSpace([string]$directory)) {
                throw ("O ambiente '{0}' contem um caminho vazio em directories." -f $property.Name)
            }
            if (-not [System.IO.Path]::IsPathRooted([string]$directory)) {
                throw ("O caminho '{0}' do ambiente '{1}' deve ser absoluto." -f $directory, $property.Name)
            }
        }
    }

    Write-Host 'Autoverificacao concluida: PowerShell e ZIP/XML estao disponiveis.'
    Write-Host 'Nenhum recurso externo e necessario; nenhum download sera feito.'
    Write-Host ''
    Write-Host 'Ambientes configurados:'
    for ($index = 0; $index -lt $environmentProperties.Count; $index++) {
        Write-Host ('  {0}. {1}' -f ($index + 1), $environmentProperties[$index].Name)
    }

    $selection = Read-Host 'Informe o numero ou nome do ambiente'
    $selectedEnvironment = $null
    $selectedIndex = 0
    if ([int]::TryParse($selection, [ref]$selectedIndex) -and
        $selectedIndex -ge 1 -and $selectedIndex -le $environmentProperties.Count) {
        $selectedEnvironment = $environmentProperties[$selectedIndex - 1]
    }
    else {
        foreach ($property in $environmentProperties) {
            if ([StringComparer]::OrdinalIgnoreCase.Equals($property.Name, $selection)) {
                $selectedEnvironment = $property
                break
            }
        }
    }
    if ($null -eq $selectedEnvironment) {
        throw ("Ambiente '{0}' nao reconhecido. Nenhum diretorio foi analisado." -f $selection)
    }

    $safeEnvironmentName = [System.Text.RegularExpressions.Regex]::Replace(
        [string]$selectedEnvironment.Name,
        '[^A-Za-z0-9._-]',
        '_'
    )
    if ([string]::IsNullOrWhiteSpace($safeEnvironmentName) -or
        $safeEnvironmentName -eq '.' -or $safeEnvironmentName -eq '..') {
        $safeEnvironmentName = 'ENV'
    }
    $reportDirectory = Join-Path (Join-Path $scriptDirectory 'relatorios') $safeEnvironmentName
    New-Item -ItemType Directory -Path $reportDirectory -Force | Out-Null

    $writeProbe = Join-Path $reportDirectory ('.write-check-' + [Guid]::NewGuid().ToString('N'))
    try {
        [System.IO.File]::WriteAllText($writeProbe, '')
    }
    finally {
        if (Test-Path -LiteralPath $writeProbe) {
            Remove-Item -LiteralPath $writeProbe -Force
        }
    }
    Write-Host ('Pasta de relatorios pronta: {0}' -f $reportDirectory)

    $configuredDirectories = @($selectedEnvironment.Value.directories | ForEach-Object { [string]$_ })
    if ($configuredDirectories.Count -eq 0) {
        throw ("O ambiente '{0}' nao possui diretorios configurados." -f $selectedEnvironment.Name)
    }

    $configurationWarnings = New-Object 'System.Collections.Generic.List[string]'
    $uniqueDirectories = New-Object 'System.Collections.Generic.List[string]'
    $seenDirectories = @{}
    foreach ($directory in $configuredDirectories) {
        $fullPath = [System.IO.Path]::GetFullPath($directory)
        $key = $fullPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
        if ($seenDirectories.ContainsKey($key)) {
            $configurationWarnings.Add(("Diretorio duplicado ignorado: {0}" -f $fullPath))
            continue
        }
        $seenDirectories[$key] = $true
        $uniqueDirectories.Add($fullPath)
    }

    $folderResults = New-Object 'System.Collections.Generic.List[object]'
    foreach ($directory in $uniqueDirectories) {
        $folderStart = [DateTimeOffset]::Now
        $folderTimer = [System.Diagnostics.Stopwatch]::StartNew()
        $folderResultsList = New-Object 'System.Collections.Generic.List[object]'
        $folderError = ''

        try {
            if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
                throw ("Diretorio nao encontrado ou inacessivel: {0}" -f $directory)
            }

            $zipFiles = @(Get-ChildItem -LiteralPath $directory -Filter '*.zip' -File -Force |
                Sort-Object -Property FullName)
            foreach ($zipFile in $zipFiles) {
                $zipResult = Get-ZipAnalysis -ZipFile $zipFile -AttributeName ([string]$config.attributeName)
                $folderResultsList.Add($zipResult)
                Write-Host ('[{0}] {1}: {2}' -f $selectedEnvironment.Name, $zipFile.Name, $zipResult.Status)
            }
        }
        catch {
            $folderError = $_.Exception.Message
            Write-Warning $folderError
        }
        finally {
            $folderTimer.Stop()
        }

        $folderResults.Add([pscustomobject]@{
            Path = $directory
            StartedAt = $folderStart
            FinishedAt = [DateTimeOffset]::Now
            Elapsed = $folderTimer.Elapsed
            Error = $folderError
            Results = $folderResultsList.ToArray()
        })
    }

    $runTimer.Stop()
    $runFinishedAt = [DateTimeOffset]::Now
    $html = New-HtmlReport `
        -EnvironmentName $selectedEnvironment.Name `
        -AttributeName ([string]$config.attributeName) `
        -FolderResults $folderResults.ToArray() `
        -ConfigurationWarnings $configurationWarnings.ToArray() `
        -StartedAt $runStartedAt `
        -FinishedAt $runFinishedAt `
        -Elapsed $runTimer.Elapsed

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $reportPath = Join-Path $reportDirectory (
        'relatorio-mock-{0}-{1}.html' -f $safeEnvironmentName, $timestamp
    )
    $suffix = 1
    while (Test-Path -LiteralPath $reportPath) {
        $reportPath = Join-Path $reportDirectory (
            'relatorio-mock-{0}-{1}-{2}.html' -f $safeEnvironmentName, $timestamp, $suffix
        )
        $suffix++
    }
    [System.IO.File]::WriteAllText($reportPath, $html, [System.Text.Encoding]::UTF8)

    # Segunda apresentação dos mesmos resultados em memória, sem nova análise.
    . (Join-Path $scriptDirectory 'relatorio-v2.ps1')
    $htmlV2 = New-HtmlReportV2 `
        -EnvironmentName $selectedEnvironment.Name `
        -AttributeName ([string]$config.attributeName) `
        -FolderResults $folderResults.ToArray() `
        -ConfigurationWarnings $configurationWarnings.ToArray() `
        -StartedAt $runStartedAt `
        -FinishedAt $runFinishedAt `
        -Elapsed $runTimer.Elapsed

    $reportStemV2 = [System.IO.Path]::GetFileNameWithoutExtension($reportPath) + '-v2'
    $reportPathV2 = Join-Path $reportDirectory ($reportStemV2 + '.html')
    $suffixV2 = 1
    while (Test-Path -LiteralPath $reportPathV2) {
        $reportPathV2 = Join-Path $reportDirectory ('{0}-{1}.html' -f $reportStemV2, $suffixV2)
        $suffixV2++
    }
    [System.IO.File]::WriteAllText($reportPathV2, $htmlV2, [System.Text.Encoding]::UTF8)

    $allFileResults = New-Object 'System.Collections.Generic.List[object]'
    foreach ($folder in $folderResults) {
        foreach ($result in $folder.Results) {
            $allFileResults.Add($result)
        }
    }
    $finalCounts = Get-ResultCounts -Results $allFileResults.ToArray()
    Write-Host ''
    Write-Host ('Definitions lidas: {0}; mock ativo: {1}; mock inativo: {2}; sem atributo: {3}; erros: {4}' -f
        $finalCounts.DefinitionsRead,
        $finalCounts.Active,
        $finalCounts.Inactive,
        $finalCounts.WithoutAttribute,
        ($finalCounts.Errors + @($folderResults | Where-Object { -not [string]::IsNullOrEmpty($_.Error) }).Count))
    Write-Host ('Relatório V1 salvo em: {0}' -f $reportPath)
    Write-Host ('Relatório V2 salvo em: {0}' -f $reportPathV2)
    Start-Process -FilePath $reportPathV2
    Write-Host 'Relatório V2 aberto no navegador padrão.'

    $hasErrors = ($finalCounts.Errors -gt 0) -or
        (@($folderResults | Where-Object { -not [string]::IsNullOrEmpty($_.Error) }).Count -gt 0)
    if ($hasErrors) {
        exit 2
    }
    exit 0
}
catch {
    Write-Error $_.Exception.Message
    exit 1
}
