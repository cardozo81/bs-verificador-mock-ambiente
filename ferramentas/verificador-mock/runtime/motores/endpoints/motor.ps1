# Independent static endpoint rules. No execution of extracted content.
function Get-EndpointNameCheck {
    param([string]$Value,[string]$Identifier,[string]$PresenceRule,[string]$PrefixRule,[switch]$Route,[string]$ExpectedPrefix,[string]$ExpectedName)
    $comparison = [StringComparison]::OrdinalIgnoreCase
    $candidate = $Value
    if ($Route -and $candidate.StartsWith('/')) { $candidate = $candidate.Substring(1) }
    if ($candidate.IndexOf($Identifier,$comparison) -lt 0) {
        return [ordered]@{ classification='Critico'; rule=$PresenceRule; value=$Value; guidance="Inclua '$Identifier' no identificador." }
    }
    $exact = [StringComparison]::Ordinal
    if ($Route -and $PSBoundParameters.ContainsKey('ExpectedName') -and [string]::IsNullOrWhiteSpace($ExpectedName)) {
        return [ordered]@{ classification='Indeterminado'; rule=$null; value=$Value; guidance='Nome RESTEndpoint nao identificado para comparar a rota.' }
    }
    $valid = $candidate.StartsWith($Identifier,$exact)
    if ($Route -and $PSBoundParameters.ContainsKey('ExpectedName')) {
        $valid = $candidate.IndexOf($Identifier,$exact) -ge 0 -and [string]::Equals($candidate,$ExpectedName,$exact)
    } elseif (-not $Route) {
        $prefix = if ($PSBoundParameters.ContainsKey('ExpectedPrefix')) { $ExpectedPrefix } else { $Identifier }
        $valid = $candidate.IndexOf($Identifier,$exact) -ge 0 -and $candidate.StartsWith($prefix,$exact) -and $candidate.Length -gt $prefix.Length
    }
    if (-not $valid) {
        return [ordered]@{ classification='DesvioLeve'; rule=$PrefixRule; value=$Value; guidance="Revise a composicao, a capitalizacao e a correspondencia literal do identificador '$Identifier'." }
    }
    [ordered]@{ classification='Aderente'; rule=$null; value=$Value; guidance='' }
}
function Get-EndpointSeverity {
    param([object[]]$Checks)
    if (@($Checks | Where-Object { $_.classification -eq 'Critico' }).Count) { return 'Critico' }
    if (@($Checks | Where-Object { $_.classification -eq 'Indeterminado' }).Count) { return 'Indeterminado' }
    if (@($Checks | Where-Object { $_.classification -eq 'DesvioLeve' }).Count) { return 'DesvioLeve' }
    if (@($Checks | Where-Object { $_.classification -eq 'Aderente' }).Count) { return 'Aderente' }
    'NaoAplicavel'
}
function Test-EndpointApiDirectory {
    param([string]$Path)
    $segments = $Path -split '[\\/]'
    for ($i=0; $i -lt ($segments.Count-1); $i++) {
        if ($segments[$i] -in @('definition','definitions') -and $segments[$i+1] -ieq 'API') { return $true }
    }
    $false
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
    $result = [ordered]@{ zip=$Path; zipName=[IO.Path]::GetFileName($Path); name=''; modelType=''; eligible=$false; purpose='Indeterminada'; mockDeclared=$false; evidence=@(); read=$false; status='ForaEscopo'; classification='Indeterminado'; nameCheck=$null; findings=@(); endpoints=@(); error=''; warnings=@() }
    try {
        $package = Read-BcDefinitionPackage -Path $Path
        if ($package.diagnostics.status -ne 'Read') {
            $message = $package.diagnostics.errors -join '; '
            if ($message -like '*byte limit*') { $message = 'Definition exceeds 32 MiB safety limit.' }
            throw $message
        }
        $result.warnings += @($package.diagnostics.warnings | ForEach-Object { 'EMC-008: '+$_ })
        $root = $package.document.DocumentElement
        $result.read = $true
        $result.name = [string]$package.definition.name
        $result.modelType = [string]$package.definition.modelType
        $inside = Test-EndpointApiDirectory ([IO.Path]::GetDirectoryName($Path))
        $hasIdentifier = $result.name.IndexOf($Identifier,[StringComparison]::OrdinalIgnoreCase) -ge 0
        if (-not $inside -and $hasIdentifier) {
            $result.findings += [ordered]@{ classification='Critico'; rule='EMC-007'; value=$Path; guidance='Localize a Definition mockada em definition(s)/API.' }
            $result.classification = 'Critico'
        }
        $identityMissing = [string]::IsNullOrWhiteSpace($result.name)
        if ($identityMissing) { $result.status='Parcial' }
        if ([string]::IsNullOrWhiteSpace($result.modelType)) {
            $result.status = 'Parcial'
            $result.warnings += 'EMC-008: modelType missing; eligibility undetermined.'
            return $result
        }
        if ($result.modelType -ine 'api') {
            if (-not $identityMissing) { $result.purpose='NaoAplicavel'; if ($result.classification -ne 'Critico') { $result.classification='NaoAplicavel' } }
            if ($inside) { $result.warnings += 'EMC-008: non-api Definition inside API.' }
            return $result
        }
        $result.eligible = $true
        $result.mockDeclared = $hasIdentifier
        $result.status = 'Concluido'
        if ([string]::IsNullOrWhiteSpace($result.name)) {
            $result.nameCheck = [ordered]@{classification='Indeterminado';rule=$null;value=$result.name;guidance='Nome da Definition nao identificado.'}
            $result.status='Parcial'
            # Missing identity already reported by the shared structural reader.
        } elseif ($hasIdentifier) { $result.purpose='MockDeclarado'; $result.nameCheck = Get-EndpointNameCheck $result.name $Identifier 'EMC-001' 'EMC-002' }
        else { $result.nameCheck = [ordered]@{classification='NaoAplicavel';rule=$null;value=$result.name;guidance=''} }
        if ($result.nameCheck.rule) { $result.findings += $result.nameCheck }
        $endpointIndex=0
        foreach ($attribute in @($root.SelectNodes('.//ProductPolicyAttribute') | Where-Object { $_.GetAttribute('type') -ieq 'RESTEndpoint' })) {
            $endpointIndex++
            $properties = [ordered]@{}
            foreach ($key in @('servicePath','httpMethod','contentType','serviceAction','responseBody')) {
                $properties[$key] = Get-EndpointProperty $attribute $key
            }
            $name = $attribute.GetAttribute('name')
            $nameHasMock = $name.IndexOf($Identifier,[StringComparison]::OrdinalIgnoreCase) -ge 0
            $pathHasMock = $properties.servicePath.state -eq 'Presente' -and ([string]$properties.servicePath.value).IndexOf($Identifier,[StringComparison]::OrdinalIgnoreCase) -ge 0
            if ($nameHasMock) { $result.evidence += [ordered]@{ endpoint=$name; endpointIndex=$endpointIndex; property='name'; value=$name } }
            if ($pathHasMock) { $result.evidence += [ordered]@{ endpoint=$name; endpointIndex=$endpointIndex; property='servicePath'; value=$properties.servicePath.value } }
            $nameCheck = Get-EndpointNameCheck $name $Identifier 'EMC-003' 'EMC-004' -ExpectedPrefix $result.name
            $pathCheck = if ($properties.servicePath.state -in @('Duplicado','EstruturaDesconhecida')) {
                [ordered]@{ classification='Indeterminado'; rule=$null; value=$null; guidance='Resolva a ambiguidade de servicePath.' }
            } else { Get-EndpointNameCheck ([string]$properties.servicePath.value) $Identifier 'EMC-005' 'EMC-006' -Route -ExpectedName $name }
            if (-not $hasIdentifier) {
                $nameCheck = [ordered]@{classification='NaoAplicavel';rule=$null;value=$name;guidance=''}
                if ($pathCheck.classification -ne 'Indeterminado') { $pathCheck = [ordered]@{classification='NaoAplicavel';rule=$null;value=$properties.servicePath.value;guidance=''} }
                if ($identityMissing) {
                    $nameCheck.classification='Indeterminado'; $nameCheck.guidance='Finalidade nao identificada.'
                    $pathCheck.classification='Indeterminado'; $pathCheck.guidance='Finalidade nao identificada.'
                } elseif ($properties.servicePath.state -in @('Ausente','Vazio') -or [string]::IsNullOrWhiteSpace([string]$properties.servicePath.value)) {
                    $pathCheck.classification='Indeterminado'; $pathCheck.guidance='servicePath ausente ou vazio; evidencia incompleta.'
                }
            }
            if ([string]::IsNullOrWhiteSpace($name)) { $nameCheck=[ordered]@{classification='Indeterminado';rule=$null;value=$name;guidance='Nome RESTEndpoint nao identificado.'}; $result.status='Parcial' }
            $diagnostics = @(foreach ($key in $properties.Keys) { if ($properties[$key].state -ne 'Presente') { "$key : $($properties[$key].state)" } })
            if ($pathCheck.classification -eq 'Indeterminado') { $result.status='Parcial' }
            if ([string]::IsNullOrWhiteSpace($name)) { $result.warnings += "EMC-008: RESTEndpoint #$endpointIndex name missing." }
            if ($properties.servicePath.state -ne 'Presente' -or [string]::IsNullOrWhiteSpace([string]$properties.servicePath.value)) { $result.warnings += "EMC-008: RESTEndpoint #$endpointIndex servicePath incomplete ($($properties.servicePath.state))." }
            $checks = @($nameCheck,$pathCheck)
            $result.endpoints += [ordered]@{ name=$name; type='RESTEndpoint'; properties=$properties; responseFormat=(Get-EndpointBodyFormat $properties.responseBody); nameCheck=$nameCheck; pathCheck=$pathCheck; endpointIndex=$endpointIndex; mockRulesApplicable=$hasIdentifier; classification=(Get-EndpointSeverity $checks); findings=@($checks | Where-Object { $_.rule }); diagnostics=$diagnostics }
        }
        if (-not $identityMissing -and -not $hasIdentifier) {
            if ($result.evidence.Count -gt 0) {
                $result.purpose='PossivelInconsistencia'
                $result.nameCheck=[ordered]@{classification='Critico';rule='EMC-001';value=$result.name;guidance='Configuracao critica: nome da Definition sem identificador de mock, mas existem evidencias no nome RESTEndpoint ou servicePath. Corrija a declaracao ou as evidencias conforme a finalidade real.'}
                $result.findings += $result.nameCheck
            } elseif ($result.status -eq 'Concluido' -and $result.endpoints.Count -gt 0) { $result.purpose='ApiConvencional' }
        }
        if ($result.endpoints.Count -eq 0) {
            if ($result.status -ne 'Parcial') { $result.status='SemDados' }
            $result.warnings += 'No supported RESTEndpoint found.'
        }
        $result.classification = Get-EndpointSeverity (@($result.nameCheck)+@($result.endpoints)+@($result.findings))
        if ($result.purpose -eq 'ApiConvencional' -and $result.classification -eq 'Aderente') { $result.classification='NaoAplicavel' }
        if ($result.status -ne 'Concluido' -and $result.classification -in @('Aderente','NaoAplicavel')) { $result.classification='Indeterminado' }
    } catch {
        $result.status='Parcial'
        $result.error=$_.Exception.Message
        $result.warnings += 'EMC-008: structural read failed.'
        if ($result.classification -ne 'Critico' -and -not @($result.findings | Where-Object { $_.classification -eq 'Critico' }).Count) { $result.classification='Indeterminado' } else { $result.classification='Critico' }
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
    if ($trim -match '^[{\["0-9-]|^(true|false|null)(\s|$)|^//|^/\*') {
        $tokenPattern='\G[ \t\r\n]*(?://[^\r\n]*|/\*[\s\S]*?\*/|%\{[A-Za-z_][A-Za-z0-9_]*\}|"(?:[^"\\\x00-\x1f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"|(?:-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)|true|false|null|[{}\[\],:])'
        $regex=New-Object Text.RegularExpressions.Regex($tokenPattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant,[TimeSpan]::FromSeconds(2))
        $trailingWhitespace=[regex]::new('\G[ \t\r\n]*\z',[Text.RegularExpressions.RegexOptions]::CultureInvariant)
        $stack=New-Object 'System.Collections.Generic.Stack[string]'
        $state='Value'
        $pos=0
        try {
            while ($pos -lt $trim.Length) {
                if ($trailingWhitespace.IsMatch($trim,$pos)) { break }
                $match=$regex.Match($trim,$pos)
                if (-not $match.Success -or $match.Index -ne $pos) {
                    if ($state -eq 'Value' -and $stack.Count -gt 0 -and $stack.Peek() -eq 'Object' -and $trim.Substring($pos) -cmatch '\A[ \t\r\n]*%\{') { return 'JSONIndeterminado' }
                    return 'JSONInvalido'
                }
                $token=$match.Value.Trim()
                $pos+=$match.Length
                if ($token.StartsWith('//') -or $token.StartsWith('/*')) { continue }
                if ($token.StartsWith('%{') -and ($state -ne 'Value' -or $stack.Count -eq 0 -or $stack.Peek() -ne 'Object')) { return 'JSONInvalido' }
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
