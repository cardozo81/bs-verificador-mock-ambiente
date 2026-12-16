$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$runtime=Join-Path (Split-Path -Parent $PSScriptRoot) 'runtime'
. (Join-Path $runtime 'remediacao.ps1')
. (Join-Path $runtime 'apresentacao\relatorio.ps1')
function Assert-Suggestion($condition,[string]$message) { if (-not $condition) { throw $message } }
function New-TestInvoker([string]$service,[string]$classification='Critico',[bool]$direct=$false) {
    [ordered]@{id='SyntheticInvoker';brick='Root';service=$service; configurationClassification=$classification; related=(-not $direct); directMock=$direct; comment=[ordered]@{classification='NaoAplicavel'}}
}
$def=[ordered]@{name='Synthetic';zip='Synthetic.zip';found=$true;error='';locationErrors=@();attributeNameStatus='DesvioLeve';inputTypeStatus='Critico';invalidValue=$true;value='all';invokers=@()}
$def.invokers+=New-TestInvoker "%if(Synthetic.flag->rawValue=='01','http://localhost:8443/apis/SimProductOp','%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['Original']}')"
$def.invokers+=New-TestInvoker "%if(Synthetic.flag->rawValue=='','%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['Original']}','http://localhost:8443/apis/SimProductOp')"
$def.invokers+=New-TestInvoker 'http://localhost:8443/apis/SimProductOp' 'Critico' $true
$def.invokers+=New-TestInvoker "%if(Synthetic.flag->rawValue=='01' OR Synthetic.flag->rawValue=='ALL','http://localhost:8443/apis/SimProductOp','%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['Original']}')" 'DesvioLeve'
$def.invokers+=New-TestInvoker "%if(Synthetic.flag->rawValue=='01','http://localhost:8443/apis/ProductOpSim','%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['Original']}')"
$usage=[ordered]@{engine='utilizacao';attribute='Flag';folders=@([ordered]@{definitions=@($def)})}
$ep=[ordered]@{name='ProductOpSim';nameCheck=[ordered]@{classification='DesvioLeve'};pathCheck=[ordered]@{classification='DesvioLeve'};properties=[ordered]@{servicePath=[ordered]@{state='Presente';value='/ProductOpSim'}};comment=[ordered]@{classification='DesvioLeve'}}
$ed=[ordered]@{zip='synthetic.zip';name='SimProduct';read=$true;error='';mockDeclared=$true;nameCheck=[ordered]@{rule=$null};findings=@();endpoints=@($ep)}
$end=[ordered]@{engine='endpoints';mockIdentifier='Sim';folders=@([ordered]@{definitions=@($ed)})}
$payload=[ordered]@{engine='composicao';usage=$usage;endpoints=$end}
Add-BcMockSuggestions -Payload $payload -MockIdentifier 'Sim'
Assert-Suggestion ($def.suggestions.Count -eq 3) 'Expected three control suggestions'
Assert-Suggestion ($def.invokers[0].suggestions[0].value -ceq "%if(Synthetic.Flag->rawValue=='ALL' OR Synthetic.Flag->rawValue=='01', 'http://localhost:8443/apis/SimProductOp', '%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['Original']}')") 'Preserve numeric lexeme and YAML key'
Assert-Suggestion ($def.invokers[1].suggestions[0].state -eq 'Dependente') 'Documented initial convention needs human confirmation'
Assert-Suggestion ($def.invokers[1].suggestions[0].value -ceq "%if(Synthetic.Flag->rawValue=='ALL' OR Synthetic.Flag->rawValue=='0', 'http://localhost:8443/apis/SimProductOp', '%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['Original']}')") 'Use documented initial convention and preserve known destinations'
Assert-Suggestion ($def.invokers[1].suggestions[0].guidance -like '*não como valor identificado*') 'Do not present 0 as extracted evidence'
Assert-Suggestion ($def.invokers[2].suggestions[0].state -eq 'Indeterminado') 'Direct mock must not invent YAML'
Assert-Suggestion ($def.invokers[3].suggestions[0].value -ceq $def.invokers[0].suggestions[0].value) 'Reorder ALL'
Assert-Suggestion ($ep.suggestions[0].value -ceq 'SimProductOp') 'Endpoint name'
Assert-Suggestion ($ep.suggestions[1].value -ceq '/SimProductOp') 'Route matches endpoint'
Assert-Suggestion ($ep.consumerSuggestions.Count -eq 1) 'Consumer visible in RESTEndpoint'
Assert-Suggestion ($ep.consumerSuggestions[0].suggestion.value -ceq $def.invokers[0].suggestions[0].value) 'Complete consumer URL uses corrected route'
Assert-Suggestion ($ep.suggestions[2].state -eq 'Indeterminado') 'No invented comment'
Assert-Suggestion ($def.invokers[0].configurationClassification -eq 'Critico') 'Original severity changed'
foreach ($redesign in @($false,$true)) {
    $html=New-HtmlReport -Payload $payload -ManualHref '' -Redesign:$redesign
    $match=[regex]::Match($html,'id="report-data">([^<]+)</script>')
    $view=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($match.Groups[1].Value)) | ConvertFrom-Json
    Assert-Suggestion ($view.usage.folders[0].definitions[0].invokers[0].suggestions[0].value -ceq $def.invokers[0].suggestions[0].value) 'Suggestion missing from HTML'
    Assert-Suggestion ($html.Contains('Padrão não determinístico')) 'Suggestion UI missing'
}
# Same target from different names: no winner may depend on iteration order.
$ep2=[ordered]@{name='Op';nameCheck=[ordered]@{classification='Critico'};pathCheck=[ordered]@{classification='Critico'};properties=[ordered]@{servicePath=[ordered]@{state='Presente';value='/Op'}};comment=[ordered]@{classification='NaoAplicavel'}}
$ed.endpoints=@($ep,$ep2)
Add-BcMockSuggestions -Payload $payload -MockIdentifier 'Sim'
Assert-Suggestion ($ep.suggestions[0].state -eq 'Indeterminado' -and $ep2.suggestions[0].state -eq 'Indeterminado') 'Collision must block both candidates'
Write-Host 'PASS remediacao consultiva'
