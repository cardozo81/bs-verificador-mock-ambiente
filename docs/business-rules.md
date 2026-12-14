# Regras de negócio

Este documento descreve o comportamento observado em `ferramentas/verificador-mock/runtime/motores/utilizacao/motor.ps1`. Em caso de divergência, o código executado é a fonte de verdade e esta documentação deve ser atualizada junto da mudança.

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
4. O `attributeName` é procurado entre os `ProductPolicyAttribute` filhos diretos da root; a comparação do atributo `name` não diferencia maiúsculas/minúsculas.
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
5. Para ativar o mock, os valores aceitos são `ALL` em maiúsculas ou um número não negativo reconhecido pelo script. O formato numérico usa cultura invariável, aceita sinal `+` opcional e notação exponencial, e usa ponto como separador decimal.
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

ou à mesma estrutura com a condição numérica antes de `ALL`.

- A condição deve conter exatamente um `ALL` maiúsculo e um número maior ou igual a zero. Dois `ALL`, valor ausente/vazio, `all`, texto ou número negativo geram erro crítico.
- O ramo verdadeiro precisa iniciar por `http://localhost:8443/apis/` e o endpoint deve conter `mock`, sem diferenciar maiúsculas/minúsculas.
- O ramo `else` precisa conter os resolvedores `Basic` e uma propriedade original não vazia.
- Ordem, nomes de propriedades, aspas, `%if`, referências e estrutura dos ramos são estritos; somente espaços nos locais tolerados pela expressão regular são aceitos.
- Service vazio, condição vazia ou qualquer desvio do padrão resulta em erro crítico.

## Classificação de endpoints diretos

- Um service que começa com `http://localhost` ou `https://localhost`, com o host `localhost` exato, porta opcional e limite de URL válido, é endpoint local direto.
- Se esse service contiver `mock` em qualquer posição, sem diferenciar maiúsculas/minúsculas, é mock direto crítico (não roteado pelo atributo).
- Se não contiver `mock` e não houver motivo crítico, é endpoint local direto aderente.
- Uma expressão `%if(...)` que contém uma URL local em um dos ramos não começa por localhost e não entra na classificação de endpoint direto.

## Filtros do relatório de auditoria

O relatório primário, derivado da antiga V2, é a única saída gerada e não altera as classificações do motor. Por padrão, a consulta mostra todos os resultados. Os filtros de nome, diretório, status, classificação de HTTPInvoker, atributo fora da brick root e avisos de histórico combinam por E; o seletor de HTTPInvoker mantém apenas as definitions com ao menos uma linha correspondente. O filtro Achados da Definition permite reunir críticos de Input type, localização e HTTPInvoker; o modo de revisão inclui também Input type indeterminado, default inválido/whitespace, avisos de histórico e erros de leitura. Há seleções específicas de Input type crítico ou não identificado. Os totais e as ocorrências de atributo fora da raiz na visão geral permanecem independentes dos filtros. Os atalhos substituem os filtros atuais.

## Erros e códigos de saída

- `0`: execução concluída sem erros de leitura de definitions nem erros de diretório coletados.
- `1`: erro fatal de configuração, ambiente ou inicialização.
- `2`: um ou mais ZIPs/definitions não puderam ser lidos ou um diretório falhou.
- Erros críticos de Input type, sintaxe de HTTPInvoker, mock direto e atributo em brick interna são sinalizados no HTML. No código atual, esses críticos não são incluídos no cálculo do exit code `2`.

## Configuração de endpoints (EMC)

EMC significa **Endpoint Mock Configuration** (E = Endpoint, M = Mock, C = Configuration; configuração de endpoints de mock). É o prefixo dos códigos das regras deste motor.

Somente Product/@modelType igual a api, sem distinção de maiúsculas, determina elegibilidade técnica. O nome lógico vem exclusivamente de Product/@name. API é tipo técnico; mock é finalidade. O identificador configurável é literal e comparado sem distinção de maiúsculas.

