> **Estado:** estudo histórico. Decisão superveniente de 16/12/2026: o relatório oficial e única saída HTML da Auditoria de Mocks é o layout redesenhado. Referências à V2 neste estudo registram a proposta original e não definem a saída vigente. A implementação incremental está na issue #1; consulte docs/architecture.md e README.md para estado atual. Decisão posterior: o novo inventário de ambientes e parâmetros específicos usa PSD1 com contrabarras literais, não JSON. JSON permanece somente no modo legado.

# Estudo de viabilidade — Central de padrões BC

Estado: proposta para revisão, sem alteração do runtime. Base: c3c07cdf28be22a37917abcbb0412b3381f98a1c. Nome de trabalho: Central de Padrões BC.

## 1. Objetivo e personas

Transformar o verificador local em primeiro módulo de um portal extensível de manuais técnicos e ferramentas de apoio, mantendo o relatório V2 como única saída de auditoria. Personas do prompt de implementação:
- Arquiteto de informação/UI/UX: reutilizar a identidade visual V2; navegação por tarefa, acessível, offline e responsiva.
- Redator técnico instrucional: escrever para configuradores com conhecimento básico do Business Canvas, com passos, exemplos, resultado esperado e checklist; explicar uma vez, referenciar depois.
- Especialista funcional Skye/BC: preservar terminologia de interface, diferenciar convenção operacional, validação estática e comportamento em execução; não presumir comportamento de versões não testadas.
- Engenheiro PowerShell/HTML: preservar compatibilidade 5.1 e contrato de dados; integrar módulos sem reescrever motor.
- QA e governança: cobrir casos positivos, negativos, limites, rastreabilidade, privacidade e regressão; explicitar o que exige validação humana.

## 2. Fontes e limites

Para comportamento existente prevalece runtime/verificar-mock.ps1; docs/business-rules.md é explicação auxiliar. Normas organizacionais não são inferidas a partir de aceitação sintática do código. Materiais internos, imagens originais, endereços, dados e fluxos corporativos não são incluídos neste estudo público. Validar versão e escopo do BC em ambiente autorizado antes de afirmar compatibilidade.

| Tema | Constatação a partir do código atual | Implicação documental |
| --- | --- | --- |
| Raiz | Get-ZipAnalysis exige Product e nome igual ao ZIP, um XML Definition_*.xml na raiz; atributo único na root; ocorrência em brick interna é crítica | Distinguir ausência, duplicidade e localização; compatibilidade de outros tipos de exportação depende de fixture |
| Default value | Não vazio = ativo, mesmo se inválido. Vazio = inativo. ALL ou número não negativo é aceito pelo validador | Não equiparar ativo a chamadas realizadas. Explicar exemplos convencionais separadamente da aceitação mais ampla |
| HTTPInvoker | Get-HttpInvokers lista todos os delegates reconhecidos, mas valida sintaxe estrita apenas quando referência da root/atributo é encontrada | Não prometer validação universal; service vazio ou referência errada pode ficar não relacionado |
| IF | Get-HttpInvokerCriticalConfigurationReasons exige ALL maiúsculo e número não negativo, ramo local /apis/ contendo mock, e resolvedores Basic + propriedade original | Usar exemplo sintético coerente com regex; não afirmar que o endpoint/propriedade existe |
| Localhost | URL direta com localhost e substring mock gera crítico; sem mock e sem crítico é classificada como aderente | Heurística textual, não prova de execução ou de ausência de mock |
| Histórico | Consultado para default não vazio; XML prevalece sobre histórico | Não confundir autor da alteração com autorização |
| Exit code | 2 apenas para falhas coletadas de leitura/diretório; críticos de configuração podem coexistir com 0 | Não usar código de saída como aprovação de publicação |

Tipo de dado do atributo, Input type, autorizações, chamadas reais e regras de promoção não são validados pelo motor atual. Mudança nessas regras exige tarefa própria e regressões.

## 3. Arquitetura de informação proposta

- Início: objetivo, escolha entre aprender o padrão e executar a ferramenta.
- Manuais > Mocks: dois padrões distintos — utilização de mocks em HTTPInvokers (atributo, URL condicional, ativação/desativação e controles) e criação/configuração dos endpoints de mock (a definir a partir de material futuro).
- Ferramentas > Auditoria de mocks: configuração e uso dos endpoints; seleção do escopo por execução; interpretar relatório; limites. A interface reúne dois motores independentes.
- Glossário: termos com identificadores estáveis e referências cruzadas.

