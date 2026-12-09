# Verificador de configuração de mock para Skye

## Objetivo

O verificador é um programa local para Windows que examina arquivos ZIP de definições (definitions) da plataforma no-code Skye, usados pelo e-commerce Bradesco Seguros. Para cada ambiente configurado, ele analisa os ZIPs dos diretórios informados, localiza o atributo definido em `attributeName` e rastreia os HTTPInvokers relacionados a esse atributo.

O objetivo é ajudar a identificar:

- se o mock está ativo na definição e qual é o valor configurado;
- quais HTTPInvokers usam o atributo de mock;
- se o `service` desses HTTPInvokers segue a sintaxe esperada;
- quais endpoints locais indicam mock direto ou uma configuração aderente;
- quais definições e HTTPInvokers precisam de revisão.

O resultado são dois relatórios HTML da mesma análise, salvos em `runtime/relatorios/<AMBIENTE>/`. Somente a V2 é aberta automaticamente no navegador padrão. A análise é estática: o programa lê a configuração nos ZIPs, mas não executa endpoints nem comprova o comportamento em runtime.

## Estrutura do projeto

- `runtime/`: isola os arquivos necessários para executar a aplicação:
  - `runtime/verificar-mock.ps1`: script que analisa os ZIPs e gera os dois relatórios.
  - `runtime/relatorio-v2.ps1` e `runtime/relatorio-v2.template.html`: apresentação V2, sem leitura adicional de ZIP/XML.
  - `runtime/config.json`: configuração editável do atributo, dos ambientes e dos diretórios.
  - `runtime/relatorios/<AMBIENTE>/`: relatórios HTML gerados por ambiente.
- `README.md`: objetivo, requisitos, regras de análise e instruções de uso.
- `docs/`: documentação de arquitetura, regras de negócio e orientação para agentes.
- `AGENTS.md` e `CLAUDE.md`: instruções para agentes compatíveis com Codex/ChatGPT e Claude Code.
- `.github/copilot-instructions.md`: instruções do GitHub Copilot.
- `.claude/skills/skye-mock-definition-audit/SKILL.md`: skill de auditoria Skye para Claude Code, também referenciada pelas instruções compartilhadas.

O script, a configuração e a pasta de relatórios ficam juntos em `runtime/`, pois o programa resolve `config.json` e `relatorios/` relativamente ao diretório do próprio script. A documentação e as instruções dos agentes permanecem fora dessa pasta.

## Requisitos e dependências

- Windows com Windows PowerShell 5.1 ou PowerShell 7 ou superior.
- Acesso de leitura aos diretórios e arquivos ZIP configurados.
- Permissão de escrita em `runtime/` para criar `runtime/relatorios/<AMBIENTE>/` e salvar o relatório.
- ZIPs contendo a estrutura de definição Skye esperada.

Não é necessário instalar módulos, pacotes ou ferramentas externas. O script usa bibliotecas incluídas no .NET para ler ZIP e XML. A autoverificação confere os recursos locais; como não há dependências externas, nenhum download é feito.

## Configuração

Edite `runtime/config.json` em um editor de texto e salve-o como UTF-8. O script lê essa codificação explicitamente, inclusive em caminhos que contenham acentos.

- `attributeName`: nome/ID do atributo a procurar. O valor padrão é `mock`; o nome precisa corresponder exatamente, mas a comparação não diferencia maiúsculas de minúsculas.
- `environments`: objeto cujas chaves definem as opções apresentadas no menu inicial. É possível adicionar ou remover ambientes.
- `directories`: caminhos absolutos dos diretórios que devem ser analisados para aquele ambiente.

Exemplo:

```json
{
  "attributeName": "mock",
  "environments": {
    "DEV": {
      "directories": [
        "D:\\Skye\\DEV\\ProductA",
        "D:\\Skye\\DEV\\ProductB"
      ]
    },
    "UAT": {
      "directories": [
        "D:\\Skye\\UAT\\ProductA"
      ]
    }
  }
}
```

