# Comparador de Repositórios — arquitetura e contratos vigentes

## Finalidade e limites

Comparação local, nominal, somente leitura de dois diretórios Windows. Uma sessão válida por vez; nenhum reaproveitamento de hash, inventário ou diff entre execuções. A/B são lados, sem precedência cronológica. Não há edição, merge, sincronização, monitoramento ou execução de conteúdo. O histórico de implementação, gates e decisões de entrega está na Issue #4.

## Responsabilidades e reutilização

| Componente | Responsabilidade |
|---|---|
| Discovery.cs, ReadOnlyFiles.cs | Inventário recursivo, caminhos literais, cobertura, captura limitada, leitura streaming e SHA-256. |
| Pairing.cs, IntegrityComparison.cs, ContentPolicy.cs | Correspondência ordinal pelo caminho relativo integral, conflitos, integridade e seleção de análise. |
| PairCoordinator.cs, ConsistencyComparison.cs | Observação por par e verificação de estabilidade, sem snapshot atômico. |
| TextComparison.cs, ExactText.cs | Decodificação e único diff oficial: comparação ordinal, reconstrução de ambos os lados, terminadores e spans exatos quando suportados. Limites explícitos, sem alinhamento especulativo. |
| compare-package.ps1, workbook-evidence.ps1, LegacyWorkbook.cs | ZIP, Definitions, XML, histórico, comentários e Excel, utilizando bytes capturados; sem extração em A/B. |
| presentation.ps1, viewer.ps1, bundle-export.ps1 | Projeções paginadas WPF/HTML e exportação, sem recalcular o diff ou reler A/B. |
| Workspace e armazenamento | Sessão isolada, índices em RAM, evidências em RAM ou arquivo temporário segmentado, integridade por registro, descarte seguro. |

Reutilizar leitor compartilhado de Definitions (Read-BcDefinitionPackage, Copy-BcEntryToMemory, Get-BcPackageEntry, Test-BcInternalPath), configuração de caminhos, portal/catalogo.js, CSS/JS, GRT e infraestrutura de testes. As regras EMC e de utilização permanecem nos respectivos motores; o comparador não aplica regras negociais dos mocks.

## Correspondência, integridade e segurança

Inventário de arquivos e diretórios, incluindo ocultos e vazios. Pareamento por grafia ordinal do caminho relativo completo; não associar por UUID, hash, nome lógico, similaridade ou movimento. Diferenciar Equal, Different, OnlyA, OnlyB, Directory, TypeConflict e estados inconclusivos. Exclusividade depende de cobertura suficiente; diferença binária não implica diferença funcional. Hash e conteúdo observados na mesma leitura, com revalidação posterior. Rejeitar sobreposição de destinos, links/reparse points observáveis, paths ambíguos e fontes instáveis. Nenhuma gravação em A/B. Cancelamento ou falha não substituem resultado válido por parcial. Diagnóstico parcial isolado quando admitido pelo contrato; não exportar como sessão completa.

## Cobertura por formato

- Texto: .skye externo e dentro de ZIP, CSV, XML, JSON, YAML, código e SVG; decodificação estrita, BOM, encoding, espaços, CR/LF/CRLF e terminador final preservados. CSV não recebe alinhamento semântico. XML estrutural é complementar ao original.
- ZIP: membros pelo caminho nominal, tamanho/hash e verificação de integridade; separar empacotamento, conteúdo interno, presença e cobertura. ZIPs aninhados dentro de limites cumulativos. Definitions: nome físico e lógico distintos, XML original e estrutura, inventário literal de UUIDs, histórico integral observado e comentários reconhecidos; tipos distintos não constituem erro. Não parear XMLs de nomes distintos por inferência.
- Excel: XLSX OOXML e XLS BIFF8 reconhecidos recebem evidência especializada limitada, além de tamanho/SHA-256. Valores lógicos observados, fórmulas literais/derivadas, cache separado, estilos, estrutura, comentários e registros internos conforme formato. Projeção aditiva por célula (contentRows/contentStatus) conserva rows técnicos; interpretação inconclusiva explícita. Strings compartilhadas/inline/str iguais não geram alteração apenas pela representação. Fórmulas locais compartilhadas: gramática limitada com funções aninhadas suportadas, referências A1 mistas/absolutas/relativas, strings, operadores e intervalos; BIFF tokens e derivação restrita. Sem inferir fórmula individual de matriz, recalcular, executar macros, afirmar equivalência semântica ou visual. Realce de valores não vazios e expressões via ExactText, até 2048 caracteres por lado, custo conservador até 65536 por célula e 2000000 por workbook incluindo scans; sem realce, conteúdo integral preservado. Valores vazios/ausentes e multilinha não recebem marcação inferida.
- PDF e imagens raster: evidência binária; não extrair significado nem comparar pixels. SVG também recebe texto/XML seguro. Extensões desconhecidas permanecem no inventário.

