# Roteiro de homologação prática — candidato RC1

Roteiro inicial histórico: exclusivamente massa sintética. Para o retorno vigente, consulte a seção de homologação residual abaixo. Só iniciar quando o SHA exato do checkout estiver explicitamente liberado na Issue #4 e os checks precision (powershell), precision (pwsh) e portal estiverem concluídos com sucesso nele. Não é autorização para produção; fontes reais isoladas só entram na etapa prática descrita ao final, após liberação explícita do SHA e aprovação local da fixture sintética. Não executar pull, build ou provisionamento dentro das fontes.

## Preparação e teste sintético

Da raiz da cópia confiável da branch feat/comparador-repositorios, em Windows:

    git status --short
    git fetch origin
    git switch feat/comparador-repositorios
    git pull --ff-only origin feat/comparador-repositorios
    git rev-parse HEAD

Conferir o SHA com o registro de liberação na issue. Interromper se houver alterações locais não conciliadas, erro de comando Git ou SHA diferente. Conferir também se `ferramentas/comparador-repositorios/runtime/config.psd1` existe: limites locais prevalecem sobre defaults e não devem ser sobrescritos. Registrar os limites usados. Após a conferência:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\New-HomologationFixture.ps1

Não descartar alterações locais para forçar a troca de branch. Anotar os caminhos A, B, workspace e root retornados. O gerador cria pasta temporária nova, sem receber caminhos de repositórios. A pasta Output é irmã de A/B.

    powershell.exe -NoProfile -STA -File .\iniciar.ps1 -Comparador

Selecionar A e B da fixture. Escolher armazenamento temporário, usando Output, ou RAM. Resultado esperado: 22 registros, 1 igual, 18 diferentes, 1 somente A, 1 somente B e 1 diretório comum vazio. sample.pdf, sample.xls, sample.xlsx e sample.webp contêm bytes de teste de classificação, não formatos válidos. Os seis pares valid.png, valid.jpg, valid.gif, valid.webp, valid.ico e valid.avif são imagens codificadas sintéticas de 16 × 16; comparar tamanho e SHA-256, sem decodificação ou avaliação de pixels. Os pares valid.pdf (uma página) e valid.xlsx (uma planilha, A1 = 1/2) são documentos sintéticos estruturados; conferir hashes e tamanho e, para valid.xlsx, aba Planilhas com A1 = 1/2. sample.xls ainda é uma fixture de classificação, não uma planilha XLS válida.

Verificar root.skye em Lado a lado (Split)/Unificado (Unified), CRLF/LF e cópia da coluna escolhida; data.csv sem normalização; data.xml na aba Estrutura XML com comentários old/new; generic.zip com nested/inside.skye; definition.zip com nome lógico Synthetic, XML, comentário e histórico NewStr one/two; icon.svg com diferença textual e estrutural; filtros, árvore e hashes. No Split, somente pares reciprocamente alinhados pelo motor ocupam a mesma linha; blocos não alinhados permanecem separados. Exportar para Output, abrir HTML offline extraído fora de A/B e conferir SHA-256 do ZIP e manifesto. Registrar o caminho, o ID de sessão e o SHA-256 externo apresentados na janela. Conferir o pacote em outro processo, sem acesso às fontes, substituindo os três valores pelo registro confiável da exportação:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\runtime\verificar-pacote-comparacao.ps1 -Path 'C:\destino\comparacao-EXEMPLO.zip' -SessionId '<id de 32 caracteres>' -ExpectedSha256 '<hash de 64 caracteres>'

Esperado: JSON com code=0, status=VerifiedExperimental, records=22 se exportado com Todos, 20 no filtro padrão ou 18 em Arquivos diferentes (sem outros filtros), e SHA-256 coincidente. Hash/ID incorreto deve resultar em code=1. O HTML exportado agrupa os mesmos pares alinhados do Split WPF, inclusive com paginação mínima; Unified mantém todas as linhas originais. Fechar sessão; verificar ausência de gravação em A/B e descarte normal do workspace.

## CLI interativa (mesma massa, nova leitura)

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\runtime\iniciar-comparador-cli.ps1

Fornecer A/B da fixture e escolher armazenamento; confirmar as mesmas contagens e ausência de exportação automática. A CLI direta requer manifesto pinado e hash independente conforme manual. Conferir o HEAD com `git rev-parse HEAD`; não descartar alterações locais.

## Testes negativos e evidência

- Cancelar nova comparação e conferir preservação da sessão anterior.
- Test-AbruptInterruption encerra somente seu subprocesso sintético durante publicação; verifica ausência de ZIP publicado, descarte do backing, preservação de .part e arquivos alheios e nova sessão independente. Não simular queda de energia ou matar processos em fontes reais. Não apagar .part por nome em operação normal.
- Em cópia exclusivamente sintética, alterar um arquivo para codificação inválida e verificar diagnóstico parcial, aviso e exportação bloqueada.
- Selecionar A como destino de exportação: rejeição, sem gravação.
- Validar teclado, contraste, legibilidade, dimensões da janela e navegação em resolução real. Confirmar rótulos PT-BR, filtros por chaves oficiais, intervalo exibido de páginas, Conteúdo A/B sem indicar precedência; JSON e CSV mantêm os estados internos.
- O gate portal inclui Test-OfflineBundleBrowser.ps1, com Edge/Playwright exclusivamente de teste: pacote extraído e verificado, caminhos A/B sintéticos indisponíveis, todas as páginas HTML alcançáveis, navegação real, conteúdo inerte e ausência de solicitações de rede. Não é necessária instalação dessa biblioteca para usar o comparador.
- Registrar HEAD, CI, Windows/PowerShell, hardware, cenário, esperado, observado e evidência visual sem dados internos.
- Remover manualmente apenas a pasta root sintética gerada, após fechar o comparador e confirmar o caminho. Não excluir A/B reais.

## Registro de homologação inicial (preencher localmente)

