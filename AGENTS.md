# Instruções para agentes

Este arquivo contém as instruções compartilhadas para agentes que trabalham neste projeto. Leia-o antes de alterar código ou configuração.

## Contexto obrigatório

- Leia `docs/architecture.md` para entender os componentes, o fluxo e os limites do sistema.
- Leia `docs/business-rules.md` antes de alterar qualquer regra de análise.
- Leia `docs/ai-agent-guide.md` para escopo, restrições, validação e fluxo de implementação.
- Para tarefas de análise de definitions Skye ou HTTPInvokers, siga também `.claude/skills/skye-mock-definition-audit/SKILL.md`.

## Invariantes de segurança e compatibilidade

- Os arquivos de runtime ficam em `runtime/`. Não os mova individualmente: o programa localiza `config.json` e `relatorios/` relativamente ao script.
- Não altere `runtime/config.json` nem os relatórios existentes para fazer testes. Trate caminhos, usuários e dados de relatórios como informação local.
- Não altere regras de identificação de atributos, bricks ou relacionamentos de HTTPInvoker em uma tarefa de apresentação/documentação. Se uma solicitação exigir mudança nessas regras, faça uma alteração separada, pequena e com regressões focadas.
- Preserve Windows PowerShell 5.1: evite sintaxe exclusiva do PowerShell 7 e dependências externas.
- A V2 é a única saída HTML suportada; não reintroduza renderizadores paralelos. O script é a fonte de verdade para o comportamento. Documente o comportamento real e indique divergências conhecidas em vez de afirmar comportamentos desejados como se já existissem.
- Não use os relatórios gerados como entrada do analisador nem os edite manualmente.

## Fluxo de implementação

1. Identifique se a solicitação afeta documentação, apresentação HTML, configuração ou lógica de análise.
2. Leia as funções e call sites relacionados; não reescreva o analisador inteiro para uma mudança localizada.
3. Faça a menor alteração coerente e mantenha o formato de saída e os caminhos existentes.
4. Valide o parse no Windows PowerShell 5.1. Para mudanças funcionais, use ZIPs de fixture ou cópias temporárias e valide o relatório produzido.
5. Não execute a configuração de produção por padrão: ela pode analisar diretórios corporativos e abrir relatórios reais.
6. Revise as diferenças e informe claramente o que foi verificado e o que permaneceu como limitação.

## Ferramentas e testes

- Não há suíte automatizada de testes nem gerenciador de dependências no projeto no momento.
- Teste mínimo de sintaxe:

  ```powershell
  $tokens = $null
  $errors = $null
  [System.Management.Automation.Language.Parser]::ParseFile(
      (Resolve-Path .\runtime\verificar-mock.ps1),
      [ref]$tokens,
      [ref]$errors
  ) | Out-Null
  if ($errors.Count -gt 0) {
      $errors
      throw 'Falha de parse do PowerShell.'
  }
  ```

- Para comportamento, gere ZIPs mínimos em diretório temporário ou use cópias locais controladas. Não sobrescreva a configuração real.
