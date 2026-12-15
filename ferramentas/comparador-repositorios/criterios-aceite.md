# Matriz de aceite — Issue #4

Esta matriz é instrumento de engenharia, não termo de homologação. Gate 49561259016 confirmado success nos três checks obrigatórios do HEAD 910355666c5022dc309afcb455852c89ae053a67. Interrupção abrupta e massa de 20 registros passaram no contrato de comparação binária; revisão independente detectou JPEG sintético inválido apesar do gate verde. Esta entrega corrige os bytes da fixture JPEG e amplia para 22 registros, com PDF/XLSX estruturados. Reference da CI 49557791533 completed/success, 12.300 arquivos revalidados em cada uma das seis combinações; resultado e metodologia reconciliados na arquitetura. Gate 49564959720 success nos três checks obrigatórios do HEAD 9466d2cecdc5c2ae80d41a78c6406e4aef4c1d1f; massa de 22 registros, rótulos WPF/HTML, Smoke e regressão offline Edge aprovados. A entrega de fechamento documental/visual nominal tem gate próprio. Não substituir evidências reais por fixtures.

| Critério | Evidência / roteiro | Lacuna para aceite |
|---|---|---|
| Identidade ordinal, estrutura, cobertura | Test-Pairing, Test-Observation, Test-Consistency | Adversarial de volumes, concorrência e limites |
| SHA-256, .skye e texto literal | Test-ReadOnlyFiles, Test-ExactText, Test-Formats, Test-EvidenceIntegrity | Massa real autorizada e limites de arquivos extensos |
| Imagens, PDF, Excel, CSV | Test-ImagesAndCli, Test-Formats, Test-Packages | Semântica de pixels/células/PDF fora do escopo; validação com formatos representativos |
| ZIP, XML e Definitions | Test-Packages, regressão do leitor compartilhado | ZIP64/variantes não suportadas: diagnóstico explícito; amostras representativas |
| Histórico e comentários | Test-Packages, campos confirmados pelo leitor, inventário de nós XML | Localização e estrutura de comentários proprietários e variantes de histórico reais |
| Workspace e isolamento de fontes | Test-Workspace, Test-ReadOnlyFiles, Test-OperationalCandidate (inclui hard link e junction de destino) | Testes anteriores aprovados na CI 49544676215; fixtures de integridade aprovadas na CI 49546788185; diagnóstico isolado aprovado na CI 49552787986, leitura concorrente serializada do backing RAM/disco (CI 49557791533); ensaio abrupto isolado e nova sessão aprovados na CI 49561259016; queda de energia fora desse ensaio |
| GRT e runtime | Test-Resources, Test-VerifiedRuntime | Manifesto v2 aprovado na CI 49555150735; preflight comum e inclusão da configuração compartilhada transitiva no inventário aprovados na CI 49556802585; confiança no bootstrap, distribuição autenticada completa, licença e eventual provisionamento necessário |
| Persistência e performance | Measure-Persistence (inclui SQLiteSystem experimental), Measure-RepositoryComparison Smoke/Reference, job Reference opt-in por dispatch ou marcador explícito no commit | Decisão RAM/SegmentFile registrada na arquitetura com métricas dos dois hosts; SQLite somente em testes. Smoke com exportação aprovado na CI 49552787986; Reference hospedado concluído na CI 49557791533: 11.400.725.400 bytes por execução, 0/162/650 divergências ZIP, latências de consulta abaixo das metas preliminares. Hardware-alvo, pico isolado, repetições e WPF pendentes; cenário 25% com +13,45% de tempo total em SegmentFile, não isolado como custo de persistência. Nova instrumentação e ensaio de navegação moderada aprovados na CI 49564959720: projeção inicial 545,52/264,90 ms (5.1/7), navegação p95 205,24/103,23 ms, desvio de 5,24 ms em 5.1 frente à meta preliminar; confirmar em desktop |
| CLI e apresentação | Test-ImagesAndCli, Test-Presentation, Test-ViewerXaml, Test-ViewerInteraction, Test-OperationalCandidate | Eventos anteriores aprovados; CLI direta pinada e diagnóstico WPF aprovados na CI 49552787986; Split alinhado, PSD1 e aba XML aprovados na CI 49555150735; navegação por célula e acessibilidade nominal aprovadas na CI 49556802585; busca binária de índice (CI 49557791533); rótulos PT-BR, intervalo de páginas e nomes acessíveis aprovados na cobertura automatizada da CI 49564959720; interação visual real, screenshots, responsividade, acessibilidade e clipboard em ambiente autorizado |
| Exportação | Test-Presentation, Test-OperationalCandidate | Split HTML equivalente e verificador independente de hash externo, contagem de pares e componentes; fixture de adulteração de tamanho igual aprovados na CI 49556802585. Cancelamento determinístico em gravação, verificação e publicação, exportações simultâneas independentes (CI 49557791533); ensaio abrupto isolado aprovado na CI 49561259016; navegação offline integral no Edge sem A/B originais e conteúdo inerte aprovadas na CI 49564959720 (38 páginas alcançáveis); exportação em volume Reference pendente |
| Portal, manual e documentação | Job portal e regressões dos motores existentes | Roteiro prático e gerador ampliados para Definitions, histórico, XLS, SVG e seis pares de imagens codificadas e PDF/XLSX; correção de JPEG e massa de 22 registros aprovadas na CI 49564959720; fechamento documental sujeito ao gate do novo HEAD |
| Aceite final | Checks verdes no HEAD exato, registros de testes e evidências | Aprovação explícita do responsável; sem merge ou encerramento automático |

