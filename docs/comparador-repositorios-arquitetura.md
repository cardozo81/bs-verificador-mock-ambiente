# Comparador de Repositórios — arquitetura modular e recursos técnicos

Decisão aprovada em 15/12/2026, exclusivamente em feat/comparador-repositorios. Complementa a Issue #4; não altera a baseline dos mocks. Estado: implementação experimental, sem liberação operacional.

## Reutilizar antes de criar

| Recurso existente | Decisão |
|---|---|
| compartilhado/definitions/leitor-definition.ps1 | Reutilizar Read-BcDefinitionPackage com Archive já aberto, Test-BcInternalPath, Get-BcPackageEntry, Copy-BcEntryToMemory e parser seguro; extensão aditiva se necessária, preservar perfis legados. |
| compartilhado/configuracao/caminhos.ps1 | Reutilizar Test-AbsoluteWindowsPath e padrão PSD1 literal; não reutilizar resolução específica de ambientes de mocks para seleção de A/B. |
| ferramentas/verificador-mock/runtime/descoberta.ps1 | Reutilizar estratégia de cobertura explícita, literal paths e rejeição de reparse points; seu contrato inventaria diretórios e ZIPs, não todos os arquivos e identidade ordinal; não modificar nem chamar como inventário do comparador. |
| coordenacao.ps1 dos mocks | Reutilizar padrão de isolamento e composição de contratos, não suas regras negociais. |
| atualizar-central-bc-fase3.ps1 | Reutilizar princípios de SHA certificado, backup verificado, fast-forward e preservação de dados; não invocar script vinculado a branch histórica. |
| portal/catalogo.js, central.css/js e relatorio.ps1 | Reutilizar catálogo, tokens e renderização inerte/payload seguro quando aderentes. Não replicar catálogo nem mudar HTML de mocks. |
| Get-FileHash e bibliotecas nativas .NET | Reutilizar SHA-256 nativo. Hash e captura de conteúdo de A/B ocorrem na mesma leitura streaming, não reler com Get-FileHash para montar o diff. GRT usa Get-FileHash para observar arquivos de dependência sem carregar conteúdo. |
| iniciar.ps1 | Preservar portal independente; extensão aditiva posterior para acesso ao comparador. |
| CI Windows 5.1/7 | Reutilizar testes existentes e acrescentar gates por submotor. |

Antes de novo componente, documentar busca, contrato existente, reutilização direta, extensão ou motivo técnico da implementação própria. Não duplicar regras ou funções apenas para unificar nomes; não refatorar motores homologados sem necessidade comprovada.

## Fronteiras do monólito modular

Pairing.cs agora apenas planeja correspondência nominal. ContentPolicy.cs determina candidatos a texto/ZIP sem acessar fonte. IntegrityComparison.cs compara evidências binárias. TextComparison.cs recebe bytes capturados e delega decodificação/diff a ExactText.cs (único algoritmo oficial nesta fase). PairCoordinator.cs coordena leitura e composição provisória. Discovery.cs inventaria caminhos e cobertura sem abrir conteúdos; ReadOnlyFiles.cs concentra validação de paths, acesso read-only e captura coerente de SHA-256. ConsistencyComparison.cs confronta metadados observados durante a leitura com o inventário inicial, inclusive divergências de timestamp com tamanho igual; revalidação final e proteção por handle permanecem pendentes.

Próximos módulos: pacotes ZIP (inventário e integridade), XML estrutural, Definitions (especialização sobre leitor compartilhado), consistência/cobertura e consolidação. Apresentação/Exportação consomem o mesmo resultado oficial sem recalcular o diff. Persistência, segurança, diagnóstico e recursos técnicos são infraestrutura, não regras de comparação. Contratos tipados/versionados e identificação de etapa; falha específica não apaga evidência independente. Evitar um processo por submotor, hierarquia de interfaces sem uso real e cópias/serializações desnecessárias.

O arquivo .skye esperado fica na raiz de A e B. Pareamento estrito por caminho relativo/nome/extensão; não criar regra de associação pelo conteúdo nem motor exclusivo. Manter suporte a .skye em outras localizações e interno de ZIP conforme escopo original. Fixtures incluem .skye na raiz, homônimos em subpastas e política de identificação de entradas internas; comparação real de ZIP ainda pendente.

## Gerenciador de Recursos Técnicos (GRT)

Portable First, Offline First, Local First. Reutilizar componentes nativos quando suficientes. Preferir distribuição autocontida com conjunto transitivo homologado, sem procurar instalações globais arbitrárias. Ainda validar SO, arquitetura efetiva, permissões, espaço, política corporativa, integridade e teste de carga. Manifesto por ferramenta, dados PSD1, versões fixas e hashes confiáveis, sem latest ou execução de texto de configuração. Somente recursos adotados após avaliação de benefício, licença de redistribuição e segurança.

