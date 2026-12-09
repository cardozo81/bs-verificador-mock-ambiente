# Guia de trabalho para agentes de IA

## Objetivo e escopo

Este repositório mantém um verificador local de configurações Skye. A tarefa padrão de um agente é entender e preservar o comportamento existente, implementar apenas o pedido explícito e manter Windows PowerShell 5.1 como runtime suportado.

Este projeto não é um lugar para:

- executar ou invocar endpoints;
- alterar definitions ZIP/XML de origem;
- automatizar uma varredura em caminhos corporativos sem pedido;
- introduzir upload, telemetria, acesso remoto ou dependências externas;
- reorganizar arquivos runtime de modo que caminhos relativos deixem de funcionar.

## Premissas

- `runtime/verificar-mock.ps1` é a entrada da aplicação e contém o fluxo de análise e geração de relatórios. A única saída HTML é a V2, cuja camada de apresentação está em `runtime/relatorio-v2.ps1` e `runtime/relatorio-v2.template.html`.
- `runtime/config.json` é necessário para execução e pode conter caminhos locais.
- O script encontra `config.json` e `relatorios/` relativamente ao próprio diretório; mantenha ambos dentro de `runtime/`.
- ZIPs e seus relatórios podem conter dados internos, caminhos absolutos e nomes de usuários.
- `README.md`, `docs/business-rules.md` e `runtime/verificar-mock.ps1` devem permanecer coerentes.
- Não existe suíte de testes automatizada ou infraestrutura de build atualmente.

## Restrições e bloqueios

- Não mover/renomear arquivos de runtime sem migrar explicitamente os paths e preservar a forma de execução existente.
- Não sobrescrever a configuração local, outputs HTML ou ZIPs originais.
- Não executar a varredura configurada por padrão; ela pode ler diretórios de trabalho reais e abrir um relatório.
- Não trocar comparação case-sensitive/case-insensitive, relações UUID, definição de root, ou sintaxe aceita sem solicitação explícita e testes de regressão.
- Não ampliar a validação de HTTPInvoker não relacionado ao atributo como se fosse uma mudança de apresentação.
- Manter strings inseridas em HTML codificadas; não interpolar XML/service sem `Get-HtmlEncoded` ou mecanismo equivalente.
- Evitar recursos PowerShell exclusivos da versão 7, módulos adicionais ou comandos que dependam de instalação.

## Fluxo de implementação recomendado

1. Classifique o pedido: documentação, filtro/UI, parsing ZIP/XML, regra de negócio, configuração ou layout.
2. Leia a seção correspondente em `docs/business-rules.md` e localize a função no script.
3. Registre a regra atual antes de alterá-la; mantenha intactas as regras adjacentes.
4. Faça uma alteração cirúrgica. Para alterar a regra do domínio, adicione casos que cubram situação válida, inválida e limite.
5. Parse com Windows PowerShell 5.1.
6. Para comportamento, crie ZIPs mínimos ou trabalhe com cópia descartável do ZIP em `%TEMP%`. Se o script interativo precisar ser automatizado, use cópia temporária do script e substitua somente o ponto de input/abertura do browser nesse teste.
7. Verifique a estrutura do HTML gerado e, para JavaScript de filtro, exercite o relatório num navegador quando disponível.
8. Confirme que nenhum arquivo de entrada/configuração/relatório preexistente foi modificado.
9. Atualize README e docs quando as regras observáveis mudarem.

## Critérios de aceite

- O escopo solicitado está implementado sem mudanças incidentais em regras de análise.
- Windows PowerShell 5.1 consegue fazer parse do script.
- A validação funcional cobre o comportamento alterado e um caso de regressão relacionado.
- Relatórios e filtros continuam seguros para valores XML/service com caracteres especiais.
- As instruções e documentos descrevem o código real.
- O resultado final lista arquivos/documentos alterados, verificações realizadas e limitações remanescentes.

## Organização documental

- `AGENTS.md`: instruções comuns aos agentes.
- `CLAUDE.md`: configuração de entrada para Claude Code.
- `.github/copilot-instructions.md`: configuração de instruções do Copilot.
- `.claude/skills/skye-mock-definition-audit/SKILL.md`: procedimento ativável para análise específica de ZIPs/definitions.
- `docs/architecture.md`: arquitetura e fluxo.
- `docs/business-rules.md`: regras derivadas da implementação.