Cada critério só será encerrado com evidência correspondente e decisão registrada. Ausência de autorização não é bloqueio: leitura de comentários técnicos autorizada; faltam amostras de formato. A versão atual é candidata experimental, não produção.

## Reconciliação dos 17 critérios originais — checkpoint anterior à RC1

Classificação de engenharia, não aceite final. Evidência de entrada: CI 49564959720, três checks obrigatórios verdes no HEAD 9466d2cecdc5c2ae80d41a78c6406e4aef4c1d1f. Reference hospedado concluído no HEAD anterior registrado. A liberação para o ensaio sintético requer novo gate verde no SHA final e registro explícito na Issue #4.

| # | Critério | Estado | Evidência / reserva |
|---|---|---|---|
| 1 | Reutilização, módulos, contratos, diff único | Certificado na cobertura automatizada | Test-Modules, Test-ExactText, arquitetura |
| 2 | Branch única, main e regressões | Certificado no HEAD de entrada | Baseline c955280e, precision e portal; reconferir gate final |
| 3 | Inventário e correspondência | Certificação parcial | Test-ReadOnlyFiles, Test-Pairing, Test-Consistency; Reference sintético 12.300 arquivos por execução aprovado, volumes reais pendentes |
| 4 | XLS, XLSX, CSV e PDF | Certificado no contrato binário/textual | Test-Formats; PDF/XLSX estruturados aprovados na CI 49564959720; amostra XLS válida pendente |
| 5 | Hashes, tamanhos, instabilidade | Certificação parcial | Test-Observation, Test-Consistency, Test-EvidenceIntegrity; Reference revalidou 12.300 arquivos por execução; sem snapshot atômico |
| 6 | Texto e .skye interno/externo | Certificado na cobertura automatizada | Test-ExactText, Test-Pairing, Test-Packages |
| 7 | Definitions, histórico, comentários | Certificação parcial | Test-Packages, regressão do leitor; variantes proprietárias pendentes |
| 8 | Read-only e segurança | Certificação parcial | Test-Workspace, Test-ReadOnlyFiles, Test-AdversarialOperations; abrupto aprovado na CI 49561259016 |
| 9 | Sessão, cancelamento, descarte | Certificação parcial | Test-Workspace, Test-OperationalCandidate; abrupto aprovado na CI 49561259016 |
| 10 | Dependências e auto provisionamento | Condicionalmente não aplicável | Manifesto nativo; não criar download artificial |
| 11 | GRT, cadeia transitiva, rollback | Parcial | Test-Resources, Test-VerifiedRuntime; bootstrap autenticado e rollback de pacote externo não demonstrados |
| 12 | Isolamento e offline | Certificação parcial | Preflight e regressões; fornecedor real só se necessário |
| 13 | UI/UX e acessibilidade | Homologação humana | Test-ViewerXaml, Test-ViewerInteraction, Test-Presentation; rótulos PT-BR aprovados na CI 49564959720; screenshots, contraste, resolução, latência |
| 14 | Exportação íntegra offline | Certificação parcial | Test-Presentation, Test-OperationalCandidate, Test-AdversarialOperations; abrupto aprovado; Test-OfflineBundleBrowser aprovado na CI 49564959720; volume |
| 15 | Benchmark e documentação | Certificação parcial | Smoke e Reference hospedado aprovados nos HEADs registrados; ensaio de navegação moderada aprovado no gate; 5.1 p95 205,24 ms (meta preliminar 200 ms), hardware-alvo e p95 representativo pendentes |
| 16 | Gate documental no HEAD | Certificação parcial | Portal verde no HEAD de entrada; conferir gate do fechamento e SHA liberado na issue |
| 17 | Aceite explícito antes do merge | Homologação humana | Issue aberta, main intocada, sem integração |