Cada módulo pode registrar ID, tipo (manual/ferramenta), título, ordem, caminhos e relações. Manual acessível sem ZIP, config ou execução. Ferramentas não são obrigatórias para todos os manuais. A navegação global não substitui o menu interno V2 (visão geral, diretórios, definitions).

## 4. Arquitetura modular e integração técnica proposta (revisada)

### 4.1. Estratégia de repositório

Adotar um monorepo modular: uma central de navegação, manuais e ferramentas independentes, com identidade visual e glossário compartilhados. Não adotar um runtime global para aplicações distintas. A unidade de evolução é o módulo, não o portal inteiro. Manuais podem existir sem ferramenta; ferramentas podem servir a vários manuais. Relacionar por identificadores estáveis no catálogo, sem duplicar conteúdo. Separar repositórios quando houver necessidade de controle de acesso, distribuição, dependências ou ciclos de release independentes. Antes de incorporar qualquer material interno, resolver a visibilidade pública do repositório; pastas não são fronteiras de autorização. Adiar renomeação do repositório e das branches.

### 4.2. Estrutura-alvo (ainda não implementada)

```text
/
├── index.html                          # entrada da central
├── portal/
│   ├── catalogo.js                     # registro de módulos e relações (offline)
│   └── assets/                        # CSS, componentes JS e identidade compartilhados
├── configuracoes/
│   ├── ambientes.example.json         # modelo de ambientes e grupos de diretórios
│   └── ambientes.json                 # configuração local, ignorada pelo Git
├── compartilhado/
│   └── configuracao/                  # contrato e leitor comum, sem motor de auditoria
├── manuais/
│   └── mocks-endpoints/
│       ├── index.html                  # padrão técnico BC
│       ├── assets/                     # imagens autorizadas deste manual
│       └── referencias.md
├── ferramentas/
│   └── verificador-mock/
│       ├── index.html                  # manual de uso e configuração da ferramenta
│       ├── runtime/
│       │   ├── verificar-mock.ps1
│       │   ├── relatorio-v2.ps1
│       │   ├── relatorio-v2.template.html
│       │   ├── config.example.json
│       │   ├── config.json             # local, ignorado pelo Git
│       │   └── relatorios/             # local, ignorado pelo Git
│       └── tests/
│           └── fixtures/              # exclusivamente sintéticas
├── glossario/
│   ├── index.html
│   └── termos.js                       # fonte compartilhada
├── docs/                              # arquitetura, decisões e contribuição
├── AGENTS.md
├── README.md
└── iniciar.ps1                        # launcher opcional
```

Cada ferramenta terá autonomia sobre dependências, execução, parâmetros específicos, saídas, testes e manual de uso; poderá consumir um inventário local compartilhado de ambientes e diretórios, sem depender de outra ferramenta. Não compartilhar regras de domínio por antecipação; extrair componentes comuns apenas quando houver reutilização comprovada. Manuais mantêm seus recursos próximos do conteúdo. O catálogo contém ID, tipo, título, descrição, caminho relativo, relações e, quando necessário, versão/status documental; não contém configuração de ambientes nem caminhos locais. Para navegação file://, evitar fetch de JSON local, usar script JS local com dados declarativos ou gerar HTML previamente, sem servidor obrigatório.

### 4.3. Configuração híbrida: ambientes compartilhados, aplicações independentes

A expansão prevista inclui um segundo manual e auditor para a criação dos próprios endpoints de mock no BC, distinto do auditor atual de consumo/roteamento de mocks em Definitions. Futuras ferramentas podem analisar Definitions e Resources sem relação com mocks. O formato de exportação, as regras e os diretórios exigidos pelo novo auditor serão confirmados quando o material chegar; não presumir que endpoints sejam necessariamente Resources.

Revisão da proposta anterior de configurações inteiramente independentes: compartilhar apenas os dados que de fato se repetem — inventário de ambientes e grupos de diretórios de entrada. Cada ferramenta preserva seu runtime, regras, configurações específicas, filtros, relatórios e testes. Não há ambiente global ativo, execução centralizada, configuração monolítica de todas as ferramentas nem dependência de outra aplicação.

Modelo recomendado revisado de `configuracoes/ambientes.json` (exemplo versionado em ambientes.example.json, arquivo efetivo ignorado pelo Git):

