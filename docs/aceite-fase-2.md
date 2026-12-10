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
