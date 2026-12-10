# Matriz de aceite — Fase 2

Estado: evidência técnica consolidada na referência; RC1 depende da certificação do HEAD resultante e da entrega operacional. Não é autorização de homologação.

Referência: d556a19ada819e2763104bfcf95f1f3aa7 — [CI 62](https://github.com/cardozo81/bs-verificador-mock-ambiente/actions/runs/48559539534), três jobs concluídos com success. Estados abaixo correspondem a essa referência, não certificam automaticamente commits posteriores.

| ID | Requisito | Componente, teste e evidência (CI 62 ou consulta remota indicada) | Estado na referência |
|---|---|---|---|
| CA-01 | Ancestralidade autorizada | Test-Baseline; ancestralidade remota 42 à frente, 0 atrás | Atendido e comprovado |
| CA-02 | Main preservada | Main remota c3c07cdf28be22a37917abcbb0412b3381f98a1c | Atendido e comprovado |
| CA-03 | Origem preservada | Origem remota 72fd9690e0bebbcea3b51d11ba613c0b9d732ca8 | Atendido e comprovado |
| CA-04 | Motor de utilização intacto | Test-Baseline: dois blobs protegidos confirmados nos três jobs | Atendido e comprovado |
| CA-05 | Contrato de utilização | Test-Auditoria: equivalência baseline/legado/novo, contagens e payload | Atendido e comprovado |
| CA-06 | Motor de endpoints independente | Test-AuditoriaEndpoints: isolamento bidirecional e contratos independentes | Atendido e comprovado |
| CA-07 | Configuração sem duplicação | Inventário único e PSD1 específico; override substitutivo e identificadores independentes | Atendido e comprovado |
| CA-08 | Inventário compartilhado | Test-Auditoria e Test-AuditoriaEndpoints: raízes, deduplicação, override, migração e UNC sintático | Atendido e comprovado |
| CA-09 | Identificador parametrizável | Test-AuditoriaEndpoints: identificador a+b e rejeição de vazio | Atendido e comprovado |
| CA-10 | Comparação sem distinção de caixa | Test-AuditoriaEndpoints: A+Btest versus a+b | Atendido e comprovado |
| CA-11 | modelType | Test-AuditoriaEndpoints: elegibilidade e ausência de tipo, cobertura parcial | Atendido e comprovado |
| CA-12 | Estrutura API | Test-AuditoriaEndpoints: segmentos API, EMC-007, raízes sobrepostas | Atendido e comprovado |
| CA-13 | Classificações | Test-AuditoriaEndpoints: quatro classificações e precedência | Atendido e comprovado |
| CA-14 | Achados independentes | Test-AuditoriaEndpoints: achados independentes, sem multiplicar achado da Definition | Atendido e comprovado |
| CA-15 | Propriedades RESTEndpoint | Test-AuditoriaEndpoints: estados das propriedades e GET informativo; Test-Portal: filtros | Atendido e comprovado |
| CA-16 | Visualizador JSON/XML | Test-Portal: precisão JSON, chaves repetidas, XML original, formato seguro | Atendido e comprovado |
| CA-17 | Original preservado | Test-AuditoriaEndpoints: conteúdo e hashes ZIP; Test-Portal: cópia integral e fallback | Atendido e comprovado |
| CA-18 | Três escopos | Test-Auditoria e Test-AuditoriaEndpoints: três escopos e falha isolada | Atendido e comprovado |
| CA-19 | HTML primário único | Test-Auditoria e Test-AuditoriaEndpoints: relatório único por execução | Atendido e comprovado |
| CA-20 | Design system | Test-Portal: geometria 38x38/22x22, raio 7px, contraste, foco e viewport | Atendido e comprovado |
| CA-21 | Filtros preservados | Test-Portal: 15 filtros, combinações e totais invariantes | Atendido e comprovado |
| CA-22 | Documentação integrada | Manuais, contrato, glossário; Test-Portal: 146 referências e legenda YAML | Atendido e comprovado |
| CA-23 | CI aprovada | CI 62: três jobs aprovados no SHA de referência | Atendido e comprovado |
| CA-24 | PowerShell 5.1 e 7 | Jobs windows-powershell e powershell-7: regressões aprovadas | Atendido e comprovado |
| CA-25 | Offline | Test-Portal: file:// e ausência de requisições HTTP; runtime estático local | Atendido e comprovado |
| CA-26 | Sem dados corporativos | Árvore atual sem ZIP/config efetiva; workflow publica quatro fixtures; histórico não auditado integralmente | Atendido e comprovado |
| CA-27 | Sem execução de endpoints | Contrato estático e testes sintéticos sem chamadas aos endpoints auditados | Atendido e comprovado |
| CA-28 | Sem merge não autorizado | Histórico remoto: 42 commits lineares desde origem, branches preservadas | Atendido e comprovado |
| CA-29 | Relatórios históricos | Test-Auditoria: colisões; Test-AuditoriaEndpoints: hashes de relatórios e configurações preservados | Atendido e comprovado |
| CA-30 | Validação humana restrita ao HTML | Homologação humana exclusiva do HTML sintético; não realizada | Pendente de homologação visual |

## Evidências complementares

- Jobs 149197818374 (5.1), 149197818431 (7), 149197817853 (Edge): baseline e suítes aprovadas. Segurança sintética: ZIP/XML hostis, limite 32 MiB, DTD/XXE, junction, ZIP reparse point, acesso negado com restauração ACL, caminhos inválidos, escape da base, UNC sintático e preservação de hashes.
- Desempenho: 200 Definitions / 2.000 endpoints; auditoria 6061 ms (5.1), 5177 ms (7), 3474 ms (job Edge); HTML 62/85/81 ms respectivamente, 1.995.540 bytes sem BOM. Edge: abertura 383 ms, DOM 70.347, filtros 55 ms, limpeza 199 ms, expansão de 20 Definitions 1496 ms; heap JS 24.669.764 → 30.469.208 bytes. Pesquisa na linha 10.000 e cópia integral de linha de 100.000 caracteres verificadas. Não são SLA nem memória total do navegador.
- [Artefato 16412457048](https://github.com/cardozo81/bs-verificador-mock-ambiente/actions/runs/48559539534/artifacts/16412457048): 83.143 bytes, SHA256 635ff3a37271212311b9fe52231b195b8339d7f68fa4f47431a4e9042df17547, expira 24/12/2026. Log confirma bc-synthetic-report.html (81979 bytes), bc-synthetic-report.html.sem-dados.html (57719), bc-endpoint-report.html (73771), bc-endpoint-report.html.endpoints.html (70887). ZIP publicado não inspecionado diretamente.
- Limites: análise estática, sem varredura corporativa ou execução de endpoints; sem garantia de funcionamento, certificação WCAG completa ou proteção contra alterações maliciosas simultâneas no sistema de arquivos. Histórico de dados não auditado integralmente.
- Homologação humana: somente estrutura e visual dos HTMLs sintéticos após gates técnicos; não exigir validação corporativa nesta fase.

## Histórico de certificação

Os registros abaixo são históricos; suas pendências não representam automaticamente o estado vigente.

## Evidências adicionais e lacunas

- EMC-001 a EMC-008: motores/endpoints/motor.ps1, Test-AuditoriaEndpoints.ps1; matriz completa ampliada em fd4bc740, aguardando certificação.
- Segurança: ZIP inválido, XML ausente/múltiplo/malformado, DTD/XXE, hash dos ZIPs: CI 30. Limite de 32 MiB: teste novo fd4bc740. Junctions, reparse points, diretórios inacessíveis, UNC e cobertura de limites: revisar.
- Desempenho: f3f3a0ad adiciona carga de 200 Definitions / 2.000 endpoints e mede tempo de auditoria; geração e abertura HTML, DOM, memória, filtros sob carga ainda requerem evidência.
- Interface: 3ebee64a testa controles e combinações; confirmar opções informativas presentes nas fixtures, acessibilidade, navegação contextual, estados vazios e classificação.
- Visualizador: 5b680a00 adiciona prévia limitada, pesquisa na linha 10.000, linha de 100.000 caracteres e cópia integral; certificar CI, ampliar XML, formatação e injeção.
- Configurações/integração: revisar caminhos relativos, absolutos, UNC, overrides, deduplicação, ValidatePathsOnly, NoOpen, entrada legada e preservação de arquivos históricos.
- Manuais: conferir links, legendas, catálogo e documentação de contratos antes do candidato.
- Nenhum requisito pendente é dispensado. Atualizar a matriz com links de evidência no HEAD candidato antes de liberar validação visual.


## Incremento de certificação — 2026-12-10

- CI 36 (ea7b31a4): três jobs aprovados, abrangendo matriz EMC, limite ZIP, filtros com propriedades informativas e visualizador de 10.000 linhas.
- CI 37 (d33c52a4): três jobs aprovados; junctions e raízes inexistentes geram cobertura parcial; caminho UNC validado apenas sintaticamente, sem acesso a rede; caminhos relativos e absolutos equivalentes e rejeição de escape da base.
- CI 39 (65b0f527): três jobs aprovados, incluindo carga de 200 Definitions/2.000 endpoints e HTML sob carga. Logs: https://github.com/cardozo81/bs-verificador-mock-ambiente/actions/runs/48552202913 .
- Medições CI 39: auditoria Windows PowerShell 5.1 = 3500 ms, PowerShell 7 = 4434 ms, job Edge = 2897 ms; geração HTML = 68, 91 e 71 ms respectivamente. HTML UTF-8 = 1.992.381 bytes sem BOM. Edge: abertura 301 ms, 70.331 elementos DOM, combinação de filtros 49 ms, limpeza 151 ms. Medições isoladas em runner de CI, não SLA nem garantia corporativa. Memória e expansão simultânea ainda não mensuradas.
- 93dbbd53 adiciona fidelidade JSON/XML, cópia formatada, segurança de renderização e teclado; 0c1e45be corrige fallback manual do clipboard; 034d0cca adiciona regressão correspondente. Certificação desses commits ainda pendente no momento deste registro.
- Main c3c07cdf e origem 72fd9690 novamente conferidas. Blobs e ancestralidade confirmados nos logs da CI 37.
- Ainda pendentes: revisão final de configuração/override e contratos, casos de acesso negado e ZIP reparse point, navegação contextual e acessibilidade completa, documentação integrada e certificação final no candidato. Não liberar homologação.


## Certificação incremental — navegação, contratos e desempenho

- CI 43 (24e4f7a7): concluída com sucesso nos três jobs; certifica fidelidade JSON/XML, segurança de renderização, cópia integral e formatada e fallback manual.
- CI 45 (57d67792): três jobs aprovados, navegação ativa com aria-current e diagnóstico de falha isolada nos dois sentidos.
- CI 46 (48ff6b55): três jobs aprovados. Edge: abertura 385 ms, 70.331 elementos DOM, filtros 66 ms, limpeza 193 ms, expansão de 20 Definitions em 1.676 ms. Heap JavaScript antes 8.138.044 bytes e depois 9.911.852 bytes. Não corresponde à memória total do navegador.
- CI 48 (f88eb63c): três jobs aprovados; inclui override real pelo entry point, identificador independente, preservação SHA256 da configuração e dos relatórios históricos, e alinhamento do contrato.
- Comparação com a origem 72fd9690: ahead 28, behind 0 no commit f88eb63c; arquivos protegidos de utilização ausentes do diff. Isso não substitui verificação da baseline no candidato.
- 7059fd2a e 99fe4ba7: referências contextuais e manual de endpoints no HTML, testes de navegação; e9bff49b: teste de ZIP em reparse point. Aguardam certificação no HEAD posterior.
- Permanecem pendentes a cobertura específica de acesso negado, revisão final de acessibilidade/documentação, e atualização consolidada dos estados CA no candidato. Não liberar homologação.