```json
{
  "environments": {
    "DEV": {
      "baseDirectory": "C:/BC/DEV",
      "definitions": ["definition"],
      "resources": ["resources"]
    },
    "UAT": {
      "baseDirectory": "D:/BC/UAT",
      "definitions": ["definition"],
      "resources": ["E:/Exportacoes/UAT/resources"]
    }
  }
}
```

O diretório base de cada ambiente, quando informado, deve ser absoluto. Cada grupo contém uma lista de caminhos relativos à base daquele ambiente ou caminhos absolutos independentes (inclusive misturados na mesma lista). Caminho absoluto não recebe prefixo da base. A base é dispensável quando todos os caminhos necessários forem absolutos. Não repetir a base em cada entrada. Preservar os IDs existentes DEV, UAT, SIT, HF e OUTRO durante a migração; nomes e pastas do exemplo são fictícios. A configuração não impõe nomes físicos de diretórios. Novos grupos somente quando necessários.

Para manter JSON válido, simples e portátil entre tecnologias, recomendar barra simples / nos caminhos configurados e normalizá-la para o separador Windows antes da leitura/exibição. Aceitar também JSON válido com contrabarras escapadas; contrabarra simples literal em string JSON não é válida em geral e pode ser interpretada como escape. Não tentar reparar JSON inválido automaticamente. Exibir caminhos efetivos no formato Windows com contrabarra simples, exceto prefixo UNC que exige duas. Caso seja imprescindível editar caminhos com contrabarra literal, avaliar formato de dados PowerShell .psd1 (Import-PowerShellDataFile, sem executar scripts), mas não introduzir dois formatos nem abandonar JSON apenas por estética nesta etapa.

#### Dados de origem externos e estrutura por ambiente

Definitions e Resources são arquivos de trabalho externos ao repositório, já existentes na máquina do operador e organizados por ambiente em uma estrutura equivalente à do Skye. A central não é repositório, sincronizador, importador ou gestor desses arquivos: não exige cópia, upload, movimentação, extração persistente nem alteração de dados de origem. Cada execução lê diretamente os diretórios externos selecionados, em modo somente leitura. Somente configurações locais e resultados gerados pertencem à aplicação; fixtures versionadas são exclusivamente sintéticas.

Por decisão revisada do operador, favorecer diretório base absoluto por ambiente e caminhos relativos por grupo, preservando caminhos absolutos como opção de primeira classe para múltiplas origens, unidades distintas e UNC acessível. Resolver caminhos relativos somente em relação à base do ambiente selecionado, nunca ao diretório corrente ou ao runtime. Validar caminhos plenamente qualificados (rejeitar caminhos relativos à unidade, como C:folder, e caminhos sem unidade, como /folder); rejeitar caminhos relativos que escapem da base, sem restringir caminhos absolutos expressamente fornecidos. Normalizar e deduplicar caminhos efetivos; não assumir a estrutura física nem alterar implicitamente regras de descoberta. Diagnosticar ausência de base quando um grupo selecionado contiver caminho relativo. Aceitar caminhos com espaços e acentos. Não copiar nem reorganizar os arquivos externos.

#### Hierarquia de diretórios e escopo de varredura

O operador confirmou que sob `*\\definition\\*` podem existir N pastas, cada uma com N arquivos, e que Resources pode seguir organização equivalente. A configuração deve aceitar caminhos relativos à base absoluta do ambiente ou caminhos absolutos da raiz externa do grupo ou de subpastas específicas, sem exigir a digitação de cada pasta interna quando a política de descoberta do módulo contemplar a hierarquia. A grafia física de `definition` foi informada pelo operador; o nome físico de Resources, a profundidade máxima, os formatos e a possibilidade de arquivos diretamente na raiz ainda precisam ser confirmados.

Separar a resolução de diretórios (compartilhada) da seleção de arquivos (política declarada por ferramenta). Propor descoberta automática de subpastas para módulos que precisem de cobertura integral do grupo, com profundidade, extensão e filtros definidos pelo módulo conforme a estrutura efetiva; permitir seleção de subconjuntos ou diretórios explícitos quando necessário. Não criar uma regra global de recursão nem seguir links simbólicos/junctions automaticamente para fora do escopo. Evitar duplicidade de arquivos/diretórios por caminhos sobrepostos e registrar falhas de leitura, pastas efetivamente visitadas, quantidade de arquivos elegíveis e cobertura incompleta. Agrupar o relatório por ambiente e caminho relativo ao grupo, distinguindo arquivos homônimos em pastas diferentes.

