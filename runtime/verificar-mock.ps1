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
    # Única apresentação dos resultados em memória.
    . (Join-Path $scriptDirectory 'relatorio-v2.ps1')
    $htmlV2 = New-HtmlReportV2 `
        -EnvironmentName $selectedEnvironment.Name `
        -AttributeName ([string]$config.attributeName) `
        -FolderResults $folderResults.ToArray() `
        -ConfigurationWarnings $configurationWarnings.ToArray() `
        -StartedAt $runStartedAt `
        -FinishedAt $runFinishedAt `
        -Elapsed $runTimer.Elapsed

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $reportStemV2 = 'relatorio-mock-{0}-{1}-v2' -f $safeEnvironmentName, $timestamp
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