Diretórios: dependencias/manifestos/ (versionado); dependencias/locais/<id>/<versao>/<arquitetura>/, dependencias/pacotes/<id>/<versao>/<arquitetura>/package.zip e dependencias/staging/ (locais e ignorados pelo Git). Recursos grandes não entram no Git; distribuição portátil completa ou GitHub Releases autorizados por versão e hash, mais fonte oficial homologada como recuperação. Guardar licenças/avisos e manifesto transitivo. Não remover versão em uso no git pull, não limpar indiscriminadamente ignorados. Versões coexistem; não atualizar dependência por latest. Falha de terceiro não afeta instalações completas válidas, mas licença, CVEs, mudança de Windows/API, revogação e política corporativa permanecem riscos. Rollback só se versão explicitamente homologada para o código atual e não revogada; sem fallback silencioso.

Implementado neste incremento: gerenciador.ps1 faz planejamento somente leitura, reutiliza validação literal e Get-FileHash, seleciona versão/arquitetura fixas, observa arquivos declarados e pacote local, recusa hash divergente e caminhos anômalos/reparse points observáveis, retorna ValidateLocal / RecoverFromLocalPackage / ProvisionRequired / Blocked ou NoDependencies. Não busca componentes instalados no SO. Não confundir HashVerified com recurso pronto. Manifesto de produção ainda vazio porque nenhum componente externo foi escolhido/homologado; host PowerShell/.NET existente é base do protótipo, não distribuição autocontida final.

Pendentes: detecção efetiva de SO/arquitetura e requisitos, cobertura de todos os arquivos carregáveis e extras, assinatura/licença/origem allowlist, download HTTPS com limites, staging seguro e proteção por handle contra aliases/corridas e sobreposição A/B, extração limitada, teste funcional autorizado, publicação atômica, locks concorrentes, recuperação segura, licença/segurança/revogação e política de atualização. Nenhum pacote externo real foi baixado ou ativado. O planejamento não executa nem extrai conteúdo. Test-Resources.ps1 usa bytes sintéticos somente para validar seleção/diagnóstico; não certifica provisionamento completo.

## Ondas consolidadas (mesma branch)

1. **Base modular e viabilidade técnica:** reutilização auditada, revisão dos protótipos, contratos, GRT e manifesto, política .skye/paths/codificação, validação de amostras autorizadas, experimentos comparativos de diff, persistência, UI e distribuição/provisionamento. Gate: CI 5.1/7, decisões com medições, sem adoção externa fictícia. Impedimento de amostra real não paralisa módulos independentes.
2. **Motores e evidência integral:** descoberta, correspondência, integridade, segurança/estabilidade, diff escalável com invariantes, ZIP, XML, Definitions/histórico/comentários comprovados e complementares, workspace escolhido, diagnósticos, CLI. Gate: propriedades, referência independente, limites, segurança, regressão e zero divergências incorretas conhecidas na cobertura testada.
3. **Operação integrada:** GRT completa e provisionamento na mesma inicialização, pacotes portáteis certificados, atualização/recuperação, isolamento, catálogo/lançador, UI GitHub-like, paginação/virtualização, cancelamento, exportação e documentação. Gate: execução offline, falhas controladas, evidência capturada única e testes ponta a ponta.
4. **Certificação e homologação:** matriz completa, massa real autorizada, benchmarks previstos, segurança de dependências e leitura, UI visual, regressões do HEAD, roteiro e comandos locais, issue aberta até aceite expresso; sem merge em main.

Não pedir homologação operacional de protótipos. Não declarar ausência absoluta de bugs a partir dos testes. Registrar decisões e limitações no checkpoint de cada onda.

## Cobertura explícita de formatos

Inventário e correspondência abrangem todos os arquivos, sem allowlist de extensão. XLS e XLSX (Excel) e PDF entram explicitamente no rol obrigatório: presença, tamanho, SHA-256 e igualdade binária para pares. XLSX não é Definition, ainda que seja um contêiner ZIP. CSV recebe os mesmos critérios e diff textual literal, preservando delimitadores, aspas, quebras, espaços e codificação. Nenhum desses resultados certifica validade de formato ou equivalência semântica de células, fórmulas, estilos, registros, páginas, texto extraído ou imagem. Comparações especializadas de Excel/PDF e alinhamento semântico de registros CSV não foram autorizados nesta etapa; requerem escopo e avaliação de dependências próprios. Test-Formats.ps1 usa fixtures sintéticas de roteamento, não documentos reais válidos.

## Documentação integrada — critério obrigatório de entrega

A documentação acompanha as ondas, e a entrega operacional só é considerada completa quando a implementação efetiva estiver refletida em Markdown e nas páginas HTML da Central BC. Não publicar instruções executáveis, parâmetros, telas, resultados ou dependências ainda não implementados como disponíveis. O código e os testes efetivamente executados são fontes de verdade; registrar limitações e separar propostas de recursos certificados.