| Cenário | Esperado | Observado / evidência |
|---|---|---|
| Inicialização e seleção | GUI abre, identifica A/B, armazenamento e progresso; sem download | |
| Comparação em RAM e em disco | 22 registros em cada nova leitura, 1/18/1/1/1 | |
| Filtros e árvore | Pesquisa global e navegação por diretório, contagens consistentes | |
| Diff Skye/CSV/XML e SVG | Texto literal, CRLF/LF, lado A/B, comentários e estrutura XML | |
| Definition e ZIP genérico | Nome físico/lógico, histórico one/two e membros internos | |
| Binários | Tamanhos/hash, sem comparação semântica ou visual fabricada | |
| Exportação | ZIP voluntário em Output, HTML offline, verificador externo code=0 e records=22 | |
| CLI | Nova leitura, contagens equivalentes, exit code 0, sem exportação automática | |
| Cancelamento e falhas | Sessão anterior preservada, parcial claramente identificado, sem exportar | |
| Visual e acessibilidade | Capturas de seleção, progresso, listagem, diff, vazio, falha e parcial; teclado, foco, contraste e resolução | |
| Preservação | A/B intactos e descarte normal do backing após fechamento | |

Registrar resultado aprovado, reprovado ou não executado por cenário; anotar SHA, CI, hardware, Windows, PowerShell, limites e passos para reproduzir qualquer problema. Não publicar arquivos, capturas ou relatórios com conteúdo interno. Encerrar somente a sessão e a massa sintética que criou; não limpar automaticamente outros arquivos. Uma falha em precisão, integridade ou isolamento impede avanço para fontes reais; falhas visuais e de desempenho devem ser registradas para correção e novo gate.

## Capacidade e aceite

Executar Reference separadamente em hardware identificado (16 GB e NVMe como referência), com espaço disponível:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Reference -Storage Both -Repetitions 3

O ensaio moderado da CI 49564959720 mediu projeção inicial de 545,52/264,90 ms (5.1/7) e navegação p95 de 205,24/103,23 ms, sem renderização WPF. O pequeno desvio de 5,24 ms em 5.1 frente a 200 ms deve ser reavaliado no equipamento-alvo. Reference hospedado já foi concluído na CI 49557791533 (12.300 arquivos por execução, seis combinações); consulte a arquitetura para números por etapa e ressalvas. O script atualizado mostra cenário/amostra no console, confirma descarte do backing e mede projeção/navegação de texto moderado em ensaio separado. Reference também pode ser disparado no GitHub Actions por workflow_dispatch ou commit explicitamente marcado [reference-benchmark], em job separado após precision. Hardware hospedado não equivale ao alvo, uma repetição por combinação não certifica p95. Não confundir Smoke com Reference; incluir exportação somente com -IncludeExport e capacidade suficiente. Registrar latências, memória, disco e limitações. Aprovação visual, formatos proprietários representativos e segurança adversarial continuam critérios de aceite. Não integrar em main nem encerrar Issue #4 sem aprovação explícita.

## Ensaio de escala após estabilização

A observação de aproximadamente 390 MB foi feita antes da falha, não é pico nem tamanho final. Aproximadamente 60 mil arquivos no teste real é estimativa, não contagem confirmada de pares. Não repetir a massa real antes da estabilização e novo gate.

Executar perfis sintéticos separadamente, com hardware e espaço identificados:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Cardinality60k -Storage TemporaryFile -Repetitions 1
    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile DenseDefinitions -Storage Both -Repetitions 1

Cardinality60k gera 60.000 arquivos físicos (30.000 pares comuns), com tamanhos pequenos. DenseDefinitions usa 100 pares ZIP com 1.000 itens XML e 1.000 registros de histórico por lado, 20 alterações nos ZIPs divergentes, além dos outros formatos. Ambos ensaiam 0/25/100% de ZIPs divergentes. Não equivalem a uma massa de 60.000 pares densos. Conferir contagens, revalidação, tempo por etapa, pico de memória, bytes físicos e lógicos de evidências e descarte. O objetivo de poucos minutos exige comparação em equipamento e carga representativos, com repetições; 5 minutos é referência inicial de engenharia, não SLA. Registrar causas sanitizadas de eventual falha, não publicar conteúdo das fontes.

## Homologação da seleção gráfica de caminhos

- Na janela Nova comparação, cole os caminhos retornados pela fixture em A e B (inclusive `"C:\\pasta com espaços"` copiado pelo Explorer), sem navegar pela árvore. Use Procurar em pelo menos um campo e confirme que o caminho escolhido permanece editável.
- Selecione Arquivo temporário, informe pasta inexistente ou dentro de A/B, clique Comparar: mensagem na própria janela e campos preservados. Corrija para Output. Em RAM, a pasta temporária desabilitada não é utilizada. Cancelar ou Esc não inicia worker nem cria arquivos.
- Em sessão estável, Exportar ZIP abre o mesmo seletor de destino, com aviso de conteúdo interno; colar caminho da pasta de resultado. Destino sobreposto deve ser recusado; destino disjunto permite confirmar explicitamente. O motor mantém as verificações nativas no momento de abrir workspace/exportar; a validação gráfica não é autorização de escrita.
- Validar navegação nativa, colagem Ctrl+V, seleção Ctrl+A, Tab/Enter/Esc, contraste, resolução e comportamento no Windows PowerShell 5.1 e PowerShell 7. O seletor moderno WPF é usado quando disponível no host, com fallback ao FolderBrowserDialog. Testes sintéticos de eventos não substituem a inspeção visual nem a colagem real.

## Perfil Zip563 e comparação de performance

Somente após gate do HEAD exato e autorização de homologação sintética, execute em PowerShell 5.1 e 7, disco local com espaço suficiente. Compare 3 repetições por configuração, inicialmente em arquivo temporário:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Zip563 -Storage TemporaryFile -MaxWorkers 1 -Repetitions 3
    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Zip563 -Storage TemporaryFile -MaxWorkers 4 -Repetitions 3

Repita com pwsh e RAM ou Both dentro da quota permitida. Falha de capacidade é resultado negativo, não conclusão. 1.126 arquivos ZIP físicos, 563 pares comuns, 1.000 itens e campos UUID por lado, histórico e template divergente de outro tipo; dois templates, não distribuição real de tamanhos. Cenários 0/25/100%. Registrar tempo, throughput, CPU, memória, bytes físicos/lógicos, workerStageTotalsMs (acumulado e sobreposto), initialWorkerLimit/peakInFlight (não threads ativas), serialização e persistência incluindo compressão. Referência exploratória: 76/563 em seis minutos, projeção 44,5 minutos sem revalidação. Cinco minutos é meta, não SLA. Homologação real ainda bloqueada.

## ZIP com tamanho igual e hash diferente

