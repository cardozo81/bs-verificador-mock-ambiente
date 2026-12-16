# Central de Padrões Técnicos BC

A **Central BC** reúne documentação técnica, padrões de configuração e ferramentas de auditoria para Definitions do Business Canvas (Skye). O portal funciona localmente, sem servidor.

A **Auditoria de Mocks** inspeciona exportações ZIP/XML sem modificar os arquivos de origem nem executar os serviços auditados.

| Motor | Finalidade |
| --- | --- |
| Utilização de mocks | Verificar o atributo de controle, a ativação de mocks e a configuração dos HTTPInvokers. |
| Configuração de endpoints de mock | Verificar APIs e RESTEndpoints quanto à finalidade de mock, nomenclatura, rotas, propriedades e localização. |

Os motores são independentes e podem ser executados separadamente ou em conjunto, com um único relatório HTML por execução.

## Comparador de Repositórios — candidato experimental (Issue #4)

Candidato em estabilização após ensaio próximo ao real, exclusivamente na branch `feat/comparador-repositorios`. Antes de executar, confira na Issue #4 o SHA liberado e os três checks obrigatórios concluídos com sucesso nesse HEAD. Não constitui homologação corporativa. A homologação prática controlada é permitida somente no SHA explicitamente liberado após os três checks obrigatórios; perfis Cardinality60k e DenseDefinitions constam no roteiro e não equivalem à homologação. O comparador é um módulo independente, somente leitura sobre A/B, com evidências de integridade, diff textual/estrutural, imagens e ZIPs, interface WPF e exportação offline certificadas na cobertura sintética automatizada; revisão visual real pendente. Consulte a [página da ferramenta](ferramentas/comparador-repositorios/index.html), o [manual experimental](manuais/comparador-repositorios/index.html) e o [estado técnico](ferramentas/comparador-repositorios/estado-tecnico.html). A branch oficial da Auditoria de Mocks permanece main; não usar candidatos não liberados com fontes reais nem interpretar a homologação controlada como aprovação de produção. O candidato inclui CLI interativa autônoma e modo direto com runtime pinado, além de diagnóstico parcial isolado na GUI. Acesso pelo inicializador central com `powershell.exe -NoProfile -STA -File .\iniciar.ps1 -Comparador`; sem switch abre o portal. Limites opcionais em config.psd1 local (modelo no runtime). A exportação tem verificador independente offline em `runtime/verificar-pacote-comparacao.ps1` do comparador (hash externo e ID de sessão obrigatórios). Consulte o [roteiro sintético](ferramentas/comparador-repositorios/roteiro-homologacao.md) e o manual para comandos, limites e condições de liberação.

## Requisitos

- Windows PowerShell 5.1 ou PowerShell 7+.
- Git para instalar e atualizar o repositório.
- Navegador e acesso autorizado aos diretórios de exportação das Definitions.

O uso normal não requer Node.js, npm, servidor web ou módulos externos. A análise e a documentação local funcionam offline.

## Início rápido

No Windows, execute `iniciar.cmd` na raiz (duplo clique ou ` .\iniciar.cmd` no terminal) para escolher Portal, Comparador de Repositórios ou Auditoria de Mocks. A execução direta por PowerShell permanece disponível. Para registrar uma futura ferramenta, crie `ferramentas/<id>/launcher.psd1` com `@{Label='Nome'; Script='runtime/iniciar-ferramenta.ps1'}` e o respectivo script local; o menu lê os descritores na inicialização, não executa ferramentas sem escolha explícita.


Execute os comandos no PowerShell. A branch oficial é `main`.

### 1. Obter o repositório

```powershell
git clone https://github.com/cardozo81/bs-verificador-mock-ambiente.git
Set-Location .\bs-verificador-mock-ambiente
git switch main
```

### 2. Preparar a configuração local

Na raiz do repositório, execute em uma única sessão, sem inicializações concorrentes. Os comandos criam os arquivos somente se estiverem ausentes:

```powershell
if (-not (Test-Path -LiteralPath .\configuracoes\ambientes.psd1)) {
    Copy-Item -LiteralPath .\configuracoes\ambientes.example.psd1 -Destination .\configuracoes\ambientes.psd1
}

if (-not (Test-Path -LiteralPath .\ferramentas\verificador-mock\runtime\config.psd1)) {
    Copy-Item -LiteralPath .\ferramentas\verificador-mock\runtime\config.example.psd1 -Destination .\ferramentas\verificador-mock\runtime\config.psd1
}
```

| Arquivo local | Finalidade |
| --- | --- |
| `configuracoes/ambientes.psd1` | Obrigatório. Define os ambientes e as origens externas de Definitions. |
| `ferramentas/verificador-mock/runtime/config.psd1` | Opcional. Personaliza os identificadores `attributeName` (padrão `Mock`) e `mockIdentifier` (padrão `mock`), configura o limite opcional `historyMaxMiB` (padrão 128 MiB), além de overrides de diretórios. |

