# Matriz de aceite Fase 3 — checkpoint da Onda 03

Referência intermediária: CI 71, SHA a9a7d638d2932f20d8c676ef1e2327a726b5331f. Esta matriz é conservadora: aprovação de suíte não equivale a evidência individual de todos os critérios. Atualizar a evidência e o estado na issue #2 após verificação individual e CI final.

| ID | Descrição | Implementação | Teste/verificação | Evidência / referência | Estado |
|---|---|---|---|---|---|
| CA3-01 | Nova branch derivada diretamente da baseline homologada. | Git: refs e ancestralidade | Test-Baseline.ps1 / consulta refs | 71 + refs | Atendido e comprovado |
| CA3-02 | Main preservada. | Git: refs e ancestralidade | Test-Baseline.ps1 / consulta refs | 71 + refs | Atendido e comprovado |
| CA3-03 | Branch de origem homologada preservada. | Git: refs e ancestralidade | Test-Baseline.ps1 / consulta refs | 71 + refs | Atendido e comprovado |
| CA3-04 | Branch estudo/portal-padroes-bc preservada. | Git: refs e ancestralidade | Test-Baseline.ps1 / consulta refs | 71 + refs | Atendido e comprovado |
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
| CA3-15 | Ausência de propriedades explicitamente tratada. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Parcialmente atendido |
| CA3-16 | Preservação do conteúdo original. | leitor-definition.ps1 | Test-Definitions.ps1 | 71 | Parcialmente atendido |
| CA3-17 | Motor de endpoints integrado. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-18 | Motor de utilização integrado. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-19 | Eliminação da igualdade obrigatória entre XML e ZIP. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-20 | Elegibilidade de APIs exclusivamente por modelType. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-21 | EMC-007 independente. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-22 | EMC-008 coerente. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Parcialmente atendido |
| CA3-23 | Regras EMC-001 a EMC-006 preservadas. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-24 | Regras de utilização preservadas. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Atendido e comprovado |
| CA3-25 | Interpretação do histórico preservada. | motores de endpoints/utilizacao | Test-AuditoriaEndpoints.ps1 / Test-Auditoria.ps1 / Test-Baseline.ps1 | 71 | Parcialmente atendido |
| CA3-26 | Nome da Definition explícito no relatório. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-27 | Nome do arquivo ZIP explícito no relatório. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-28 | Caminho do ZIP preservado. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-29 | Tipo da Definition explícito no relatório. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-30 | Classificações visuais consistentes. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Parcialmente atendido |
| CA3-31 | Classificações individuais e consolidadas diferenciadas. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Parcialmente atendido |
| CA3-32 | Contratos existentes compatíveis. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Parcialmente atendido |
| CA3-33 | Escopos Utilizacao, Endpoints e Ambos preservados. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-34 | Falhas isoladas dos motores. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-35 | Relatório primário único. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Atendido e comprovado |
| CA3-36 | Filtros preservados. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Parcialmente atendido |
| CA3-37 | Design system preservado. | relatorio.template.html / coordenacao.ps1 | Test-Portal.cjs / testes integrados | 71 | Parcialmente atendido |
| CA3-38 | Segurança ZIP/XML. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 71 | Parcialmente atendido |
| CA3-39 | Segurança dos arquivos complementares. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 71 | Parcialmente atendido |
| CA3-40 | Preservação dos arquivos originais. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 71 | Parcialmente atendido |
| CA3-41 | Configuração compartilhada preservada. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 71 | Parcialmente atendido |
| CA3-42 | Relatórios históricos preservados. | leitor / descoberta / configuracao | Test-Definitions.ps1 / testes integrados | 71 | Parcialmente atendido |
| CA3-43 | Compatibilidade Windows PowerShell 5.1. | workflow | jobs Windows PS 5.1 / PS7 / Edge | 71 | Atendido e comprovado |
| CA3-44 | Compatibilidade PowerShell 7. | workflow | jobs Windows PS 5.1 / PS7 / Edge | 71 | Atendido e comprovado |
| CA3-45 | Certificação Microsoft Edge. | workflow | jobs Windows PS 5.1 / PS7 / Edge | 71 | Atendido e comprovado |
| CA3-46 | Funcionamento offline. | runtime e HTML | offline / métricas PERF | 71 | Parcialmente atendido |
| CA3-47 | Desempenho medido e revisado. | runtime e HTML | offline / métricas PERF | 71 | Parcialmente atendido |
| CA3-48 | Documentação atualizada. | entrega final | gate final | Pendente | Não verificado |
| CA3-49 | Governança atualizada. | entrega final | gate final | Pendente | Não verificado |
| CA3-50 | CI correspondente ao HEAD final aprovada. | entrega final | gate final | Pendente | Não verificado |
| CA3-51 | Artefatos sintéticos disponíveis. | entrega final | gate final | Pendente | Não verificado |
| CA3-52 | Script de atualização local entregue. | entrega final | gate final | Pendente | Não verificado |
| CA3-53 | Atalhos e comandos operacionais entregues. | entrega final | gate final | Pendente | Não verificado |
| CA3-54 | Homologação humana estrutural e visual. | entrega final | gate final | Pendente | Pendente de homologação humana |