No candidato aprovado pelo gate, reproduzir em cópias isoladas: dois ZIPs com mesmos membros e timestamp de entrada distinto. Confirmar coluna Condição binária = Arquivos diferentes e Conteúdo ZIP = Somente empacotamento, Resumo com hashes externos distintos, contagem de entradas diferentes zero, Diff com explicação. Verificar também ZIP com membro binário diferente de igual tamanho (Conteúdo interno diferente), exclusivos e análise parcial. Ausência de diff de texto não é equivalência; não inferir causa de empacotamento sem evidência. Verificar HTML exportado e JSON. Para o caso real, coletar somente contagens e condições sanitizadas, não publicar originais. Validar também arraste de uma pasta, inversão A/B, restauração de última seleção e limites RAM/disco; acompanhar taxa, ETA por etapa, quota e memória; repetir benchmark com MaxWorkers 1 e 4, inclusive rehashWorkerLimit. Não há homologação real liberada automaticamente pelo gate.

## Onda 3 — investigação e medição

Em sessão de ZIP divergente com Definition reconhecida, usar UUID, buscar literal e alternar lado/resolução. Conferir posição e declaração única no JSON; Missing/Ambiguous não significam erro negocial. Inventário B pode ser reconstruído por A + delta ordinal oficial; paths XML distintos permanecem independentes. Conferir Cobertura dos membros e diagnóstico complementar. Em ZIP externamente igual, confirmar mensagem de inspeção interna não repetida. Exportar voluntariamente; testar Abrir pasta exportada somente após sucesso e diagnóstico retido copiável, com aviso de truncamento.

Benchmark sintético (PowerShell 5.1 ou 7, checkout da branch candidata, somente após gate):
```powershell
.\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Zip563 -Storage TemporaryFile -MaxWorkers 1 -DiskEvidenceBytes 8589934592 -Repetitions 1
.\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Zip563 -Storage TemporaryFile -MaxWorkers 4 -DiskEvidenceBytes 8589934592 -Repetitions 1
```
Repetir com 3 ou mais amostras quando viável, registrar host, hardware, quota real, tamanho físico/lógico, CPU, RAM, pico ativo, tempos por etapa, e usar IncludeExport em execução específica. Zip563 contém 563 pares comuns e 2 exclusivos, não 1126 arquivos exatos. Matriz hospedada opt-in não substitui o equipamento-alvo; não prometer aceleração. Analisar regressão da quota e tempo após inclusão do inventário A + delta B.

## Diagnóstico de limites no ensaio real

1. Consultar Resumo do ZIP: SHA-256 distinto comprova diferença binária, mesmo com tamanho igual. Verificar condição interna, cobertura de membros e diagnóstico, inclusive quando não há linhas de diff.
2. Identificar o nome do limite excedido e os valores observados. Copiar config.example.psd1 para config.psd1 apenas se ainda não existir; editar o arquivo local no diretório runtime, preservando outros ajustes. Não substituir configuração já existente.
3. Aumentar apenas o limite identificado e dentro do máximo documentado, preferir arquivo temporário fora das fontes; se houver pressão de RAM, diminuir MaxWorkers (1 força sequência). MaxEvidenceBytes não aumenta memória de análise; quota de disco requer espaço livre. Exemplo: MaxCaptureBytes = 67108864 para captura de 64 MiB, MaxEvidenceBytes = 2147483648 para quota em disco de 2 GiB, somente se esses limites forem de fato o problema. Não elevar todos simultaneamente. Reexecutar após nova inicialização e comparar evidências. Registrar limites efetivos, tamanho A/B, diagnóstico e memória observada. Não compartilhar dados proprietários sem autorização.

## Onda 5 — foco em histórico e comparação densa

Medir no checkout candidato após gate verde, mantendo os parâmetros e o perfil Zip563 anteriores. Exemplo de execução direcionada ao gargalo identificado:
```powershell
.\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Zip563 -Storage TemporaryFile -MaxWorkers 4 -DifferencePercent 100 -DiskEvidenceBytes 8589934592 -Repetitions 1
```
A opção DifferencePercent aceita 0, 25 ou 100; sem argumento mantém os três cenários. Comparar zipHistoryMs (acumulado de workers), comparisonAndConsumerMs (parede), serializationMs e elapsedMs, além de hashes/contagens e memória. Resultados prévios de 100% divergente: 622,41 s (5.1) e 370,35 s (7) com 4 workers solicitados, 3 ativos. Não afirmar ganho antes do novo resultado. Validar com os ZIPs reais e seus formatos de histórico/comentários, incluindo limites de análise e usabilidade.

## Onda 6 — exportação de evidência densa

Se a sessão possui volume lógico elevado, configurar MaxExportBytes e MaxExportEntries no config.psd1; manter MaxEvidenceBytes separado. A exportação expande JSON e acrescenta HTML e CSV, ainda que o armazenamento temporário tenha dezenas de MiB. Exemplo sintético, com disco suficiente:
```powershell
.\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Zip563 -Storage TemporaryFile -MaxWorkers 4 -DifferencePercent 100 -IncludeExport -ExportBudgetBytes 4294967296
```
O verificador offline usa as mesmas quotas do PSD1 salvo argumentos explícitos MaxUncompressedBytes e MaxEntries. Registrar tempo, SHA-256, contagem, tamanho expandido e memória; validar navegação offline e cancelamento. Resultado histórico da onda 5: 46,18/42,82 s (5.1/7) sem exportação em runner, uma amostra por combinação. A comparação prática com os originais permanece imprescindível.

## Onda 7 — política de execução e medição de exportação

Use SerializationMode='Coordinator' (padrão) inicialmente; compare com 'Workers' somente se houver necessidade de medir no mesmo equipamento, mesmas entradas, limites e versões. Os modos não alteram conteúdo ou classificação. O benchmark registra a política e o tempo de exportação separado em construção, verificação e publicação, além de bytes físicos/expandidos e entradas. Na onda 6 a exportação densa PS7 levou 479,84 s; não confundir com os 57,99 s da comparação. Se a exportação não couber no orçamento, elevar apenas o limite indicado e verificar espaço livre. Não desativar verificação nem usar redução de evidência como otimização.

## Onda 8 — roteiro da homologação prática inicial após liberação do SHA

