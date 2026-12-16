# Guia para agentes de IA

Fontes: código do motor, testes efetivamente executados, documentação derivada, padrão organizacional. Consulte AGENTS.md, docs/architecture.md, docs/business-rules.md e docs/baseline.md. O estudo anterior é referência histórica.

## Fluxo

1. Delimite módulo e regra alterada. Confirme branch autorizada e baseline.
2. Preserve contrato de resultados e comportamento atual, salvo mudança autorizada separadamente.
3. Implemente com fixtures sintéticas, sem alterar configuração/relatórios reais.
4. Valide parse Windows PowerShell 5.1 e PowerShell 7 quando disponível; compare resultados com baseline, valide o relatório offline e links.
5. Documente decisões, limitações e testes não executados; registre na issue.

## Novos módulos

Manual: diretório em manuais, página index.html, referências e ativos seguros, IDs estáveis no catálogo e glossário. Ferramenta: runtime isolado, parâmetros próprios, grupos compartilhados declarados, testes próprios. Novo motor de mocks: regras, fixtures e resultados específicos, seleção de escopo no coordenador, composição do relatório sem misturar métricas. Não criar menus ou resultados fictícios. Não executar endpoints nem modificar dados originais.

## Aceite de implementação

Manter CI verde em Windows PowerShell 5.1, PowerShell 7 e Edge, inclusive verificação de referências locais renderizadas e âncoras. A homologação corporativa é uma etapa posterior à conclusão das implementações disponíveis. O motor de configuração dos endpoints segue material próprio e as regras EMC autorizadas; não criar regras adicionais.

A fase 2 possui material estrutural e regras EMC autorizadas. Consulte o novo motor, manual e contrato; preserve a baseline da Fase 2 e as funções negociais protegidas e os dados corporativos fora do GitHub. A validação humana desta fase limita-se à estrutura e aparência do relatório sintético após CI.

## Fase 3

Use o contrato estrutural compartilhado documentado em contrato-interpretacao-definitions.md. Novos motores consultam propriedades e arquivos sob demanda, sem incorporar regras ao leitor. Não filtre utilização por modelType, nem restrinja endpoints elegíveis por diretório. Não confunda nome lógico, tipo e ZIP físico. A CI final deve corresponder ao HEAD e os 54 critérios e 20 gates devem ter evidências; a issue #2 registra a certificação sem alterar o SHA final.

## Evolução da finalidade de mock

Aplique a matriz EMC atual em business-rules.md; ausência de identificador em API convencional não é violação. Evidências internas no nome RESTEndpoint ou servicePath sem declaração no nome lógico conhecido da Definition geram EMC-001 crítico, sem impor regras de mock aos outros endpoints. EMC-003 é crítico para nome RESTEndpoint conhecido sem identificador de mock declarado; EMC-004 permanece leve para composição ou capitalização inadequada com identificador presente; EMC-006 verifica correspondência literal da rota com o nome RESTEndpoint, desconsiderando somente uma barra inicial opcional. Mantenha fixtures de finalidade, ocorrências repetidas e reconciliação de contadores. Não reutilize CI de SHA anterior como certificação final.