Cada diretório deve ser declarado no ambiente correspondente. O programa analisa apenas arquivos `.zip` que estejam diretamente dentro desses diretórios; não percorre subpastas. Alterações em `runtime/config.json` entram em vigor na próxima execução. Durante uma execução, é usada a configuração carregada no início.

## Fluxo da análise

1. O script verifica os requisitos locais e lê `runtime/config.json`.
2. O usuário seleciona um dos ambientes configurados.
3. São analisados os arquivos `.zip` encontrados no nível imediato dos diretórios daquele ambiente.
4. Cada ZIP é tratado como uma definition. O nome da definition é o nome do arquivo sem a extensão `.zip`.
5. O script procura a definição `Definition_*.xml` e o atributo configurado.
6. Os HTTPInvokers são identificados e classificados conforme a relação com o atributo e o conteúdo de `service`.
7. Ao final, o script grava os relatórios V1 e V2 a partir dos mesmos resultados em memória, informa os caminhos e abre somente a V2 no navegador padrão.

Erros de um ZIP ou diretório são registrados no relatório e não interrompem a análise dos demais arquivos.

## Regras de análise

### Atributo e default value

- O ZIP deve conter exatamente uma definição `Definition_*.xml` na raiz do arquivo. O nome do produto raiz deve corresponder ao nome do ZIP sem a extensão.
- O atributo é procurado na raiz do produto, na propriedade `name` de `ProductPolicyAttribute`. A comparação com `attributeName` é exata, sem diferenciar maiúsculas de minúsculas.
- O `attributeName` pode existir somente na brick root da definition. Se o mesmo atributo for encontrado dentro de uma `ProductBrick` interna, o relatório aponta erro crítico de configuração com o nome da brick; o alerta também aparece no resumo mesmo quando os filtros ocultam a definition.
- A ausência do atributo é reportada como `Sem atributo`; não é contabilizada como mock inativo.
- Um valor `null` ou uma string vazia significa mock inativo. Qualquer caractere torna o mock ativo, inclusive espaços. O script não remove espaços antes de avaliar o estado.
- Um `default value` vazio não é erro por si só: o mock permanece inativo, sem interpretação, e o relatório exibe `[UNDEFINED]` em itálico.
- O `default value` (valor padrão) é obtido do XML, resolvendo a referência de `DefinitionValueRelation` para `ProductValue`.
- Para ativar o mock, o valor deve ser exatamente `ALL` (em maiúsculas) ou um número maior ou igual a zero. A interpretação é informativa: `ALL` indica ativação para todos os mocks; um número indica ativação quando o atributo tiver aquele valor.
- Valores com espaços em branco, `all` em minúsculas, negativos ou não numéricos são destacados no relatório. Para valores não vazios, uma linha explica a interpretação ou o motivo da invalidade; um valor vazio continua sendo mock inativo e não recebe interpretação. O destaque não altera as contagens de mock ativo/inativo.
- Um espaço comum é exibido como `[SPACE]`; tabulações, quebras de linha e outros caracteres não visíveis são exibidos pelo código Unicode, como `[U+0009]`, `[U+000A]` e `[U+00A0]`. Um `rawValue` vazio em uma condição de service aparece como `[EMPTY]` e continua sendo erro crítico de sintaxe; isso é diferente do `default value` vazio do atributo.

### Histórico

O arquivo `Editor/History.log` é consultado somente quando o atributo existe e seu `default value` não está vazio. O relatório pode apresentar o usuário e a data/hora da alteração mais recente de `DefaultValue` para o atributo e o produto raiz. Se o histórico não tiver essa informação, os campos aparecem como indisponíveis.

O histórico não determina o estado atual do mock: a fonte do valor atual é a definição XML. Se o valor atual divergir do último valor registrado no histórico, o relatório sinaliza a divergência.

### HTTPInvokers e classificação dos endpoints

