# Camada consultiva: consome resultados já auditados, sem alterar classificações.
# A composição carrega os motores em escopo local. Disponibilizar os validadores
# também neste escopo, sem invocar nenhuma auditoria nem modificar seus arquivos.
. (Join-Path $PSScriptRoot 'motores\utilizacao\motor.ps1')
. (Join-Path $PSScriptRoot 'motores\endpoints\motor.ps1')
function New-BcSuggestion {
    param([string]$Field,[AllowNull()][string]$Value,[string]$Guidance,[switch]$Dependent)
    $state = if ($null -eq $Value -or $Value.Length -eq 0) { 'Indeterminado' } elseif ($Dependent) { 'Dependente' } else { 'Deterministico' }
    [ordered]@{ field=$Field; state=$state; value=$Value; guidance=$Guidance }
}
function Test-BcSuggestionFinding($Classification) { $Classification -in @('Critico','DesvioLeve','Indeterminado') }
function Get-BcCommentSuggestion($Comment) {
    if ($null -eq $Comment -or -not (Test-BcSuggestionFinding $Comment.classification)) { return }
    $guide = switch ($Comment.classification) {
        'Critico' { 'Revise os blocos indicados no comentário original; corrija a sintaxe JSON/JSONC sem modificar os dados ou expressões Skye. Não há reparo único comprovado.' }
        'DesvioLeve' { 'Documente no comentário do atributo os exemplos reais de resposta JSON/JSONC, conforme o contrato da integração. Não invente payloads.' }
        default { 'Confirme a associação estrutural e o conteúdo do comentário no BC antes de editar.' }
    }
    New-BcSuggestion 'Comentário' $null $guide
}
function Get-BcSuggestionRoute([AllowNull()][string]$Value) {
    if ($null -ne $Value -and $Value.StartsWith('/')) { return $Value.Substring(1) }
    return $Value
}
function Get-BcSuggestionName {
    param([string]$Name,[string]$Identifier,[string]$Prefix,[string]$OldPrefix)
    if ([string]::IsNullOrWhiteSpace($Name) -or [string]::IsNullOrWhiteSpace($Identifier) -or [string]::IsNullOrWhiteSpace($Prefix) -or $Name -match '\s') { return }
    $cmp=[StringComparison]::OrdinalIgnoreCase
    if ($OldPrefix -and $Name.StartsWith($OldPrefix,$cmp) -and $Name.Length -gt $OldPrefix.Length) { return $Prefix+$Name.Substring($OldPrefix.Length) }
    if ($Name.StartsWith($Prefix,$cmp) -and $Name.Length -gt $Prefix.Length) { return $Prefix+$Name.Substring($Prefix.Length) }
    if ($Name.Equals($Prefix,$cmp) -or ($OldPrefix -and $Name.Equals($OldPrefix,$cmp))) { return }
    $pos=$Name.IndexOf($Identifier,$cmp)
    $tail=$Name
    if ($pos -ge 0) {
        if ($Name.IndexOf($Identifier,$pos+$Identifier.Length,$cmp) -ge 0) { return }
        $tail=$Name.Remove($pos,$Identifier.Length)
    }
    if ($Prefix.StartsWith($Identifier,[StringComparison]::Ordinal)) {
        $product=$Prefix.Substring($Identifier.Length)
        if ($product -and $tail.StartsWith($product,$cmp)) { $tail=$tail.Substring($product.Length) }
    }
    if ($tail.Length -gt 0) { return $Prefix+$tail }
}
function Get-BcUsageServiceSuggestion {
    param($Definition,$Invoker,[string]$Attribute,[string]$Identifier,$RoutePlans)
    $service=[string]$Invoker.service
    $flag=Test-BcSuggestionFinding $Invoker.configurationClassification
    # Dependências de rota não alteram a classificação original do consumidor.
    if (-not $flag) {
        if (-not $Invoker.related -or $Invoker.configurationClassification -ne 'Aderente') { return }
        $changed=@($RoutePlans | Where-Object { $_.oldRoute -and $_.newRoute -and $_.oldRoute -cne $_.newRoute -and $service.Contains("http://localhost:8443/apis/$($_.oldRoute)'") })
        if ($changed.Count -eq 0) { return }
    }
    if ([string]::IsNullOrWhiteSpace($Identifier) -or [string]::IsNullOrWhiteSpace($Attribute) -or -not $Definition.found -or $Definition.error -or $Definition.locationErrors.Count -gt 0) {
        return New-BcSuggestion 'Service > URL' $null 'Confirme o atributo de controle único na brick root, a identidade da Definition e os identificadores configurados antes de reconstruir o Service.'
    }
    if ($Invoker.directMock) {
        return New-BcSuggestion 'Service > URL' $null ('Mock direto: rota atual: '+$service+'. Identifique a propriedade YAML do destino real e a condição numérica individual. Configure o IF com ALL OR número, mock no ramo verdadeiro e Basic + propriedade original no ramo falso.')
    }
    $ref='(?i:'+ [regex]::Escape([string]$Definition.name)+ '\.'+[regex]::Escape($Attribute)+')->rawValue'
    # Reconhecer somente a condição de controle e dois ramos com limites inequívocos.
    $q=[string][char]39
    $term=$ref+'(?<op>==|!=)'+$q+'(?<n>[^'+$q+']*)'+$q
    $local='http://localhost:8443/apis/(?<route>[^'+$q+'\s]+)'
    $real='%\{SkyeConfigurationProperty\['+$q+'Basic'+$q+'\]\}%\{SkyeConfigurationProperty\['+$q+'(?<property>[^'+$q+']+)'+$q+'\]\}'
    $condition=$term+'(?:\s+OR\s+'+$term+')?'
    $pattern='\A%if\(\s*'+$condition+'\s*,\s*'+$q+'(?<mock>'+ $local+')'+$q+'\s*,\s*'+$q+'(?<real>'+$real+')'+$q+'\s*\)\z'
    $m=[regex]::Match($service,$pattern)
    $reverse=$false
    if (-not $m.Success) {
        $pattern='\A%if\(\s*'+$condition+'\s*,\s*'+$q+'(?<real>'+$real+')'+$q+'\s*,\s*'+$q+'(?<mock>'+$local+')'+$q+'\s*\)\z'
        $m=[regex]::Match($service,$pattern)
        $reverse=$m.Success
    }
    if (-not $m.Success) {
        return New-BcSuggestion 'Service > URL' $null 'Revise a estrutura completa no BC: identifique a condição numérica, o endpoint local e a propriedade YAML original. Preserve parâmetros, URLs remotas, condições internas e resolvedores adicionais; não os substitua sem equivalência funcional comprovada.'
    }
    $route=$m.Groups['route'].Value
    $planned=@($RoutePlans | Where-Object { $_.oldRoute -ieq $route })
    $routeGuide=''
    $dependent=$Definition.attributeNameStatus -eq 'DesvioLeve'
    if ($planned.Count -gt 1) { return New-BcSuggestion 'Service > URL' $null 'A rota local corresponde a mais de um RESTEndpoint inventariado. Identifique o destino correto no BC.' }
    if ($planned.Count -eq 1 -and $planned[0].newRoute -and $planned[0].oldRoute -ceq $route -and $planned[0].newRoute -cne $route) {
        $route=$planned[0].newRoute
        $dependent=$true
        $routeGuide=' Adeque primeiro o RESTEndpoint e seu servicePath para a rota sugerida; revise todos os consumidores.'
    }
    $nums=@($m.Groups['n'].Captures | ForEach-Object { $_.Value } | Where-Object { Test-NonNegativeNumber $_ })
    $other=@($m.Groups['n'].Captures | ForEach-Object { $_.Value } | Where-Object { -not (Test-NonNegativeNumber $_) -and $_ -ine 'ALL' })
    $conditions=@($m.Groups['n'].Captures | ForEach-Object { $_.Value })
    # Manual: 0 é a condição inicial convencional, não um valor inferido do
    # Default value. Só propô-lo quando o IF antigo compara exclusivamente
    # vazio e os dois destinos foram reconhecidos. A mudança é dependente
    # de homologação funcional; não é equivalência comprovada.
    $initialConvention=$conditions.Count -eq 1 -and $conditions[0] -ceq ''
    if (-not $initialConvention -and ($reverse -or $nums.Count -ne 1 -or $other.Count -gt 0 -or @($m.Groups['op'].Captures | Where-Object { $_.Value -ne '==' }).Count -gt 0)) {
        $guide='Identifique o número individual de acionamento e valide a inversão dos ramos, se existente. Não derive o número do Default value. Use ALL OR número, o mock no ramo verdadeiro e o destino original no falso. Rota identificada: '+$route+'. Propriedade YAML identificada: '+$m.Groups['property'].Value+'.'+$routeGuide
        return New-BcSuggestion 'Service > URL' $null $guide
    }
    if ($planned.Count -eq 1 -and (-not $planned[0].newRoute -or $planned[0].oldRoute -cne $m.Groups['route'].Value)) {
        return New-BcSuggestion 'Service > URL' $null 'A rota inventariada tem adequação não comprovada ou capitalização divergente. Resolva o RESTEndpoint e confirme o destino antes de editar o Service.'
    }
    if ($route.IndexOf($Identifier,[StringComparison]::Ordinal) -lt 0) {
        return New-BcSuggestion 'Service > URL' $null ('Confirme a rota mockada aderente no inventário. Não altere o nome ou a capitalização da rota sem comprovar o RESTEndpoint correspondente. Rota atual: '+$route+'.')
    }
    $reference=$Definition.name+'.'+$Attribute+'->rawValue'
    $number=if ($initialConvention) { '0' } else { $nums[0] }
    # Mesmo modelo literal da documentação, com substituição apenas dos
    # componentes identificados e a condição inicial explicitamente documentada.
    $candidate="%if($reference=='ALL' OR $reference=='$number', 'http://localhost:8443/apis/$route', '$($m.Groups['real'].Value)')"
    $minor=@()
    $critical=@(Get-HttpInvokerCriticalConfigurationReasons -ServiceText $candidate -ProductName $Definition.name -AttributeName $Attribute -MockIdentifier $Identifier -MinorReasons ([ref]$minor))
    if ($critical.Count -gt 0 -or $minor.Count -gt 0) { return New-BcSuggestion 'Service > URL' $null 'A reconstrução não passou pelo validador vigente. Revise manualmente o Service.' }
    if ($initialConvention) {
        $dependent=$true
        $guide='Substitua o Service > URL completo somente após validar a intenção de acionamento. O IF anterior não declara número individual: foi proposto 0 como condição inicial convencional do manual, não como valor identificado. A expressão muda a lógica de acionamento anterior; confirme se deve utilizar 0 ou outro número seletivo e valide os ramos mock e original.'+$routeGuide
    } else {
        $guide='Substitua o Service > URL completo. Foram preservados o número lexical, a propriedade original e a rota identificada (ou sua adequação vinculada). Confirme o acionamento por ALL e a equivalência funcional.'+$routeGuide
    }
    if ($Definition.attributeNameStatus -eq 'DesvioLeve') { $guide+=' Adeque também o nome do atributo de controle na root e as referências existentes.' }
    New-BcSuggestion 'Service > URL' $candidate $guide -Dependent:$dependent
}
function Add-BcMockSuggestions {
    param([System.Collections.IDictionary]$Payload,[AllowEmptyString()][string]$MockIdentifier)
    $usage=if ($Payload.engine -eq 'utilizacao') { $Payload } elseif ($Payload.engine -eq 'composicao') { $Payload.usage }
    $end=if ($Payload.engine -eq 'endpoints') { $Payload } elseif ($Payload.engine -eq 'composicao') { $Payload.endpoints }
    $plans=@()
    if ($null -ne $end) {
        $identifier=[string]$end.mockIdentifier
        $defs=@(foreach ($f in $end.folders) { foreach ($d in $f.definitions) { $d } })
        foreach ($d in $defs) {
            $d.suggestions=@()
            $prefix=[string]$d.name
            $nameRule=if ($null -ne $d.nameCheck) { $d.nameCheck.rule }
            if ($nameRule -eq 'EMC-001') {
                $d.suggestions+=New-BcSuggestion 'Nome da Definition' $null 'Confirme a finalidade real da API: se mock, declare o identificador no nome e revise os endpoints; se convencional, remova a evidência indevida. Não renomeie automaticamente.'
            } elseif ($nameRule -eq 'EMC-002') {
                $newName=Get-BcSuggestionName $d.name $identifier $identifier ''
                if ($newName -and (Get-EndpointNameCheck $newName $identifier 'EMC-001' 'EMC-002').classification -eq 'Aderente' -and @($defs | Where-Object { $_.zip -cne $d.zip -and $_.name -ieq $newName }).Count -eq 0) {
                    $prefix=$newName
                    $d.suggestions+=New-BcSuggestion 'Nome da Definition' $prefix 'Renomeie a Definition e revise os nomes, rotas e referências dependentes. Confirme a inexistência de colisões fora do inventário.' -Dependent
                } else { $d.suggestions+=New-BcSuggestion 'Nome da Definition' $null 'Determine o complemento do nome ou resolva a colisão com outra Definition antes de renomear.' }
            }
            if (@($d.findings | Where-Object { $_.rule -eq 'EMC-007' }).Count) { $d.suggestions+=New-BcSuggestion 'Localização da Definition' $null 'Confirme a finalidade e organize a Definition em definition(s)/API conforme a regra EMC-007. Revise referências e estrutura de exportação.' }
            foreach ($ep in $d.endpoints) {
                $ep.suggestions=@()
                $ep.consumerSuggestions=@()
                $path=$ep.properties.servicePath
                $oldRoute=if ($path.state -eq 'Presente') { Get-BcSuggestionRoute $path.value }
                $newName=$null
                $newRoute=$null
                if ($d.mockDeclared -and $d.read -and -not $d.error -and ($nameRule -ne 'EMC-002' -or $prefix -cne $d.name)) {
                    if ($ep.nameCheck.classification -eq 'Aderente' -and $prefix -ceq $d.name) { $newName=$ep.name }
                    elseif ($ep.nameCheck.classification -ne 'Indeterminado') { $newName=Get-BcSuggestionName $ep.name $identifier $prefix $d.name }
                    if ($newName -and (Get-EndpointNameCheck $newName $identifier 'EMC-003' 'EMC-004' -ExpectedPrefix $prefix).classification -ne 'Aderente') { $newName=$null }
                    if ($newName -and $path.state -notin @('Duplicado','EstruturaDesconhecida')) {
                        $newRoute=$newName
                        if ((Get-EndpointNameCheck $newRoute $identifier 'EMC-005' 'EMC-006' -Route -ExpectedName $newName).classification -ne 'Aderente') { $newRoute=$null }
                    }
                }
                $plans+= [pscustomobject]@{ definition=$d; endpoint=$ep; oldRoute=$oldRoute; newRoute=$newRoute; newName=$newName; prefix=$prefix }
            }
        }
        # Detectar todos os conflitos antes de invalidar candidatos (independente da ordem).
        $conflicts=@(foreach ($p in $plans) {
            $candidate=$p.newName
            if ($candidate -and @($plans | Where-Object { -not [object]::ReferenceEquals($_,$p) -and ($_.endpoint.name -ieq $candidate -or $_.oldRoute -ieq $candidate -or $_.newName -ieq $candidate -or $_.newRoute -ieq $candidate) }).Count -gt 0) { $p }
        })
        foreach ($p in $conflicts) { $p.newName=$null; $p.newRoute=$null }
        foreach ($p in $plans) {
            $ep=$p.endpoint; $d=$p.definition
            $nameNeeded=(Test-BcSuggestionFinding $ep.nameCheck.classification) -or ($d.mockDeclared -and $p.prefix -cne $d.name)
            $pathNeeded=(Test-BcSuggestionFinding $ep.pathCheck.classification) -or ($d.mockDeclared -and (($p.newName -and $p.newName -cne $ep.name) -or $p.prefix -cne $d.name))
            if ($nameNeeded) {
                $ep.suggestions+=New-BcSuggestion 'Nome do RESTEndpoint' $p.newName 'Use o nome lógico completo da Definition seguido do complemento da operação, preservando os termos originais. Se não houver sugestão, confirme a identidade, finalidade ou colisões. Revise servicePath e consumidores.' -Dependent
            }
            if ($pathNeeded) {
                $pathValue=if ($p.newRoute) { if ([string]$ep.properties.servicePath.value -clike '/*' -or $ep.properties.servicePath.state -in @('Ausente','Vazio')) { '/'+$p.newRoute } else { $p.newRoute } }
                $ep.suggestions+=New-BcSuggestion 'Service path' $pathValue 'Faça o servicePath corresponder literalmente ao nome final do RESTEndpoint (barra inicial opcional). Confirme a unicidade da rota e atualize os consumidores; resolva antes qualquer ambiguidade de propriedade.' -Dependent
            }
            $ep.suggestions+=@(Get-BcCommentSuggestion $ep.comment)
        }
    }
    if ($null -ne $usage) {
        $attribute=[string]$usage.attribute
        foreach ($f in $usage.folders) { foreach ($d in $f.definitions) {
            $d.suggestions=@()
            if ($d.found -and -not $d.error) {
                if ($d.attributeNameStatus -eq 'DesvioLeve') { $d.suggestions+=New-BcSuggestion 'Nome do atributo de controle' $attribute 'Renomeie na brick root e revise as referências ao atributo em todos os HTTPInvokers.' -Dependent }
                if ($d.inputTypeStatus -eq 'Critico') { $d.suggestions+=New-BcSuggestion 'Input type' 'Hidden Field' 'Selecione Hidden Field no BC (HiddenField no XML).' }
                if ($d.invalidValue) {
                    $v=$null
                    if ([string]$d.value -ieq 'ALL') { $v='ALL' }
                    if ($v -and -not (Test-ValidMockDefaultValue $v)) { $v=$null }
                    $d.suggestions+=New-BcSuggestion 'Default value' $v 'Confirme a intenção de ativação: vazio desativa, ALL ativa todos, inteiro lexical não negativo seleciona a condição individual. Não calcule nem escolha um número arbitrário.'
                }
            }
            if ($d.found -and $d.inputTypeStatus -eq 'Indeterminado') { $d.suggestions+=New-BcSuggestion 'Input type' $null 'Confirme no BC o Input type do atributo único na root. O padrão requer Hidden Field, mas a evidência exportada é insuficiente.' }
            if ($d.locationErrors.Count -gt 0) { $d.suggestions+=New-BcSuggestion 'Localização do atributo' $null 'Revise os atributos nas bricks internas e mantenha o controle único na brick root. Confirme as referências antes de mover ou remover.' }
            foreach ($i in $d.invokers) {
                $i.suggestions=@(Get-BcUsageServiceSuggestion $d $i $attribute $MockIdentifier $plans)
                $i.suggestions+=@(Get-BcCommentSuggestion $i.comment)
                # Exibir o URL completo de cada consumidor no próprio RESTEndpoint,
                # apenas quando a rota literal identifica um único destino no inventário.
                $serviceSuggestion=@($i.suggestions | Where-Object { $_.field -eq 'Service > URL' })
                if ($serviceSuggestion.Count -gt 0) {
                    $routeMatches=@([regex]::Matches([string]$i.service,'http://localhost:8443/apis/([^''\s,]+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -CaseSensitive -Unique)
                    foreach ($route in $routeMatches) {
                        $linked=@($plans | Where-Object { $_.oldRoute -ieq $route })
                        if ($linked.Count -eq 1 -and $linked[0].oldRoute -ceq $route -and $linked[0].definition.mockDeclared) {
                            $linked[0].endpoint.consumerSuggestions+= [ordered]@{
                                definition=$d.name; zip=$d.zip; brick=$i.brick; id=$i.id
                                current=[string]$i.service; suggestion=$serviceSuggestion[0]
                            }
                        }
                    }
                }
            }
        } }
    }
}
