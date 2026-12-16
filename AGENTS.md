# Instruções para agentes

Leia docs/architecture.md, docs/business-rules.md, docs/baseline.md e docs/ai-agent-guide.md antes de modificar. Para análise Skye, consulte .claude/skills/skye-mock-definition-audit/SKILL.md.

- Trabalhe no módulo solicitado. Não altere regra do motor como efeito colateral de documentação, configuração ou UI.
- A central é local, modular e offline. O relatório oficial (layout redesenhado, `relatorio.redesign.template.html`) é a única saída HTML de auditoria em todos os escopos; não reative nem remova o layout descontinuado sem autorização explícita; mantenha payload seguro, contagens, filtros, códigos de saída e compatibilidade Windows PowerShell 5.1.
- Inventário de ambientes em configuracoes/ambientes.psd1, configuração particular em ferramentas/verificador-mock/runtime/config.psd1, ambos ignorados. Caminhos Windows literais; JSON somente legado. Não publique ZIPs, configurações, relatórios, capturas ou informações internas.
- Preserve runtime/verificar-mock.ps1 como entrada legada, com config e relatórios históricos locais. Não sobrescreva entradas. Não execute varredura real sem autorização.
- Motor de configuração de endpoints: seguir regras EMC documentadas; manter isolado do motor de utilização.
- Adicione módulos via portal/catalogo.js, páginas HTML locais, links estáveis, glossário centralizado. Não use CDN ou servidor obrigatório.
- Teste com fixtures sintéticas, parse 5.1, regressão com baseline e navegação offline. Declare testes não executados; não confunda ausência de crítico com aderência nem análise estática com runtime.
- Atualize a documentação e a issue de implementação; preserve a main e as referências protegidas conforme a governança registrada na issue correspondente.

- Concluir as melhorias independentes e executar CI com fixtures antes de solicitar homologação real. A fase 2 possui material específico; não ampliar as regras sem autorização. Solicitar apenas validação visual/estrutural do HTML sintético após a CI.

- Identidade institucional: Central de Engenharia e Qualidade BC (Central BC), voltada exclusivamente ao ecossistema Business Canvas (Skye), independente de clientes e segmentos empresariais. Não introduza marcas, nomes, siglas identificadoras ou logotipos de clientes em conteúdo versionado, código, comentários, interface, exemplos, modelos, testes, documentação, issues ou pull requests. Identificadores técnicos legítimos não devem ser alterados por substituição global. Dados reais permanecem sob controle local autorizado; não os publique.

- Use nomes de produtos e operações exclusivamente genéricos ou sintéticos na documentação, fixtures e exemplos. O nome de um produto presente em uma exportação de referência não é parte fixa do padrão; aplique somente a correspondência literal entre RESTEndpoint e servicePath autorizada em D03/EMC-006 e as demais regras EMC documentadas; não introduza igualdades ou requisitos adicionais. Preserve os nomes efetivamente lidos somente nos resultados locais da auditoria.

- Na Fase 3, use o leitor estrutural compartilhado; não duplique parsing ZIP/XML. Nome e tipo são atributos Product; ZIP é identidade física. Regras negociais ficam nos motores, sem inferência de identidade. Preserve a baseline da Fase 2 com testes AST e regressão. Consulte docs/matriz-aceite-fase3.md e os gates na issue #2 antes de liberar homologação.

- Evolução de finalidade de mock: aplicar EMC-001 a EMC-006 conforme docs/business-rules.md, distinguindo elegibilidade técnica, finalidade e conformidade. Não ampliar a inspeção para conteúdo textual arbitrário. As funções Get-EndpointSeverity e Invoke-MockEndpointAudit foram autorizadas especificamente para esta evolução; preservar as demais proteções da baseline e a independência da utilização.

- Antes de criar motor, serviço, helper, configuração ou recurso visual, verificar componentes existentes e seus consumidores. Priorizar reutilização direta, extensão aditiva com regressão ou reaproveitamento da mesma lógica quando contratos divergirem; justificar implementações próprias e evitar duplicação. No comparador (Issue #4), manter submotores especializados no mesmo processo e GRT compartilhado; não introduzir dependência global ou modificar regras homologadas por conveniência.

- Documentação é parte do entregável: a cada evolução atualizar Markdown técnico e, quando houver impacto operacional, HTML correspondente. Na Issue #4 integrar manual do Comparador à coleção existente e ao catálogo, README, instalação, configuração e glossário; documentar premissas, execução, análise, evidências e limitações conforme comportamento real. Reutilizar navegação, CSS/JS, clipboard e testes offline; não publicar comandos/telas fictícios. A certificação documental do HEAD é gate de liberação, conforme docs/comparador-repositorios-arquitetura.md.

- Issue #4: antes de modificar o comparador, conferir os três checks obrigatórios do HEAD exato. Corrigir falhas pela causa raiz, preservar main e baseline e certificar a entrega consolidada. Planejamento, histórico de implementação, SHA, CI, limitações e escopo residual ficam exclusivamente na issue; Markdown e HTML descrevem contratos e uso vigentes, sem cronologia de entregas nem nomes de branches além de main. Referências de desenvolvimento e instruções específicas de homologação ficam na issue correspondente.

- No gate do comparador, os três checks obrigatórios são `precision (powershell)`, `precision (pwsh)` e `portal`. Preservar `fetch-depth: 0` nos jobs que executam regressão histórica Git. Não substituir a baseline histórica por uma referência recente para facilitar a CI. O benchmark Smoke não equivale à certificação Reference, nem o check verde equivale à homologação.
