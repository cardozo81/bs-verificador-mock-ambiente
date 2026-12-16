# Regras de negócio

Este documento descreve o comportamento observado em `ferramentas/verificador-mock/runtime/motores/utilizacao/motor.ps1`. Em caso de divergência, o código executado é a fonte de verdade e esta documentação deve ser atualizada junto da mudança.

O [padrão técnico aprovado](#padrão-técnico-aprovado--evolução-da-auditoria-de-mocks) está separado das regras executáveis abaixo; não constitui evidência de implementação ou homologação.

## Ambiente e seleção dos arquivos

A lista abaixo descreve o modo legado. A nova entrada usa ambientes.psd1, valida o grupo definitions do ambiente selecionado, e aceita descoberta recursiva explícita via -Discovery Recursiva. As regras negociais permanecem; a Fase 3 corrige a identidade estrutural.

1. `attributeName` deve ser texto não vazio.
2. `environments` deve conter pelo menos uma opção. Cada ambiente precisa ter `directories` como lista JSON; os caminhos precisam ser absolutos e não vazios.
3. A escolha do ambiente aceita número do menu ou nome, sem diferenciar maiúsculas/minúsculas.
4. O ambiente selecionado deve possuir pelo menos um diretório configurado.
5. Caminhos duplicados são processados uma única vez e geram aviso.
6. São lidos arquivos `.zip` no nível imediato de cada diretório, ordenados pelo caminho completo. Subpastas não são percorridas.
7. Erro em um diretório não interrompe os demais; o erro é incluído no relatório.

## Definition e brick root

1. Cada ZIP deve conter exatamente um arquivo `Definition_*.xml` na raiz.
2. O elemento raiz deve ser `Product`.
3. O atributo `Product/@name` identifica a Definition, independentemente do nome físico do ZIP. Nome ausente ou vazio não é inferido e impede certificar a identidade. `Product/@modelType` é informado sem filtrar a utilização.
4. O `attributeName` é procurado entre os `ProductPolicyAttribute` filhos diretos da root; a presença é detectada sem distinguir maiúsculas/minúsculas; a aderência exige igualdade ordinal exata. Capitalização divergente é desvio leve, sem alterar a resolução do atributo.
5. Uma ausência na root resulta em status `Sem atributo`, não em mock inativo.
6. Mais de uma ocorrência correspondente na root é erro de leitura/configuração do ZIP.
7. Cada ocorrência do mesmo `attributeName` sob uma `ProductBrick` interna é registrada como erro crítico, incluindo o nome da brick. A checagem é independente da ocorrência na root: raiz mais brick interna também é erro.
8. Erros de localização em bricks internas são exibidos no resumo global e no detalhe da definition. O status de mock ainda representa o atributo da root, se houver.
9. Para o atributo único da root, o Input type esperado na interface Skye é `Hidden field`, representado no XML como `<InputType>HiddenField</InputType>`, filho direto de `ProductPolicyAttribute`. O valor literal `HiddenField` é comparado por igualdade ordinal sem distinguir maiúsculas/minúsculas e sem aparar o valor. Valor identificado diferente é crítico, independentemente da ativação. Elemento ausente, vazio, em branco ou ambíguo é indeterminado e exige revisão da exportação; não se infere o Input type de `type`, UUID, atributos XML ou elementos aninhados. O relatório preserva o valor literal encontrado.

## Default value e status do mock

1. O valor explícito do elemento `DefaultValue` tem precedência. Se não existir, o script resolve `DefinitionValueRelation/DefinitionValueUUID` para `ProductValue/UUID` e lê `ProductValue/Value`.
2. UUIDs e valores precisam resolver de forma única; várias relações precisam resultar no mesmo valor exato. Falhas de resolução são erros de leitura.
3. Valor nulo ou string vazia significa mock inativo. Qualquer caractere, inclusive whitespace, significa mock ativo. O valor não é aparado.
4. Default vazio é exibido como `[UNDEFINED]` e não recebe interpretação de valor ativo.
5. Para ativar o mock, os valores aceitos são `ALL` literal em maiúsculas ou dígitos ASCII de 0 a 9 (inteiro lexical não negativo, zeros à esquerda permitidos). Sinais, decimais, expoentes, cálculos e espaços são inválidos. O vazio continua válido e inativo.
6. `all`, valores negativos, espaços/whitespace e texto não numérico são destacados e explicados. Essa validação do default value não é, por si só, um erro crítico de HTTPInvoker e não altera as contagens ativo/inativo.
7. `[SPACE]` marca espaço ASCII; controles e caracteres não visíveis são exibidos por código Unicode, por exemplo `[U+0009]`. No texto de `service`, um rawValue vazio aparece como `[EMPTY]`.

## Histórico

1. `Editor/History.log` só é consultado quando o atributo existe na root e seu default value não está vazio.
2. São consideradas entradas cujo `Prop` seja `DefaultValue`, nó `Node` tenha `Name` igual ao `attributeName` sem diferenciar maiúsculas/minúsculas, `Type` igual a `Attribute` e `Parent` igual ao nome do produto root.
3. O registro com timestamp válido mais recente entre as entradas elegíveis é usado para apresentar usuário e data/hora da última alteração do DefaultValue do mock na root. Alterações de outros atributos, bricks ou propriedades não são consideradas. Não representa a última alteração geral da Definition ou de seus HTTPInvokers.
4. Divergência entre `NewStr` do histórico e o valor atual é sinalizada. O histórico é auxiliar; XML permanece fonte do valor atual.
5. `Editor/History.log` tem limite padrão de 128 MiB de bytes descomprimidos, ajustável no `config.psd1` da ferramenta com `historyMaxMiB` ou por execução com `-HistoryMaxMiB` (inteiro de 1 a 512; 1 MiB = 1.048.576 bytes). Precedência: argumento explícito, propriedade persistente, padrão 128. Configuração efetiva inválida impede a execução (código 1); Endpoints isolado ignora a propriedade. O modo legado JSON conserva argumento/padrão. Acima do teto, a consulta histórica falha com orientação para ajuste; a leitura da Definition, seu status de mock e os HTTPInvokers são preservados. O limite não altera a leitura de outros arquivos. DTD e resolução externa continuam proibidas. Aumentar o teto eleva o consumo potencial de memória.

## HTTPInvokers e relacionamentos

1. O analisador percorre `ProductPolicyAttribute` de toda a definition.
2. Um atributo é incluído na tabela quando `type` é `ServiceDelegate` e `Skye.ServiceDelegate` tem valor `HTTPInvokerServiceDelegate`; a comparação desses nomes/valores não diferencia maiúsculas/minúsculas.
3. O ID apresentado é o `name` do atributo; o nome da brick é obtido dos ancestrais `ProductBrick`.
4. O texto analisado vem de `Skye.httpInvoker.url`/`Info`. HTTPInvokers sem essa propriedade permanecem com service vazio.
5. A relação com o mock é determinada pela ocorrência de `<ProductRoot>.<attributeName>->` no service. Produto e atributo são comparados sem diferenciar maiúsculas/minúsculas; o texto pode conter outros prefixos/sufixos.
6. A validação estrita da sintaxe condicional é aplicada apenas aos HTTPInvokers relacionados.
7. IDs de HTTPInvoker não são fixos nem usados para determinar o relacionamento.

## Sintaxe obrigatória de HTTPInvoker relacionado

O `service` precisa corresponder estruturalmente a:

```text
%if(<ProdutoRoot>.<attributeName>->rawValue=='ALL' OR <ProdutoRoot>.<attributeName>->rawValue=='<numero>', 'http://localhost:8443/apis/<endpoint_mock>', '%{SkyeConfigurationProperty['Basic']}%{SkyeConfigurationProperty['<endpoint_original>']}')
```

A mesma estrutura com a condição numérica antes de `ALL` é funcional, mas desvio leve se o restante for válido.

- A condição deve conter exatamente um `ALL` maiúsculo e um inteiro lexical não negativo (dígitos ASCII). Dois `ALL`, valor ausente/vazio, `all`, texto, sinal, decimal ou expoente geram erro crítico.
- O ramo verdadeiro precisa iniciar por `http://localhost:8443/apis/` e o endpoint deve conter o `mockIdentifier` configurado. Ausência é crítica; capitalização divergente é desvio leve. As referências ao `attributeName` são detectadas sem distinção de maiúsculas, mas a capitalização exata é exigida para aderência.
- O ramo `else` precisa conter os resolvedores `Basic` e uma propriedade original não vazia.
- Ordem, nomes de propriedades, aspas, `%if`, referências e estrutura dos ramos são estritos; somente espaços nos locais tolerados pela expressão regular são aceitos.
- Service vazio, condição vazia ou qualquer desvio do padrão resulta em erro crítico.

## Classificação de endpoints diretos

- Um service que começa com `http://localhost` ou `https://localhost`, com o host `localhost` exato, porta opcional e limite de URL válido, é endpoint local direto.
- Se esse service contiver o `mockIdentifier` configurado em qualquer posição, sem diferenciar maiúsculas/minúsculas, é mock direto crítico (não roteado pelo atributo).
- Se não contiver o `mockIdentifier` e não houver motivo crítico, é endpoint local direto aderente.
- Uma expressão `%if(...)` que contém uma URL local em um dos ramos não começa por localhost e não entra na classificação de endpoint direto.

## Filtros do relatório de auditoria

O relatório oficial (layout redesenhado) é a única saída HTML de auditoria gerada e não altera as classificações do motor. A geração anterior está desativada; a descrição funcional desta seção preserva as regras de consulta, sem exigir reprodução dos controles visuais do layout descontinuado. O filtro de HTTPInvoker inclui desvios leves de configuração, comentário indeterminado e identificador indeterminado. Os indicadores contam cada categoria separadamente; um mesmo invoker pode ter diagnóstico de comentário e achado de configuração. A divergência exclusivamente de maiúsculas/minúsculas do nome do atributo de controle é exibida como Nome do atributo divergente · Desvio leve na Definition, com nome esperado e encontrado no diagnóstico contextual. Na composição Ambos, um mockIdentifier inválido impede a auditoria de Endpoints, mas os resultados de Utilização independentes do identificador são preservados; as verificações que dependem dele são indeterminadas. Por padrão, a consulta mostra todos os resultados. Os filtros de nome, diretório, status, classificação de HTTPInvoker, atributo fora da brick root e avisos de histórico combinam por E; o seletor de HTTPInvoker mantém apenas as definitions com ao menos uma linha correspondente. O filtro Achados da Definition permite reunir críticos de Input type, localização e HTTPInvoker; o modo de revisão inclui também Input type indeterminado, default inválido/whitespace, avisos de histórico e erros de leitura. Há seleções específicas de Input type crítico ou não identificado. Os totais e as ocorrências de atributo fora da raiz na visão geral permanecem independentes dos filtros. Os atalhos substituem os filtros atuais.

## Erros e códigos de saída

- `0`: execução concluída sem erros de leitura de definitions nem erros de diretório coletados.
- `1`: erro fatal de configuração, ambiente ou inicialização.
- `2`: um ou mais ZIPs/definitions não puderam ser lidos ou um diretório falhou.
- Erros críticos de Input type, sintaxe de HTTPInvoker, mock direto e atributo em brick interna são sinalizados no HTML. No código atual, esses críticos não são incluídos no cálculo do exit code `2`.

## Configuração de endpoints (EMC)

EMC significa **Endpoint Mock Configuration** (E = Endpoint, M = Mock, C = Configuration; configuração de endpoints de mock). É o prefixo dos códigos das regras deste motor.

Somente Product/@modelType igual a api, sem distinção de maiúsculas, determina elegibilidade técnica. O nome lógico vem exclusivamente de Product/@name. API é tipo técnico; mock é finalidade. O identificador configurável é literal (padrão `Mock`). Aderência usa comparação ordinal exata; presença para severidade usa comparação ordinal sem distinção de maiúsculas.

| Regra | Aplicação | Resultado |
|---|---|---|
| EMC-001 | API sem identificador no nome, com evidência interna no nome RESTEndpoint ou servicePath | Crítico; inconsistência grave de configuração da Definition, sem impor regras de mock aos outros endpoints |
| EMC-002 | Mock declarado com identificador fora do início, capitalização incorreta ou sem complemento | Desvio leve |
| EMC-003 | Mock declarado com nome RESTEndpoint conhecido sem identificador | Crítico |
| EMC-004 | Mock declarado com nome RESTEndpoint sem prefixo lógico completo e operação adicional ou com capitalização incorreta, mas com identificador presente | Desvio leve |
| EMC-005 | Mock declarado com servicePath sem identificador, ausente ou vazio | Crítico |
| EMC-006 | Mock declarado com servicePath divergente do nome RESTEndpoint após desconsiderar somente uma barra inicial opcional, ou capitalização incorreta, com identificador presente | Desvio leve |
| EMC-007 | Nome lógico com identificador fora de definition(s)/API | Crítico, independente de elegibilidade |
| EMC-008 | Diagnóstico estrutural ou de enquadramento | Limitação de cobertura, não novo crítico |

EMC-001 é um único achado crítico por Definition com nome lógico conhecido sem o identificador e evidência em pelo menos um nome RESTEndpoint ou servicePath reconhecido. As evidências individuais são preservadas; a finalidade continua `PossivelInconsistencia` e não se transformam os demais endpoints em mocks declarados. Nome lógico ausente permanece diagnóstico de cobertura. A correção deve respeitar a finalidade real: declarar corretamente o mock ou remover a indicação indevida de mock.

APIs convencionais, sem declaração nem evidências internas, não são mocks aderentes ou não aderentes. Evidências são propriedades estruturadas de RESTEndpoint (nome e servicePath), não ocorrências em ZIP, comentários ou responseBody. Identidade ausente e propriedades ambíguas não comprovam aderência; estados ausente, vazio e ambíguo são preservados. A ausência de nome RESTEndpoint é indeterminada. Achados independentes são preservados; crítico prevalece sobre indeterminado, que prevalece sobre desvio leve. A classificação Não aplicável não representa aderência. A organização de diretórios e as regras de utilização permanecem independentes. Nenhuma classificação comprova funcionamento.

O filtro Achados da Definition / endpoint oferece somente erros e desvios, somente erros críticos, somente desvios leves ou somente indeterminados. Considera também o comentário transmitido pelo motor. Considera achados independentes da Definition, nome RESTEndpoint e servicePath; também inclui erros de leitura nos modos de erro e preserva evidências EMC-001. Endpoints aderentes sem evidência são omitidos; a Definition com achado próprio permanece mesmo sem endpoint correspondente. Combina por E com os demais filtros, sem alterar dados ou totais globais. O seletor utiliza a mesma grade dos demais filtros. Os estados internos são traduzidos exclusivamente na apresentação (por exemplo, `ForaEscopo` → Fora do Escopo, `Concluido` → Concluído e `SemDados` → Sem dados); valores originais, critérios e contrato permanecem intactos.

A nomenclatura ilustrativa `<identificador_mock><nome_produto>` representa um prefixo configurável seguido do nome variável do produto. Nomes de produtos e operações de exemplos nunca são constantes de validação. O RESTEndpoint inicia pelo nome lógico completo da Definition e possui operação adicional; servicePath corresponde literalmente ao RESTEndpoint, desconsiderando somente uma barra inicial opcional.

### Cobertura residual

API sem RESTEndpoint reconhecido não comprova finalidade convencional: permanece Indeterminada se não declarada, com status SemDados. Tipo não API conhecido e identidade conhecida recebem NaoAplicavel, salvo EMC-007 crítico independente. Nome RESTEndpoint ausente e servicePath ausente, vazio, em branco ou ambíguo produzem diagnóstico EMC-008 por ocorrência, sem duplicar achados negociais. Para mock declarado, a ausência/vazio de rota continua crítica; a ambiguidade não autoriza selecionar valor. Valores originais não são normalizados.

## Padrão técnico aprovado — evolução da auditoria de mocks

**Distinção de escopo:** esta seção estabelece o padrão de configuração aprovado (requisitos D01, D02, D03, D07, D10, D22 e D25). As seções anteriores descrevem as verificações executáveis da versão instalada. D01–D03, D07 e D10 estão implementados; D25 usa validação lexical compartilhada de JSONC e das formas Skye reconhecidas. D22 possui classificador de conteúdo para comentários cuja associação esteja comprovada; a origem estrutural real não está comprovada e, nos resultados de HTTPInvokers relacionados a mock, a classificação de comentários permanece indeterminada. Não interpretar indeterminação como ausência ou erro sintático.

### Identificadores configuráveis e aplicabilidade

`attributeName` identifica o atributo de controle; `mockIdentifier` identifica a nomenclatura de mock. São independentes, literais, configuráveis e podem diferir. `Mock` nos exemplos é ilustrativo, não constante de negócio. Para aderência, comparar ordinalmente com capitalização exata; para detectar presença e graduar severidade, comparar ordinalmente sem distinguir capitalização. Identificador presente com posição, composição ou capitalização inadequada: leve; ausência quando obrigatório: crítico; não obrigatório: não aplicável; evidência insuficiente: indeterminado. Não confundir ausência de atributo com inatividade nem modificar a regra vigente de ativação ou de histórico.

API convencional sem identificador no nome lógico nem evidências internas, com cobertura suficiente, permanece não aplicável. EMC-001 permanece um único crítico por Definition de nome conhecido sem identificador, quando presente (mesmo com capitalização divergente) em algum nome RESTEndpoint ou servicePath. Preservar todas as evidências e não aplicar automaticamente regras de mock declarado aos demais endpoints convencionais. ZIP, comentários, responseBody e propriedades alheias não são evidências de finalidade. Identidade insuficiente mantém diagnóstico de cobertura; EMC-007 e EMC-008 permanecem independentes.

### Nomenclatura de endpoints (D01–D03)

| Requisito | Aderência | Desvio leve | Crítico |
|---|---|---|---|
| D01 / EMC-002 | Nome lógico XML começa exatamente por `mockIdentifier` e possui complemento livre | Identificador presente, mas capitalização, posição ou composição inadequada (inclusive identificador sozinho) | EMC-001 se nome conhecido sem identificador e evidências internas |
| D02 / EMC-003 e 004 | RESTEndpoint de mock declarado começa exatamente pelo nome lógico completo da Definition, com operação adicional e identificador na capitalização correta | Identificador presente, mas composição, posição ou capitalização inadequada | Nome conhecido sem identificador |
| D03 / EMC-005 e 006 | Service path de mock declarado idêntico literalmente ao nome RESTEndpoint após remover exclusivamente uma barra inicial opcional, com identificador correto | Identificador presente, mas divergência de nome, composição ou capitalização | Identificador ausente, rota ausente ou vazia |

Nome ausente ou estrutura ambígua: diagnóstico indeterminado quando não há erro comprovado. Achados de nome e rota são independentes. Não normalizar espaços nem outros caracteres; não exigir barra inicial ou lista fixa de produtos. Com `mockIdentifier = 'Mock'`: `MockLife` / `MockLifeConsultarCliente` / `/MockLifeConsultarCliente` são aderentes; `mockLife`, `Mock`, `LifeMock`, `MockTravelConsultarCliente` em MockLife e `/MockLifeConsultarPagamento` são leves nos respectivos contextos; `ConsultarCliente` sem identificador é crítico em mock declarado. `MockLifeConsultarCliente` sem barra é aderente na validação de correspondência. Uma API `Life` sem evidência não é penalizada.

### Default value e IF (D07 e D10)

Default value aceita somente vazio (inativo), literal `ALL` ou inteiro não negativo representado exclusivamente por dígitos ASCII de 0 a 9 (validação lexical `\A[0-9]+\z`). Exemplos válidos: 0, 1, 100, 00, 01, 001. Inválidos: +1, -0, -1, 2.5, 1.0, 1,5, 1e2, 1+2, 1-2, 1*2, 1/2, all, espaços e dígitos não ASCII. Não converter para número nem aparar; zeros à esquerda permanecem distintos. O conteúdo não vazio continua contando como ativo, mesmo inválido; preservar resolução estrutural, histórico e diagnóstico vigente de default inválido.

IF de HTTPInvoker relacionado deve manter toda a estrutura obrigatória vigente e conter exatamente uma condição ALL literal e uma condição inteira lexical válida. ALL OR 0, ALL OR 01, ALL OR 100: aderentes. 0 OR ALL e 01 OR ALL: leves somente se todos os demais elementos forem válidos. ALL OR ALL, 1 OR 2, all OR 1, ALL OR +1, ALL OR -0, ALL OR 2.5, ALL OR 1e2: críticos. Capitalização dos identificadores segue a regra transversal; não relaxar ALL ou demais elementos nativos. Mock direto localhost permanece crítico. HTTPInvoker convencional não exige IF de mock. Não cruzar default value e condição individual, nem exigir condição 0 para ALL ou reset para 0 na auditoria.

### Comentários de HTTPInvokers (D22)

Aplicável a todo HTTPInvoker relacionado a mock, ativo ou inativo. Comentário é texto livre; avaliar todos os blocos JSON pretendidos, não o comentário integral. Aceitar texto descritivo, códigos HTTP, títulos, separadores, crases/fences Markdown, objetos, arrays e estruturas aninhadas, JSON multilinha, JSONC e expressões Skye reconhecidas em valores. Não exigir cenário de erro, códigos ou rótulos fixos.

| Evidência | Classificação |
|---|---|
| Pelo menos um bloco válido, todos os identificados válidos | Aderente |
| Comentário ausente, vazio, só whitespace ou sem JSON | Desvio leve |
| Ao menos um bloco comprovadamente inválido, inclusive junto de válidos | Crítico |
| Evidência estrutural insuficiente ou bloco indeterminado sem erro comprovado | Indeterminado |
| HTTPInvoker convencional | Não aplicável |

Exemplo aderente (dois blocos independentes):

```text
codstatus 200
{"nome": "Cliente"}

codstatus 500
{"erro": "Cliente"}
```

Também é válido um único bloco multilinha precedido de `codstatus 500`, inclusive entre crases ou em fence JSONC. Se o segundo bloco acima for `{"erro": "Cliente",}`, o resultado é crítico, mesmo com o primeiro válido.

A associação do comentário deve ser comprovada estruturalmente, preferencialmente por UUID/identidade da ocorrência, sem inventar caminho XML. Não confundir chaves de texto livre com JSON inválido. Examinar todos os candidatos, preservar comentário original e, quando viável, informar totais identificados/válidos/inválidos/indeterminados, bloco e motivo. Não penalizar lacuna de extração como erro sintático.

### JSONC, Skye e Response Body (D25; regra compartilhável com D22)

Response Body permanece conteúdo integral, informativo e não obrigatório em JSON. Preservar classificações JSON, JSON inválido/indeterminado, XML, XML inválido, texto, vazio e ausente. Texto livre externo a blocos é tolerado somente no D22. JSON inválido no Response Body não constitui por si só erro crítico EMC.

Aceitar comentários de linha `//` e bloco `/* ... */` sem confundir strings (por exemplo `"https://localhost/api"`, `"texto // conteúdo"`, `"texto /* conteúdo */"`). Respeitar aspas, escapes, delimitadores textuais e aninhamento. Não remover comentários indiscriminadamente por regex. Aceitar expressões Skye reconhecidas exclusivamente nos valores das propriedades JSON, sem executá-las; preservar conteúdo original mesmo se houver representação temporária.

```jsonc
{
  // Identificação do cliente
  "nome": "Cliente",
  /* Identificador */
  "id": %{variavelSkye},
  "ativo": true
}
```

`{"id":"%{variavel}"}` e `{"id":%{variavel}}` (sintaxe reconhecida) são válidos. `{"id":%{variavel},}`, `{"id" %{variavel}}`, `{"id":%{variavel} "ativo":true}` e `{"id":%{variavel},"ativo":tru}` são inválidos. Vírgula excedente/ausente, dois-pontos ausentes, chaves/colchetes não fechados, strings/literais malformados e comentário de bloco não encerrado permanecem erros. Variantes Skye sem evidência suficiente: indeterminado se não houver erro estrutural comprovado. A tolerância jamais mascara erro estrutural.

### Limites e apresentação

Precedência: crítico > indeterminado > leve > aderente; não aplicável é separado. Manter achados independentes, originais, indicadores, filtros e detalhes coerentes. Não exigir validação de nome/local de brick, correspondência entre default e IF, cruzamento de RESTEndpoints entre motores, Service Action, igualdade de HTTP Method, APIDiscoveryProduct, Store in DB, Response Code 200, JSON obrigatório no Response Body, comparação com resposta real, identificação textual de sucesso/erro, Authorization type ou categoria Generic. Não alterar historyMaxMiB nem o Comparador de Repositórios. A auditoria continua estática e não substitui homologação funcional.

Para D22, delimitações Markdown independentes permitem recuperar a análise de outro bloco mesmo quando o anterior não fecha. Dentro de uma cerca `json` ou `jsonc`, uma estrutura iniciada por chave ou colchete no início de linha é evidência de intenção JSON; chaves arbitrárias em texto livre não são automaticamente erro. A classificação geral do HTTPInvoker considera configuração e comentário (crítico > indeterminado > leve > aderente; não aplicável separado). Os dois achados e respectivas contagens permanecem independentes; configuração sem erro crítico não certifica comentário ou mock completo. A associação por UUID em Editor/Comments.xml é implementada. Evidência individual insuficiente resulta em comentário indeterminado nos atributos aplicáveis; o diagnóstico local de marcador é opcional para investigar formatos ou casos ainda não reconhecidos, sem publicar dados reais.

O relatório de Utilização oferece exploração somente quando houver texto original com associação comprovada. Os destaques e a navegação seguem os intervalos fornecidos pelo motor; não indicam o caractere exato do erro. A paginação, numeração de linhas, pesquisa e cópia integral são recursos de apresentação, sem recalcular regras ou totais. Os badges de comentário crítico, leve e indeterminado e os filtros específicos permanecem distintos dos achados de configuração do Service. A lacuna de associação mantém o diagnóstico indeterminado, sem inventar conteúdo.

### Extensão de D22 aos RESTEndpoints (decisão posterior)

A mesma classificação de comentários se aplica a HTTPInvokers e RESTEndpoints relacionados a mock. No motor Endpoints, aplicabilidade é definida pelo mock declarado ou evidência no próprio nome/rota; identidade ou cobertura insuficiente é indeterminada. Não impor a regra a endpoints convencionais sem evidência, mesmo em Definition com EMC-001. A regra de comentário permanece independente de EMC e Response Body; a classificação geral por atributo consolida configuração e comentário com a mesma precedência. O original estruturalmente comprovado é exibível inclusive quando a validação não é aplicável. Pesquisa global textual em ambos os motores utiliza somente comentários comprovados. O esquema comprovado usa Editor/Comments.xml e associação pelo UUID; tipos e nomes não participam da resolução.

O layout aprovado organiza as duas consultas em filtros principais, complementares, tags removíveis e atalhos. Os resumos distinguem estado operacional, identidade, quantidade visível/total e achados. O comentário original possui controle expansível com a classificação explícita, independentemente do estado do mock, somente quando a origem foi comprovada. A apresentação não modifica regras ou contadores.


A associação estrutural de comentários é genérica: o elemento XML de origem possui filho direto UUID, relacionado ao atributo Uuid de Comments/Comment em Editor/Comments.xml; o texto vem de Content. Não depende do nome, modelType, tipo de Definition ou tipo de atributo. O índice é criado uma vez por ZIP aberto, com leitura segura de até 32 MiB descomprimidos e DTD proibida. UUID duplicado, ausente ou inválido, registro duplicado, arquivo ausente/ilegível/ambíguo ou esquema não comprovado não permitem presumir ausência; somente índice completo e UUID único sem registro correspondente caracterizam comentário ausente. Conteúdo presente vazio é distinguido de ausência. A validação JSON de mock é independente da associação; comentário comprovado pode ser exibido mesmo quando a regra não se aplica, inclusive no atributo de controle. Os dois atalhos Comentários críticos usam a mesma aparência dos demais botões de filtro; a severidade permanece nas tags de resultado.


## Sugestões de adequação (camada consultiva)

O relatório oficial (layout redesenhado), única saída HTML gerada pela execução, utiliza a camada consultiva posterior à auditoria. O layout descontinuado permanece preservado no código, com geração desativada, exclusivamente até autorização de higienização definitiva. Não são alterados os achados, classificações, contadores, histórico ou códigos de saída. O valor sugerido é exibido no detalhe do elemento, com orientação e cópia literal quando disponível. O estado **Padrão não determinístico** indica evidência insuficiente ou conflito: não há valor pronto para aplicação. Sugestões com dependências exigem revisão coordenada no BC. O identificador do mock e o atributo de controle são independentes e vêm da configuração efetiva.

A camada reutiliza os validadores de Default value, HTTPInvoker e nomenclatura de endpoint. Preserva o número lexical, a chave YAML e os ramos comprovados; não inventa propriedade YAML, comentário, resposta JSON ou equivalência de expressão composta. Quando o IF anterior compara exclusivamente o valor vazio e os dois destinos são inequivocamente reconhecidos, pode propor a condição inicial convencional 0 documentada no manual, como sugestão com dependências, sem apresentá-la como valor extraído ou equivalência funcional. Nos demais casos sem número inequívoco, não inventa condição seletiva. O bloco Service > URL apresenta somente a expressão sugerida; a expressão original permanece no visualizador de origem. EMC-001 exige confirmação da finalidade real. Colisões no inventário bloqueiam candidatos, sem presumir cobertura fora do escopo. O cruzamento de rotas locais é auxiliar, não é nova regra de auditoria. A sugestão não comprova funcionamento, existência de propriedade YAML ou ausência de impactos externos; a aplicação é manual e exige validação profissional humana.
