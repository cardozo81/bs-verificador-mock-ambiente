# Central de Padrões Técnicos BC

Portal local de documentação técnica e Auditoria de Mocks em Definitions Skye. Reúne dois motores independentes: Utilização de mocks e Configuração de endpoints de mock. Não exige servidor ou módulos externos para a auditoria.

## Instalação, atualização e configuração

A branch oficial é `main`. Consulte [Instalação e atualização](instalacao/index.html) para os comandos de clone, criação não destrutiva dos PSD1, atualização Git e revisão eventual de parâmetros. Antes de atualizar, verifique o estado do Git e faça backup externo das configurações e relatórios. A exclusão pelo .gitignore não protege arquivos já rastreados.

Configure os caminhos externos em `configuracoes/ambientes.psd1` e, se necessário, os identificadores independentes em `ferramentas/verificador-mock/runtime/config.psd1`. Consulte [Ambientes e diretórios](configuracoes/index.html).

## Uso

1. Abra `index.html` no navegador.
2. Consulte o manual [Utilização de mocks](manuais/utilizacao-mocks/index.html) ou [Configuração de endpoints de mock](manuais/configuracao-endpoints-mock/index.html).
3. Valide os caminhos e execute a auditoria pelo procedimento em [Auditoria de Mocks](ferramentas/verificador-mock/index.html).
4. Revise os indicadores, evidências, cobertura e diagnóstico; corrija na origem autorizada, exporte novamente e repita a auditoria. Valide funcionalmente em ambiente autorizado.

## Limites e fontes

A análise estática não executa serviços nem certifica conformidade. Código 0 não significa ausência de críticos. O motor de configuração de endpoints audita APIs RESTEndpoint estaticamente; a homologação corporativa continua pendente. Regras em docs/business-rules.md; arquitetura em docs/architecture.md; baseline em docs/baseline.md. O portal usa imagens representativas em HTML; não publica as capturas internas. A migração possui CI em Windows PowerShell 5.1/7 e testes em Edge; ainda exige validação com os diretórios e políticas reais antes da adoção. O detalhamento anterior pode ser consultado no commit f088e18861d5c25d94ea2291c1854aa6d5893e6b.

## Contrato e ajuda contextual

O motor de utilização oferece Invoke-MockUsageAudit, independente da gravação HTML; ver docs/contrato-motores.md. O relatório incorpora ações de correção por classificação e links para os procedimentos correspondentes. Arquivos não ZIP são registrados como ignorados, sem serem abertos. Diretórios vazios exigem revisão de cobertura.

## Compatibilidade histórica — migração opcional (somente instalações legadas)

Somente se existir uma configuração JSON legada a migrar, antes de criar os PSD1, faça backup externo. O migrador preserva a origem, rejeita destinos existentes e aceita `-WhatIf`:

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

## Identidade e escopo

Os motores compartilham leitura estrutural de ZIP/XML. Nome e tipo vêm de Product; o nome e caminho físicos do ZIP são apresentados separadamente. Endpoints considera modelType api em qualquer pasta autorizada; separa API convencional, mock declarado, possível inconsistência e finalidade indeterminada. EMC-007 continua independente. O nome lógico e as evidências estruturadas de RESTEndpoint determinam a finalidade; APIs convencionais não são contabilizadas como mocks aderentes. Utilização não filtra por tipo. Consulte docs/contrato-interpretacao-definitions.md e docs/matriz-aceite-fase3.md. A homologação corporativa requer validação no ambiente autorizado.
