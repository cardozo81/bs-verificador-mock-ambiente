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

Selecionar A e B da fixture. Escolher armazenamento temporário, usando Output, ou RAM. Resultado esperado: 11 registros, 1 igual, 7 diferentes, 1 somente A, 1 somente B e 1 diretório comum vazio. PDF, XLSX e WebP são bytes sintéticos, não documentos ou imagens válidos.

Verificar root.skye em Split/Unified, CRLF/LF e cópia da coluna escolhida; data.csv sem normalização; data.xml na aba Estrutura XML com comentários old/new; generic.zip com nested/inside.skye; filtros, árvore e hashes. No Split, somente pares reciprocamente alinhados pelo motor ocupam a mesma linha; blocos não alinhados permanecem separados. Exportar para Output, abrir HTML offline extraído fora de A/B e conferir SHA-256 do ZIP e manifesto. Fechar sessão; verificar ausência de gravação em A/B e descarte normal do workspace.

## Testes negativos e evidência

- Cancelar nova comparação e conferir preservação da sessão anterior.
- Em cópia exclusivamente sintética, alterar um arquivo para codificação inválida e verificar diagnóstico parcial, aviso e exportação bloqueada.
- Selecionar A como destino de exportação: rejeição, sem gravação.
- Validar teclado, contraste, legibilidade, dimensões da janela e navegação em resolução real.
- Registrar HEAD, CI, Windows/PowerShell, hardware, cenário, esperado, observado e evidência visual sem dados internos.
- Remover manualmente apenas a pasta root sintética gerada, após fechar o comparador e confirmar o caminho. Não excluir A/B reais.

## Capacidade e aceite

Executar Reference separadamente em hardware identificado (16 GB e NVMe como referência), com espaço disponível:

    powershell.exe -NoProfile -File .\ferramentas\comparador-repositorios\tests\Measure-RepositoryComparison.ps1 -Profile Reference -Storage Both -Repetitions 3

Não confundir Smoke com Reference; incluir exportação somente com -IncludeExport e capacidade suficiente. Registrar latências, memória, disco e limitações. Aprovação visual, formatos proprietários representativos e segurança adversarial continuam critérios de aceite. Não integrar em main nem encerrar Issue #4 sem aprovação explícita.