## Separação de gates

**Prontidão para homologação sintética:** gate obrigatório verde no HEAD final, massa de 22 registros, operação local GUI/CLI, exportação verificada, documentação reconciliada e registro explícito do SHA na Issue #4. Os testes anteriores dão evidência de prontidão, não de aceite.

**Aceite integral:** manter as 17 caixas da issue abertas até comprovar as evidências correspondentes, inclusive UI visual/acessibilidade, formatos proprietários, capacidade real, limites e segurança. O roteiro de homologação registra o observado e os desvios; não tratar requisitos condicionais de componentes externos como executados. Nenhuma integração em main nesta fase.

## Estabilização após ensaio próximo ao real

Relato do operador: cerca de 60 mil arquivos, sem confirmação de se representar arquivos físicos A+B ou itens do plano; 32 minutos até falha de orçamento de evidências, 235 análises incompletas já contabilizadas. O tamanho de aproximadamente 390 MB foi observado alguns minutos antes da falha; tamanho final, orçamento efetivo e quantidade remanescente exata não foram medidos. Gate RC1 c28c33c3 verde, homologação prática real não aprovada.

Apenas arquivos nos dois lados com caminho relativo integral ordinalmente igual entram em diff. Exclusivos têm inventário/hash individual e revalidação, nunca comparação cruzada, nem abertura de ZIP para comparação. Novos testes de homônimos ZIP, extensões distintas e rejeição da chamada direta para exclusivo. Captura direta no buffer final, reuso estritamente intrapar de análise de bytes internos iguais, progressos limitados em frequência e compressão lossless de registros grandes no backing temporário quando reduz tamanho; hashes do conteúdo armazenado e lógico, decompression limitada e round-trip literal testados. Falha informa quota efetiva, próximo registro, consumo e contagem; ZIP parcial informa causas internas. Perfis opt-in Cardinality60k e DenseDefinitions separam quantidade de arquivos e densidade de diff. Novo gate, benchmarks comparativos e homologação prática pendentes. Não elevar limites indiscriminadamente, não eliminar revalidação, não prometer poucos minutos sem medição.

## Seleção gráfica de diretórios

Gate de entrada 49607895345 verde no SHA 688f5630. O seletor WPF compartilhado agrega A/B e armazenamento; destino de exportação usa o mesmo componente. Campos editáveis, caminhos absolutos locais existentes, aspas externas de Copiar como caminho, seleção nativa opcional, erro inline sem apagar campos, RAM desabilita workspace, cancelamento sem escrita. Test-ViewerInteraction cobre os handlers com fixtures, incluindo sobreposição, caminho relativo, aspas, alternância e cancelamento. Gate do novo HEAD e homologação visual/clipboard pendentes. Nenhuma mudança de motor ou de persistência; investigação de performance segue separada.

## Incremento de desempenho — gate do novo HEAD obrigatório

Gate de entrada 49609980210 verde. XML nativo, leitura ZIP limitada, inventário UUID literal independente, tipos heterogêneos e fila adaptativa com ordem determinística implementados como candidato. Test-Packages e Test-ConcurrentObservation verificam JSON por registro, revalidação, exportação, cancelamento, quota e mutação. Se hardware não admitir mais de um trabalho em voo, equivalência concorrente permanece sem evidência. Conferir conclusão dos três checks do SHA exato. Relações semânticas de UUID, inventário integral de nós para caminho comum além do diff, granularidade separada de SHA/CRC/compressores e revalidação concorrente permanecem residuais. Não afirmar ganhos sem benchmark representativo.

