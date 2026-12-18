# Roteiro de homologação prática — Comparador de Repositórios

Use este roteiro em um checkout autorizado, com os três checks obrigatórios concluídos com sucesso no SHA liberado na Issue #4. A homologação prática já informada pelo responsável inclui Excel; repita casos somente por necessidade de regressão. Não é autorização de produção. Não executar pull, build ou provisionamento dentro das fontes.

## Preparação e teste sintético

Da raiz da cópia confiável, em Windows. Use a versão certificada; para homologação de código ainda não integrado à main, siga exclusivamente as instruções da Issue #4:

    git status --short
    git fetch origin
    git rev-parse HEAD

Conferir o SHA com o registro de liberação na issue. Interromper se houver alterações locais não conciliadas, erro de comando Git ou SHA diferente. Conferir também se `ferramentas/comparador-repositorios/runtime/config.psd1` existe: limites locais prevalecem sobre defaults e não devem ser sobrescritos. Registrar os limites usados. Após a conferência:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\New-HomologationFixture.ps1

Não descartar alterações locais para forçar a atualização. Anotar os caminhos A, B, workspace e root retornados. O gerador cria pasta temporária nova, sem receber caminhos de repositórios. A pasta Output é irmã de A/B.

    powershell.exe -NoProfile -STA -File .\iniciar.ps1 -Comparador

Selecionar A e B da fixture. Escolher armazenamento temporário, usando Output, ou RAM. Resultado esperado: 22 registros, 1 igual, 18 diferentes, 1 somente A, 1 somente B e 1 diretório comum vazio. sample.pdf, sample.xls, sample.xlsx e sample.webp contêm bytes de teste de classificação, não formatos válidos. Os seis pares valid.png, valid.jpg, valid.gif, valid.webp, valid.ico e valid.avif são imagens codificadas sintéticas de 16 × 16; comparar tamanho e SHA-256, sem decodificação ou avaliação de pixels. Os pares valid.pdf (uma página) e valid.xlsx (uma planilha, A1 = 1/2) são documentos sintéticos estruturados; conferir hashes e tamanho e, para valid.xlsx, aba Planilhas com A1 = 1/2. sample.xls ainda é uma fixture de classificação, não uma planilha XLS válida.

Verificar root.skye em Lado a lado (Split)/Unificado (Unified), CRLF/LF e cópia da coluna escolhida; data.csv sem normalização; data.xml na aba Estrutura XML com comentários old/new; generic.zip com nested/inside.skye; definition.zip com nome lógico Synthetic, XML, comentário e histórico NewStr one/two; icon.svg com diferença textual e estrutural; filtros, árvore e hashes. No Split, somente pares reciprocamente alinhados pelo motor ocupam a mesma linha; blocos não alinhados permanecem separados. Exportar para Output, abrir HTML offline extraído fora de A/B e conferir SHA-256 do ZIP e manifesto. Registrar o caminho, o ID de sessão e o SHA-256 externo apresentados na janela. Conferir o pacote em outro processo, sem acesso às fontes, substituindo os três valores pelo registro confiável da exportação:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\runtime\verificar-pacote-comparacao.ps1 -Path 'C:\destino\comparacao-EXEMPLO.zip' -SessionId '<id de 32 caracteres>' -ExpectedSha256 '<hash de 64 caracteres>'

Esperado: JSON com code=0 (verificação concluída com sucesso), publishable=false, records=22 se exportado com Todos, 20 no filtro padrão ou 18 em Arquivos diferentes (sem outros filtros), e SHA-256 coincidente. Hash/ID incorreto deve resultar em code=1. O HTML exportado agrupa os mesmos pares alinhados do Split WPF, inclusive com paginação mínima; Unified mantém todas as linhas originais. Fechar sessão; verificar ausência de gravação em A/B e descarte normal do workspace.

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


## Casos dirigidos de regressão

- Excel: valores e fórmulas alterados, referência relativa/absoluta, cache isolado, representação equivalente, estilo sem alteração de conteúdo, pendências e exclusividade. Conferir expressão completa, realce preciso A/B de valores e fórmulas, categorias, pesquisa exata e HTML exportado. XLS BIFF8 tem cobertura limitada; não executar fórmulas.
- ZIP: mesmo tamanho e hash diferente; somente empacotamento quando membros verificados iguais, ZIP aninhado, membros exclusivos e limites. Definitions heterogêneas, UUIDs, histórico e comentários; sem associação por nome lógico.
- Operação: exportar TXT/ZIP no recorte aplicado, alterar filtros após exportação, cancelar e executar nova comparação; revisar seções múltiplas, tooltip de caminhos, zoom, modo foco F11/Esc e redimensionamento.
- Capacidade: registrar hardware, host, parâmetros, volume, duração, pico observado de memória e bytes de evidência/exportação quando houver necessidade de medir. Smoke é ensaio de regressão; Reference/zip563/zip563_dense não são rotina obrigatória. Não extrapolar métricas de CI para equipamento-alvo.

