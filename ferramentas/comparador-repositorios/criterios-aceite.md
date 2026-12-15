# Matriz de aceite — Issue #4

Esta matriz é instrumento de engenharia, não termo de homologação. Gate 49557791533 confirmado success nos três checks obrigatórios do HEAD 2eacbd78aff8a9154ae517bd706941cb70f19c1f. Concorrência, cancelamento determinístico, sincronização do store, busca binária de projeção e massa anterior de 14 registros passaram. Reference ainda em execução na consulta; novos ensaios de interrupção abrupta e massa de 20 registros aguardam gate. Não substituir evidências reais por fixtures.

| Critério | Evidência / roteiro | Lacuna para aceite |
|---|---|---|
| Identidade ordinal, estrutura, cobertura | Test-Pairing, Test-Observation, Test-Consistency | Adversarial de volumes, concorrência e limites |
| SHA-256, .skye e texto literal | Test-ReadOnlyFiles, Test-ExactText, Test-Formats, Test-EvidenceIntegrity | Massa real autorizada e limites de arquivos extensos |
| Imagens, PDF, Excel, CSV | Test-ImagesAndCli, Test-Formats, Test-Packages | Semântica de pixels/células/PDF fora do escopo; validação com formatos representativos |
| ZIP, XML e Definitions | Test-Packages, regressão do leitor compartilhado | ZIP64/variantes não suportadas: diagnóstico explícito; amostras representativas |
| Histórico e comentários | Test-Packages, campos confirmados pelo leitor, inventário de nós XML | Localização e estrutura de comentários proprietários e variantes de histórico reais |
| Workspace e isolamento de fontes | Test-Workspace, Test-ReadOnlyFiles, Test-OperationalCandidate (inclui hard link e junction de destino) | Testes anteriores aprovados na CI 49544676215; fixtures de integridade aprovadas na CI 49546788185; diagnóstico isolado aprovado na CI 49552787986, leitura concorrente serializada do backing RAM/disco (CI 49557791533); ensaio abrupto isolado e nova sessão aguardam gate; queda de energia fora desse ensaio |
| GRT e runtime | Test-Resources, Test-VerifiedRuntime | Manifesto v2 aprovado na CI 49555150735; preflight comum e inclusão da configuração compartilhada transitiva no inventário aprovados na CI 49556802585; confiança no bootstrap, distribuição autenticada completa, licença e eventual provisionamento necessário |
| Persistência e performance | Measure-Persistence (inclui SQLiteSystem experimental), Measure-RepositoryComparison Smoke/Reference, job Reference opt-in por dispatch ou marcador explícito no commit | Decisão RAM/SegmentFile registrada na arquitetura com métricas dos dois hosts; SQLite somente em testes. Smoke com exportação aprovado na CI 49552787986; Reference hospedado opt-in nesta onda; hardware-alvo, pico isolado e critérios de latência pendentes |
| CLI e apresentação | Test-ImagesAndCli, Test-Presentation, Test-ViewerXaml, Test-ViewerInteraction, Test-OperationalCandidate | Eventos anteriores aprovados; CLI direta pinada e diagnóstico WPF aprovados na CI 49552787986; Split alinhado, PSD1 e aba XML aprovados na CI 49555150735; navegação por célula e acessibilidade nominal aprovadas na CI 49556802585; busca binária de índice (CI 49557791533); interação visual real, screenshots, responsividade, acessibilidade e clipboard em ambiente autorizado |
| Exportação | Test-Presentation, Test-OperationalCandidate | Split HTML equivalente e verificador independente de hash externo, contagem de pares e componentes; fixture de adulteração de tamanho igual aprovados na CI 49556802585. Cancelamento determinístico em gravação, verificação e publicação, exportações simultâneas independentes (CI 49557791533); ensaio abrupto isolado aguarda gate; volume |
| Portal, manual e documentação | Job portal e regressões dos motores existentes | Roteiro prático e gerador ampliados para Definitions, histórico, XLS, SVG e seis pares de imagens codificadas; gate pendente e revisão final |
| Aceite final | Checks verdes no HEAD exato, registros de testes e evidências | Aprovação explícita do responsável; sem merge ou encerramento automático |

Cada critério só será encerrado com evidência correspondente e decisão registrada. Ausência de autorização não é bloqueio: leitura de comentários técnicos autorizada; faltam amostras de formato. A versão atual é candidata experimental, não produção.

## Reconciliação dos 17 critérios originais — checkpoint anterior à RC1

Classificação de engenharia, não aceite final. Evidência de entrada: CI 49557791533, três checks obrigatórios verdes. Novo gate e Reference ainda pendentes.

| # | Critério | Estado | Evidência / reserva |
|---|---|---|---|
| 1 | Reutilização, módulos, contratos, diff único | Certificado na cobertura automatizada | Test-Modules, Test-ExactText, arquitetura |
| 2 | Branch única, main e regressões | Certificado no HEAD de entrada | Baseline c955280e, precision e portal; reconferir gate final |
| 3 | Inventário e correspondência | Certificação parcial | Test-ReadOnlyFiles, Test-Pairing, Test-Consistency; volumes reais |
| 4 | XLS, XLSX, CSV e PDF | Certificado no contrato binário/textual | Test-Formats; sem validação de formato documental |
| 5 | Hashes, tamanhos, instabilidade | Certificação parcial | Test-Observation, Test-Consistency, Test-EvidenceIntegrity; sem snapshot atômico |
| 6 | Texto e .skye interno/externo | Certificado na cobertura automatizada | Test-ExactText, Test-Pairing, Test-Packages |
| 7 | Definitions, histórico, comentários | Certificação parcial | Test-Packages, regressão do leitor; variantes proprietárias pendentes |
| 8 | Read-only e segurança | Certificação parcial | Test-Workspace, Test-ReadOnlyFiles, Test-AdversarialOperations; abrupto aguarda gate |
| 9 | Sessão, cancelamento, descarte | Certificação parcial | Test-Workspace, Test-OperationalCandidate; abrupto aguarda gate |
| 10 | Dependências e auto provisionamento | Condicionalmente não aplicável | Manifesto nativo; não criar download artificial |
| 11 | GRT, cadeia transitiva, rollback | Parcial | Test-Resources, Test-VerifiedRuntime; bootstrap autenticado e rollback de pacote externo não demonstrados |
| 12 | Isolamento e offline | Certificação parcial | Preflight e regressões; fornecedor real só se necessário |
| 13 | UI/UX e acessibilidade | Homologação humana | Test-ViewerXaml, Test-ViewerInteraction, Test-Presentation; screenshots, contraste, resolução, latência |
| 14 | Exportação íntegra offline | Certificação parcial | Test-Presentation, Test-OperationalCandidate, Test-AdversarialOperations; volume e abrupto |
| 15 | Benchmark e documentação | Certificação parcial | Smoke e documentação; Reference e hardware-alvo pendentes |
| 16 | Gate documental no HEAD | Certificação parcial | Portal verde no HEAD de entrada; reconciliar após novos gates |
| 17 | Aceite explícito antes do merge | Homologação humana | Issue aberta, main intocada, sem integração |
