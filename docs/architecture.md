# Arquitetura da Central BC

A Central BC (Central de Engenharia e Qualidade BC) é uma plataforma modular de apoio à engenharia e à garantia da qualidade técnica de soluções Business Canvas (Skye). A central é um monorepo local e offline. O portal é independente da auditoria. A entrada legada continua disponível, com JSON e saída no runtime original; a nova entrada usa inventário PSD1 e saída própria.

- `index.html` e `portal/`: catálogo e navegação, CSS derivado dos tokens V2, JS local.
- `manuais/utilizacao-mocks/`: padrão técnico e diagramas representativos.
- `configuracoes/`: inventário local de ambientes; somente modelo versionado.
- `compartilhado/configuracao/caminhos.ps1`: leitura restrita de dados PSD1, resolução de caminhos e seleção dos grupos.
- `ferramentas/verificador-mock/runtime/verificar-mock.ps1`: coordenação, escopo, discovery e saída.
- `motores/utilizacao/motor.ps1`: funções extraídas sem alterações nas regras (baseline em docs/baseline.md).
- `motores/utilizacao/auditoria.ps1`: entrada independente Invoke-MockUsageAudit; recebe diretórios resolvidos, ambiente e atributo, devolve contrato versionado com status, cobertura, contagens, avisos e resultados. Não grava HTML nem abre navegador.
- `descoberta.ps1`: enumeração imediata/recursiva e registro de erros, sem seguir reparse points. O diagnóstico de caminhos na entrada nova inspeciona metadados sem abrir arquivos; avisos de ausência de ZIP não mudam os códigos de saída nem as classificações do motor. A validação não certifica acesso futuro nem a causa exata de uma falha UNC.
- `apresentacao/`: relatório autônomo, contrato de dados preservado; payload Base64 UTF-8.
- `glossario/`: termos com IDs estáveis.
- `runtime/verificar-mock.ps1`: encaminhador legado; não mover relatórios históricos.

## Extensibilidade

O motor de endpoints possui funções e testes próprios. O coordenador compõe resultados por ambiente/escopo/status/duração/diretórios/erros; não recalcula regras na apresentação. O motor independente e a composição estão implementados na fase 2; verificar a CI do commit utilizado. Não implementar segundo aplicativo independente.

Adicionar manual ou ferramenta: criar módulo próprio, registrar ID, tipo, página e relações em portal/catalogo.js, usar CSS comum, testar links offline e documentar limites. Compartilhar somente componentes com uso real. Não introduzir servidor, CDN ou dependência de rede.

## Limites

O módulo de utilização conserva o contrato e comportamento anteriores. CI anterior aprovada em Windows PowerShell 5.1 e 7; verificar o run associado a cada novo commit. O relatório mantém contagens e filtros; ajuda geral incorporada, link complementar ao manual e metadados de escopo/descoberta/cobertura; links por classificação incorporados; contexto composto disponível nos escopos Endpoints e Ambos. O estudo é referência histórica de arquitetura, não estado executado.

A apresentação deriva o resumo de evidência exclusivamente de `executionStatus`, `directoryErrors` e `folders[].counts.DefinitionsRead` do contrato v1. Não altera contagens, classificações, filtros ou códigos de saída. O componente de clipboard aceita código comum com quebras preservadas e expressões Skye com transformação específica para linha única.

A persistência do relatório utiliza criação exclusiva (`CreateNew`) e sufixo em colisão. `New-HtmlReport` continua puro; `Save-HtmlReport` é responsável apenas pela gravação local, sem alterar o contrato do motor. O diagnóstico isolado verifica novamente os metadados do diretório antes de enumerá-lo. Essas proteções não constituem isolamento contra alterações simultâneas maliciosas do sistema de arquivos.

Antes de criar a pasta de saída e de salvar o HTML, são verificados os ancestrais existentes quanto a reparse points. O glossário utiliza busca local no catálogo de termos já carregado, sem indexador, servidor ou dependência externa. Links por âncora continuam funcionais mesmo com filtro ativo.

## Fase 2: motores independentes

O motor endpoints e coordenacao.ps1 compõem os resultados dos escopos Endpoints/Ambos. O contrato de Utilizacao permanece intacto. O relatório primário único exibe as seções pertinentes, com dados originais e indicadores segregados. Nenhum segundo inventário, aplicação ou servidor foi criado.

