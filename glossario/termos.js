'use strict';
window.BC_TERMOS = [
  {
    "id": "bc",
    "nome": "Business Canvas",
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
    "detalhe": "O auditor trabalha com arquivos ZIP contendo XML de definição.",
    "link": "manuais/utilizacao-mocks/index.html#preparar"
  },
  {
    "id": "product",
    "nome": "Product",
    "resumo": "Tipo de definição / raiz XML esperada.",
    "detalhe": "O analisador exige elemento raiz Product com nome exatamente igual ao ZIP.",
    "link": "manuais/utilizacao-mocks/index.html#preparar"
  },
  {
    "id": "generic",
    "nome": "Generic",
    "resumo": "Categoria de Definition.",
    "detalhe": "O padrão contempla Product e Generic; a compatibilidade de cada exportação depende de estrutura XML reconhecida.",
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
    "detalhe": "O auditor procura ProductPolicyAttribute com nome configurado.",
    "link": "manuais/utilizacao-mocks/index.html#atributo"
  },
  {
    "id": "default-value",
    "nome": "Default value",
    "resumo": "Valor padrão do atributo.",
    "detalhe": "Vazio indica inativo; não vazio indica ativo para o motor, mesmo quando inválido.",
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
    "resumo": "Delegate de chamada HTTP.",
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
    "link": "manuais/utilizacao-mocks/index.html#preparar"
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
    "detalhe": "Pode existir com código de saída zero; revisar classificação e contexto.",
    "link": "manuais/utilizacao-mocks/index.html#erros"
  },
  {
    "id": "historico",
    "nome": "Histórico",
    "resumo": "Registro auxiliar de alterações, consultado sob demanda no arquivo Editor/History.log.",
    "detalhe": "O XML atual prevalece; histórico não confirma autorização.",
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
    "resumo": "Tipo de atributo que configura um endpoint REST.",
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
    "detalhe": "Padrão mock; não se confunde com attributeName do motor de utilização.",
    "link": "manuais/configuracao-endpoints-mock/index.html#nomenclatura"
  },
  {
    "id": "servicepath",
    "nome": "servicePath",
    "resumo": "Rota declarada no atributo RESTEndpoint.",
    "detalhe": "Nos mocks declarados, o identificador deve iniciar a rota após a barra estrutural. APIs convencionais não estão sujeitas a essa regra.",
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
    "detalhe": "Inclui posição inadequada, ausência do identificador no nome RESTEndpoint de mock declarado ou possível inconsistência EMC-001. Não prova funcionamento.",
    "link": "manuais/configuracao-endpoints-mock/index.html#classificacoes"
  },
  {
    "id": "finalidade-mock",
    "nome": "Finalidade de mock",
    "resumo": "Contexto negocial distinto do tipo técnico API.",
    "detalhe": "Declarada pelo nome lógico; evidências internas sem declaração indicam possível inconsistência. Ausência de evidências em inspeção suficiente identifica API convencional.",
    "link": "manuais/configuracao-endpoints-mock/index.html#escopo"
  },
  {
    "id": "nao-aplicavel",
    "nome": "Não aplicável",
    "resumo": "Regra negocial fora do contexto avaliado.",
    "detalhe": "Não equivale a aderência; APIs convencionais não são contabilizadas como mocks aderentes.",
    "link": "manuais/configuracao-endpoints-mock/index.html#classificacoes"
  }
];
