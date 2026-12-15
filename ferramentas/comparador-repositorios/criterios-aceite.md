# Matriz de aceite — Issue #4

Esta matriz é instrumento de engenharia, não termo de homologação. Gate de entrada da onda mais recente confirmado: 49555150735, três checks success, HEAD 8885bccd7785a045fe401567096c2fe2828f3e97. Split, configuração PSD1, manifesto v2 e fixture anterior certificados nesse HEAD. Novas fixtures de exportação, verificador independente, navegação e massa de 14 registros dependem do gate de saída. Não substituir evidências reais por fixtures.

| Critério | Evidência / roteiro | Lacuna para aceite |
|---|---|---|
| Identidade ordinal, estrutura, cobertura | Test-Pairing, Test-Observation, Test-Consistency | Adversarial de volumes, concorrência e limites |
| SHA-256, .skye e texto literal | Test-ReadOnlyFiles, Test-ExactText, Test-Formats, Test-EvidenceIntegrity | Massa real autorizada e limites de arquivos extensos |
| Imagens, PDF, Excel, CSV | Test-ImagesAndCli, Test-Formats, Test-Packages | Semântica de pixels/células/PDF fora do escopo; validação com formatos representativos |
| ZIP, XML e Definitions | Test-Packages, regressão do leitor compartilhado | ZIP64/variantes não suportadas: diagnóstico explícito; amostras representativas |
| Histórico e comentários | Test-Packages, campos confirmados pelo leitor, inventário de nós XML | Localização e estrutura de comentários proprietários e variantes de histórico reais |
| Workspace e isolamento de fontes | Test-Workspace, Test-ReadOnlyFiles, Test-OperationalCandidate (inclui hard link e junction de destino) | Testes anteriores aprovados na CI 49544676215; fixtures de integridade aprovadas na CI 49546788185; diagnóstico isolado aprovado na CI 49552787986, concorrência adversarial, interrupção e recuperação |
| GRT e runtime | Test-Resources, Test-VerifiedRuntime | Manifesto v2 aprovado na CI 49555150735; preflight comum e inclusão da configuração compartilhada transitiva no inventário (gate pendente); confiança no bootstrap, distribuição autenticada completa, licença e eventual provisionamento necessário |
| Persistência e performance | Measure-Persistence (inclui SQLiteSystem experimental), Measure-RepositoryComparison Smoke/Reference, disparo manual Reference | Decisão RAM/SegmentFile registrada na arquitetura com métricas dos dois hosts; SQLite somente em testes. Smoke com exportação aprovado na CI 49552787986; Reference no hardware identificado, pico isolado e critérios de latência pendentes |
| CLI e apresentação | Test-ImagesAndCli, Test-Presentation, Test-ViewerXaml, Test-ViewerInteraction, Test-OperationalCandidate | Eventos anteriores aprovados; CLI direta pinada e diagnóstico WPF aprovados na CI 49552787986; Split alinhado, PSD1 e aba XML aprovados na CI 49555150735; navegação por célula e acessibilidade nominal ampliadas (gate pendente); interação visual real, screenshots, responsividade, acessibilidade e clipboard em ambiente autorizado |
| Exportação | Test-Presentation, Test-OperationalCandidate | Split HTML equivalente e verificador independente de hash externo, contagem de pares e componentes; fixture de adulteração de tamanho igual (gate pendente). Cancelamento em curso, concorrência, publicação/limpeza adversarial, volume |
| Portal, manual e documentação | Job portal e regressões dos motores existentes | Roteiro prático e gerador ampliados para Definitions, histórico, XLS e SVG; revisão final conforme versão homologada |
| Aceite final | Checks verdes no HEAD exato, registros de testes e evidências | Aprovação explícita do responsável; sem merge ou encerramento automático |

Cada critério só será encerrado com evidência correspondente e decisão registrada. Ausência de autorização não é bloqueio: leitura de comentários técnicos autorizada; faltam amostras de formato. A versão atual é candidata experimental, não produção.
