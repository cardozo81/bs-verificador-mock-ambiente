# Matriz de aceite — Issue #4

Esta matriz é instrumento de engenharia, não termo de homologação. Gate de entrada da onda mais recente confirmado: 49546788185, três checks success, HEAD a99aa35b9e66b7826971728e5b8a37f1a38d587b. Novas fixtures RC1 dependem do gate de saída. Não substituir evidências reais por fixtures.

| Critério | Evidência / roteiro | Lacuna para aceite |
|---|---|---|
| Identidade ordinal, estrutura, cobertura | Test-Pairing, Test-Observation, Test-Consistency | Adversarial de volumes, concorrência e limites |
| SHA-256, .skye e texto literal | Test-ReadOnlyFiles, Test-ExactText, Test-Formats, Test-EvidenceIntegrity | Massa real autorizada e limites de arquivos extensos |
| Imagens, PDF, Excel, CSV | Test-ImagesAndCli, Test-Formats, Test-Packages | Semântica de pixels/células/PDF fora do escopo; validação com formatos representativos |
| ZIP, XML e Definitions | Test-Packages, regressão do leitor compartilhado | ZIP64/variantes não suportadas: diagnóstico explícito; amostras representativas |
| Histórico e comentários | Test-Packages, campos confirmados pelo leitor, inventário de nós XML | Localização e estrutura de comentários proprietários e variantes de histórico reais |
| Workspace e isolamento de fontes | Test-Workspace, Test-ReadOnlyFiles, Test-OperationalCandidate (inclui hard link e junction de destino) | Testes anteriores aprovados na CI 49544676215; fixtures de integridade aprovadas na CI 49546788185; diagnóstico isolado pendente de gate, concorrência adversarial, interrupção e recuperação |
| GRT e runtime | Test-Resources, Test-VerifiedRuntime | Manifesto pinado verifica C# do checkout (gate pendente); distribuição autenticada completa, licença e eventual provisionamento necessário |
| Persistência e performance | Measure-Persistence (inclui SQLiteSystem experimental), Measure-RepositoryComparison Smoke/Reference, disparo manual Reference | Decisão RAM/SegmentFile registrada na arquitetura com métricas dos dois hosts; SQLite somente em testes. Smoke com exportação e agregação de detalhe/exportação (gate pendente); Reference no hardware identificado, pico isolado e critérios de latência pendentes |
| CLI e apresentação | Test-ImagesAndCli, Test-Presentation, Test-ViewerXaml, Test-ViewerInteraction, Test-OperationalCandidate | Eventos anteriores aprovados; CLI autônoma interativa/direta pinada e diagnóstico WPF adicionados (gate pendente); interação visual real, screenshots, responsividade, acessibilidade e clipboard em ambiente autorizado |
| Exportação | Test-Presentation, Test-OperationalCandidate | Cancelamento em curso, concorrência, publicação/limpeza adversarial, volume |
| Portal, manual e documentação | Job portal e regressões dos motores existentes | Revisão final de instruções conforme versão efetivamente homologada |
| Aceite final | Checks verdes no HEAD exato, registros de testes e evidências | Aprovação explícita do responsável; sem merge ou encerramento automático |

Cada critério só será encerrado com evidência correspondente e decisão registrada. Ausência de autorização não é bloqueio: leitura de comentários técnicos autorizada; faltam amostras de formato. A versão atual é candidata experimental, não produção.