| Regra | Aplicação | Resultado |
|---|---|---|
| EMC-001 | API sem identificador no nome, com evidência interna no nome RESTEndpoint ou servicePath | Crítico; inconsistência grave de configuração da Definition, sem impor regras de mock aos outros endpoints |
| EMC-002 | Mock declarado com identificador fora do início do nome lógico | Desvio leve |
| EMC-003 | Mock declarado com nome RESTEndpoint conhecido sem identificador | Crítico |
| EMC-004 | Mock declarado com identificador fora do início do nome RESTEndpoint | Desvio leve |
| EMC-005 | Mock declarado com servicePath sem identificador, ausente ou vazio | Crítico |
| EMC-006 | Mock declarado com identificador fora do início da rota após a barra estrutural | Desvio leve |
| EMC-007 | Nome lógico com identificador fora de definition(s)/API | Crítico, independente de elegibilidade |
| EMC-008 | Diagnóstico estrutural ou de enquadramento | Limitação de cobertura, não novo crítico |

EMC-001 é um único achado crítico por Definition com nome lógico conhecido sem o identificador e evidência em pelo menos um nome RESTEndpoint ou servicePath reconhecido. As evidências individuais são preservadas; a finalidade continua `PossivelInconsistencia` e não se transformam os demais endpoints em mocks declarados. Nome lógico ausente permanece diagnóstico de cobertura. A correção deve respeitar a finalidade real: declarar corretamente o mock ou remover a indicação indevida de mock.

APIs convencionais, sem declaração nem evidências internas, não são mocks aderentes ou não aderentes. Evidências são propriedades estruturadas de RESTEndpoint (nome e servicePath), não ocorrências em ZIP, comentários ou responseBody. Identidade ausente e propriedades ambíguas não comprovam aderência; estados ausente, vazio e ambíguo são preservados. A ausência de nome RESTEndpoint é indeterminada. Achados independentes são preservados; crítico prevalece sobre indeterminado, que prevalece sobre desvio leve. A classificação Não aplicável não representa aderência. A organização de diretórios e as regras de utilização permanecem independentes. Nenhuma classificação comprova funcionamento.

O filtro Achados de configuração oferece somente erros e desvios, somente erros críticos ou somente desvios leves. Considera achados independentes da Definition, nome RESTEndpoint e servicePath; também inclui erros de leitura nos modos de erro e preserva evidências EMC-001. Endpoints aderentes sem evidência são omitidos; a Definition com achado próprio permanece mesmo sem endpoint correspondente. Combina por E com os demais filtros, sem alterar dados ou totais globais. O seletor utiliza a mesma grade dos demais filtros. Os estados internos são traduzidos exclusivamente na apresentação (por exemplo, `ForaEscopo` → Fora do Escopo, `Concluido` → Concluído e `SemDados` → Sem dados); valores originais, critérios e contrato permanecem intactos.

A nomenclatura ilustrativa `<identificador_mock><nome_produto>` representa um prefixo configurável seguido do nome variável do produto. Nomes de produtos e operações de exemplos nunca são constantes de validação. Não se exige correspondência entre o sufixo do nome da Definition, nome do endpoint e servicePath; somente as regras EMC autorizadas se aplicam.

### Cobertura residual

API sem RESTEndpoint reconhecido não comprova finalidade convencional: permanece Indeterminada se não declarada, com status SemDados. Tipo não API conhecido e identidade conhecida recebem NaoAplicavel, salvo EMC-007 crítico independente. Nome RESTEndpoint ausente e servicePath ausente, vazio, em branco ou ambíguo produzem diagnóstico EMC-008 por ocorrência, sem duplicar achados negociais. Para mock declarado, a ausência/vazio de rota continua crítica; a ambiguidade não autoriza selecionar valor. Valores originais não são normalizados.
