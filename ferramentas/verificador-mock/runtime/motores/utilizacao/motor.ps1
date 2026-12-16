. (Join-Path $PSScriptRoot '..\json-validation.ps1')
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
    return -not [string]::IsNullOrEmpty($Value) -and [regex]::IsMatch($Value,'\A[0-9]+\z',[Text.RegularExpressions.RegexOptions]::CultureInvariant)
}

function Test-ValidMockDefaultValue {
    param([AllowNull()][string]$Value)

    return [string]::IsNullOrEmpty($Value) -or ($Value -ceq 'ALL') -or (Test-NonNegativeNumber -Value $Value)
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
            $VisibleValue + '). Use ALL (maiúsculo) ou um inteiro não negativo (dígitos de 0 a 9).'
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
        return 'Default value inválido para ativar mock: número negativo. Use ALL (maiúsculo) ou um inteiro não negativo (dígitos de 0 a 9).'
    }

    return 'Default value inválido para ativar mock: use ALL (maiúsculo) ou um inteiro não negativo (dígitos de 0 a 9).'
}

function Get-HttpInvokerCriticalConfigurationReasons {
    param(
        [string]$ServiceText,
        [string]$ProductName,
        [string]$AttributeName,
        [ref]$MinorReasons,
        [AllowEmptyString()][string]$MockIdentifier='Mock'
    )

    $minor = New-Object 'System.Collections.Generic.List[string]'
    $reasons = New-Object 'System.Collections.Generic.List[string]'
    $quote = [string][char]39
    $attributeReference = '(?i:' + [System.Text.RegularExpressions.Regex]::Escape($ProductName) +
        ')\.(?<attribute>(?i:' + [System.Text.RegularExpressions.Regex]::Escape($AttributeName) +
        '))->rawValue'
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
            $reasons.Add("As condições devem comparar 'ALL' (em maiúsculas) e um inteiro não negativo (dígitos de 0 a 9).")
        }

        $mockEndpoint = $match.Groups['mockEndpoint'].Value
        if (-not [string]::IsNullOrWhiteSpace($MockIdentifier)) {
            if ($mockEndpoint.IndexOf($MockIdentifier,[StringComparison]::OrdinalIgnoreCase) -lt 0) {
                $reasons.Add("O endpoint local após /apis/ deve conter '$MockIdentifier'.")
            } elseif ($mockEndpoint.IndexOf($MockIdentifier,[StringComparison]::Ordinal) -lt 0) {
                $minor.Add("O identificador de mock na rota deve respeitar a capitalização '$MockIdentifier'.")
            }
        }
        if (@($match.Groups['attribute'].Captures | Where-Object { -not [string]::Equals($_.Value,$AttributeName,[StringComparison]::Ordinal) }).Count -gt 0) {
            $minor.Add("A referência do atributo deve respeitar a capitalização '$AttributeName'.")
        }
    }

    if ($null -ne $MinorReasons) {
        if ($reasons.Count -gt 0) { $minor.Clear() }
        if ($reasons.Count -eq 0 -and $match.Success -and $match.Groups['condition1'].Value -cne 'ALL') {
            $minor.Add('A condição ALL deve preceder a condição numérica; a inversão é funcional, mas constitui desvio leve.')
        }
        $MinorReasons.Value = $minor.ToArray()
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
        [string]$CurrentValue,
        [ValidateRange(1,512)][int]$HistoryMaxMiB = 128
    )

    $historyEntry = (Get-BcPackageEntry -Archive $Archive -InternalPath 'Editor/History.log')
    if ($null -eq $historyEntry) {
        return [pscustomobject]@{
            User = ''
            Timestamp = ''
            Status = 'Historico ausente'
            Mismatch = $false
        }
    }

    $historyMaxBytes = [long]$HistoryMaxMiB * 1MB
    try {
        $historyDocument = Read-BcDefinitionXmlEntry -Entry $historyEntry -MaxCharacters 0 -MaxBytes $historyMaxBytes
    } catch {
        if ($_.Exception.Message -like '*Entry exceeds byte limit*') {
            throw ('Editor/History.log excede o limite de {0} MiB (tamanho declarado: {1} bytes). Aumente -HistoryMaxMiB na proxima execucao, se autorizado (maximo 512 MiB).' -f $HistoryMaxMiB,$historyEntry.Length)
        }
        throw
    }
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
        [string]$AttributeName,
        [AllowEmptyString()][string]$MockIdentifier='Mock',
        $CommentIndex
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
        $identifierAvailable = -not [string]::IsNullOrWhiteSpace($MockIdentifier)
        $serviceContainsMock = $identifierAvailable -and ($serviceText.IndexOf($MockIdentifier,[StringComparison]::OrdinalIgnoreCase) -ge 0)
        $identifierUnknown = -not $identifierAvailable -and ($startsWithLocalhost -or $relatedToAttribute)
        $directMockConfigurationError = $startsWithLocalhost -and
            $serviceContainsMock
        $criticalReasons = @()
        $minorReasons = @()
        if ($relatedToAttribute) {
            $criticalReasons += @(
                Get-HttpInvokerCriticalConfigurationReasons `
                    -ServiceText $serviceText `
                    -ProductName $ProductName `
                    -AttributeName $AttributeName -MinorReasons ([ref]$minorReasons) -MockIdentifier $MockIdentifier
            )
        }
        if ($directMockConfigurationError) {
            $criticalReasons += "Service inicia com localhost e contém o identificador '$MockIdentifier', indicando mock direto sem roteamento pelo attributeName."
        }
        $directEndpointCompliant = $startsWithLocalhost -and $identifierAvailable -and
            -not $serviceContainsMock -and
            $criticalReasons.Count -eq 0

        $commentCheck=Get-BcAttributeCommentCheck -Attribute $attributeNode -CommentIndex $CommentIndex -Applicable ($relatedToAttribute -or $directMockConfigurationError -or $identifierUnknown)
        $configurationClassification=if($criticalReasons.Count -gt 0){'Critico'}elseif($identifierUnknown){'Indeterminado'}elseif($minorReasons.Count -gt 0){'DesvioLeve'}elseif($relatedToAttribute){'Aderente'}else{'NaoAplicavel'}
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
            MinorConfigurationReasons = @($minorReasons)
            IdentifierUnknown = $identifierUnknown
            ConfigurationClassification = $configurationClassification
            CommentClassification = $commentCheck.classification
            CommentCheck = $commentCheck
            MockClassification = Get-BcMockSeverity @($configurationClassification,$commentCheck.classification)
        })
    }

    return $httpInvokers.ToArray()
}

function New-ZipResult {
    param([string]$ZipPath)

    return [pscustomobject]@{
        ZipPath = $ZipPath
        DefinitionName = ''
        ZipName = [IO.Path]::GetFileName($ZipPath)
        ModelType = ''
        StructuralWarnings = @()
        DefinitionRead = $false
        AttributeFound = $false
        AttributeNameStatus = 'NaoAplicavel'
        AttributeNameFound = ''
        AttributeComment = $null
        AttributeInputType = ''
        AttributeInputTypeStatus = 'NaoAplicavel'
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
        [string]$AttributeName,
        [ValidateRange(1,512)][int]$HistoryMaxMiB = 128,
        [AllowEmptyString()][string]$MockIdentifier='Mock'
    )

    $result = New-ZipResult -ZipPath $ZipFile.FullName
    $archive = $null
    try {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($ZipFile.FullName)
        $package = Read-BcDefinitionPackage -Path $ZipFile.FullName -Archive $archive -MaxCharacters 0 -MaxBytes 0 -AllowQualifiedProduct -LegacyDiagnostics
        $result.StructuralWarnings = @($package.diagnostics.warnings)
        if ($package.diagnostics.status -ne 'Read') { throw ($package.diagnostics.errors -join '; ') }
        $definitionDocument = $package.document
        $root = $definitionDocument.DocumentElement
        $productName = [string]$package.definition.name
        $result.DefinitionName = $productName
        $result.ModelType = [string]$package.definition.modelType
        if ([string]::IsNullOrWhiteSpace($productName)) { throw 'Nome da Definition ausente ou vazio.' }

        $result.DefinitionRead = $true
        $commentIndex=New-BcDefinitionCommentIndex -Archive $archive -Document $definitionDocument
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
                -AttributeName $AttributeName -MockIdentifier $MockIdentifier -CommentIndex $commentIndex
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
        $result.AttributeNameFound = $matches[0].GetAttribute('name')
        $result.AttributeComment=Get-BcAttributeCommentCheck -Attribute $matches[0] -CommentIndex $commentIndex -Applicable $false
        $result.AttributeNameStatus = if ([string]::Equals($result.AttributeNameFound,$AttributeName,[StringComparison]::Ordinal)) { 'Aderente' } else { 'DesvioLeve' }
        # InputType is a direct child of the control attribute, not an XML attribute.
        # Preserve its literal value; do not infer it from UUID or the data type.
        $inputTypes = @($matches[0].ChildNodes | Where-Object {
            $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and
            [StringComparer]::OrdinalIgnoreCase.Equals($_.LocalName, 'InputType')
        })
        if ($inputTypes.Count -eq 1) {
            $result.AttributeInputType = $inputTypes[0].InnerText
        }
        if ([string]::IsNullOrWhiteSpace($result.AttributeInputType)) {
            $result.AttributeInputTypeStatus = 'Indeterminado'
        }
        elseif ([StringComparer]::OrdinalIgnoreCase.Equals($result.AttributeInputType, 'HiddenField')) {
            $result.AttributeInputTypeStatus = 'Aderente'
        }
        else {
            $result.AttributeInputTypeStatus = 'Critico'
        }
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
                    -CurrentValue $result.DefaultValue -HistoryMaxMiB $HistoryMaxMiB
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
        AttributeNameMinor = @($Results | Where-Object { $_.AttributeNameStatus -eq 'DesvioLeve' }).Count
        AttributeInputTypeCritical = @($Results | Where-Object { $_.AttributeInputTypeStatus -eq 'Critico' }).Count
        AttributeInputTypeUnknown = @($Results | Where-Object { $_.AttributeInputTypeStatus -eq 'Indeterminado' }).Count
        HttpInvokers = $httpInvokers.Count
        HttpInvokersRelated = $httpInvokerRelated
        HttpInvokersUnrelated = $httpInvokerUnrelated
        HttpInvokerDirectMockErrors = $httpInvokerDirectMockErrors
        HttpInvokerDirectEndpointCompliant = $httpInvokerDirectEndpointCompliant
        HttpInvokerCriticalConfigurationErrors = $httpInvokerCriticalConfigurationErrors
        HttpInvokerMinorConfigurationErrors = @($httpInvokers | Where-Object { -not $_.CriticalConfigurationError -and @($_.MinorConfigurationReasons).Count -gt 0 }).Count
        HttpInvokerIdentifierUnknown = @($httpInvokers | Where-Object { $_.IdentifierUnknown }).Count
        HttpInvokerCommentUnknown = @($httpInvokers | Where-Object { $_.CommentClassification -eq 'Indeterminado' }).Count
        HttpInvokerCommentCritical = @($httpInvokers | Where-Object { $_.CommentClassification -eq 'Critico' }).Count
        HttpInvokerCommentMinor = @($httpInvokers | Where-Object { $_.CommentClassification -eq 'DesvioLeve' }).Count
        HttpInvokerCommentAdherent = @($httpInvokers | Where-Object { $_.CommentClassification -eq 'Aderente' }).Count
        HttpInvokerCommentNotApplicable = @($httpInvokers | Where-Object { $_.CommentClassification -eq 'NaoAplicavel' }).Count
        HttpInvokerMockCritical = @($httpInvokers | Where-Object { $_.MockClassification -eq 'Critico' }).Count
        HttpInvokerMockUnknown = @($httpInvokers | Where-Object { $_.MockClassification -eq 'Indeterminado' }).Count
        HttpInvokerMockMinor = @($httpInvokers | Where-Object { $_.MockClassification -eq 'DesvioLeve' }).Count
        HttpInvokerMockAdherent = @($httpInvokers | Where-Object { $_.MockClassification -eq 'Aderente' }).Count
        HttpInvokerMockNotApplicable = @($httpInvokers | Where-Object { $_.MockClassification -eq 'NaoAplicavel' }).Count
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
