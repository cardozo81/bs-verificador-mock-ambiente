# Roteiro da primeira homologação prática — candidato RC1

Preparação, não autorização de uso corporativo. Só iniciar com gate verde no HEAD exato e liberação explícita. Não selecionar diretórios reais até a liberação. Não executar pull, build ou provisionamento dentro das fontes.

## Preparação e teste sintético

Da raiz da cópia confiável da branch feat/comparador-repositorios, em Windows:

    git status --short
    git fetch origin
    git switch feat/comparador-repositorios
    git pull --ff-only origin feat/comparador-repositorios
    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\New-HomologationFixture.ps1

Não descartar alterações locais para forçar a troca de branch. Anotar os caminhos A, B, workspace e root retornados. O gerador cria pasta temporária nova, sem receber caminhos de repositórios. A pasta Output é irmã de A/B.

    powershell.exe -NoProfile -STA -File .\iniciar.ps1 -Comparador

Selecionar A e B da fixture. Escolher armazenamento temporário, usando Output, ou RAM. Resultado esperado: 22 registros, 1 igual, 18 diferentes, 1 somente A, 1 somente B e 1 diretório comum vazio. PDF, XLS, XLSX e sample.webp contêm bytes de teste de classificação, não formatos válidos. Os seis pares valid.png, valid.jpg, valid.gif, valid.webp, valid.ico e valid.avif são imagens codificadas sintéticas de 16 × 16; comparar tamanho e SHA-256, sem decodificação ou avaliação de pixels. Os pares valid.pdf (uma página) e valid.xlsx (uma planilha, A1 = 1/2) são documentos sintéticos estruturados; conferir apenas hashes e tamanho. sample.xls ainda é uma fixture de classificação, não uma planilha XLS válida.

Verificar root.skye em Lado a lado (Split)/Unificado (Unified), CRLF/LF e cópia da coluna escolhida; data.csv sem normalização; data.xml na aba Estrutura XML com comentários old/new; generic.zip com nested/inside.skye; definition.zip com nome lógico Synthetic, XML, comentário e histórico NewStr one/two; icon.svg com diferença textual e estrutural; filtros, árvore e hashes. No Split, somente pares reciprocamente alinhados pelo motor ocupam a mesma linha; blocos não alinhados permanecem separados. Exportar para Output, abrir HTML offline extraído fora de A/B e conferir SHA-256 do ZIP e manifesto. Registrar o caminho, o ID de sessão e o SHA-256 externo apresentados na janela. Conferir o pacote em outro processo, sem acesso às fontes, substituindo os três valores pelo registro confiável da exportação:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\runtime\verificar-pacote-comparacao.ps1 -Path 'C:\destino\comparacao-EXEMPLO.zip' -SessionId '<id de 32 caracteres>' -ExpectedSha256 '<hash de 64 caracteres>'

Esperado: JSON com code=0, status=VerifiedExperimental, records=22 e SHA-256 coincidente. Hash/ID incorreto deve resultar em code=1. O HTML exportado agrupa os mesmos pares alinhados do Split WPF, inclusive com paginação mínima; Unified mantém todas as linhas originais. Fechar sessão; verificar ausência de gravação em A/B e descarte normal do workspace.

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

## Capacidade e aceite

Executar Reference separadamente em hardware identificado (16 GB e NVMe como referência), com espaço disponível:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Reference -Storage Both -Repetitions 3

Reference hospedado já foi concluído na CI 49557791533 (12.300 arquivos por execução, seis combinações); consulte a arquitetura para números por etapa e ressalvas. O script atualizado mostra cenário/amostra no console, confirma descarte do backing e mede projeção/navegação de texto moderado em ensaio separado. Reference também pode ser disparado no GitHub Actions por workflow_dispatch ou commit explicitamente marcado [reference-benchmark], em job separado após precision. Hardware hospedado não equivale ao alvo, uma repetição por combinação não certifica p95. Não confundir Smoke com Reference; incluir exportação somente com -IncludeExport e capacidade suficiente. Registrar latências, memória, disco e limitações. Aprovação visual, formatos proprietários representativos e segurança adversarial continuam critérios de aceite. Não integrar em main nem encerrar Issue #4 sem aprovação explícita.
