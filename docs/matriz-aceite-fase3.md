# Matriz de aceite Fase 3 — registro de certificação

> Registro histórico da certificação desta fase. As referências ao template anterior e às evidências originais foram preservadas. Desde 16/12/2026, o layout redesenhado é a única saída HTML oficial; consulte `docs/architecture.md` para a arquitetura vigente.

Referências intermediárias: CI 71, 73, 74 e 76 (SHA a9198364e91e538bdbc328eeaaed391c38ae4560). Esta matriz é conservadora: aprovação de suíte não equivale a evidência individual de todos os critérios. Atualizar a evidência e o estado na issue #2 após verificação individual e CI final.

| ID | Descrição | Implementação | Teste/verificação | Evidência / referência | Estado |
|---|---|---|---|---|---|
| CA3-01 | Nova branch derivada diretamente da baseline homologada. | Git: refs e ancestralidade | Test-Baseline.ps1 / consulta refs | 71 + refs | Atendido e comprovado |
| CA3-02 | Main preservada. | Git: refs e ancestralidade | Test-Baseline.ps1 / consulta refs | 71 + refs | Atendido e comprovado |
| CA3-03 | Branch de origem homologada preservada. | Git: refs e ancestralidade | Test-Baseline.ps1 / consulta refs | 71 + refs | Atendido e comprovado |
| CA3-04 | Referência de origem protegida preservada. | Git: refs e ancestralidade | Test-Baseline.ps1 / consulta refs | 71 + refs | Atendido e comprovado |
| CA3-05 | Motor estrutural independente. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Atendido e comprovado |
| CA3-06 | Contrato estrutural versionado. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Atendido e comprovado |
| CA3-07 | Inventário dos arquivos internos. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Atendido e comprovado |
| CA3-08 | Leitura segura do XML principal. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Parcialmente atendido |
| CA3-09 | Nome obtido de Product/@name. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Atendido e comprovado |
| CA3-10 | Tipo obtido de Product/@modelType. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Atendido e comprovado |
| CA3-11 | Metadados estruturais disponíveis. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Atendido e comprovado |
| CA3-12 | Identificadores e propriedades estruturalmente consultáveis. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Atendido e comprovado |
| CA3-13 | Arquivos complementares acessíveis sob demanda. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Atendido e comprovado |
| CA3-14 | Ambiguidades explicitamente tratadas. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Atendido e comprovado |
| CA3-15 | Ausência de propriedades explicitamente tratada. | leitor-definition.ps1 | Test-Definitions.ps1 | 74: estados Ausente/Vazio/Duplicado | Atendido e comprovado |
| CA3-16 | Preservação do conteúdo original. | leitor-definition.ps1 | Test-Definitions.ps1 | 74: hash e valores literais | Atendido e comprovado |
| CA3-17 | Motor de endpoints integrado. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-18 | Motor de utilização integrado. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-19 | Eliminação da igualdade obrigatória entre XML e ZIP. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-20 | Elegibilidade de APIs exclusivamente por modelType. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-21 | EMC-007 independente. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-22 | EMC-008 coerente. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 74: matriz EMC-008 | Atendido e comprovado |
| CA3-23 | Regras EMC-001 a EMC-006 preservadas. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-24 | Regras de utilização preservadas. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-25 | Interpretação do histórico preservada. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 76: equivalência baseline e histórico | Atendido e comprovado |
| CA3-26 | Nome da Definition explícito no relatório. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-27 | Nome do arquivo ZIP explícito no relatório. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-28 | Caminho do ZIP preservado. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-29 | Tipo da Definition explícito no relatório. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-30 | Classificações visuais consistentes. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 76: Test-Portal.cjs | Atendido e comprovado |
| CA3-31 | Classificações individuais e consolidadas diferenciadas. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 76: filtros definitionClass/endpointClass/pathClass | Atendido e comprovado |
| CA3-32 | Contratos existentes compatíveis. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 76: payload e equivalência | Atendido e comprovado |
| CA3-33 | Escopos Utilizacao, Endpoints e Ambos preservados. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-34 | Falhas isoladas dos motores. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-35 | Relatório primário único. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-36 | Filtros preservados. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 76: 15 filtros e filtros utilização | Atendido e comprovado |
| CA3-37 | Design system preservado. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 76: clipboard, viewport, foco | Atendido e comprovado |
| CA3-38 | Segurança ZIP/XML. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 71 | Parcialmente atendido |
| CA3-39 | Segurança dos arquivos complementares. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 74: DTD complementar e ambiguidades | Atendido e comprovado |
| CA3-40 | Preservação dos arquivos originais. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 74: hash e recurso exclusivo | Atendido e comprovado |
| CA3-41 | Configuração compartilhada preservada. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 76: configuração e migração | Atendido e comprovado |
| CA3-42 | Relatórios históricos preservados. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 76: PASS updater | Atendido e comprovado |
| CA3-43 | Compatibilidade Windows PowerShell 5.1. | workflow | jobs Windows PS 5.1 / PS7 / Edge | 71 | Atendido e comprovado |
| CA3-44 | Compatibilidade PowerShell 7. | workflow | jobs Windows PS 5.1 / PS7 / Edge | 71 | Atendido e comprovado |
| CA3-45 | Certificação Microsoft Edge. | workflow | jobs Windows PS 5.1 / PS7 / Edge | 71 | Atendido e comprovado |
| CA3-46 | Funcionamento offline. | runtime e HTML | offline / métricas PERF | 76: file://, zero HTTP, 146 referências | Atendido e comprovado |
| CA3-47 | Desempenho medido e revisado. | runtime e HTML | offline / métricas PERF | 71/74/76: PERF; variabilidade documentada | Atendido e comprovado |
| CA3-48 | Documentação atualizada. | entrega final | gate final | 73: manuais e contratos | Atendido e comprovado |
| CA3-49 | Governança atualizada. | entrega final | gate final | Issue #2; refs conferidas | Atendido e comprovado |
| CA3-50 | CI correspondente ao HEAD final aprovada. | entrega final | gate final | Pendente | Não verificado |
| CA3-51 | Artefatos sintéticos disponíveis. | entrega final | gate final | 76: 16437535435; SHA-256 e quatro entradas conferidos | Atendido e comprovado |
| CA3-52 | Script de atualização local entregue. | entrega final | gate final | Pendente | Não verificado |
| CA3-53 | Atalhos e comandos operacionais entregues. | entrega final | gate final | docs/roteiro-operacional-fase3.md | Atendido e comprovado |
| CA3-54 | Homologação humana estrutural e visual. | entrega final | gate final | Pendente | Pendente de homologação humana |