Edite o inventário local com os caminhos reais; os caminhos dos modelos são ilustrativos. Use PSD1 com UTF-8 com BOM e contrabarras literais. `resources` não é exigido pelos motores atuais. Se houver configurações anteriores em backup, preserve ou recupere seus valores antes de preencher um novo modelo.

```powershell
notepad .\configuracoes\ambientes.psd1
```

### 3. Validar os caminhos e executar

Substitua `DEV` pelo nome de um ambiente efetivamente configurado. A validação consulta caminhos e metadados sem abrir ZIP/XML ou gerar relatório.

```powershell
.\ferramentas\verificador-mock\runtime\verificar-mock.ps1 -Environment DEV -Scope Ambos -Discovery Recursiva -ValidatePathsOnly
```

Para escolher escopo e ambiente pelo menu, execute:

```powershell
.\ferramentas\verificador-mock\runtime\verificar-mock.ps1
```

Também é possível selecionar diretamente `-Scope Utilizacao`, `-Scope Endpoints` ou `-Scope Ambos`. Utilização usa descoberta imediata por padrão; adicione `-Discovery Recursiva` para incluir subpastas. Endpoints é sempre recursivo. `-Environment` seleciona o ambiente e `-NoOpen` evita a abertura automática do relatório. Em Utilizacao ou Ambos, configure `historyMaxMiB = 256` dentro da tabela existente de `ferramentas/verificador-mock/runtime/config.psd1` para persistir o teto de leitura de `Editor/History.log`. A opção `-HistoryMaxMiB 256` prevalece apenas na execução atual. Sem ambos, usa 128 MiB. O valor persistente deve ser um inteiro de 1 a 512 MiB descomprimidos, sem aspas; um valor efetivo inválido impede a execução (código 1). Endpoints isolado ignora a propriedade. Não altera os limites de outros arquivos. Aumente apenas se necessário: há custo de memória e CPU.

### 4. Abrir a Central BC

```powershell
Invoke-Item .\index.html
```

Abra o portal no navegador a partir da cópia local. Os links para HTML abaixo identificam os arquivos do repositório; a visualização interativa ocorre no navegador local, não na prévia de código do GitHub.

## Documentação e recursos

| Recurso | Conteúdo |
| --- | --- |
| [Central BC](index.html) | Entrada e catálogo de módulos. |
| [Instalação e atualização](instalacao/index.html) | Procedimento completo de instalação, atualização e revisão de configuração. |
| [Ambientes e diretórios](configuracoes/index.html) | Inventário PSD1, caminhos, cobertura, overrides e diagnóstico. |
| [Auditoria de Mocks](ferramentas/verificador-mock/index.html) | Execução, escopos e interpretação dos relatórios. |
| [Utilização de mocks](manuais/utilizacao-mocks/index.html) | Configuração, ativação, desativação e correção de mocks em HTTPInvokers. |
| [Configuração de endpoints de mock](manuais/configuracao-endpoints-mock/index.html) | Padrões de APIs, RESTEndpoints, classificações e correção. |
| [Glossário](glossario/index.html) | Termos técnicos e referências contextuais. |

## Atualizar uma instalação existente

Faça backup externo das configurações e dos relatórios locais. Na raiz do repositório, confira o estado do Git e se os arquivos efetivos ou relatórios estão rastreados:

```powershell
git status
git ls-files -- configuracoes/ambientes.psd1 ferramentas/verificador-mock/runtime/config.psd1 ferramentas/verificador-mock/runtime/relatorios/ runtime/config.json runtime/relatorios/
```

Se houver alterações pendentes ou saída inesperada de arquivos rastreados, resolva antes de prosseguir. Com a cópia local em condições de atualização:

```powershell
git switch main
git pull --ff-only origin main
```

Os arquivos locais efetivos e os relatórios HTML gerados são excluídos do versionamento pelas regras atuais do `.gitignore`. A exclusão não protege arquivos já rastreados. O pull não executa a auditoria nem regenera relatórios. Revise os modelos somente quando necessário e incorpore novas propriedades manualmente, sem substituir os arquivos locais. Não descarte alterações locais com reset ou clean.

## Relatórios e limites

Os relatórios são gravados em `ferramentas/verificador-mock/runtime/relatorios/<AMBIENTE>/` e abertos automaticamente, salvo com `-NoOpen`. Novas execuções não sobrescrevem relatórios históricos.

Em Configuração de endpoints de mock, use Achados de configuração para listar somente erros e desvios, somente críticos ou somente leves, sem alterar os totais. A ausência do identificador configurado no nome conhecido de RESTEndpoint de mock declarado é erro crítico EMC-003.