Registre resultados e limitações na Issue #4, sem publicar arquivos reais. Compare com [critérios de aceite](criterios-aceite.md) e [manual](../../manuais/comparador-repositorios/index.html).

## Capacidade dirigida a incompletudes

A configuração candidata integral encontra-se em `runtime/config.homologacao.example.psd1`. Revise os valores e o espaço disponível antes de substituir o arquivo local; use armazenamento temporário externo às origens. Não tratar a configuração como garantia de ausência de limites. O limite de evidências em disco é independente da quota de exportação e do espaço transitório dos produtores.

O ensaio sintético pesado abaixo gera quatro ZIPs por lado: inventário XML de mais de um milhão de nós, History.log com mais de um milhão de linhas, Definition com dois blocos alternados cuja solução exata é conhecida e um pacote combinado com XML de grande cardinalidade e histórico de 1,224 milhão de linhas com alterações distantes. Executa o produtor real, verifica as páginas de primeira/última posição e autentica integralmente os registros por streaming. Não depende dos arquivos reais nem certifica suas particularidades.

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\Test-LimitRecovery.ps1 -MaxWorkers 4 -SerializationMode Workers

Para pares reais ainda incompletos, execute o diagnóstico isolado em um host novo com os dois caminhos locais explícitos e workspace existente fora das origens. O resultado contém métricas e causas categorizadas, não o conteúdo dos membros. O diagnóstico não é um resultado de comparação integral.

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\Invoke-IsolatedPairDiagnostic.ps1 -FileA 'C:\A\arquivo.zip' -FileB 'C:\B\arquivo.zip' -WorkspaceDirectory 'C:\Saida'

O modo padrão não mantém cache ou arquivos de sessão entre processos. A retomada persistente não deve ser inferida a partir do retry por par: exigiria um novo contrato de retenção, revalidação e segurança. Para homologação, uma tentativa interrompida deve iniciar nova sessão. Não autorizar integração apenas com o ensaio sintético verde: confirmar os casos reais de incompletude e a estabilidade no equipamento-alvo.

### Aceite da correção residual no equipamento-alvo

1. Conferir o SHA da branch candidata e a aprovação do gate precision/portal, limit_recovery e residual_capacity para o mesmo SHA. Não substituir a configuração local sem backup.
2. Usar o perfil integral `runtime/config.homologacao.example.psd1`, armazenamento temporário externo a A/B, espaço livre compatível com o spool transitório e o armazenamento final. Executar a mesma comparação real anterior, com os mesmos diretórios e critérios.
3. Registrar duração, workers solicitados/efetivos, pico privado e gerenciado, bytes físicos e lógicos, maior spool, recuperação de memória e a contagem de revalidações. A referência de tempo e memória deve ser a execução anterior na mesma máquina, não o runner hospedado.
4. Exigir zero pares incompletos, zero alterações durante a revalidação e status ObservedStable. Verificar os quatro ZIPs antes incompletos, incluindo todas as divergências textuais, XML estrutural, histórico e paginação de evidências nos extremos e no interior. Não aceitar ausência de evidência como igualdade.
5. Verificar exportação voluntária do recorte e a validação do pacote quando aplicável; a quota de exportação é independente. Em caso de qualquer incompletude, exportar o diagnóstico técnico local e registrar somente métricas e causas sem conteúdo privado.
6. Somente após confirmação explícita da homologação real, avaliar integração. Não executar merge automaticamente.

Não há garantia de que toda combinação arbitrária de tamanho e cardinalidade seja processável. Os limites de segurança permanecem ativos e a evidência de incompletude não é substituída por alinhamento aproximado.

### Consulta após recuperação dos limites

A ausência de incompletudes no motor não certifica, por si só, a consulta WPF. Selecionar os quatro ZIPs anteriormente incompletos, confirmar progresso visível, resumo, ZIP, diff inicial lado a lado, histórico e estrutura; alternar entre os itens e confirmar que a preferência Unificado/Lado a lado não é sobrescrita. No registro acima do limite de materialização, a aba JSON informa a restrição sem bloquear abas paginadas. Selecionar uma imagem externa diferente e conferir A/B; modificar apenas uma cópia sintética após a sessão para validar que o lado alterado não é mostrado como evidência. O gate de capacidade gera valores longos no histórico, exige projeções pequenas e exercita os eventos WPF dos quatro ZIPs. A homologação visual no Windows real continua necessária.
