# Central de Padrões Técnicos BC

Portal local de documentação técnica e auditoria de utilização e configuração de endpoints de mock em Definitions Skye. Nome provisório. O relatório de auditoria é a única saída; seu layout deriva da antiga V2, agora promovida ao formato primário. Não há servidor ou instalação de módulos externos.

## Atualização segura da cópia existente

Antes de trocar de branch ou atualizar, verifique git status e faça backup de config.json e relatórios. A configuração anteriormente rastreada foi retirada do índice nesta branch; o checkout pode removê-la se estiver limpa ou ser bloqueado se estiver modificada. Não descarte alterações locais. O histórico remoto não foi reescrito.

```powershell
Set-Location 'C:\IA-PROJETOS\github\bs-verificador-mock-ambiente'
git status
git branch --show-current
git remote -v
$backup = Join-Path $env:USERPROFILE ('bc-backup-' + (Get-Date -Format yyyyMMdd-HHmmss))
New-Item -ItemType Directory -Path $backup | Out-Null
if (Test-Path .\runtime\config.json) { Copy-Item .\runtime\config.json $backup }
if (Test-Path .\runtime\relatorios) { Copy-Item .\runtime\relatorios $backup -Recurse }
git fetch origin
```

Se houver alterações locais, preserve-as em backup externo e resolva antes da troca. Não faça reset/clean. Se a branch já existir localmente: `git switch estudo/interpretacao-estrutural-definitions`. Se existir apenas no GitHub: `git switch --track origin/estudo/interpretacao-estrutural-definitions`. Depois: `git pull --ff-only` e `git log -1 --oneline`. Não faça merge na main.

## Primeira execução

```powershell
.\iniciar.ps1
if (-not (Test-Path .\configuracoes\ambientes.psd1)) { Copy-Item .\configuracoes\ambientes.example.psd1 .\configuracoes\ambientes.psd1 }
```

Abra o inventário PSD1 e configure os caminhos externos reais. Transcreva cada lista de directories do JSON anterior para definitions no ambiente correspondente. Preserve nomes dos ambientes e o valor de attributeName em ferramentas/verificador-mock/runtime/config.psd1 se diferente de Mock. Os arquivos PSD1 usam contrabarra literal, sem escapes. Resources não é necessário à ferramenta atual. A configuração nova e a legada não são combinadas. Salve PSD1 em UTF-8 com BOM. Veja o manual de ambientes no portal.

```powershell
.\ferramentas\verificador-mock\runtime\verificar-mock.ps1
# Para descoberta explicitamente recursiva:
.\ferramentas\verificador-mock\runtime\verificar-mock.ps1 -Discovery Recursiva
```

Antes de auditar, confira os caminhos: ` .\ferramentas\verificador-mock\runtime\verificar-mock.ps1 -Environment DEV -ValidatePathsOnly`. Para listar subpastas inclua -Discovery Recursiva. A validação nova enumera somente metadados, informa caminhos efetivos, duplicações, erros de descoberta e quantidade de ZIPs elegíveis por diretório. Diretório vazio ou sem ZIP é aviso (código 0 se não houver erros); caminho inacessível, não diretório ou reparse point rejeitado retorna 2. A ausência de ZIPs não comprova aderência. Diagnósticos UNC podem não distinguir indisponibilidade de inexistência quando o Windows não fornece essa informação. Resources não é validado neste escopo. O modelo config.example.psd1 documenta directoryOverrides opcional.

Selecione escopo e ambiente. A execução parametrizada com -Environment e sem -Scope mantém Utilizacao. Endpoints percorre as raízes de Definitions recursivamente; Ambos combina resultados independentes em um único relatório. O HTML do relatório primário é salvo em ferramentas/verificador-mock/runtime/relatorios/<AMBIENTE>/ e aberto automaticamente. A opção -NoOpen destina-se a testes. Se precisar da entrada legada, restaure o JSON local do backup somente se não existir e execute .\runtime\verificar-mock.ps1; saída histórica continua em runtime/relatorios/. Não sobrescreva arquivos existentes.

## Uso

1. Abra index.html ou iniciar.ps1. Consulte Manuais > Utilização de mocks ou Configuração de endpoints de mock.
2. Configure ambientes e diretórios, consulte Ferramentas > Auditoria de Mocks.
3. Execute no PowerShell, selecione ambiente e descoberta; examine o relatório, filtros e ajuda.
4. Corrija no BC, exporte e repita. Teste funcionalmente em ambiente autorizado.