Consulte os indicadores, a cobertura dos diretórios, a identidade lógica das Definitions (distinta do nome físico do ZIP), os atributos/endpoints, as evidências e o diagnóstico de correção. Em Utilização de mocks, o Input type esperado do atributo de controle é Hidden field; tipos identificados diferentes são críticos e tipos não identificados exigem revisão. O filtro Achados da Definition reúne os críticos e pontos a revisar. O histórico mostrado refere-se ao DefaultValue do mock na brick root, não à última edição geral da Definition.

- A análise é estática: não comprova funcionamento, disponibilidade de serviços ou autorização de uso.
- Código de saída `0` não significa ausência de achados críticos; `2` indica falha coletada ou execução parcial; `1`, falha fatal.
- Ausência de dados ou cobertura incompleta não comprova conformidade.
- Não publique exportações, configurações locais nem relatórios corporativos no GitHub.

## Referências técnicas e manutenção

A documentação operacional detalhada está no portal. Para desenvolvimento e manutenção, consulte:

- [Arquitetura](docs/architecture.md) e [regras de negócio](docs/business-rules.md).
- [Contrato dos motores](docs/contrato-motores.md) e [interpretação de Definitions](docs/contrato-interpretacao-definitions.md).
- [Baseline](docs/baseline.md), [testes de regressão](ferramentas/verificador-mock/tests/README.md) e [GitHub Actions](https://github.com/cardozo81/bs-verificador-mock-ambiente/actions).

A certificação automatizada usa dados sintéticos; a homologação funcional em ambientes corporativos é independente.


A seleção gráfica do comparador aceita digitar ou colar caminhos de A/B, pasta temporária e destino do resultado, com Procurar opcional e validação antes da execução. Consulte o manual.

## Comparador — incremento de desempenho em certificação

O candidato da Issue #4 usa travessia DOM nativa, leitura de entradas ZIP com buffer limitado, CRC-32 e SHA-256, e fila concorrente limitada no mesmo processo. Na inicialização GUI/CLI, `MaxWorkers` (1–8; padrão 4) é o teto solicitado, adaptado a CPU e memória física livre; 1 força execução sequencial. Argumento explícito prevalece sobre PSD1 e padrão. Definitions de tipos/subtipos distintos não são erro; UUIDs são evidências literais, não chave de pareamento. Consulte o roteiro Zip563. Gate e benchmark pertinentes são obrigatórios; nenhuma aceleração está comprovada neste incremento.

O candidato seguinte diferencia a condição binária do ZIP de seu conteúdo interno: tamanhos iguais não são igualdade de bytes; SHA-256 externo diferente com membros verificados iguais indica somente empacotamento. WPF/HTML explicam ausência de diff e mantêm as contagens binárias. Seleção aceita arraste, inversão A/B, quota visual e retomada da última seleção durante a sessão. Revalidação nativa limitada permanece obrigatória; consultar gate e roteiro antes da homologação.

Incremento em certificação: aba UUID pesquisável/paginada para Definitions observadas, inventário integral de nós reconstruível sem releitura, cobertura dos membros separada da análise complementar, métricas de workers efetivamente ativos e tempos nativos, abertura voluntária do diretório exportado e cópia explícita do diagnóstico retido. Perfil sintético Zip563 ampliado; desempenho e homologação real não certificados automaticamente.

Limites por ZIP, membro, expansão, XML, histórico e linhas internas são configuráveis no runtime/config.psd1 (modelo config.example.psd1). Defaults mantidos. Quota de evidências, tamanho de captura e memória do processo são conceitos distintos; não aumentar limites indiscriminadamente. Diagnósticos identificam o limite e, em falhas de armazenamento, fase e caminho. Consulte manual e roteiro.

O comparador usa projeção nativa do histórico e reutiliza bytes verificados do XML principal no leitor compartilhado, sem filtros negociais nem cache entre execuções. A nova medição de desempenho é direcionada ao histórico, gargalo identificado na matriz Zip563. A certificação prática continua condicionada aos gates e ao roteiro de homologação.

Na onda 6, a serialização das evidências foi experimentada nos workers limitados, mantendo o JSON e a ordem de gravação. MaxExportBytes e MaxExportEntries configuram a capacidade expandida de exportação e verificação, independentemente de MaxEvidenceBytes. Benchmark denso da onda 5 (563 pares): 46,18 s em 5.1, 42,82 s em 7, em runner hospedado; não é SLA. Consulte roteiro e manual para homologação.

O padrão de serialização é `SerializationMode = 'Coordinator'`; `'Workers'` é uma alternativa mensurável, pois o benchmark da onda 6 não demonstrou ganho frente à onda 5. A exportação registra tempos separados de construção, verificação e publicação, mantendo evidências integrais e integridade.

Gate da onda 7 (49637364258) aprovado no SHA `b12365bed8545b0b3d40bf5c7517ac5dc6dace3f`: comparação sintética Zip563 em 79,59 s (5.1) e 53,55 s (7), exportação PS7 verificada em 360,87 s com 1.280.604.818 bytes expandidos e 56.499.476 bytes físicos. A construção dominou o tempo de exportação; a onda seguinte reutiliza HTML de cada linha oficial entre os dois modos, com teste de equivalência. Não há ganho adicional medido nem liberação automática de homologação pelo gate anterior. Consulte a Issue #4 e o roteiro vigente para o SHA autorizado.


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


### Nomenclatura vigente dos filtros de repositório — Onda 19

**Todas as divergências e pendências** (`ExceptEqual`, padrão): inclui arquivos diferentes, exclusivos A/B, conflitos arquivo/diretório e inconclusivos; exclui iguais e diretórios comuns. **Arquivos diferentes** (`Different`): apenas pares de arquivos A/B com diferença binária comprovada. As chaves internas, critérios, contagens e recortes permanecem inalterados. Rótulos específicos de membros ZIP e células Excel continuam genéricos.


## Onda 21 — visão de conteúdo Excel (candidato)

A aba Planilhas abre em Alterações de conteúdo (somente alterações confirmadas): uma linha por célula, comparando valores literais e tipos observados, expressões explícitas ou derivadas, e distinguindo cache. Textos s/inlineStr/str de mesmo conteúdo não são alterações de valor apenas por representação. Pendências não provam alteração nem igualdade. As categorias de formatação, estrutura, comentários, registros internos e Todas as diferenças técnicas mantêm os campos oficiais; as contagens de células e campos são unidades distintas. A pesquisa de endereço usa correspondência exata; as demais pesquisas são textuais. O JSON conserva rows e acrescenta contentRows/contentStatus; o HTML inclui páginas de conteúdo/cache/pendências e páginas técnicas integrais. O filtro interno não altera o recorte global de exportação. A projeção usa o orçamento MaxPackageRows compartilhado e limites de sessão/exportação; quando indisponível, a evidência técnica permanece acessível.

Fórmulas compartilhadas OOXML: gramática local limitada, com IF/COUNTIFS e outras chamadas expressamente suportadas, aninhamento, strings com aspas duplas escapadas, operadores relacionais/concatenação e referências A1 relativas/absolutas/mistas. Sem avaliação, recálculo ou execução. Referências externas/qualificadas, nomes e estruturas fora da gramática continuam pendentes; BIFF8 preserva tokens e derivação limitada. Matrizes não recebem fórmula individual inventada. Não se afirma equivalência visual ou semântica do Excel. Homologação residual com os dois casos reais de valor e fórmula após gate verde; demais testes anteriores aprovados pelo operador. Sem merge ou encerramento.

Complemento da Onda 21: pendências e cache têm categorias próprias e contador explícito, sem poluir a visão padrão. Contadores por planilha/arquivo antes de condição e pesquisa; pesquisa automática, endereço exato ou texto; Evidência da célula selecionada abre os campos técnicos do mesmo endereço e planilha. O realce de expressão usa o ExactText oficial capturado, limitado por comprimento (2048 caracteres por lado), custo por célula (65536) e orçamento por planilha de arquivo (2000000 por workbook); sem realce, a expressão integral permanece disponível com aviso. O HTML separa grupos principais de conteúdo/cache/pendências, sem duplicar células; mantém as páginas de campos técnicos e o JSON original com projeção aditiva. Fixture sintética com mais de 140 diferenças técnicas e duas alterações de conteúdo. O gate 49783614202 certificou o lote anterior; novo gate obrigatório para este complemento. Sem recálculo ou equivalência semântica irrestrita.


## Onda 22 — ajuste residual e estado vigente

**Situação vigente — Onda 22 (candidato):** Onda 21 certificada no SHA `a45c919e7c24f86fa77210cdb1ec9dada75a089a` (gate 49785020625). O operador aprovou o critério de comparação Excel em arquivos reais, com as duas alterações esperadas isoladas; o ajuste residual é o destaque intralinha dos valores literais. O candidato estende o mesmo ExactText oficial a valores A/B não vazios e divergentes, dentro do orçamento já usado para fórmulas; preserva valores completos, condição, hash, evidência técnica e distinção de cache. WPF e HTML consomem os mesmos spans capturados. Valores vazios/ausentes, múltiplas linhas e limites não geram marcação inferida. A apresentação omite atributos de grupos de fórmula quando não informados. Conferir o novo gate e a liberação explícita na Issue #4; homologar somente o ajuste dirigido e conferir a evidência exportada. Sem merge ou aceite definitivo automático.
