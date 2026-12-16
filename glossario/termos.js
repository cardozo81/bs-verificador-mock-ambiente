'use strict';
window.BC_TERMOS = [
  {
    "id": "bc",
    "nome": "Business Canvas (BC)",
    "resumo": "Interface de configuração do Skye.",
    "detalhe": "Ambiente de modelagem e configuração. Este manual não comprova o comportamento de versões específicas.",
    "link": "manuais/utilizacao-mocks/index.html#fundamentos"
  },
  {
    "id": "skye",
    "nome": "Skye",
    "resumo": "Plataforma de configuração de aplicações.",
    "detalhe": "O auditor lê exportações locais; não acessa a plataforma.",
    "link": "manuais/utilizacao-mocks/index.html#fundamentos"
  },
  {
    "id": "definition",
    "nome": "Definition",
    "resumo": "Unidade de configuração exportável.",
    "detalhe": "O nome lógico e o tipo são extraídos de Product/@name e Product/@modelType; o nome físico do ZIP é apresentado separadamente.",
    "link": "manuais/utilizacao-mocks/index.html#preparar"
  },
  {
    "id": "product",
    "nome": "Product",
    "resumo": "Elemento XML estrutural; Product também designa uma categoria de Definition.",
    "detalhe": "O elemento Product fornece a identidade lógica por seus atributos name e modelType. A seleção do XML de origem segue os critérios do leitor; o nome lógico não deve ser inferido do nome do ZIP.",
    "link": "manuais/utilizacao-mocks/index.html#preparar"
  },
  {
    "id": "generic",
    "nome": "Generic",
    "resumo": "Categoria de Definition.",
    "detalhe": "Categoria de Definition. A auditoria de utilização não filtra por modelType; a auditoria interna de endpoints exige modelType api.",
    "link": "manuais/utilizacao-mocks/index.html#preparar"
  },
  {
    "id": "brick",
    "nome": "Brick",
    "resumo": "Bloco interno de configuração.",
    "detalhe": "Pode conter atributos, inclusive delegates; o atributo Mock não deve estar em bricks internas.",
    "link": "manuais/utilizacao-mocks/index.html#atributo"
  },
  {
    "id": "root",
    "nome": "Brick root",
    "resumo": "Raiz da Definition.",
    "detalhe": "Local obrigatório do atributo de controle Mock.",
    "link": "manuais/utilizacao-mocks/index.html#atributo"
  },
  {
    "id": "atributo",
    "nome": "Atributo",
    "resumo": "Elemento de configuração.",
    "detalhe": "ProductPolicyAttribute representa atributos da Definition. Cada motor seleciona as propriedades pertinentes ao seu escopo.",
    "link": "manuais/utilizacao-mocks/index.html#atributo"
  },
  {
    "id": "default-value",
    "nome": "Default value",
    "resumo": "Valor padrão do atributo.",
    "detalhe": "Para o atributo de controle em Utilização de mocks, vazio indica inativo e não vazio indica ativo, mesmo quando inválido.",
    "link": "manuais/utilizacao-mocks/index.html#ativacao"
  },
  {
    "id": "mock",
    "nome": "Mock",
    "resumo": "Substituto simulado de dependência.",
    "detalhe": "Usado temporariamente em testes para controlar respostas e reduzir dependências; não prova o serviço real.",
    "link": "manuais/utilizacao-mocks/index.html#fundamentos"
  },
  {
    "id": "httpinvoker",
    "nome": "HTTPInvoker",
    "resumo": "Delegate de chamada HTTP (Hypertext Transfer Protocol; protocolo de transferência de hipertexto).",
    "detalhe": "Service > URL contém a expressão condicional e os destinos.",
    "link": "manuais/utilizacao-mocks/index.html#httpinvoker"
  },
  {
    "id": "delegate",
    "nome": "Service delegate",
    "resumo": "Atributo de delegação de serviço.",
    "detalhe": "O motor reconhece HTTPInvokerServiceDelegate e consulta sua URL.",
    "link": "manuais/utilizacao-mocks/index.html#httpinvoker"
  },
  {
    "id": "endpoint",
    "nome": "Endpoint",
    "resumo": "Destino de chamada de serviço.",
    "detalhe": "No motor de utilização é o destino de chamada; no motor de configuração, RESTEndpoint é o atributo auditado estaticamente.",
    "link": "manuais/utilizacao-mocks/index.html#httpinvoker"
  },
  {
    "id": "resolver",
    "nome": "Variable resolver",
    "resumo": "Expressão que resolve valor configurado.",
    "detalhe": "No ramo original, a combinação de propriedades substitui URL fixa.",
    "link": "manuais/utilizacao-mocks/index.html#httpinvoker"
  },
  {
    "id": "property",
    "nome": "SkyeConfigurationProperty",
    "resumo": "Resolvedor de variável no arquivo YAML de properties.",
    "detalhe": "O argumento entre colchetes é o nome da variável, não o valor nem a URL final. O auditor verifica a sintaxe esperada; não confirma existência ou valor resolvido.",
    "link": "manuais/utilizacao-mocks/index.html#httpinvoker"
  },
  {
    "id": "rawvalue",
    "nome": "rawValue",
    "resumo": "Referência ao valor bruto do atributo.",
    "detalhe": "É comparado com ALL e um valor numérico na condição IF.",
    "link": "manuais/utilizacao-mocks/index.html#httpinvoker"
  },
  {
    "id": "hidden",
    "nome": "Hidden field",
    "resumo": "Tipo de entrada oculto.",
    "detalhe": "Configuração recomendada no padrão; não validada pelo motor atual.",
    "link": "manuais/utilizacao-mocks/index.html#atributo"
  },
  {
    "id": "localhost",
    "nome": "Localhost",
    "resumo": "Endereço local ao ambiente de execução.",
    "detalhe": "O padrão usa localhost:8443/apis/ para o ramo mock; a análise não abre essa URL.",
    "link": "manuais/utilizacao-mocks/index.html#httpinvoker"
  },
  {
    "id": "resources",
    "nome": "Resources",
    "resumo": "Arquivos externos de recursos.",
    "detalhe": "O contexto atual utiliza somente Definitions.",
    "link": "configuracoes/index.html"
  },
  {
    "id": "whitespace",
    "nome": "Whitespace",
    "resumo": "Espaço ou caractere de controle.",
    "detalhe": "Não é removido do default value e pode produzir mock ativo inválido.",
    "link": "manuais/utilizacao-mocks/index.html#erros"
  },
  {
    "id": "estatica",
    "nome": "Análise estática",
    "resumo": "Inspeção de configuração sem executar serviços.",
    "detalhe": "Não substitui teste de chamadas, aprovação nem conferência operacional.",
    "link": "manuais/utilizacao-mocks/index.html#validacao"
  },
  {
    "id": "direto",
    "nome": "Mock direto",
    "resumo": "URL mock sem roteamento condicional.",
    "detalhe": "A heurística identifica URL iniciada por localhost e contendo mock.",
    "link": "manuais/utilizacao-mocks/index.html#erros"
  },
  {
    "id": "ativo",
    "nome": "Mock ativo",
    "resumo": "Atributo com default value não vazio.",
    "detalhe": "Não significa que a chamada ocorreu ou que o valor é válido.",
    "link": "manuais/utilizacao-mocks/index.html#ativacao"
  },
  {
    "id": "inativo",
    "nome": "Mock inativo",
    "resumo": "Atributo presente com default value vazio.",
    "detalhe": "Não exclui mock direto ou configuração independente do atributo.",
    "link": "manuais/utilizacao-mocks/index.html#desativacao"
  },
  {
    "id": "local",
    "nome": "Endpoint local aderente",
    "resumo": "Classificação da heurística local.",
    "detalhe": "Não é certificação de aderência completa.",
    "link": "manuais/utilizacao-mocks/index.html#erros"
  },
  {
    "id": "critico",
    "nome": "Erro crítico",
    "resumo": "Ocorrência crítica sinalizada pelo motor.",
    "detalhe": "Pode existir com código de saída zero; revisar classificação e contexto. No motor de endpoints, EMC-001, EMC-003, EMC-005 e EMC-007 são críticos.",
    "link": "manuais/utilizacao-mocks/index.html#erros"
  },
  {
    "id": "historico",
    "nome": "Histórico",
    "resumo": "Registro auxiliar de alterações, consultado sob demanda no arquivo Editor/History.log.",
    "detalhe": "O XML atual prevalece; histórico não confirma autorização. Limite de Editor/History.log: 128 MiB por padrão, ajustável de 1 a 512 MiB com historyMaxMiB em config.psd1 ou -HistoryMaxMiB por execução (argumento prevalece).",
    "link": "manuais/utilizacao-mocks/index.html#validacao"
  },
  {
    "id": "undefined",
    "nome": "UNDEFINED",
    "resumo": "Marcador de default value vazio.",
    "detalhe": "Não é um valor a ser inserido no atributo.",
    "link": "manuais/utilizacao-mocks/index.html#desativacao"
  },
  {
    "id": "empty",
    "nome": "EMPTY",
    "resumo": "Marcador de rawValue vazio na visualização.",
    "detalhe": "Não é texto literal de uma configuração correta.",
    "link": "manuais/utilizacao-mocks/index.html#erros"
  },
  {
    "id": "space",
    "nome": "SPACE",
    "resumo": "Marcador de espaço ASCII.",
    "detalhe": "Outros caracteres invisíveis aparecem com código Unicode.",
    "link": "manuais/utilizacao-mocks/index.html#erros"
  },
  {
    "id": "restendpoint",
    "nome": "RESTEndpoint",
    "resumo": "Tipo de atributo que configura um endpoint REST (Representational State Transfer; transferência de estado representacional).",
    "detalhe": "Único tipo auditável no motor de configuração atual.",
    "link": "manuais/configuracao-endpoints-mock/index.html#propriedades"
  },
  {
    "id": "modeltype",
    "nome": "modelType",
    "resumo": "Atributo técnico do Product que identifica o modelo.",
    "detalhe": "O valor api (sem distinção de maiúsculas) determina elegibilidade interna nas raízes autorizadas; a localização é uma regra organizacional independente.",
    "link": "manuais/configuracao-endpoints-mock/index.html#escopo"
  },
  {
    "id": "mockidentifier",
    "nome": "mockIdentifier",
    "resumo": "Identificador literal de nomenclatura.",
    "detalhe": "Identificador literal configurado no PSD1, padrão Mock, independente de attributeName. Aderência exige capitalização exata; presença para severidade é verificada sem distinção de maiúsculas.",
    "link": "manuais/configuracao-endpoints-mock/index.html#nomenclatura"
  },
  {
    "id": "servicepath",
    "nome": "servicePath",
    "resumo": "Rota declarada no atributo RESTEndpoint.",
    "detalhe": "Nos mocks declarados, a rota deve corresponder exatamente ao nome RESTEndpoint, desconsiderando uma barra inicial opcional. APIs convencionais não estão sujeitas a essa regra.",
    "link": "manuais/configuracao-endpoints-mock/index.html#nomenclatura"
  },
  {
    "id": "responsebody",
    "nome": "responseBody",
    "resumo": "Conteúdo de resposta declarado no endpoint.",
    "detalhe": "Exibido sem execução; original preservado, formato detectado independentemente do contentType.",
    "link": "manuais/configuracao-endpoints-mock/index.html#propriedades"
  },
  {
    "id": "desvio-leve",
    "nome": "Desvio leve",
    "resumo": "Achado de menor severidade, conforme a regra e a finalidade.",
    "detalhe": "Inclui posição inadequada do identificador (EMC-002, 004 e 006). EMC-001 e EMC-003 são críticos. Não prova funcionamento.",
    "link": "manuais/configuracao-endpoints-mock/index.html#classificacoes"
  },
  {
    "id": "finalidade-mock",
    "nome": "Finalidade de mock",
    "resumo": "Contexto negocial distinto do tipo técnico API.",
    "detalhe": "Declarada pelo nome lógico; evidências no nome RESTEndpoint ou servicePath sem declaração no nome lógico conhecido constituem erro crítico EMC-001. Ausência de evidências em inspeção suficiente identifica API convencional.",
    "link": "manuais/configuracao-endpoints-mock/index.html#escopo"
  },
  {
    "id": "nao-aplicavel",
    "nome": "Não aplicável",
    "resumo": "Regra negocial fora do contexto avaliado.",
    "detalhe": "Não equivale a aderência; APIs convencionais não são contabilizadas como mocks aderentes.",
    "link": "manuais/configuracao-endpoints-mock/index.html#classificacoes"
  },
  {
    "id": "utilizacao-mocks",
    "nome": "Utilização de mocks",
    "resumo": "Motor que verifica o consumo e controle de mocks.",
    "detalhe": "Analisa o atributo de controle e HTTPInvokers em exportações, sem executar chamadas.",
    "link": "manuais/utilizacao-mocks/index.html#fundamentos"
  },
  {
    "id": "configuracao-endpoints-mock",
    "nome": "Configuração de endpoints de mock",
    "resumo": "Motor que audita configuração de RESTEndpoints em APIs.",
    "detalhe": "Distingue a elegibilidade técnica por modelType api da finalidade negocial de mock.",
    "link": "manuais/configuracao-endpoints-mock/index.html#objetivo"
  },
  {
    "id": "arquivo-zip",
    "nome": "Arquivo ZIP",
    "resumo": "Exportação física auditada.",
    "detalhe": "Possui nome e caminho próprios, distintos da identidade lógica da Definition.",
    "link": "manuais/utilizacao-mocks/index.html#preparar"
  },
  {
    "id": "api",
    "nome": "API",
    "resumo": "API (Application Programming Interface; interface de programação de aplicações). Modelo técnico elegível ao motor de endpoints.",
    "detalhe": "Nem toda API é mock; a finalidade depende do nome lógico e das evidências internas.",
    "link": "manuais/configuracao-endpoints-mock/index.html#escopo"
  },
  {
    "id": "attributename",
    "nome": "attributeName",
    "resumo": "Nome configurável do atributo de controle.",
    "detalhe": "Padrão Mock no PSD1 da ferramenta; independente de mockIdentifier.",
    "link": "configuracoes/index.html"
  },
  {
    "id": "aderente",
    "nome": "Aderente",
    "resumo": "Classificação de conformidade às regras efetivamente verificadas.",
    "detalhe": "Não comprova execução nem funcionamento do serviço.",
    "link": "manuais/configuracao-endpoints-mock/index.html#classificacoes"
  },
  {
    "id": "indeterminado",
    "nome": "Indeterminado",
    "resumo": "Evidência insuficiente para a classificação aplicável.",
    "detalhe": "Não deve ser interpretado como aderência nem ausência de problema.",
    "link": "manuais/configuracao-endpoints-mock/index.html#classificacoes"
  },
  {
    "id": "cobertura",
    "nome": "Cobertura",
    "resumo": "Universo efetivamente alcançado pela auditoria.",
    "detalhe": "Depende das raízes autorizadas, descoberta e limitações de leitura; não equivale a conformidade.",
    "link": "configuracoes/index.html#diagnostico"
  },
  {
    "id": "descoberta",
    "nome": "Descoberta de arquivos",
    "resumo": "Identificação de arquivos nas origens configuradas.",
    "detalhe": "Utilização usa descoberta imediata por padrão ou recursiva; Endpoints usa recursiva.",
    "link": "configuracoes/index.html"
  },
  {
    "id": "evidencia",
    "nome": "Evidência",
    "resumo": "Informação de origem que fundamenta um achado.",
    "detalhe": "Preserva a distinção entre propriedades extraídas, classificação e limitações de leitura.",
    "link": "manuais/configuracao-endpoints-mock/index.html#classificacoes"
  },
  {
    "id": "estado-execucao",
    "nome": "Estado de execução",
    "resumo": "Situação da execução, distinta das severidades negociais.",
    "detalhe": "Conclusão ou ausência de falha operacional não implica aderência; cobertura parcial ou ausência de dados exige avaliação.",
    "link": "manuais/utilizacao-mocks/index.html#validacao"
  },
  {
    "id": "emc",
    "nome": "EMC",
    "resumo": "Endpoint Mock Configuration — E = Endpoint, M = Mock, C = Configuration.",
    "detalhe": "Prefixo das regras de configuração de endpoints de mock (EMC-001 a EMC-008). EMC-001 indica erro crítico de configuração: evidência de mock sem declaração no nome lógico conhecido.",
    "link": "manuais/configuracao-endpoints-mock/index.html#classificacoes"
  },
  {
    "id": "xml",
    "nome": "XML",
    "resumo": "Extensible Markup Language — linguagem de marcação extensível.",
    "detalhe": "Formato estruturado do conteúdo principal das Definitions; o XML original é a fonte de verdade da configuração.",
    "link": "manuais/configuracao-endpoints-mock/index.html#escopo"
  },
  {
    "id": "uuid",
    "nome": "UUID",
    "resumo": "Universally Unique Identifier — identificador universalmente único.",
    "detalhe": "Identificador usado em relações internas, cuja resolução deve respeitar o escopo e a unicidade aplicáveis.",
    "link": "manuais/utilizacao-mocks/index.html#fundamentos"
  },
  {
    "id": "url",
    "nome": "URL",
    "resumo": "Uniform Resource Locator — localizador uniforme de recursos.",
    "detalhe": "Endereço de um recurso ou serviço; a auditoria não executa as chamadas.",
    "link": "manuais/utilizacao-mocks/index.html#httpinvoker"
  },
  {
    "id": "json",
    "nome": "JSON",
    "resumo": "JavaScript Object Notation — notação de objetos JavaScript.",
    "detalhe": "Formato textual de dados, inclusive em responseBody; a formatação visual não altera o valor original.",
    "link": "manuais/configuracao-endpoints-mock/index.html#propriedades"
  },
  {
    "id": "yaml",
    "nome": "YAML",
    "resumo": "YAML Ain’t Markup Language — YAML não é linguagem de marcação.",
    "detalhe": "Formato textual de configuração usado no contexto de properties.",
    "link": "manuais/utilizacao-mocks/index.html#fundamentos"
  },
  {
    "id": "html",
    "nome": "HTML",
    "resumo": "Hypertext Markup Language — linguagem de marcação de hipertexto.",
    "detalhe": "Formato dos manuais e relatórios locais da Central BC.",
    "link": "ferramentas/verificador-mock/index.html"
  },
  {
    "id": "ci",
    "nome": "CI",
    "resumo": "Continuous Integration — integração contínua.",
    "detalhe": "Execução automatizada de testes de regressão e certificação sobre um commit específico; não substitui homologação corporativa.",
    "link": "ferramentas/verificador-mock/index.html"
  },
  {
    "id": "bom",
    "nome": "BOM",
    "resumo": "Byte Order Mark — marca de ordem de bytes.",
    "detalhe": "Marcador de codificação; os arquivos PSD1 locais seguem UTF-8 com BOM para compatibilidade com Windows PowerShell 5.1.",
    "link": "configuracoes/index.html"
  },
  {
    "id": "snapshot-comparador",
    "nome": "Snapshot atômico",
    "resumo": "Estado simultâneo de uma fonte em um único instante.",
    "detalhe": "A revalidação sequencial do comparador não constitui snapshot atômico.",
    "link": "manuais/comparador-repositorios/index.html#premissas"
  },
  {
    "id": "sha256-comparador",
    "nome": "SHA-256",
    "resumo": "Função de resumo criptográfico de 256 bits.",
    "detalhe": "Com tamanho, fundamenta a evidência de integridade binária; não comprova equivalência visual, autoria ou semântica.",
    "link": "manuais/comparador-repositorios/index.html#interpretar"
  },
  {
    "id": "diff-comparador",
    "nome": "Diff",
    "resumo": "Sequência de diferenças entre conteúdos.",
    "detalhe": "Split e Unified apresentam a mesma evidência oficial, sem recalcular alterações.",
    "link": "manuais/comparador-repositorios/index.html#diff"
  },
  {
    "id": "grt-comparador",
    "nome": "GRT",
    "resumo": "Gerenciador de Recursos Técnicos.",
    "detalhe": "Planeja dependências locais fixadas em manifesto; o comparador atual não adota dependências portáteis externas.",
    "link": "manuais/comparador-repositorios/index.html#limites"
  },
  {
    "id": "cache-formula-excel",
    "nome": "Cache de fórmula Excel",
    "resumo": "Resultado armazenado na célula com fórmula.",
    "detalhe": "Pode mudar sem alteração de expressão. O comparador não recalcula nem executa fórmulas.",
    "link": "manuais/comparador-repositorios/index.html#formatos"
  },
  {
    "id": "evidencia-celula",
    "nome": "Evidência da célula",
    "resumo": "Campos técnicos capturados de um endereço de planilha.",
    "detalhe": "A visão de conteúdo separa valores e fórmulas de cache, estilo, estrutura e registros internos, sem eliminar a evidência oficial.",
    "link": "manuais/comparador-repositorios/index.html#formatos"
  },
  {
    "id": "jsonc",
    "nome": "JSONC",
    "resumo": "JSON com comentários de linha ou bloco.",
    "detalhe": "O padrão aprovado permite // e /* ... */ fora de strings, sem tolerar erros estruturais como vírgula excedente. Response Body e comentários de atributos usam o validador lexical compartilhado; a associação de comentários por UUID é independente da validação JSON.",
    "link": "manuais/configuracao-endpoints-mock/index.html#response-body-jsonc"
  },
  {
    "id": "comentario-httpinvoker",
    "nome": "Comentário de HTTPInvoker",
    "resumo": "Texto livre que pode documentar respostas simuladas.",
    "detalhe": "O comentário é associado pelo UUID em Editor/Comments.xml. HTTPInvokers e RESTEndpoints relacionados a mock usam a mesma regra: ao menos um bloco JSON válido, sem bloco inválido ou indeterminado. Qualquer bloco comprovadamente inválido é crítico; não se exige código HTTP ou descrição fixa.",
    "link": "manuais/utilizacao-mocks/index.html#comentarios-json"
  }
];