Resultado do gate 49637364258 (onda 7): 79,59 s (5.1), 53,55 s (7), 3 workers ativos, 563 pares divergentes, 113 somente empacotamento, 1128 arquivos físicos revalidados. Exportação PS7 verificada em 360,87 s (356,20 construção / 1,67 verificação / 2,97 publicação); 1.280.604.818 bytes expandidos, 56.499.476 físicos. Uma amostra em cada runner distinto, não SLA. O padrão de 1 GiB de MaxExportBytes não comporta esse pacote; o orçamento explícito de 4 GiB usado na CI comportou. Não confundir com MaxEvidenceBytes.

1. Atualizar com os comandos do início, sem reset/clean e sem sobrescrever config.psd1. Confirmar SHA exato e os três checks verdes registrados na Issue #4. Executar a fixture sintética local, verificar 22 registros e exportação offline; se falhar em precisão, integridade ou isolamento, não prosseguir.
2. Em diretórios A/B isolados e autorizados contendo os ZIPs reais (563 pares esperados, confirmar inventário), iniciar a GUI por `powershell.exe -NoProfile -STA -File .\\iniciar.ps1 -Comparador` ou `pwsh -NoProfile -STA -File .\\iniciar.ps1 -Comparador`. Preferir arquivo temporário, pasta local disjunta e SSD; iniciar com MaxWorkers=4, SerializationMode='Coordinator' e limites padrão, preservando ajustes locais deliberados. Se houver erro de limite, registrar nome, observado e teto antes de ajustar apenas esse limite. Não aumentar todos os budgets. Comparar PowerShell 7 e 5.1 somente em novas sessões equivalentes se necessário.
3. Conferir contagens: pares comuns, exclusivos, conflitos, incompletos, revalidação e condição interna ZIP. Investigar ZIP de mesmo tamanho com hashes diferentes: Somente empacotamento só se membros verificados iguais e cobertura completa; Conteúdo interno diferente pode não ter diff textual; análise não estabelecida requer diagnóstico. Investigar tipos de Definition distintos, XMLs de nomes diferentes, UUID, histórico e comentários reais sem pareamento artificial. Verificar amostra independente dos hashes por Get-FileHash -LiteralPath (SHA256), sem editar os originais.
4. Exportar voluntariamente fora de A/B após sessão estável. Para volume semelhante ao Zip563 sintético, 4 GiB de MaxExportBytes (4294967296) é orçamento de partida testado quando houver espaço, não requisito de comparação; MaxExportEntries precisa comportar pelo menos duas entradas por registro, páginas de lista, três arquivos fixos e páginas adicionais de diff. Reabrir o comparador após alterar PSD1. Registrar hash e ID da sessão; usar o verificador offline com o hash esperado (comando e opções no manual). Verificar HTML/CSV/JSON sem depender de A/B. Quota recusada ou cancelamento não devem publicar resultado parcial.
5. Só após os casos isolados, repetir com a massa maior autorizada (confirmar se 60 mil arquivos físicos ou registros). Registrar espaço livre inicial/final, quota física/lógica, CPU, memória total e do processo, tempos por etapa, taxa, ETA, workers ativos e contagem de análises incompletas. Se RAM pressionada, reduzir MaxWorkers; se quota insuficiente, aumentar apenas o budget identificado dentro do máximo. Não interpretar falha de quota como estouro de memória. Capturar diagnósticos sanitizados, sem dados internos.

Aprovação inicial: inventário e hashes consistentes; ausência de falso pareamento e falsa igualdade; ZIPs sem diff explicados; falhas de cobertura explícitas; A/B intactos; cancelamento sem publicação parcial; exportação verificável quando dentro dos limites; navegação utilizável e tempos registrados. Reprovar divergência comprovada, omissão silenciosa, perda de evidência ou alteração de fontes. Formatos proprietários representativos, desempenho no hardware-alvo, acessibilidade e distribuição autenticada permanecem condicionantes de aceite integral. Não fazer merge nem fechar Issue #4 antes de autorização.


## Onda 9 — correções decorrentes da homologação

A projeção de History.log com formas XML não reconhecidas mantém PartialKnownFields como limitação semântica, com XML literal completo, encoding e BOM preservados, sem invalidar comparação de bytes e texto verificados. Falhas de parse/decoding, limites e diff incompleto continuam bloqueantes. Filtros globais e por diretório compartilham índice paginado; nome/caminho, contém/exato/prefixo/sufixo, caixa, condição, tipo e conteúdo ZIP. TXT voluntário em destino protegido, ordenado ordinalmente, apenas arquivos completos Arquivos diferentes/Somente A/Somente B; parcial explicitamente diagnóstico, exclui registros incompletos. Cores suaves de linha com seleção contrastante. Perfil inicial sugerido para limites reais: MaxXmlNodes=250000, MaxHistoryRecords=50000, MaxLines=250000, MaxCells=8000000; defaults preservados, limites reais ainda devem ser verificados. XLS/XLSX especializados e melhoria algorítmica de diffs muito extensos ainda não entregues nesta etapa; a classificação binária continua válida. Novo gate obrigatório antes de retomar homologação.


## Onda 9 — segundo lote: Excel OOXML e capacidade

XLSX divergente reconhecido recebe projeção nativa limitada de planilhas por nome ordinal, ordem/visibilidade, presença de células, tipos, valores literais (incluindo shared strings e inline strings), fórmulas e seus atributos, índice literal de estilo e intervalos mesclados. Todos os membros OPC são verificados e diferenças SHA-256 de partes ficam separadas de células. Reutiliza leitor ZIP e XML seguro, sem Excel instalado, COM, recálculo, macros ou dependência externa. A aba Planilhas apresenta exclusivamente diferenças paginadas, pesquisa literal e seleção de arquivo/planilha; HTML offline mostra até 500 linhas por arquivo Excel e JSON integral. Estilos resolvidos, comentários, rich text, metadados interpretados, XLS BIFF, OOXML Strict e variantes não suportadas não estão certificados; não inferir equivalência semântica. XLS e XLSX sem assinatura em ambos os lados mantêm diagnóstico de cobertura complementar não estabelecida e classificação binária; falha de leitura/limite em XLSX reconhecido é inconclusiva. MaxPackageRows limita campos de cada lado e linhas resultantes. Diff de regiões totalmente disjuntas usa conjunto ordinal e mantém reconstrução integral e distância mínima; regiões com linhas comuns continuam no algoritmo existente. Admissão adaptativa passa a considerar elevação de MaxLines e MaxCells; defaults não alterados. Sem medição de ganho real e sem homologação liberada até novo gate.