- São identificados os atributos `ProductPolicyAttribute` cujo delegate seja `HTTPInvokerServiceDelegate`, tenham ou não relação com o atributo configurado.
- A relação é determinada dinamicamente pela referência `<nome-do-produto>.<attributeName>->` em `Skye.httpInvoker.url`. IDs de HTTPInvoker não são predefinidos.
- HTTPInvokers relacionados e não relacionados são listados. A validação estrita da sintaxe abaixo se aplica somente aos relacionados.
- Um `service` que comece literalmente com `http://localhost` ou `https://localhost`, usando o host `localhost` exato e com porta opcional, é classificado pelo texto integral, sem diferenciar maiúsculas de minúsculas:
  - se contiver `mock`, é apontado como possível mock direto, sem roteamento pelo atributo;
  - se não contiver `mock` e não tiver erro crítico de configuração, é considerado uma configuração direta aderente no endpoint de destino.
- Services dentro de expressões, como `%if(...)`, não são considerados iniciados diretamente por uma URL local.

### Sintaxe exigida para HTTPInvokers relacionados

O `service` deve corresponder a uma das duas formas abaixo. A ordem entre `ALL` e o número pode variar; os demais elementos e a ordem dos ramos devem ser mantidos:

```text
%if(<definition>.<attributeName>->rawValue=='ALL' OR <definition>.<attributeName>->rawValue=='<numero>', 'http://localhost:8443/apis/<endpoint_mock>', '%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['<endpoint_original>']}')
```

```text
%if(<definition>.<attributeName>->rawValue=='<numero>' OR <definition>.<attributeName>->rawValue=='ALL', 'http://localhost:8443/apis/<endpoint_mock>', '%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['<endpoint_original>']}')
```

- `<definition>` é o nome do produto raiz da definition analisada.
- `<attributeName>` é o valor configurado em `config.json`.
- `ALL` deve estar em maiúsculas e exatamente uma das condições deve ser um número maior ou igual a zero. Condição vazia, dois `ALL`, ausência de `ALL`, `all` em minúsculas e valor não numérico ou negativo são erros críticos.
- O ramo verdadeiro aponta para `http://localhost:8443/apis/<endpoint_mock>`. O trecho `<endpoint_mock>` deve conter `mock`, sem diferenciar maiúsculas de minúsculas.
- O ramo `else` usa os resolvedores `Basic` e `<endpoint_original>`. O nome da propriedade original não pode estar vazio.
- Qualquer divergência de sintaxe é reportada como erro crítico de configuração.

## Relatório HTML

A V1 mantém o nome `relatorio-mock-<AMBIENTE>-<data-hora>.html`. A V2 usa o sufixo `-v2` antes de `.html` (com sufixo numérico em caso de colisão). Ambas são gravadas na pasta `runtime/relatorios/<AMBIENTE>/`, criada automaticamente quando necessário. Ao terminar a análise, somente a V2 é aberta automaticamente; a V1 permanece disponível para abertura manual.

O relatório apresenta:

- ambiente selecionado, diretórios analisados e horários de início, fim e duração;
- totais do ambiente e de cada diretório, incluindo mocks ativos/inativos, atributos ausentes, erros e classificações de HTTPInvoker; o número de definitions lidas aparece no resumo por diretório;
- uma seção por ZIP, com o caminho do arquivo como título da tabela de metadados;
- status, default value, marcadores de whitespace e, quando aplicável, interpretação do valor, usuário e data/hora da alteração;
- todos os HTTPInvokers encontrados, seus bricks, relação `Sim`/`Não` com o atributo, classificação do endpoint, erros críticos e texto de `service`;
- erros de leitura e de configuração encontrados durante a varredura.
- definitions agrupadas por diretório expansível/recolhível, com pesquisa pelo nome da definition.

Para a arquitetura, regras detalhadas e instruções para agentes de IA, consulte [`docs/architecture.md`](docs/architecture.md), [`docs/business-rules.md`](docs/business-rules.md) e [`docs/ai-agent-guide.md`](docs/ai-agent-guide.md).

O status `Mock ativo` e as mensagens de interpretação são exibidos em vermelho. As linhas de HTTPInvoker sem erro crítico têm somente uma borda lateral verde; as linhas críticas têm fundo branco e borda lateral vermelha. Um `default value` vazio aparece como `[UNDEFINED]` em itálico e, sozinho, não é considerado erro. Marcadores de espaços e outros caracteres não visíveis são destacados no valor exibido; condições `rawValue` vazias aparecem como `[EMPTY]`.