Pendências: CA3-08/38 (política de limite XML legado), CA3-50 (CI do HEAD definitivo), CA3-52 (entrega do script), CA3-54 (homologação). O artefato da CI 76 foi recuperado e conferido: SHA-256 189c388f372f73375d2e306b2cdde54986942d70e65e228b7f1146d523b0ee1b, quatro HTMLs esperados. O artefato final deve corresponder ao HEAD definitivo.

Revisão CA3-08/38: política por consumidor expressamente prevista no escopo; teste de XML maior que 32 MiB adicionado, risco residual documentado em contrato-interpretacao-definitions.md. A conclusão desses critérios depende da aprovação do teste no HEAD subsequente. Fixtures de homologação agora incluem API externa à organização e nome ausente. CI 77 aprovada no SHA 49de78efc9bbbff032b004460afbb91cf27d5882.

## Finalidade de mock — critérios complementares

Os resultados históricos acima são preservados como histórico, não certificam o HEAD atual. CA3-23 passa a exigir as regras EMC revisadas e não a igualdade semântica com a fase 2. CA3-36 inclui o filtro adicional de finalidade. CA3-50/51/52 exigem evidência atual na issue #2. A CI 95 (1a11f5a035a935039c586f1df8d4dfbb36b996e5) aprovou a matriz de finalidade e reconciliação; CI 98 aprovou a documentação complementar; CI 99 detectou cardinalidade desatualizada no teste do glossário, corrigida posteriormente.

| ID | Critério complementar | Evidência prevista | Estado |
|---|---|---|---|
| MF-01 | Tipo técnico separado de finalidade | Test-AuditoriaEndpoints.ps1, matriz de finalidade | CI 95, recertificar |
| MF-02 | API convencional sem penalização | Matriz de finalidade, ZIP e responseBody irrelevantes | CI 95, recertificar |
| MF-03 | Evidência de nome, rota ou ambas sem declaração; EMC-001 crítico | Matriz de finalidade | CI 95 histórica (severidade anterior); recertificar a regra revisada |
| MF-04 | Nome de endpoint sem identificador em mock declarado; EMC-003 crítico | Matriz de finalidade | CI 95 histórica (severidade anterior); recertificar a regra revisada |
| MF-05 | Rota sem identificador em mock declarado; EMC-005 crítico | Matriz de finalidade | CI 95, recertificar |
| MF-06 | Ocorrências repetidas e severidades independentes | Matriz mista | CI 95, recertificar |
| MF-07 | Contadores reconciliados | Matriz de nove Definitions e dez endpoints | CI 95, recertificar |
| MF-08 | Identidade/rota ausente, em branco ou ambígua, sem inferência | Matriz estrutural residual e SHA-256 | Consultar certificação correspondente na issue #2 |
| MF-09 | API sem endpoints e tipo não API | Matriz estrutural residual | Consultar certificação correspondente na issue #2 |
| MF-10 | Filtro e tooltip por evidência, sem duplicação de achados | Test-Portal.cjs | CI 95, recertificar |
| MF-11 | Glossário consistente | Test-Portal.cjs | Consultar certificação correspondente na issue #2 |
| MF-12 | Atualização local e artefatos do HEAD final | Workflow e roteiro operacional | Consultar certificação e atualização na issue #2 |
| MF-13 | Histórico acima de 32 MiB e teto ajustável | Test-Auditoria.ps1 | Recertificar |
| MF-14 | Filtro transversal de achados | Test-Portal.cjs | Recertificar |

Gate final: nenhuma evidência anterior substitui a CI do SHA definitivo. Resultados efetivamente verificados serão registrados na issue #2, sem modificar o commit certificado.