## Sessão, desempenho e limites

RAM padrão 64 MiB de payload (máximo 256 MiB); arquivo temporário padrão 1 GiB físico (máximo 8 GiB), compressão sem perda quando vantajosa e verificação antes/depois. Não são limites de RAM total. SQLite foi avaliado somente em testes; não é dependência operacional. Fila de workers limitada e adaptada a CPU/memória; MaxWorkers=4, 1 força sequência. SerializationMode=Coordinator por padrão; Workers é alternativa mensurável. A UI pagina evidências, preserva o último filtro aplicado e não carrega todos os detalhes de uma vez.

Fonte de defaults: [config.example.psd1](../ferramentas/comparador-repositorios/runtime/config.example.psd1). PSD1 efetivo local opcional, parâmetros explícitos prevalecem. Aumentar somente limites diagnosticados.

| Parâmetro | Padrão |
|---|---:|
| MaxEntries | 100000 |
| MaxCaptureBytes | 64 MiB |
| MaxLines / MaxCells | 250000 / 8000000 |
| MaxNestedZipDepth | 3 (máximo 6) |
| MaxZipEntries / MaxZipEntryBytes / MaxZipTotalBytes | 2000 / 64 MiB / 256 MiB por lado, cumulativo para árvore e releituras OPC conforme contrato |
| MaxXmlBytes / MaxXmlCharacters / MaxXmlNodes | 64 MiB / 67108864 / 250000 |
| MaxHistoryRecords / MaxPackageRows | 50000 / 400000 |
| MaxExportBytes / MaxExportEntries | 1 GiB expandido / 100000 |

MaxPackageRows compartilha orçamento de linhas de pacote e projeções; campos de workbook também têm limite por lado. Limites de expansão, captura, análise, evidência e exportação são independentes. Falta de cobertura não prova igualdade. Smoke e Reference sintéticos documentados na Issue #4; Reference hospedado observou 12300 arquivos e 11400725400 bytes por execução nas seis combinações, sem extrapolação para hardware-alvo. Não há medição específica de impacto do novo Excel no equipamento do operador.

## Interface e exportação

Filtro padrão Todas as divergências e pendências (ExceptEqual); Arquivos diferentes (Different) somente pares de arquivos com diferença binária. Revisão manual de seções de diff é reversível e restrita à sessão, não é aceite técnico nem exportada. Excel: Alterações de conteúdo por célula, categorias separadas de valores, fórmulas, cache, pendências, estilos, estrutura, comentários e registros internos; contadores por planilha e campos/células distintos. Pesquisa exata ou textual, evidência da célula e expressão completa. WPF e HTML usam spans capturados.

ZIP autocontido inclui HTML segmentado, CSV, JSON e manifesto de hashes; mantém IDs do recorte global aplicado, não apenas página visível. O filtro interno de Excel não altera esse recorte. TXT inclui somente caminhos de arquivos completos diferentes ou exclusivos do recorte. Exportação voluntária em destino protegido, worker cancelável, staging verificado e publicação exclusiva. Verificador independente exige hash externo e ID de sessão; não é assinatura digital.

## Recursos técnicos

Manifesto atual sem dependências externas (resources vazio); PowerShell/.NET/WPF nativos. GRT compartilhado observa arquivos e planeja recursos locais fixados, sem instalar, baixar ou ativar pacotes externos. Provisionamento automático e rollback são requisitos condicionais caso uma dependência seja adotada, não capacidades já demonstradas. Qualquer evolução exige versão/hash fixos, licença, origem autorizada, staging seguro, isolamento, teste de carga, recuperação compatível e operação offline; não criar dependência artificial. Bootstrap do checkout não equivale à distribuição autenticada.