### Filtros do relatório V1

- Por padrão, **HTTPInvokers críticos** inicia marcado e aplicado. São exibidas somente definitions que tenham HTTPInvokers críticos e somente suas linhas críticas, independentemente do status do mock.
- **Endpoint local aderente** é um filtro de linha: mostra somente HTTPInvokers cujo `service` começa com localhost, não contém `mock` e não tem erro crítico de configuração.
- **HTTPInvokers sem erro crítico** mostra todas as linhas que não foram classificadas com erro crítico, incluindo chamadas válidas por propriedade de serviço, mesmo que não sejam endpoints localhost. Essa classificação não garante que um `service` ausente ou um HTTPInvoker não relacionado tenha sido validado pela sintaxe estrita.
- Os filtros de linha **Endpoint local aderente**, **HTTPInvokers sem erro crítico** e **HTTPInvokers críticos** combinam por OU: quando selecionados em conjunto, são mostradas as linhas que correspondem a pelo menos um dos filtros.
- **Mock ativo** é o único filtro de definition; pode ser combinado com os filtros de linha.
- Um `default value` vazio não satisfaz o filtro **Mock ativo** nem adiciona, por si só, a classificação de erro crítico; erros de sintaxe nos HTTPInvokers continuam sendo avaliados normalmente.
- A pesquisa por nome da definition não diferencia maiúsculas de minúsculas e pode ser combinada com os checkboxes existentes; os resultados precisam corresponder à pesquisa e aos filtros selecionados.
- Os diretórios agrupam as definitions e podem ser expandidos ou recolhidos pelo caminho.
- Quando filtros de linha e de definition são combinados, são mantidas definitions que atendam ao filtro de mock ativo e tenham ao menos uma linha correspondente aos filtros de linha. As demais linhas são ocultadas.
- **Limpar filtros e exibir todas** apaga a pesquisa, desmarca os filtros e restaura todas as definitions e linhas.

### Relatório V2

A V2 possui menu lateral com visão geral, diretórios e consulta de definitions. Todos os resultados ficam inicialmente disponíveis; os filtros de diretório, status, nome, HTTPInvoker, localização do atributo e avisos de histórico podem ser combinados por E. O seletor de HTTPInvokers exibe as linhas correspondentes e oculta definitions sem linhas que correspondam ao filtro. Os atalhos de mocks ativos e HTTPInvokers críticos substituem os filtros atuais; limpar filtros restaura todos os resultados. Os totais do ambiente e dos diretórios não são afetados pelos filtros. Ocorrências de atributo fora da brick root permanecem consultáveis na visão geral, inclusive quando a definition está oculta. O texto original de service está disponível sob demanda, com uma visualização adicional de marcadores quando aplicável.

A V2 usa os mesmos resultados, contagens e interpretações da V1. Os dados coletados são preservados, inclusive caracteres especiais, espaços e mensagens originais do motor. O HTML é autônomo e funciona sem conexão à internet ou bibliotecas externas.

## Como executar

1. Edite `runtime/config.json` e configure o `attributeName`, os ambientes e os diretórios.
2. Abra o PowerShell na pasta raiz do projeto.
3. Se a política local bloquear scripts, siga a política definida pela organização. Não altere a política global apenas para executar o programa.
4. Execute:

```powershell
.\runtime\verificar-mock.ps1
```

Selecione o ambiente pelo número ou pelo nome. Ao final, os caminhos dos dois relatórios em `runtime/relatorios/<AMBIENTE>/` serão exibidos e somente a V2 será aberta no navegador padrão.

## Premissas e limites

- A análise é local; os ZIPs não são enviados a serviços externos.
- Apenas ZIPs no nível imediato dos diretórios configurados são considerados.
- Diretórios duplicados na configuração são processados uma única vez e sinalizados.
- A listagem de HTTPInvoker representa referências configuradas no XML; não comprova que o endpoint foi chamado em runtime.