## Onda 2 — diferença binária e interna, revalidação e UI

Gate anterior 49615683966 aprovado nos três checks, concorrência efetivamente exercitada com 3 itens em voo nos dois hosts. Novo gate obrigatório. Relato real: ZIPs com tamanhos iguais, SHA-256 distintos, sem diff textual, diferenças/conflitos zero. Sem acesso aos ZIPs originais, não afirmar PackagingOnly para o caso específico; confirmar condition e contagens internas. Fixture de ZIPs com mesmo tamanho, timestamps distintos e membros iguais exige condição binária Different, PackagingOnly, zero diferenças de membros, Resumo automaticamente visível e mensagem no Diff. Não modificar classificação binária nem relaxar integridade. Rehash nativo limitado testa hash divergente, equivalência e preservação de ordem. Seleção testa inversão, arraste sintético, quotas por modo e retomada em sessão; operação real de Explorer/clipboard e inspeção visual continuam pendentes. Gate e benchmark representativo ainda necessários.

## Onda aglutinada 3

Gate de entrada 49620501622 aprovado; novo gate exigido. Testar pico real de workers <= fila e limite, serial == concorrente para cada evidência, bytes de escopo, tempos sem alterar registros, contagem de membros e estado de cobertura separado da análise complementar. Comparar reconstrução integral B (JSON após roundtrip) com inventário direto na fixture; verificar UUIDs únicos, ausentes e ambíguos, pesquisa e paginação, controles WPF sem fontes/clipboard/Explorer reais. Zip563 com variação de densidade, tamanho e empacotamento testa contagens, exclusividades e revalidação. Matriz hospedada 1/4 workers, ambos os hosts, quota explícita. Homologação real e impacto de armazenar inventário adicional pendentes. Não relaxar teste para atingir meta de tempo.

## Onda 4 — limites e causa de ausência de diff

Reproduzir ZIP de tamanho igual/hash diferente com captura suficiente e insuficiente; verificar NotEstablished e diagnóstico de limite em vez de empacotamento puro quando não houver cobertura. Testar limite por membro, quantidade e expansão total; verificar propagação PSD1 e estimativa adaptativa, quota de evidência separada de RAM, fase/caminho da falha, seleção de seção com linhas ou Resumo. Testes direcionados em Test-Packages, Test-Session e Test-ConcurrentObservation, além da regressão obrigatória de contratos/GUI/CLI/portal nos dois hosts. Não repetir matriz Zip563 automaticamente nesta onda; comparar os dados da matriz anterior e usar execução adicional apenas se necessária.

## Onda 5 — desempenho sem perda de evidência

Validar equivalência JSON com projeção de histórico anterior para atributos ausentes/vazios, namespaces, múltiplos Node/Parent, Entry aninhado e formas parciais; validar limite, DTD e cancelamento. Testar leitor compartilhado com bytes verificados e rota legada: DOM e metadata equivalentes, caminho ordinal, comprimento e limite rejeitados. Regressão dos dois motores de mocks e contratos compartilhados é indispensável. Delta principal acima de MaxPackageRows deve produzir parcial e inventários independentes, sem alegação de reconstrução. Benchmark seletivo 100% Zip563 em 5.1/7 com 4 workers solicitados, comparável ao ensaio anterior; verificar contagens, memória e volume de evidência antes de concluir ganho. Gate sintético não é homologação real.

## Onda 6 — fechamento de capacidade e contrato

Gate anterior e benchmark denso aprovados: 46,18 s PS5.1 / 42,82 s PS7, 563 pares divergentes, 1128 arquivos revalidados. Não extrapolar para equipamento-alvo. Gate atual deve comprovar JSON integral idêntico na observação direta, sessão serial e concorrente; ordem, quota, mutação e cancelamento preservados. Verificar limites de exportação independentes, rejeição sem staging quando JSON sozinho excede orçamento, configuração e rótulos UUID. Novo benchmark somente denso e exportação PS7 com quota explícita; medir tempo de parede. GRT: recurso externo não aplicável no manifesto atual, sem alegação de distribuição assinada. Amostras reais, aceitação visual e testes de escala/hardware permanecem condicionantes de homologação; nenhuma caixa de aceite final encerrada.