## Validação e documentação

Testes de formatos, contratos, leitura, segurança, consistência, cancelamento, armazenamento, WPF, exportação e regressões dos mocks em Windows PowerShell 5.1 e 7, além do portal offline. Consulte [critérios de aceite](../ferramentas/comparador-repositorios/criterios-aceite.md), [roteiro](../ferramentas/comparador-repositorios/roteiro-homologacao.md) e [manual](../manuais/comparador-repositorios/index.html). Não declarar cobertura irrestrita. Alterações operacionais devem refletir o código vigente em Markdown e HTML; controle de implementação e resultados por commit na issue, não no manual.

## Prioridade de revisão de Definitions

Para pares ZIP de Definitions reconhecidas pelo leitor compartilhado, a coluna **Prioridade de revisão** apresenta uma única prioridade: XML principal da raiz com bytes diferentes → Revisão altamente necessária; `Editor/History.log` diferente, incluído ou removido → Revisão ideal; `Editor/Comment`, `Editor/Comment.txt`, `Editor/Comment.xml`, `Editor/Comment.log` ou `Editor/Comments.xml` (caminho comprovado nas Definitions) diferente, incluído ou removido → Revisão pontual. A regra mais alta prevalece; todos os gatilhos e os demais membros continuam disponíveis no Resumo e na aba ZIP. Apenas caminhos diretos em Editor são considerados. XMLs principais de nomes distintos ou reconhecimento não confirmado nos dois lados geram Revisão indeterminada quando a cobertura dos membros foi verificada. ZIP genérico, par igual não inspecionado e cobertura não verificada não recebem prioridade; os diagnósticos existentes permanecem. Sem prioridade de revisão não significa igualdade nem aprovação; mudanças de outros membros continuam divergências. Alterações de bytes (inclusive BOM, encoding e EOL) não implicam necessariamente mudança funcional. A prioridade é indexada na sessão e exibida também na lista HTML exportada; não modifica condições binárias, filtros, contagens ou CSV.

## Prioridade de revisão de arquivos textuais

Para pares de arquivos textuais externos (incluindo SVG/XML) com diferença binária, **Revisão ideal** exige igualdade ordinal dos corpos das linhas, mesma codificação e mesmo BOM, com divergência exclusivamente de CRLF, LF, CR ou terminador final. Inclusão/remoção de linha vazia, espaço, caractere, BOM ou codificação, ou impossibilidade de comprovar exclusividade de EOL em formato textual declarado, recebe **Revisão altamente necessária**. Arquivos sem extensão são incluídos somente após decodificação estrita de ambos os lados. A condição permanece Different; a classificação de ZIPs/Definitions, outros formatos e exclusividade A/B não é alterada. O filtro global Prioridade de revisão combina por E com os demais filtros, com seleção individual de prioridade, paginação e exportações ZIP/TXT do recorte aplicado. O índice usa a evidência capturada; não relê fontes nem recalcula o diff.

### Diagnóstico de incompletudes

Sessão parcial retida: botão Diagnóstico de incompletudes agrega as causas reconhecidas de todos os registros incompletos (não apenas a amostra de 100 do envelope). A projeção compacta é gerada do diagnóstico já coletado; não relê fontes nem altera critérios de incompletude. Conta arquivos únicos e ocorrências arquivo × causa, sem duplicar a mesma causa no arquivo. A janela filtra caminhos por causa e permite localizar um arquivo no comparador. Valores efetivos vêm dos parâmetros da sessão; observado somente quando explicitamente disponível, podendo representar limite inferior. Sugestões respeitam tetos e não são aplicadas automaticamente; contexto de configuração não prova causa. O diagnóstico resumido do ZIP pode não enumerar todas as causas; o detalhe original permanece disponível. Causas não reconhecidas não implicam solução configurável. O aumento de orçamentos pode reduzir concorrência pela admissão adaptativa e aumentar tempo, memória e evidências; quotas de armazenamento e exportação permanecem independentes. Configuração local explícita prevalece.

### Limites opcionais e suporte técnico

