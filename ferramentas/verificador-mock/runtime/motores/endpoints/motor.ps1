# Independent static endpoint rules. No execution of extracted content.
function Get-EndpointNameCheck {
    param([string]$Value,[string]$Identifier,[string]$PresenceRule,[string]$PrefixRule,[switch]$Route)
    $comparison = [StringComparison]::OrdinalIgnoreCase
    $candidate = $Value
    if ($Route -and $candidate.StartsWith('/')) { $candidate = $candidate.Substring(1) }
    if ($candidate.IndexOf($Identifier,$comparison) -lt 0) {
        return [ordered]@{ classification='Critico'; rule=$PresenceRule; value=$Value; guidance="Inclua '$Identifier' no identificador." }
    }
    if (-not $candidate.StartsWith($Identifier,$comparison)) {
        return [ordered]@{ classification='DesvioLeve'; rule=$PrefixRule; value=$Value; guidance="Posicione '$Identifier' no inicio." }
    }
    [ordered]@{ classification='Aderente'; rule=$null; value=$Value; guidance='' }
}
function Get-EndpointSeverity {
    param([object[]]$Checks)
    if (@($Checks | Where-Object { $_.classification -eq 'Critico' }).Count) { return 'Critico' }
    if (@($Checks | Where-Object { $_.classification -eq 'Indeterminado' }).Count) { return 'Indeterminado' }
    if (@($Checks | Where-Object { $_.classification -eq 'DesvioLeve' }).Count) { return 'DesvioLeve' }
    'Aderente'
}
function Test-EndpointApiDirectory {
    param([string]$Path)
    $segments = $Path -split '[\\/]'
    for ($i=0; $i -lt ($segments.Count-1); $i++) {
        if ($segments[$i] -in @('definition','definitions') -and $segments[$i+1] -ieq 'API') { return $true }
    }
    $false
}
function Read-EndpointDefinitionXml {
    param([string]$Path)
    $archive = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $entries = @($archive.Entries | Where-Object { $_.FullName -match '^Definition_[^/\\]+\.xml$' })
        if ($entries.Count -ne 1) { throw 'Expected exactly one root Definition_*.xml.' }
        if ($entries[0].Length -gt 33554432) { throw 'Definition exceeds 32 MiB safety limit.' }
        $stream = $entries[0].Open()
        try {
            $settings = New-Object System.Xml.XmlReaderSettings
            $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
            $settings.XmlResolver = $null
            $settings.MaxCharactersInDocument = 33554432
            $reader = [Xml.XmlReader]::Create($stream,$settings)
            try {
                $xml = New-Object Xml.XmlDocument
                $xml.XmlResolver = $null
                $xml.PreserveWhitespace = $true
                $xml.Load($reader)
                if ($xml.DocumentElement.PSBase.Name -cne 'Product') { throw 'Unrecognized root element.' }
                return ,$xml
            } finally { $reader.Dispose() }
        } finally { $stream.Dispose() }
    } finally { $archive.Dispose() }
}
function Get-EndpointProperty {
    param([Xml.XmlElement]$Attribute,[string]$Name)
    $nodes = @($Attribute.SelectNodes('./ProductBackendInfo') | Where-Object { $_.GetAttribute('name') -ceq ('Skye.restEndpoint.'+$Name) })
    if ($nodes.Count -eq 0) { return [ordered]@{ state='Ausente'; value=$null } }
    if ($nodes.Count -ne 1) { return [ordered]@{ state='Duplicado'; value=$null } }
    $info = @($nodes[0].SelectNodes('./Info'))
    if ($info.Count -ne 1 -or @($info[0].SelectNodes('./*')).Count -gt 0) { return [ordered]@{ state='EstruturaDesconhecida'; value=$null } }
    $value = $info[0].InnerText
    $state = if ($value.Length -eq 0) { 'Vazio' } else { 'Presente' }
    [ordered]@{ state=$state; value=$value }
}
function Get-EndpointDefinitionResult {
    param([string]$Path,[string]$Identifier)
    $result = [ordered]@{ zip=$Path; name=''; modelType=''; eligible=$false; read=$false; status='ForaEscopo'; classification='Indeterminado'; nameCheck=$null; findings=@(); endpoints=@(); error=''; warnings=@() }
    try {
        $xml = Read-EndpointDefinitionXml $Path
        $root = $xml.DocumentElement
        $result.read = $true
        $result.name = $root.GetAttribute('name')
        $result.modelType = $root.GetAttribute('modelType')
        $inside = Test-EndpointApiDirectory ([IO.Path]::GetDirectoryName($Path))
        $hasIdentifier = $result.name.IndexOf($Identifier,[StringComparison]::OrdinalIgnoreCase) -ge 0
        if (-not $inside -and $hasIdentifier) {
            $result.findings += [ordered]@{ classification='Critico'; rule='EMC-007'; value=$Path; guidance='Localize a Definition mockada em definition(s)/API.' }
            $result.classification = 'Critico'
        }
        if ([string]::IsNullOrWhiteSpace($result.modelType)) {
            $result.status = 'Parcial'
            $result.warnings += 'EMC-008: modelType missing; eligibility undetermined.'
            return $result
        }
        if (-not $inside -or $result.modelType -ine 'api') {
            if ($inside) { $result.warnings += 'EMC-008: non-api Definition inside API.' }
            return $result
        }
        $result.eligible = $true
        $result.status = 'Concluido'
        $result.nameCheck = Get-EndpointNameCheck $result.name $Identifier 'EMC-001' 'EMC-002'
        if ($result.nameCheck.rule) { $result.findings += $result.nameCheck }
        foreach ($attribute in @($root.SelectNodes('.//ProductPolicyAttribute') | Where-Object { $_.GetAttribute('type') -ieq 'RESTEndpoint' })) {
            $properties = [ordered]@{}
            foreach ($key in @('servicePath','httpMethod','contentType','serviceAction','responseBody')) {
                $properties[$key] = Get-EndpointProperty $attribute $key
            }
            $name = $attribute.GetAttribute('name')
            $nameCheck = Get-EndpointNameCheck $name $Identifier 'EMC-003' 'EMC-004'
            $pathCheck = if ($properties.servicePath.state -in @('Duplicado','EstruturaDesconhecida')) {
                [ordered]@{ classification='Indeterminado'; rule=$null; value=$null; guidance='Resolva a ambiguidade de servicePath.' }
            } else { Get-EndpointNameCheck ([string]$properties.servicePath.value) $Identifier 'EMC-005' 'EMC-006' -Route }
            $diagnostics = @(foreach ($key in $properties.Keys) { if ($properties[$key].state -ne 'Presente') { "$key : $($properties[$key].state)" } })
            if ($pathCheck.classification -eq 'Indeterminado') { $result.status='Parcial' }
            $checks = @($nameCheck,$pathCheck)
            $result.endpoints += [ordered]@{ name=$name; type='RESTEndpoint'; properties=$properties; responseFormat=(Get-EndpointBodyFormat $properties.responseBody); nameCheck=$nameCheck; pathCheck=$pathCheck; classification=(Get-EndpointSeverity $checks); findings=@($checks | Where-Object { $_.rule }); diagnostics=$diagnostics }
        }
        if ($result.endpoints.Count -eq 0) {
            $result.status='SemDados'
            $result.warnings += 'No supported RESTEndpoint found.'
        }
        $result.classification = Get-EndpointSeverity (@($result.nameCheck)+@($result.endpoints))
        if ($result.status -ne 'Concluido' -and $result.classification -eq 'Aderente') { $result.classification='Indeterminado' }
    } catch {
        $result.status='Parcial'
        $result.error=$_.Exception.Message
        $result.classification='Indeterminado'
    }
    $result
}