O verificador atual enumera apenas ZIPs no nível imediato de cada diretório configurado. Apontá-lo diretamente para a raiz `definition` sem adaptação poderia produzir uma análise vazia ou parcial. Para preservar o motor, avaliar um adaptador que descubra e entregue os diretórios elegíveis ao mecanismo existente, ou uma mudança explícita de descoberta com regressões. Comparar a cobertura contra uma lista manual equivalente; testar N pastas, múltiplos arquivos, pastas vazias, nomes duplicados em pastas distintas, subpastas adicionais, acesso negado e caminhos sobrepostos. Distinguir modo legado explícito de descoberta automática; nunca ampliar silenciosamente a cobertura de uma execução existente. As regras de validação dos mocks e a geração V2 não devem mudar como efeito da descoberta.

Uma ferramenta pode consumir um ou mais grupos, e cada uma determina suas regras de seleção de arquivos. Não varrer toda a raiz por padrão. O relatório identifica o ambiente informado pelo usuário e os diretórios efetivamente lidos; o rótulo do ambiente não comprova a origem real dos arquivos nem a atualidade da exportação. Caminhos ausentes, inacessíveis ou grupos não configurados devem gerar diagnóstico explícito, sem criar pastas de origem, procurar em outro ambiente ou apresentar leitura incompleta como ausência de desvios. A configuração e o manual devem distinguir claramente pastas externas de entrada, diretórios internos da ferramenta e saídas de auditoria.

O módulo declara quais grupos de entrada precisa e seus parâmetros específicos. Essa declaração é fornecida pelo desenvolvedor, não repetida pelo operador. O verificador atual consumiria o grupo definitions; o segundo auditor terá seu grupo definido após inspeção das exportações. Ferramentas sem esse perfil podem usar apenas configuração própria.

Exemplo conceitual de config.json local do verificador:

```json
{
  "attributeName": "Mock"
}
```

Quando necessário, a ferramenta pode declarar explicitamente uma substituição de diretórios por ambiente/grupo, documentada no seu manual, sem alterar o inventário compartilhado. A lista local substitui integralmente a lista daquele grupo naquele ambiente; não concatenar implicitamente, não recorrer a outro ambiente, não presumir fallback por diretório inexistente. Ausência de grupo exigido ou lista efetiva vazia deve ser informada antes da varredura. Validar somente os grupos relevantes à ferramenta e ao ambiente selecionado; erros de configuração de outros módulos não impedem sua execução. Manter o tratamento atual de falhas de acesso durante a varredura e a deduplicação de diretórios.

O leitor comum (PowerShell 5.1 inicialmente) deve ser uma biblioteca pequena de resolução/validação de configuração, sem estado, sem execução de ferramentas e sem regras Skye. Ler o inventário e parâmetros uma única vez por execução; apresentar os caminhos efetivos, suas origens (compartilhada ou local) e o ambiente selecionado. Não persistir segredos, credenciais ou dados de auditoria na configuração. Preservar dados originais e deixar caminhos/relatórios fora do Git. Não compartilhar parser de ZIP/XML ou renderizador completo até haver reutilização comprovada; preservar a V2 autônoma do verificador.

Compatibilidade: a configuração atual (attributeName + environments + directories) deve continuar utilizável em modo independente durante a migração. Usar modos claramente distintos, sem mesclar silenciosamente configuração legada e compartilhada. Propor migração explícita, prévia e não destrutiva dos caminhos de cada ambiente; testar equivalência das entradas efetivas e dos relatórios antes/depois. Para execução avulsa, permitir um inventário equivalente local ou modo legado documentado, sem requerer portal ou launcher. Não modificar agora os arquivos existentes.

Experiência do operador: manual comum de configuração de ambientes (criar arquivo a partir do exemplo, nomes dos ambientes, grupos, caminhos e diagnóstico); cada manual de ferramenta explica apenas os grupos exigidos, parâmetros próprios, exceções, exemplos e execução. Oferecer inicialmente edição simples de JSON e validação/previsualização da configuração; avaliar assistente interativo PowerShell somente se reduzir erros reais, sem criar servidor ou uma interface que altere arquivos por conta própria. O portal poderá indicar onde configurar, mas não será requisito para executar ferramentas.