## Onda 9 — terceiro lote: XLS BIFF8, propriedades Excel e LCS esparsa

XLS com assinatura CFB recebe leitor nativo limitado CFB v3/v4 (FAT/DIFAT, mini FAT, stream Workbook/Book) e BIFF8 de planilhas comuns: presença, valores NUMBER/RK/MULRK, LabelSst sem Continue, BoolErr, Blank/MulBlank, tokens literais de fórmula e cache, índice XF, mesclagem, ordem e visibilidade. Hash do stream separado. Não interpreta texto de fórmula BIFF, fórmulas compartilhadas/array, SST continuado, conteúdo criptografado ou versões antigas; formas reconhecidas mas não suportadas retornam Inconclusive quando detectadas. Outros registros/streams não interpretados, sem declaração de equivalência semântica. Formato sem assinatura em ambos os lados mantém cobertura não estabelecida e comparação binária. Requer homologação com XLS válido de aplicação real; fixture CFB/BIFF8 sintética testa números, strings, ciclo FAT e quota. Referências de formato: MS-CFB e MS-XLS (Microsoft Open Specifications). Sem biblioteca externa. XLSX acrescenta projeção XML literal de tabelas de estilo, metadados convencionais docProps e comentários clássicos via relacionamento interno e autor; não resolve formatação visual, comentários modernos ou rich text. ExactText acrescenta LCS esparsa exata como fallback limitado após Myers; sem alinhamento heurístico, verifica reconstrução e orçamento por estratégia. Teste 6000 linhas com 30 âncoras únicas, distância 5940; testes WPF de seleção, filtro e ausência de resultado na aba Planilhas. Novo gate obrigatório; defaults preservados, ganhos e capacidade reais não medidos.

## Onda 9 — quarto lote: continuidade SST, precisão e apresentação

O gate corretivo 49665140095 do SHA 933eea61277f074d77c5819169f257cdb14a54dd passou nos três jobs obrigatórios (5.1, 7 e Portal); benchmarks longos foram dispensados. O quarto lote candidato estende SST BIFF8 com Continue e mudanças de compressão durante caracteres, valida marcadores DIFAT, limite do diretório e tamanho v4; inclui fixture XLS gerada pelo LibreOffice Calc 25.2.3.2 (dados artificiais, hash fixo), mini FAT e ciclo inválido. XLSX projeta atributos de linhas/colunas e XF direto aplicado, além do índice e da tabela literal. Não resolve dependências indiretas de estilos, comentários modernos, fórmulas compartilhadas/matriciais ou cache textual BIFF. A aba Planilhas filtra condição junto à pesquisa e planilha, sem alterar evidências. MaxPackageRows abrange também os novos campos; padrões não mudaram. Gate do novo HEAD e validação prática ainda obrigatórios; não há ganho de desempenho medido.

## Onda 9 — lote de preparação da homologação: cobertura e precisão

Gate 49667737967 aprovado no SHA 8e2f567a87a455eea965375dc732d55607d5b723 (5.1, 7 e Portal). Novo lote: XML válido de histórico sem Entry mantém PartialKnownFields com XML literal integral; parse, decodificação e limites continuam bloqueantes. XLS BIFF8 projeta cache de fórmula textual/booleano/erro/vazio e registros literais de grupos compartilhados/matriciais sem expandir fórmulas. XLSX verifica endereços no grid, acrescenta hashes de registros explicitamente referenciados pelo XF (font/fill/border/base XF e numFmt), sem inferir renderização, e XML literal de comentários modernos via relacionamento interno. Hashes de partes e diferença binária permanecem independentes. Testes direcionados incluem cache/grupos BIFF, ausência de cache, referências de estilo com índice igual, fórmulas, shared/inline strings, propriedades de linhas/colunas, comentários clássicos/modernos, endereço inválido e XLS/XLSX dentro de ZIP. MaxPackageRows continua limitando campos de cada lado e diferenças; defaults preservados. Não há interpretação de tema, rich text, identidade de autores modernos, expansão de fórmulas, nem certificação de todas as variantes CFB/DIFAT. Novo gate obrigatório antes de liberar homologação prática controlada; homologação integral depende de aceite do operador e amostra real.

## Onda 10 — ajustes pós-homologação

Onda 10 — feedback da homologação: aprovação preliminar do tempo e identificação de diferenças no candidato a12a8614f60bebaf37a1b1bf64aae863f085f6d0 (gate 49668907725 verde). A GUI abre com Todas as divergências e pendências (anteriormente Exceto iguais; exclui Equal e diretórios comuns; inclui divergências, exclusivos e conflitos/inconclusivos); Todos e Limpar filtros retornam ao inventário completo. ZIP e TXT usam o último filtro efetivamente aplicado, todas as páginas, não apenas a visível. A modal informa escopo; TXT mantém contrato de arquivos completos Arquivos diferentes/Somente A/Somente B. ZIP filtrado usa manifesto v2 com IDs originais, contagens do recorte e metadados/contagens globais claramente separados; o verificador aceita v1 integral e v2 filtrado, sem inclusão de evidência individual fora do filtro. EOL: bloco de edição com sequência de corpos idêntica por comparação ordinal é alinhado sem mudar o custo mínimo, bytes, terminadores ou reconstrução. Diferença binária permanece; somente EOL destacado. Blocos mistos sem correspondência comprovada permanecem não alinhados. Excel: fórmula e cache separados, contexto de ambos os lados inclusive quando cache igual, XLSX expressão literal com = de apresentação e XLS tokens hex sem reconstrução, sem recálculo. ZIP genérico distingue ausência de Definition reconhecida, cobertura binária interna, presença, diff detalhado, cobertura mista e análise parcial; não infere igualdade por falta de diff. Novo iniciar.cmd na raiz chama menu-ferramentas.ps1; portal e ferramentas existentes, futuras por descritor launcher.psd1 com Label e Script runtime/nome.ps1 no diretório da ferramenta, sem execução automática de scripts desconhecidos. Sem alteração nos motores de mocks ou defaults. Gate do candidato e homologação isolada obrigatórios.

### Casos adicionais de aceite prático