## Limites e fontes

A análise estática não executa serviços nem certifica conformidade. Código 0 não significa ausência de críticos. O motor de configuração de endpoints audita APIs RESTEndpoint estaticamente; a homologação corporativa continua pendente. Regras em docs/business-rules.md; arquitetura em docs/architecture.md; baseline em docs/baseline.md. O portal usa imagens representativas em HTML; não publica as capturas internas. A migração possui CI em Windows PowerShell 5.1/7 e testes em Edge; ainda exige validação com os diretórios e políticas reais antes da adoção. O detalhamento anterior pode ser consultado no commit f088e18861d5c25d94ea2291c1854aa6d5893e6b.

## Contrato e ajuda contextual

O motor de utilização oferece Invoke-MockUsageAudit, independente da gravação HTML; ver docs/contrato-motores.md. O relatório incorpora ações de correção por classificação e links para os procedimentos correspondentes. Arquivos não ZIP são registrados como ignorados, sem serem abertos. Diretórios vazios exigem revisão de cobertura.

## Migração automática opcional

Antes de criar qualquer PSD1 manualmente, use o JSON do backup externo. O migrador preserva a origem, rejeita destinos existentes e aceita `-WhatIf`:

```powershell
.\configuracoes\migrar-config-legada.ps1 -SourceJson (Join-Path $backup 'config.json') -WhatIf
.\configuracoes\migrar-config-legada.ps1 -SourceJson (Join-Path $backup 'config.json')
```

Revise os ambientes migrados, incluindo listas vazias (não executáveis até preencher definitions). Resources não é inventado. A migração não testa acesso aos diretórios. Execute a validação de caminhos separadamente.

Os novos arquivos seguem o nome `relatorio-mock-<AMBIENTE>-<DATA>-<HORA>.html`, sem sufixo de versão. Relatórios históricos permanecem intactos.

O relatório apresenta a situação da execução (Concluido, Parcial ou SemDados) em linguagem de leitura, com os totais de diretórios com e sem Definitions lidas. Diretórios com erro podem conter leituras parciais; essas dimensões não são mutuamente exclusivas. A ausência de Definitions não é um resultado de conformidade. O modelo PSD1 e os comandos da ferramenta podem ser copiados pelo portal; ao contrário das expressões Skye, o código comum preserva as quebras de linha.

A gravação do HTML reserva o nome de forma exclusiva no sistema de arquivos. Em colisão, utiliza o próximo sufixo livre, sem sobrescrever relatórios anteriores. O diagnóstico de caminhos também verifica reparse points quando invocado isoladamente, sem confiar em resultados prévios de descoberta.

O glossário permite pesquisa local por nome e conteúdo, sem distinção de acentos ou maiúsculas, preservando os links diretos para termos. A saída de relatórios rejeita ancestrais com reparse point; não redirecione a pasta de relatórios por junction ou symlink. A validação não protege contra mudanças maliciosas simultâneas do sistema de arquivos.

## Escopos de auditoria

```powershell
.\ferramentas\verificador-mock\runtime\verificar-mock.ps1 -Environment DEV -Scope Utilizacao
.\ferramentas\verificador-mock\runtime\verificar-mock.ps1 -Environment DEV -Scope Endpoints
.\ferramentas\verificador-mock\runtime\verificar-mock.ps1 -Environment DEV -Scope Ambos
```

O parâmetro opcional mockIdentifier no PSD1 da ferramenta é independente de attributeName. O default mock não exige migração. Endpoints não exige Resources. Para cobrir EMC-007 configure as raízes autorizadas que incluam API e seus irmãos. Preserve também os PSD1 locais e relatórios da nova estrutura em backup externo antes de atualizar.

## Fase 3 — identidade e escopo

Os motores compartilham leitura estrutural de ZIP/XML. Nome e tipo vêm de Product; o nome e caminho físicos do ZIP são apresentados separadamente. Endpoints considera modelType api em qualquer pasta autorizada; separa API convencional, mock declarado, possível inconsistência e finalidade indeterminada. EMC-007 continua independente. O nome lógico e as evidências estruturadas de RESTEndpoint determinam a finalidade; APIs convencionais não são contabilizadas como mocks aderentes. Utilização não filtra por tipo. Consulte docs/contrato-interpretacao-definitions.md e docs/matriz-aceite-fase3.md. A homologação depende da certificação final na issue #2.