## Fase 3: interpretação estrutural compartilhada

Os dois motores consomem `compartilhado/definitions/leitor-definition.ps1`. O contrato estrutural é interno e não integra o payload HTML. Nome e tipo vêm dos atributos de Product; nome e caminho físicos do ZIP permanecem propriedades distintas. Endpoints usa exclusivamente modelType para elegibilidade técnica; EMC-007 permanece organizacional e independente. Utilização não filtra por modelType. A proteção de funções negociais compara a baseline da Fase 2, com exceções explícitas para funções de integração e contrato. Ver `contrato-interpretacao-definitions.md`.

## Finalidade de mock

A elegibilidade técnica por modelType permanece independente da finalidade negocial. O motor endpoints identifica declaração pelo nome lógico e evidências pelo nome RESTEndpoint e servicePath; fornece purpose, evidence e mockRulesApplicable ao relatório. A apresentação não pesquisa o conteúdo para inferir finalidade. Contadores de APIs convencionais e mocks são segregados. EMC-001 (Endpoint Mock Configuration) é um achado crítico único por Definition com evidência interna de mock sem declaração no nome lógico conhecido; EMC-007 permanece independente. A utilização e o leitor estrutural não recebem essas regras. EMC-003 é crítico para nome RESTEndpoint conhecido sem identificador em mock declarado; o filtro transversal usa achados do motor sem recalcular severidade. O parâmetro opcional HistoryMaxMiB é resolvido na entrada (argumento explícito > historyMaxMiB em config.psd1 > padrão), sem alterar os motores ou o leitor; é repassado pela entrada e pelo coordenador ao leitor de histórico de utilização (128 MiB por padrão, 1–512 MiB), mantendo os demais limites.

## Padrão aprovado de auditoria — requisitos arquiteturais