- Execute `iniciar.cmd` na raiz e confira as três opções; selecione Comparador, feche e confira retorno ao menu. Repita Auditoria em ambiente configurado, sem mudar regras dos motores.
- Compare textos de corpos iguais com CRLF/LF, CR, sem terminador final, e com alterações reais em bloco misto. Somente EOL deve alinhar o corpo; confira original por cópia e JSON e hash externo distinto.
- Confira abertura com Todas as divergências e pendências, Arquivos diferentes, Todos, limpar, pesquisa exata/parcial, escopo por diretório, exclusões A/B e incompletos. Altere a pesquisa sem aplicar e confirme que exporta o recorte mostrado, não a edição ainda não aplicada. ZIP deve conter exatamente todos os registros filtrados, com IDs originais, inclusive páginas posteriores; verificador externo deve aceitar o pacote. TXT só inclui caminhos dos arquivos completos divergentes/exclusivos selecionados.
- XLSX: altere fórmula mantendo cache idêntico; altere apenas cache; substitua fórmula por valor; teste fórmula compartilhada, matriz, célula vazia e ausência de cache. XLS: conferir tokens e cache; não confundir hex com expressão. Comparar GUI, HTML e JSON.
- ZIP genérico com entradas binárias de mesmo tamanho e bytes diferentes, entradas exclusivas, ZIP inválido/limite e somente empacotamento. Confirmar distinção de cobertura interna e condição binária, sem exigir Definition nem inventar diff.

Onda 11 — candidato: quando uma fórmula é substituída por valor literal (ou vice-versa), a apresentação compartilhada WPF/HTML mostra o valor literal observado mesmo se for igual ao cache anterior. JSON conserva A/B e condição do campo comparado e acrescenta contexto literalA/literalB, sem recalcular. Célula ausente continua distinta de valor vazio ou não armazenado. Testes adicionais: cache OOXML por tipo/presença, transição nos dois sentidos e roundtrip JSON; EOL em blocos mistos, exportação filtrada vazia e multipágina e descoberta do inicializador fora da raiz. Gate anterior 49682464469 aprovado; este lote exige novo gate e homologação prática. XLS BIFF8 permanece com tokens hexadecimais; sem reconstrução semântica ou alinhamento especulativo de EOL.

Onda 12 — candidato: paginação WPF preserva o último filtro aplicado mesmo quando a pesquisa foi editada sem Aplicar/Enter; ZIP e TXT continuam a usar esse mesmo recorte. A mudança de outros seletores aplica os filtros conforme o comportamento existente. Fórmulas OOXML exibem os atributos literais t (tipo), si (grupo compartilhado) e ref (intervalo) quando presentes, inclusive em diferenças apenas de cache; não expandem fórmulas compartilhadas ou matriciais. ZIP aninhado é membro binário verificado no ZIP externo, sem certificação recursiva de seus membros. Testes adicionados: grupos Excel, cobertura binária/mista/presença ZIP genérico, filtros combinados e paginação com pesquisa pendente, execução do CMD em checkout sintético com espaços e retorno ao menu. Gate de entrada 49690698643 aprovado; novo gate obrigatório. XLS BIFF8 mantém tokens hex sem reconstrução, e duplo clique real/visual e amostras corporativas dependem de homologação.

Onda 13 — certificada (gate 49692669702; registro histórico): BIFF8 preserva tokens hexadecimais, comprimento declarado e flags da fórmula; somente sequências RPN completas, pequenas (até 512 bytes), sem dados extras e sem flag compartilhada, compostas de constantes numéricas/booleanas, referência local de célula e operadores reconhecidos recebem expressão derivada parentetizada. A expressão é uma projeção complementar, não o texto original; não há cálculo ou interpretação de tokens externos, compartilhados, funções ou demais casos não suportados. Referência técnica: MS-XLS 2.5.198 (Ptg, CellParsedFormula, RgceLoc). ZIP com divergência de bytes e texto/estrutura iguais (por exemplo BOM) não recebe classificação de diff detalhado. Fixture XLSX passa a conter fórmula diferente com cache igual; testes integram WPF, JSON e HTML filtrado. O inicializador CMD usa o Windows PowerShell nativo com caminho de módulos reconstruído em ambiente isolado. Gate anterior 49692062692 aprovado; novo gate obrigatório. ZIP recursivo, expansão de grupos e decodificação integral BIFF8 continuam fora da cobertura comprovada.

Onda 14 — certificada (gate 49694678894; histórico) (gate de entrada da Onda 13: 49692669702, três checks verdes): BIFF8 acrescenta intervalos locais, constantes de texto comprimido/Unicode e erros conhecidos, funções fixas ISNA, ISERROR, SQRT, ABS, INT, SIGN, ROUND, LEN, NOT e variáveis COUNT, SUM, AVERAGE, MIN, MAX (1–30 argumentos). A projeção exige consumo integral de até 512 bytes, pilha limitada a 128 itens e expressão de até 4096 caracteres; não interpreta dados extras, funções externas/Cetab, grupos BIFF ou tokens fora da lista. Base: MS-XLS PtgArea, PtgStr, PtgErr, PtgFunc, PtgFuncVar e Ftab. OOXML associa membros compartilhados por si numérico dentro da planilha, exige âncora única com expressão e intervalo válido contendo todos os membros observados; preserva atributos, expressão literal e cache. Deriva seguidores somente para gramática local A1 (referências relativas/absolutas/mistas e números com operadores + - * / ^, até 512 caracteres), sem executar nem recalcular. Registra âncora, estado do grupo e expressão derivada em campos separados; grupos incompletos/ambíguos ou gramática/limites não suportados não recebem expressão inferida. Fórmulas matriciais, referências externas, nomes definidos e funções OOXML continuam literais; ZIP aninhado continua binário, sem inspeção recursiva. MaxPackageRows preservado. Novo gate obrigatório; homologação prática e benchmarks pesados não executados neste lote.

