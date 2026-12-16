# Matriz de aceite — Comparador de Repositórios

Critérios de engenharia e limites da entrega. A homologação prática da funcionalidade, inclusive o destaque residual de valores Excel, foi aprovada pelo responsável. A certificação do checkout, o registro definitivo de aceite e a autorização de integração são controlados na Issue #4; aprovação automatizada não equivale a autorização de produção.

| # | Critério | Evidência / situação |
|---|---|---|
| 1 | Reutilização, módulos, contratos, diff único | Implementado; Test-Modules, Test-ExactText e arquitetura. |
| 2 | Branch e regressões | Gate de proteção de baseline e regressões dos motores existentes. |
| 3 | Inventário, correspondência, conflitos e cobertura | Test-Pairing, Test-ReadOnlyFiles, Test-Observation; homologação informada. |
| 4 | XLS, XLSX, CSV e PDF | Test-Formats, Test-ViewerInteraction; Excel real aprovado no escopo observado. PDF binário e CSV textual. |
| 5 | SHA-256, tamanho e estabilidade | Test-Consistency, Test-EvidenceIntegrity; sem snapshot atômico. |
| 6 | Texto e .skye interno/externo | Test-ExactText, Test-Packages; limites explícitos. |
| 7 | Definitions, XML, UUIDs, histórico e comentários | Test-Packages, Test-HistoryObservation e leitor compartilhado; homologação informada no escopo reconhecido. |
| 8 | Read-only e segurança | Test-ReadOnlyFiles, Test-Workspace, Test-AdversarialOperations; cobertura testada, não garantia absoluta. |
| 9 | Sessão e cancelamento | Test-Session, Test-Workspace, Test-AbruptInterruption, Test-OperationalCandidate. |
| 10 | Dependências externas e provisionamento | Não aplicável ao manifesto nativo vazio; não existe pacote externo adotado. |
| 11 | GRT, recuperação e rollback | Planejamento/observação implementados (Test-Resources, Test-VerifiedRuntime); ativação e rollback de fornecedor externo condicionais, não demonstrados. |
| 12 | Isolamento e offline | Runtime nativo, portal e regressões offline; falha de fornecedor externo condicional. |
| 13 | UI, filtros, diffs e usabilidade | Test-ViewerXaml, Test-ViewerInteraction; homologação prática informada. |
| 14 | Exportação voluntária e íntegra | Test-Presentation, Test-OperationalCandidate, Test-OfflineBundleBrowser; homologação informada. |
| 15 | Performance e documentação | Smoke/Reference sintéticos e aprovação operacional informada; métricas específicas Excel no hardware-alvo não fornecidas. |
| 16 | Documentação aderente | Manual, página operacional, arquitetura, README, configuração, glossário e roteiro; certificação no checkout autorizado. |
| 17 | Aceite e integração | Decisão expressa do responsável na Issue #4; não implica merge ou encerramento automático. |

## Reservas de cobertura

Formatos/gramáticas não interpretados geram diagnóstico explícito. PDF/pixels, equivalência semântica irrestrita, execução de macros e recálculo não integram o contrato. Janela independente para segundo monitor e persistência de preferências visuais são melhorias não implementadas, não bloqueantes. Não repetir ensaios pesados sem justificativa técnica.

[Arquitetura](../../docs/comparador-repositorios-arquitetura.md) · [Manual](../../manuais/comparador-repositorios/index.html) · [Roteiro](roteiro-homologacao.md)
