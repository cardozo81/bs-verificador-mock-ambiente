# Matriz de aceite — Issue #4

Esta matriz é instrumento de engenharia, não termo de homologação. Gate de entrada da onda mais recente confirmado: 49543594074, três checks success. Os testes acrescidos nesta onda dependem do novo gate. Não substituir evidências reais por fixtures.

| Critério | Evidência / roteiro | Lacuna para aceite |
|---|---|---|
| Identidade ordinal, estrutura, cobertura | Test-Pairing, Test-Observation, Test-Consistency | Adversarial de volumes, concorrência e limites |
| SHA-256, .skye e texto literal | Test-ReadOnlyFiles, Test-ExactText, Test-Formats, Test-EvidenceIntegrity | Massa real autorizada e limites de arquivos extensos |
| Imagens, PDF, Excel, CSV | Test-ImagesAndCli, Test-Formats, Test-Packages | Semântica de pixels/células/PDF fora do escopo; validação com formatos representativos |
| ZIP, XML e Definitions | Test-Packages, regressão do leitor compartilhado | ZIP64/variantes não suportadas: diagnóstico explícito; amostras representativas |
| Histórico e comentários | Test-Packages, campos confirmados pelo leitor, inventário de nós XML | Localização e estrutura de comentários proprietários e variantes de histórico reais |
| Workspace e isolamento de fontes | Test-Workspace, Test-ReadOnlyFiles, Test-OperationalCandidate (inclui hard link e junction de destino) | Gate dos testes acrescidos, concorrência adversarial, interrupção e recuperação |
| GRT e runtime | Test-Resources, Test-VerifiedRuntime | Distribuição autenticada completa, licença e eventual provisionamento necessário |
| Persistência e performance | Measure-Persistence (inclui SQLiteSystem experimental), Measure-RepositoryComparison Smoke/Reference, disparo manual Reference | Resultados comparativos e decisão fundamentada, Reference medido no hardware identificado, pico isolado e critérios de latência |
| CLI e apresentação | Test-ImagesAndCli, Test-Presentation, Test-ViewerXaml, Test-ViewerInteraction, Test-OperationalCandidate | Gate dos eventos sintéticos, interação visual real, screenshots, responsividade, acessibilidade e clipboard em ambiente autorizado |
| Exportação | Test-Presentation, Test-OperationalCandidate | Cancelamento em curso, concorrência, publicação/limpeza adversarial, volume |
| Portal, manual e documentação | Job portal e regressões dos motores existentes | Revisão final de instruções conforme versão efetivamente homologada |
| Aceite final | Checks verdes no HEAD exato, registros de testes e evidências | Aprovação explícita do responsável; sem merge ou encerramento automático |

Cada critério só será encerrado com evidência correspondente e decisão registrada. Ausência de autorização não é bloqueio: leitura de comentários técnicos autorizada; faltam amostras de formato. A versão atual é candidata experimental, não produção.