Onda 15 — certificada (gate 49695324576; histórico): inspeção de membros ZIP divergentes pareados em profundidade, sobre bytes já verificados no nível superior; reutiliza o leitor de ZIP/Definitions, texto, XML, histórico e Excel sem extração. MaxNestedZipDepth = 3 (teto 6 níveis abaixo da raiz); MaxZipEntries e MaxZipTotalBytes passam a ser cumulativos por lado da árvore, com reserva prévia de todos os membros declarados de cada ZIP e das partes OPC de XLSX internos, inclusive cobrança de releituras XML OPC. MaxPackageRows compartilha o orçamento de linhas de diff entre níveis. MaxZipEntryBytes limita cada membro; MaxCaptureBytes limita o ZIP aninhado analisável. A/B, SHA-256, CRC-32 verificado e condição imediata são preservados. O JSON mantém nestedPackage e caminhos literais por nível; WPF/HTML mostram a hierarquia por separador > e reutilizam os mesmos diffs. Somente empacotamento de ZIP filho não apaga diferença binária do membro pai. Limite, corrupção ou falha do filho não eliminam os hashes e irmãos verificados do nível pai; o resultado fica parcial, sem autorização de exportação estável. ZIPs idênticos ou exclusivos não são expandidos, não há alegação de validação recursiva universal; um nível cuja própria validação falhe não publica inventário integral. Admissão de workers considera capturas aninhadas; sem ganho de desempenho medido. Gate de entrada 49694678894 verde; novo gate e homologação prática obrigatórios.

Onda 16 — certificada (gate 49696473593; histórico): associação BIFF8 por PtgExp e registro ShrFmla/Array imediatamente posterior à fórmula âncora, validação de intervalo, flag compartilhada e cUse; projeção de PtgRefN/PtgAreaN com deslocamentos assinados e wrap do grid BIFF8, somente para tokens integralmente suportados. Array BIFF mantém expressão derivada apenas na âncora, nunca inventa expressão individual para seguidores. OOXML amplia gramática local de fórmulas compartilhadas com intervalos e chamadas planas SUM/AVERAGE/MIN/MAX/COUNT; referências estruturadas, externas, nomes e gramática complexa ficam literais. Matrizes OOXML associam células fisicamente armazenadas ao intervalo declarado, com quota e diagnóstico, sem criar células ou fórmulas ausentes. Testes sintéticos de grupos, formatos e exportação real filtrada de ZIP aninhado (HTML/JSON/manifesto/TXT). TXT de sessão estável contém exclusivamente caminhos relativos, um por linha, sem cabeçalhos de condição nem linhas vazias; recorte vazio gera conteúdo textual vazio. TXT diagnóstico parcial conserva um aviso explícito, para não aparentar evidência integral. Gate de entrada 49695324576 verde; novo gate obrigatório. Sem equivalência semântica integral, recálculo ou dependências.

Onda 17 — candidato: paginação integral dos registros capturados de Excel e membros ZIP no HTML offline, com páginas workbook-ID-seção-página e members-ID-página vinculadas ao arquivo e JSON; sem o teto anterior de prévia de 500/100. Todos os componentes continuam sujeitos a MaxExportBytes/MaxExportEntries, cancelamento, hash e validação de identidade do recorte. O visualizador WPF pagina membros ZIP em 100 registros, pesquisa caminho hierárquico e filtra condição; navegação preserva a última pesquisa aplicada. Excel sem filtro usa indexação direta da página, sem revarrer o workbook inteiro a cada página; nenhum ganho quantitativo alegado. TXT estável mantém caminhos somente. Gate de entrada 49696473593 verde; gate do candidato e homologação prática obrigatórios. PDF/pixels e alinhamento semântico CSV permanecem fora do escopo conforme Issue #4. Fórmulas complexas sem interpretação segura permanecem literais, não são recalculadas.

## Cobertura vigente por formato — candidato à homologação

| Formato | Cobertura complementar ao SHA-256/tamanho | Limites |
|---|---|---|
| ZIP | Inventário, CRC, hash, recursão de pares divergentes, texto/XML/Excel e Definitions | Iguais/exclusivos não expandidos; limites cumulativos, sem equivalência funcional |
| XLS | CFB/BIFF8, campos e caches, tokens e grupos observados, derivação limitada | Sem Excel/COM, criptografia, versões antigas, tokens externos ou interpretação integral |
| XLSX | OPC, partes, células, estilos literais, comentários, grupos e derivação local limitada | Sem recálculo, equivalência visual, resolução de tema, nomes/referências externas |
| XML, SVG, XAML, XSD, XSL/XSLT, WSDL | Texto literal e estrutura XML segura | Sem execução ou equivalência funcional |
| SKYE, TXT, LOG, CSV/TSV, JSON, YAML, HTML, CSS, JS/TS, SQL, scripts, configuração e extensões textuais reconhecidas | Diff literal com encoding, BOM e EOL | CSV não alinhado por registro; sem normalização semântica |
| PDF e imagens rasterizadas (PNG/APNG, JPEG, GIF, WEBP, BMP, TIFF, ICO, AVIF, HEIC/HEIF, SVGZ, JXL) | Identidade binária por SHA-256 e tamanho | Sem comparação de páginas, pixels ou renderização |
| Sem extensão / binário desconhecido | Identidade binária; tentativa de decodificação estrita apenas para sem extensão | Sem inferência de formato ou semântica |

Homologar com fixture sintética e depois amostras reais isoladas; o gate automatizado não equivale ao aceite. Não utilizar um HEAD pendente/vermelho.


### Onda 18 — ergonomia WPF e repetição da varredura

- A janela de resultados inicia maximizada. O painel de arquivos usa proporção inicial 25/75, com separador ajustável; **Recolher arquivos** amplia a evidência sem ocultar filtros. **Expandir visualização** (F11; Esc restaura) oculta navegação e filtros globais e preserva arquivo, seção, página e estado anterior. Avisos diagnósticos parciais permanecem visíveis.
- Filtros e ações agrupados por finalidade: redimensionar em janela normal e testar resoluções e DPI distintos. Os grupos passam juntos para a linha seguinte; barras de rolagem automáticas ficam dentro dos grids/quadros de evidência, não em um scroll global. Diff sem quebra utiliza largura do conteúdo e scroll horizontal comum; **Quebrar linhas** altera somente apresentação. Zoom de 10 a 24 DIP (botões ou Ctrl+roda na evidência), 100% restaura 13 DIP. A lista de arquivos conserva sua própria navegação/rolagem.
- Repetir duas vezes consecutivas com os mesmos A/B/pasta temporária, fechar a primeira visualização, responder Sim e conferir novo resultado; sessão anterior é retida até substituição válida conforme contrato existente. Exceção inesperada do worker ou da visualização deve abrir diagnóstico copiável, com fase e causa, sem transmissão automática nem apresentar tentativa falha como sucesso. Sanitizar antes de compartilhar.
- Gate de entrada 49697249337 aprovado. Nova certificação e validação visual/real obrigatórias; a causa da ocorrência real relatada ainda não foi reproduzida. Sem alteração em motores, algoritmos, fontes ou exportações. Janela independente e persistência de preferências entre processos não incluídas nesta onda.


