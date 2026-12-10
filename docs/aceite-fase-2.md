# Matriz de aceite — Fase 2

Estado: em certificação. Não é uma autorização de homologação ou RC1.
Baseline certificada: f4562428e01abaf4170fe4396e794a3765c9498e, [CI 30](https://github.com/cardozo81/bs-verificador-mock-ambiente/actions/runs/48550810775), três jobs aprovados, quatro HTMLs não vazios verificados antes da publicação. Artefato 16407603310.
As evidências da baseline não certificam commits posteriores.

## Critérios consolidados

| ID | Requisito | Implementação / teste / evidência | Estado na baseline |
|---|---|---|---|
| CA-01 | Ancestralidade autorizada | Test-Baseline.ps1 / CI 30 | Atendido e comprovado |
| CA-02 | Main preservada | Consulta remota anterior: c3c07cdf | Atendido e comprovado na consulta |
| CA-03 | Origem preservada | Consulta remota anterior: 72fd9690 | Atendido e comprovado na consulta |
| CA-04 | Motor de utilização intacto | Test-Baseline.ps1 / CI 30 | Atendido e comprovado |
| CA-05 | Contrato de utilização | Test-Auditoria.ps1 / CI 30; revisão integral do contrato pendente | Parcialmente atendido |
| CA-06 | Motor de endpoints independente | motores/endpoints, coordenacao.ps1; isolamento bidirecional / CI 30 | Atendido e comprovado |
| CA-07 | Configuração sem duplicação | Inventário e configuração runtime; revisão pendente | Não verificado |
| CA-08 | Inventário compartilhado | Coordenador e testes integrados; revisão de caminhos pendente | Parcialmente atendido |
| CA-09 | Identificador parametrizável | Test-AuditoriaEndpoints.ps1 / CI 30 | Atendido e comprovado |
| CA-10 | Comparação sem distinção de caixa | Test-AuditoriaEndpoints.ps1 / CI 30 | Atendido e comprovado |
| CA-11 | modelType | Test-AuditoriaEndpoints.ps1; matriz ampliada fd4bc740 | Parcialmente atendido |
| CA-12 | Estrutura API | Test-AuditoriaEndpoints.ps1; matriz ampliada fd4bc740 | Parcialmente atendido |
| CA-13 | Classificações | Test-AuditoriaEndpoints.ps1 / CI 30; matriz ampliada fd4bc740 | Parcialmente atendido |
| CA-14 | Achados independentes | Fixture de oito endpoints / CI 30 | Atendido e comprovado |
| CA-15 | Propriedades RESTEndpoint | Test-AuditoriaEndpoints.ps1; estados ampliados fd4bc740 | Parcialmente atendido |
| CA-16 | Visualizador JSON/XML | Test-Portal.cjs; testes extensos 5b680a00; XML e cópia formatada ainda pendentes | Parcialmente atendido |
| CA-17 | Original preservado | Test-AuditoriaEndpoints.ps1; teste de cópia integral 5b680a00 pendente de CI | Parcialmente atendido |
| CA-18 | Três escopos | Test-Auditoria.ps1 e Test-AuditoriaEndpoints.ps1 / CI 30 | Atendido e comprovado |
| CA-19 | HTML primário único | Test-AuditoriaEndpoints.ps1 / CI 30 | Atendido e comprovado |
| CA-20 | Design system | Test-Portal.cjs; revisão de acessibilidade pendente | Parcialmente atendido |
| CA-21 | Filtros preservados | Test-Portal.cjs / CI 30; novos testes 3ebee64a | Parcialmente atendido |
| CA-22 | Documentação integrada | Manuais, catálogo, glossário; revisão documental pendente | Parcialmente atendido |
| CA-23 | CI aprovada | CI 30 somente para baseline | Atendido e comprovado na baseline |
| CA-24 | PowerShell 5.1 e 7 | CI 30 | Atendido e comprovado na baseline |
| CA-25 | Offline | Test-Portal.cjs bloqueia e verifica HTTP / CI 30; revisão runtime pendente | Parcialmente atendido |
| CA-26 | Sem dados corporativos | Fixtures sintéticas; revisão de release pendente | Parcialmente atendido |
| CA-27 | Sem execução de endpoints | Motor estático; revisão final pendente | Parcialmente atendido |
| CA-28 | Sem merge não autorizado | Conferência final de histórico pendente | Não verificado |
| CA-29 | Relatórios históricos | Testes de relatórios por execução; cobertura final pendente | Parcialmente atendido |
| CA-30 | Validação humana restrita ao HTML | Somente após certificação técnica integral | Não verificado |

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