Os padrões não são alterados pelo diagnóstico. Tetos opcionais: captura, membro ZIP e bytes XML 256 MiB; expansão cumulativa ZIP 1 GiB por lado; caracteres XML 134217728; nós XML 1000000; células do diff 32000000. MaxLines mantém teto 1000000. O orçamento de realce intralinha continua independente (até 4000000); aumentar limites não garante diff completo. Quando o diff de linhas está completo, a limitação exclusivamente de realce é informada no detalhe e no HTML exportado, sem invalidar a comparação nem ocultar linhas. As demais limitações continuam bloqueando a completude. O perfil de memória adapta a concorrência aos orçamentos; para casos grandes prefira arquivo temporário e 1 worker. Para XML externo e XML complementar de ZIP, declarações DOCTYPE exclusivamente externas (PUBLIC/SYSTEM) no prólogo podem ser ignoradas na leitura estrutural, independentemente da versão ou URI; não há validação por DTD, resolução externa ou expansão de entidades. Subconjuntos internos permanecem bloqueados; referências não resolvidas ou estrutura indisponível conservam a evidência textual e o diagnóstico. O XML principal de Definitions mantém a política do leitor compartilhado. Aplica-se a SVG externo ou membro de ZIP; não modifica o leitor compartilhado de Definitions. A quebra visual de linhas começa ativa e acompanha o checkbox. Na sessão completa, Execução e log técnico permite consultar duração por etapa; na parcial, use Diagnóstico de incompletudes. Exportar log técnico grava explicitamente um TXT verificado no diretório temporário selecionado, ou solicita destino fora de A/B quando a sessão é RAM; contém limites efetivos, métricas e diagnósticos de todos os pares incompletos, incluindo detalhes internos disponíveis, sem diffs integrais. Não é exportação de comparação certificada. Revisar caminhos e mensagens antes de compartilhar.

A janela de resultados apresenta duração efetiva, início/fim UTC, itens, pares revalidados, workers solicitados/iniciais/pico, serialização e armazenamento. O progresso de comparação informa ETA aproximada da etapa, usando taxa suavizada em janelas de pelo menos cinco segundos; antes de 20 itens e 10 segundos indica baixa confiança. A heterogeneidade ainda limita precisão. A revalidação SHA-256 nativa usa leitura streaming sem captura; a admissão mantém a reserva conservadora mínima, independentemente dos limites de DOM/diff. A comparação principal usa admissão ponderada pelo tipo e tamanho observado: ZIP, XML e Excel pareados conservam o orçamento complexo; itens leves usam estimativas próprias. Reservas cumulativas limitam a fila ordinal, com verificação de RAM disponível e reserva de 1 GiB; sem medida de RAM, somente um item. São estimativas conservadoras, não garantia de pico nem benchmarks. O log apresenta reserva estimada máxima e recusas de admissão por memória.

Arquivos textuais exclusivos A/B: captura opcional na mesma leitura SHA-256, até o menor valor entre MaxCaptureBytes e 8 MiB, e entre MaxLines e 50.000 linhas. A prévia integral dentro desses limites é guardada compactamente com encoding/BOM e projetada em linhas apenas na consulta/exportação, sem algoritmo de alinhamento e sem nova leitura de A/B. O lado inexistente é explícito, inclusive quando o arquivo existente é vazio. Limitação de prévia não invalida presença/hash; quotas globais de evidência continuam aplicáveis. Arquivos exclusivos não textuais conservam evidência binária.

Prévia unilateral ZIP externa: evidência opcional separada do pareamento principal, sem ZIP vazio artificial; captura até 8 MiB, expansão até 64 MiB, membro até 32 MiB, até 2.000 entradas, XML até 8 MiB/100 mil nós e histórico até 20 mil registros (prevalecem limites configurados menores). Apenas nível externo; membros textuais exclusivos dentro de ZIPs pareados ou exclusivos têm orçamento adicional cumulativo de até 8 MiB/50 mil linhas por árvore ZIP. A ausência não é igualdade; falha da prévia não altera presença/SHA externo. Membros binários sem leitor especializado são verificados por fluxo de 64 KiB com comprimento/CRC/SHA, sem alocação integral; `zipStreamOnlyBytes` registra cobertura. Históricos usam percurso iterativo em ordem documental, com contagem exata e projeção limitada; XML principal idêntico e verificado no mesmo caminho pode reutilizar DOM. A codificação do payload evita uma passagem UTF-8 redundante. Não constituem benchmark de ganho.