Critérios adicionais: adicionar uma ferramenta com grupo existente sem duplicar caminhos; adicionar um grupo novo sem exigir atualização das ferramentas antigas; alterar um caminho compartilhado e verificar somente os consumidores daquele grupo; substituir um grupo por ambiente em uma ferramenta sem afetar outras; executar ferramentas simultaneamente em ambientes distintos; executar modo legado sem inventário central; registrar claramente falhas de configuração sem confundir com não aderência técnica; testar resolução relativa, absoluta, UNC, barra simples /, contrabarra escapada em JSON, espaços e acentos, base ausente, caminho que escapa da base e equivalência com os diretórios legados.

#### Auditoria de mocks — escopo selecionado a cada execução

A experiência de usuário reúne as duas auditorias sob um único ponto de entrada de mocks, com opção obrigatória a cada execução: (1) somente configuração/criação dos endpoints de mock; (2) somente utilização dos endpoints nas Definitions/HTTPInvokers (motor existente); (3) ambas as auditorias. Propor ambas como opção padrão explícita quando os dois motores estiverem disponíveis, sem gravar o escopo em configuração global. Selecionar um ambiente por execução e aplicar o mesmo ambiente aos motores selecionados. Até a segunda auditoria existir, apenas a opção de utilização pode ser executada; as demais devem estar indisponíveis com explicação, sem fingir cobertura.

Evoluir o programa existente de verificação de mocks como uma única ferramenta de auditoria do domínio Mocks, em vez de criar uma segunda aplicação de usuário. O ponto de entrada existente continua suportado e evolui para coordenar os contextos de utilização e configuração dos endpoints. O coordenador é restrito a esse domínio e resolve apenas entradas exigidas pelos motores selecionados; não é um runtime global da central. Isolar o motor de utilização existente e, quando o material futuro chegar, adicionar o motor de configuração dos endpoints como módulo independente dentro da mesma ferramenta. Cada motor tem suas regras, testes, parâmetros específicos quando necessários e pode ser acionado isoladamente; não depende do outro motor. Executar ambos não implica introduzir validação cruzada entre criação e consumo: essa capacidade depende de identificadores, evidências e regras ainda não fornecidos. Se uma auditoria falhar ou não possuir entradas configuradas, permitir a outra quando possível e registrar resultado parcial; nunca apresentar não executado, erro ou zero arquivos como aderente.

Proposta de apresentação: uma única saída HTML V2 autônoma e uma única abertura automática por execução da ferramenta. O menu lateral terá uma visão geral do ambiente/execução e dois contextos claramente separados: Utilização de mocks e Configuração dos endpoints de mock. Ao selecionar um contexto, mostrar exclusivamente seus indicadores, diretórios, filtros, detalhes, ocorrências e links ao manual correspondente; o contexto de utilização preserva a experiência atual da V2 (visão geral, diretórios e Definitions) e suas classificações. Filtros e totais de cada contexto são independentes. Na execução de um único escopo, abrir diretamente o contexto selecionado; informar que o outro não foi executado, sem mostrar resultados antigos nem indicadores zerados como se houvesse análise. Quando ambos forem selecionados, abrir a visão geral, com estados e indicadores separados e acesso a cada contexto pelo menu. Não gerar dois relatórios HTML nem abrir duas abas no modo ambos. Preservar a V2 como única apresentação e não reintroduzir V1.

A apresentação recebe resultados estruturados de cada motor, sem reexecutar a varredura, recalcular classificações ou misturar denominadores. Preparar contrato mínimo de execução (ambiente, escopo, estado, duração, diretórios, erros e resultado específico por motor) sem definir antecipadamente o modelo de dados do futuro auditor. Para a primeira entrega, migrar apenas a utilização existente e preparar a fronteira de integração; não implementar regras, filtros ou métricas fictícias do segundo contexto. A composição efetiva do relatório será validada quando o segundo motor for definido.

Estrutura interna conceitual da ferramenta (nomes finais a decidir na implementação):
```text
ferramentas/verificador-mock/
  index.html                    # guia de uso da ferramenta
  runtime/
    verificar-mock.ps1          # entrada e coordenação do domínio
    motores/
      utilizacao/               # lógica existente isolada e preservada
      endpoints/                # futuro motor, somente quando definido
    apresentacao/               # uma V2, menu e contextos
    config.example.json
    config.json                 # local, se necessário
    relatorios/                 # local, por ambiente
  tests/                        # regressões por motor e integração
```
Não criar módulos vazios para simular a segunda auditoria. A estrutura-alvo geral acima descreve a migração inicial do runtime; esta estrutura interna descreve a evolução planejada, sem mover arquivos antes da implementação e dos testes.