Ver [padrão técnico aprovado](business-rules.md#padrão-técnico-aprovado--evolução-da-auditoria-de-mocks). Os motores reutilizam o leitor estrutural e `motores/json-validation.ps1` para validação lexical JSON/JSONC/Skye. O motor de utilização compartilha a regra lexical de inteiro entre Default value e IF. Regras de severidade e aplicabilidade permanecem nos respectivos motores. O classificador de comentários recebe estado de evidência explícito e não descobre o armazenamento; enquanto a associação estrutural não for comprovada, o motor informa Indeterminado. D22 identifica todos os blocos em comentário livre associado ao HTTPInvoker por estrutura comprovada; D25 avalia o Response Body integral. Preservar conteúdo original, não executar expressões, não inventar caminhos de armazenamento e não inferir finalidade por conteúdo arbitrário. Indicadores e filtros devem derivar do contrato, sem reclassificar na apresentação. A estrutura real dos comentários e variantes Skye deve ser comprovada antes de implementação. Não alterar o comparador.

O diagnóstico local `ferramentas/verificador-mock/runtime/diagnosticar-comentario.ps1` compara duas exportações explicitamente escolhidas, procura um marcador de teste recém-inserido e indica candidatos estruturais sem inferir a propriedade do comentário. Usa o leitor compartilhado, limita cada entrada a 32 MiB descomprimidos, separa ocorrências no histórico e não altera ZIPs nem instala uma associação. A saída contém metadados locais e não contém valores de comentários ou o marcador. Uma associação candidata ainda requer confirmação estrutural.

O explorador de comentários D22 reutiliza o mecanismo de clipboard offline (com fallback manual) e as linhas numeradas do visualizador de Response Body. A construção do conteúdo ocorre sob demanda; cada página renderiza até 500 linhas, e a pesquisa examina o original integral. O motor é a fonte dos offsets, estados e severidades. O HTML usa nós de texto, sem interpretar conteúdo como marcação nem reformatar o comentário. Não foram introduzidas dependências ou novas regras de auditoria.

Ambos os motores chamam `Get-BcAttributeCommentCheck` no módulo compartilhado `motores/json-validation.ps1`, que consulta `compartilhado/definitions/comentarios.ps1` para associação estrutural e reutiliza `Get-BcMockCommentCheck`. O adaptador consulta o índice estrutural por UUID; Unknown representa evidência insuficiente, não ausência. `Get-BcMockSeverity` consolida a classificação geral do atributo. O HTML compartilha a função de apresentação e o explorador entre Utilização e Endpoints, inclusive no escopo Endpoints isolado, e disponibiliza busca global sobre originais comprovados. O diagnóstico de marcador reconhece proprietários diretos HTTPInvoker e RESTEndpoint, sem confundir candidatos com confirmação.

Registro histórico do layout descontinuado: a revisão de layout aplicava o mesmo padrão visual às duas consultas do relatório integrado. As funções citadas neste parágrafo pertencem à apresentação anterior; a referência vigente é a seção Relatório oficial da Auditoria de Mocks. Reutiliza `refreshFilterChips`, `commentCountBadges`, `buildCommentDetail` e o explorador existente. Mantém navegação lateral, âncoras, composição de escopos, diagnósticos, contratos e Response Body. A busca e os filtros trabalham sobre o payload original; os resumos distinguem total e visíveis. Nenhum componente externo foi adicionado.


A associação estrutural de comentários é genérica: o elemento XML de origem possui filho direto UUID, relacionado ao atributo Uuid de Comments/Comment em Editor/Comments.xml; o texto vem de Content. Não depende do nome, modelType, tipo de Definition ou tipo de atributo. O índice é criado uma vez por ZIP aberto, com leitura segura de até 32 MiB descomprimidos e DTD proibida. UUID duplicado, ausente ou inválido, registro duplicado, arquivo ausente/ilegível/ambíguo ou esquema não comprovado não permitem presumir ausência; somente índice completo e UUID único sem registro correspondente caracterizam comentário ausente. Conteúdo presente vazio é distinguido de ausência. A validação JSON de mock é independente da associação; comentário comprovado pode ser exibido mesmo quando a regra não se aplica, inclusive no atributo de controle. Os dois atalhos Comentários críticos usam a mesma aparência dos demais botões de filtro; a severidade permanece nas tags de resultado.


### Relatório oficial da Auditoria de Mocks

Por decisão de 16/12/2026, o layout redesenhado é o relatório oficial e a única saída HTML da Auditoria de Mocks, em todos os escopos (Utilizacao, Endpoints e Ambos), inclusive na entrada de compatibilidade `-Legacy`. Cada execução que produz relatório gera exclusivamente o arquivo autossuficiente `auditoria-mocks-redesign-<AMBIENTE>-<DATA>.html` na pasta de saída correspondente; o relatório abre automaticamente, salvo com `-NoOpen`. O sufixo técnico `redesign` no nome identifica o layout, não uma versão experimental. A geração do layout descontinuado (`relatorio-mock-<AMBIENTE>-<DATA>.html`) permanece desativada no entry point `ferramentas/verificador-mock/runtime/verificar-mock.ps1`, com código e template preservados até autorização de higienização definitiva. Relatórios históricos permanecem intactos. A geração única evita a segunda renderização, serialização e gravação de HTML; não altera os motores. O ganho de tempo ainda deve ser medido.

O template oficial `apresentacao/relatorio.redesign.template.html` não contém dados reais. O entry point utiliza `New-HtmlReport -Redesign` para selecioná-lo. O seletor interno ainda preserva o template descontinuado exclusivamente para compatibilidade técnica e regressão; isso não o torna uma saída oficial. A interface mantém os grupos e termos da proposta, os indicadores clicáveis, filtros principais e complementares, tabelas expansíveis e painel modal lateral de inspeção. Nenhum motor é alterado.


#### Pendência de higienização do layout descontinuado

- Manter `$generatePreviousReport = $false` no entry point. A geração anterior não é opção operacional; eventual reativação excepcional da chave exige autorização explícita, sem alterar a definição do relatório oficial.
- Em etapa posterior, somente mediante autorização explícita de higienização, avaliar a remoção do ramo desativado, do template anterior, da seleção de template e dos testes/fixtures exclusivos do layout antigo; revisar documentação, referências, empacotamento e atualização local. Não remover componentes compartilhados pelos motores ou pelo redesign.
- Validar antes/depois com execução nos escopos Utilizacao, Endpoints e Ambos, preservação do contrato e arquivos históricos, geração única e tempo de entrega do HTML. Não assumir ganho percentual sem medição. Enquanto não autorizada a limpeza, o layout anterior permanece coberto por fixtures sintéticas exclusivas de CI, não geradas pelo entry point.