# Detection only: never serialize parsed JSON/XML back over the original.
function Get-EndpointBodyFormat {
    param([System.Collections.IDictionary]$Property)
    if ($Property.state -ne 'Presente') { return $Property.state }
    $text=[string]$Property.value
    $trim=$text.Trim([char[]]@([char]32,[char]9,[char]10,[char]13))
    if (-not $trim) { return 'Texto' }
    if ($trim.StartsWith('<')) {
        $settings=New-Object Xml.XmlReaderSettings
        $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver=$null
        $settings.MaxCharactersInDocument=33554432
        $source=New-Object IO.StringReader($text)
        try {
            $reader=[Xml.XmlReader]::Create($source,$settings)
            try { while ($reader.Read()) {} } finally { $reader.Dispose() }
            return 'XML'
        } catch { return 'XMLInvalido' } finally { $source.Dispose() }
    }
    # JSON grammar validation without conversion, duplicate-key loss or numeric coercion.
    if ($trim -match '^[{\["0-9-]|^(true|false|null)(\s|$)') {
        $tokenPattern='\G[ \t\r\n]*(?:"(?:[^"\\\x00-\x1f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"|(?:-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)|true|false|null|[{}\[\],:])'
        $regex=New-Object Text.RegularExpressions.Regex($tokenPattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant,[TimeSpan]::FromSeconds(2))
        $stack=New-Object 'System.Collections.Generic.Stack[string]'
        $state='Value'
        $pos=0
        try {
            while ($pos -lt $trim.Length) {
                $match=$regex.Match($trim,$pos)
                if (-not $match.Success -or $match.Index -ne $pos) { return 'JSONInvalido' }
                $token=$match.Value.Trim()
                $pos+=$match.Length
                if ($state -in @('Value','ArrayFirst')) {
                    if ($state -eq 'ArrayFirst' -and $token -eq ']') {
                        $null=$stack.Pop()
                    } elseif ($token -eq '{') {
                        $stack.Push('Object'); $state='ObjectFirst'; continue
                    } elseif ($token -eq '[') {
                        $stack.Push('Array'); $state='ArrayFirst'; continue
                    } elseif ($token -in @('}',']',',',':')) { return 'JSONInvalido' }
                } elseif ($state -in @('ObjectFirst','Key')) {
                    if ($state -eq 'ObjectFirst' -and $token -eq '}') { $null=$stack.Pop() }
                    elseif ($token.StartsWith('"')) { $state='Colon'; continue }
                    else { return 'JSONInvalido' }
                } elseif ($state -eq 'Colon') {
                    if ($token -ne ':') { return 'JSONInvalido' }
                    $state='Value'; continue
                } elseif ($state -eq 'AfterObjectValue') {
                    if ($token -eq ',') { $state='Key'; continue }
                    if ($token -ne '}') { return 'JSONInvalido' }
                    $null=$stack.Pop()
                } elseif ($state -eq 'AfterArrayValue') {
                    if ($token -eq ',') { $state='Value'; continue }
                    if ($token -ne ']') { return 'JSONInvalido' }
                    $null=$stack.Pop()
                } else { return 'JSONInvalido' }
                $state=if ($stack.Count -eq 0) { 'Done' } elseif ($stack.Peek() -eq 'Object') { 'AfterObjectValue' } else { 'AfterArrayValue' }
            }
            if ($state -eq 'Done') { return 'JSON' }
            return 'JSONInvalido'
        } catch { return 'JSONIndeterminado' }
    }
    'Texto'
}