| Local previsto (reutilizar estrutura existente) | Conteúdo e finalidade |
|---|---|
| README.md | Visão geral das ferramentas, requisitos por ferramenta, início rápido validado, links para manual e documentação técnica. Preservar instruções dos mocks e distinguir branch de desenvolvimento da versão oficial. |
| docs/ e contrato técnico Markdown do comparador | Arquitetura, responsabilidades dos submotores, reutilização, contratos versionados, correspondência, integridade, algoritmos, estabilidade, cobertura, formatos, limites e diagnóstico; GRT, dependências, segurança, decisões e resultados de testes/benchmarks. |
| manuais/comparador-repositorios/index.html e referencias.md | Manual de uso incorporado à coleção existente de manuais, acessível na navegação comum; premissas, preparação, seleção A/B, execução GUI/CLI, análise e interpretação, exportação, nova comparação, diagnóstico e limitações. |
| ferramentas/comparador-repositorios/index.html | Página operacional com acesso ao lançador/comandos realmente disponíveis, requisitos e links contextuais para manual, instalação e configuração. Não duplicar o manual integral. |
| portal/catalogo.js e navegação comum | Registrar ferramenta e manual com IDs estáveis e relações; usar central.css e central.js existentes, navegação por teclado, contraste, links locais e recursos de clipboard já disponíveis. |
| instalacao/index.html | Instalação e atualização local, pacote portátil, GRT automático, uso offline, recuperação, proteção de configurações, relatórios e dependências locais no git pull. |
| configuracoes/index.html e modelos PSD1 | Parâmetros efetivamente suportados, pares opcionais, caminhos, defaults, unidades, intervalos, precedência, exemplos e custo dos limites. Não exigir configuração de mocks para o comparador. |
| glossario/termos.js e glossario/index.html | Integrar termos novos e siglas ao glossário existente, sem criar catálogo paralelo. |
| docs/ (matriz e roteiro de homologação) | Rastreabilidade requisito → implementação → testes → documentação; resultados e SHA certificado, roteiro de atualização local, validação e uso. |

### Conteúdo mínimo do manual HTML

- Finalidade e premissas: somente leitura de dois diretórios locais A/B, sem Git/histórico de commits como requisito, sem merge automático, uma comparação vigente, nova execução sem reaproveitar evidências anteriores.
- Preparação e execução: instalação/atualização pelos procedimentos da Central BC, requisitos reais, seleção de A/B, comandos copiáveis validados e parâmetros, progressos do GRT, comparação, cancelamento e comportamento em falhas. Usar caminhos e dados sintéticos.
- Interpretação: árvore, filtros, pesquisa, contagens, caminhos relativos, presença/ausência, conflitos, ambiguidades de caixa, igualdade/diferença, tamanho e SHA-256, cobertura parcial, instabilidade e limites. Explicar que diferenças não significam automaticamente erro e que ausência só se afirma com cobertura suficiente.
- Diff: orientação A → B, linhas originais, adições/remoções, destaque intralinha, contexto, modos split/unified, navegação, cópia, BOM, codificação e quebras de linha. Explicar o que cada formato suporta: .skye na raiz e demais textos inclusive CSV, XML/ZIP/Definitions, Excel XLS/XLSX, PDF, imagens e demais binários. Não atribuir análise semântica onde há somente integridade binária.
- Definitions: nome físico vs lógico, XML original vs estrutural, histórico integral do comparador (distinto do filtro DefaultValue dos mocks), comentários e complementares, empacotamento vs conteúdo interno, sem semântica inventada para formato não comprovado.
- Exportação voluntária, evidências offline, sensibilidade dos dados, limites de SHA-256 e da ausência de snapshot atômico; reexecutar depois de ajustes manuais externos.
- Diagnóstico e solução de problemas: acessos, arquivos instáveis, links/reparse points, falhas de recursos técnicos, rede, arquitetura, limites, codificação e cobertura; diferenciar conclusivo, parcial e inconclusivo. Não orientar contorno de controles corporativos.

### Gate documental das ondas

Onda 01: registrar arquitetura, decisões, inventário de reutilização e pendências, sem anunciar protótipos como operacionais. Onda 02: atualizar contratos, regras, formatos, parâmetros, códigos e evidências junto aos motores implementados. Onda 03: entregar manual HTML, página da ferramenta e integração no catálogo, README, instalação, configuração, glossário e referências, com exemplos sintéticos reproduzíveis. Onda 04: conferir a documentação contra o HEAD candidato, executar exemplos e comandos, testar links/âncoras, navegação offline e visualização no navegador conforme os testes existentes, e reconciliar textos, estados, parâmetros/defaults, limites e recursos realmente disponíveis. A documentação é condição de liberação e aceite da Issue #4, não um trabalho opcional após homologação. Não alterar motores de mocks nem sobrescrever manuais/relatórios existentes para adequar a documentação do comparador.