## Onda 7 — certificação direcionada ao fechamento

Gate de entrada 49631034108 verde; exportação densa verificada em PS7 com 56.497.607 bytes físicos, 479,84 s. Comparação de 563 pares em 61,29/57,99 s (5.1/7), sem ganho demonstrado frente à onda 5. Validar as duas políticas de serialização por igualdade JSON exata, PSD1 e precedência; validar reutilização da projeção split/unified por igualdade do HTML, alinhamento, terminadores, segurança offline, rejeição antecipada de quota e métricas de exportação. Benchmark seletivo denso com política Coordinator, exportação PS7, sem repetir matriz completa. Gate do SHA final, decisão de prontidão e revisão de pendências antes de liberar candidato. Homologação real e aceite continuam abertos.

## Onda 8 — reconciliação para liberação controlada

Gate 49637364258 verde no SHA b12365bed8545b0b3d40bf5c7517ac5dc6dace3f. Os dois Zip563 densos observaram 563 divergências, 113 somente empacotamento, 1128 arquivos revalidados; exportação PS7 íntegra (6322 entradas, 1.280.604.818 bytes expandidos). Os critérios 1–6, 8–9 e 14 têm evidência automatizada adicional de precisão, persistência, capacidade e exportação no gate; esta evidência não fecha lacunas de ambiente real. Critério 7: amostras proprietárias e histórico real continuam pendentes. Critérios 10–12: manifesto nativo sem dependência externa; provisionamento/rollback de fornecedor real condicionais, distribuição autenticada não demonstrada. Critério 13: homologação visual e acessibilidade no desktop. Critério 15: capacidade real, medição representativa e exportação Reference pendentes. Critério 16: reconciliação de documentação e gate do novo SHA; critério 17: aceite explícito. Não encerrar caixas da issue por inferência.

Fechamento dirigido: testar HTML byte a byte contra o renderizador anterior, incluindo alinhamento nas duas ordens, intervalo não inicial, adição/remoção não alinhadas, linha vazia, CR/LF/CRLF e escape de conteúdo. Diagnóstico de quota CSV usa bytes UTF-8, não caracteres. Gate obrigatório do novo HEAD ainda necessário; nova medição de performance no hardware-alvo, sem repetir benchmark hospedado somente por formalidade. Liberação para comparação real isolada deve ser registrada na issue após o gate e passagem da fixture sintética local; não é aceite integral.

## Correção de homologação — janela modal de progresso

No candidato 4ac86bfc2, homologação Windows PowerShell 5.1 reproduziu SetValueInvocationException ao atribuir Boolean True a TextBlock.TextWrapping em Show-BcWorkerProgress. Correção: valor enum Wrap explícito e proteção do ciclo de vida do worker desde a construção da janela (inclusive falha antes do timer). Test-ViewerInteraction passa a executar a janela modal real de comparação e exportação com massa sintética, além de falha de inicialização com worker pré-cancelado. O gate anterior testava workers e outros controles separadamente, não esta rota modal. Novo gate obrigatório e repetição local; nenhuma regra de comparação, limite ou formato alterado.


## Onda 9 — correções decorrentes da homologação

A projeção de History.log com formas XML não reconhecidas mantém PartialKnownFields como limitação semântica, com XML literal completo, encoding e BOM preservados, sem invalidar comparação de bytes e texto verificados. Falhas de parse/decoding, limites e diff incompleto continuam bloqueantes. Filtros globais e por diretório compartilham índice paginado; nome/caminho, contém/exato/prefixo/sufixo, caixa, condição, tipo e conteúdo ZIP. TXT voluntário em destino protegido, ordenado ordinalmente, apenas arquivos completos Diferente/Somente A/Somente B; parcial explicitamente diagnóstico, exclui registros incompletos. Cores suaves de linha com seleção contrastante. Perfil inicial sugerido para limites reais: MaxXmlNodes=250000, MaxHistoryRecords=50000, MaxLines=250000, MaxCells=8000000; defaults preservados, limites reais ainda devem ser verificados. XLS/XLSX especializados e melhoria algorítmica de diffs muito extensos ainda não entregues nesta etapa; a classificação binária continua válida. Novo gate obrigatório antes de retomar homologação.