### Nomenclatura vigente dos filtros de repositório — Onda 19

**Todas as divergências e pendências** (`ExceptEqual`, padrão): inclui arquivos diferentes, exclusivos A/B, conflitos arquivo/diretório e inconclusivos; exclui iguais e diretórios comuns. **Arquivos diferentes** (`Different`): apenas pares de arquivos A/B com diferença binária comprovada. As chaves internas, critérios, contagens e recortes permanecem inalterados. Rótulos específicos de membros ZIP e células Excel continuam genéricos.


### Onda 20 — navegação de diferenças e retorno da exportação TXT

- Caminho e Entrada ZIP exibem tooltip com valor integral da célula. O seletor Diferenças indica seção atual/total, anterior/próxima e marcas explícitas [Pendente]/[Revisada]/[Sem diff]. Seleção automática não conta como revisão. Marcas reversíveis por ID do registro e da seção, somente na janela/sessão de visualização; preservadas ao refiltrar/reselecionar, não exportadas nem usadas como aceite.
- Faixa de cobertura distingue membros ZIP não iguais/pendentes capturados (inclusive contêineres aninhados), membros sem diff textual consultável e seções textuais revisadas. Conferir as demais abas para evidência binária/estrutural, exclusivos, Excel e limitações; contagens não representam itens desconhecidos por limites de cobertura.
- TXT usa worker modal cancelável, mantém o último recorte aplicado, restaura controles e foco em finally e exibe resumo do filtro aplicado e pesquisa ainda não aplicada. Limpar filtros evita atualizações intermediárias. Regressão WPF usa exportação efetiva e altera condição/pesquisa depois. Causa da ocorrência real ainda não confirmada; revalidar localmente. Gate de entrada 49776695634 verde; novo gate obrigatório. Nenhuma alteração em motores, critérios, fontes ou contrato de exportação.


## Onda 21 — visão de conteúdo Excel (candidato)

A aba Planilhas abre em Alterações de conteúdo (somente alterações confirmadas): uma linha por célula, comparando valores literais e tipos observados, expressões explícitas ou derivadas, e distinguindo cache. Textos s/inlineStr/str de mesmo conteúdo não são alterações de valor apenas por representação. Pendências não provam alteração nem igualdade. As categorias de formatação, estrutura, comentários, registros internos e Todas as diferenças técnicas mantêm os campos oficiais; as contagens de células e campos são unidades distintas. A pesquisa de endereço usa correspondência exata; as demais pesquisas são textuais. O JSON conserva rows e acrescenta contentRows/contentStatus; o HTML inclui páginas de conteúdo/cache/pendências e páginas técnicas integrais. O filtro interno não altera o recorte global de exportação. A projeção usa o orçamento MaxPackageRows compartilhado e limites de sessão/exportação; quando indisponível, a evidência técnica permanece acessível.

Fórmulas compartilhadas OOXML: gramática local limitada, com IF/COUNTIFS e outras chamadas expressamente suportadas, aninhamento, strings com aspas duplas escapadas, operadores relacionais/concatenação e referências A1 relativas/absolutas/mistas. Sem avaliação, recálculo ou execução. Referências externas/qualificadas, nomes e estruturas fora da gramática continuam pendentes; BIFF8 preserva tokens e derivação limitada. Matrizes não recebem fórmula individual inventada. Não se afirma equivalência visual ou semântica do Excel. Homologação residual com os dois casos reais de valor e fórmula após gate verde; demais testes anteriores aprovados pelo operador. Sem merge ou encerramento.

Complemento da Onda 21: pendências e cache têm categorias próprias e contador explícito, sem poluir a visão padrão. Contadores por planilha/arquivo antes de condição e pesquisa; pesquisa automática, endereço exato ou texto; Evidência da célula selecionada abre os campos técnicos do mesmo endereço e planilha. O realce de expressão usa o ExactText oficial capturado, limitado por comprimento (2048 caracteres por lado), custo por célula (65536) e orçamento por planilha de arquivo (2000000 por workbook); sem realce, a expressão integral permanece disponível com aviso. O HTML separa grupos principais de conteúdo/cache/pendências, sem duplicar células; mantém as páginas de campos técnicos e o JSON original com projeção aditiva. Fixture sintética com mais de 140 diferenças técnicas e duas alterações de conteúdo. O gate 49783614202 certificou o lote anterior; novo gate obrigatório para este complemento. Sem recálculo ou equivalência semântica irrestrita.


## Homologação residual — Onda 22

**Situação vigente — Onda 22 (candidato):** Onda 21 certificada no SHA `a45c919e7c24f86fa77210cdb1ec9dada75a089a` (gate 49785020625). O operador aprovou o critério de comparação Excel em arquivos reais, com as duas alterações esperadas isoladas; o ajuste residual é o destaque intralinha dos valores literais. O candidato estende o mesmo ExactText oficial a valores A/B não vazios e divergentes, dentro do orçamento já usado para fórmulas; preserva valores completos, condição, hash, evidência técnica e distinção de cache. WPF e HTML consomem os mesmos spans capturados. Valores vazios/ausentes, múltiplas linhas e limites não geram marcação inferida. A apresentação omite atributos de grupos de fórmula quando não informados. Conferir o novo gate e a liberação explícita na Issue #4; homologar somente o ajuste dirigido e conferir a evidência exportada. Sem merge ou aceite definitivo automático.

Após conferir o SHA liberado, comparar os mesmos dois XLSX em cópias isoladas. Confirmar duas alterações de conteúdo, destaque exato nos caracteres divergentes do valor (A/B), manutenção do realce de fórmula, ausência de metadados vazios indevidos, e exportação ZIP com HTML de conteúdo contendo as mesmas marcações. Conferir que pesquisa e filtros permanecem funcionais. Registrar impacto operacional percebido ou medições disponíveis sem inventar métricas. Não repetir benchmarks pesados ou toda homologação já aprovada sem justificativa.