Critérios de aceite adicionais: cada execução solicita o escopo; somente os motores selecionados são executados; modo ambos usa o mesmo ambiente; falhas em entradas não relacionadas não bloqueiam a análise selecionada; execução parcial permanece visível; configuração de caminhos absolutos e relativos à base suporta listas mistas e unidades distintas; nenhuma alteração nas regras atuais do auditor de utilização. Testar os três modos após disponibilização do segundo motor, navegação por contexto, isolamento dos filtros, ausência de resultados antigos, preservação do relatório de utilização e geração/abertura de um único HTML em cada execução.

### 4.4. Migração segura e integração

Migrar o runtime existente como unidade, pois o código resolve config.json e relatorios/ relativamente ao script; preservar nomes, contrato e regras. Manter temporariamente o caminho antigo runtime/verificar-mock.ps1 por um encaminhador compatível que repasse o código de saída; documentar migração e não apagar, sobrescrever nem versionar configuração/relatórios locais históricos. O config já rastreado deve ser avaliado separadamente: ignorar um arquivo não remove seu histórico Git. Garantir a configuração local existente por migração explícita e não destrutiva. Atualizar documentação, instruções de agentes, ignore e testes para os novos caminhos. Preservar Windows PowerShell 5.1 e a V2 como única saída aberta automaticamente.

HTML/CSS/JS local compartilha tokens visuais V2 sem CDN. HTML local não executa PowerShell diretamente; preferir comando copiável e launcher explícito opcional. O relatório V2 receberá ajuda contextual a partir da fonte versionada do glossário/manual, sem recalcular classificações. Incorporar ajuda no HTML gerado quando necessário para manter a portabilidade; links relativos à central são complementares e não devem tornar o relatório inutilizável fora do repositório. Registrar versão do manual associada à geração. Não editar relatórios históricos nem interpolar XML/service sem codificação.

Glossário: termo, definição curta, explicação completa e links ao procedimento. Exibir ajuda por foco, hover e clique/toque; fechamento por Escape, link navegável por teclado. Usar popover não modal para conteúdo interativo, não title nativo. Aplicar por contexto em rótulos e mensagens controladas; evitar substituir automaticamente texto técnico original, código, service e nomes de dados.

## 5. Entregas e aceite

1. Baseline: fixtures sintéticas para comportamento atual, incluindo vazio, ALL, 0, 1, outros números, whitespace, atributo ausente/duplicado/interno, sintaxe errada, localhost direto, não relacionado, histórico e erro de leitura.
2. Migração modular do verificador, com compatibilidade de entrada, configuração híbrida, saídas locais e teste de equivalência. Portal e catálogo: manuais independentes, navegação clara, módulo de ferramenta, visual V2 e responsividade; sem alteração do motor.
3. Manual e glossário: sequência prática, exemplos sintéticos, diagramas e referências cruzadas; imagens internas somente em distribuição autorizada após revisão.
4. Integração V2: links de termos, explicação e ação corretiva, preservar filtros, dados, totais, saída única e abertura automática.
5. Validação: parse PowerShell 5.1, comparação antes/depois com fixtures, links/âncoras, teclado/toque, offline, segurança e execução antiga; revisão humana de BC e normas internas antes da publicação.

Viabilidade alta para portal estático, manual, glossário e relatório; execução pelo navegador não é parte do MVP. Não há suíte de testes existente nem validação BC nesta etapa. Nenhum arquivo de configuração, script ou relatório foi alterado por este estudo.

## 6. Referências públicas complementares

- WireMock — Stubbing: https://wiremock.org/docs/stubbing/ (conceito de resposta simulada, não requisito de instalação).
- Innoveo Partner Hub — SmartComm integration: https://innoveo.atlassian.net/wiki/spaces/IPH/pages/1772749093/SmartComm%2Bintegration%2Bfor%2Bdocument%2Bgeneration (exemplo público de Service / URL e SkyeConfigurationProperty, não valida o padrão local).
- W3C WCAG 2.2, 1.4.13: https://www.w3.org/WAI/WCAG22/Understanding/content-on-hover-or-focus.html (conteúdo adicional acessível por foco/hover).
