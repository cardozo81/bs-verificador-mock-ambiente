# Instruções para agentes

Leia docs/architecture.md, docs/business-rules.md, docs/baseline.md e docs/ai-agent-guide.md antes de modificar. Para análise Skye, consulte .claude/skills/skye-mock-definition-audit/SKILL.md.

- Trabalhe no módulo solicitado. Não altere regra do motor como efeito colateral de documentação, configuração ou UI.
- A central é local, modular e offline. O relatório primário (layout da antiga V2) é a única saída HTML de auditoria; mantenha payload seguro, contagens, filtros, códigos de saída e compatibilidade Windows PowerShell 5.1.
- Inventário de ambientes em configuracoes/ambientes.psd1, configuração particular em ferramentas/verificador-mock/runtime/config.psd1, ambos ignorados. Caminhos Windows literais; JSON somente legado. Não publique ZIPs, configurações, relatórios, capturas ou informações internas.
- Preserve runtime/verificar-mock.ps1 como entrada legada, com config e relatórios históricos locais. Não sobrescreva entradas. Não execute varredura real sem autorização.
- Motor futuro de configuração de endpoints: não implementar regras sem material e validação; manter isolado do motor de utilização.
- Adicione módulos via portal/catalogo.js, páginas HTML locais, links estáveis, glossário centralizado. Não use CDN ou servidor obrigatório.
- Teste com fixtures sintéticas, parse 5.1, regressão com baseline e navegação offline. Declare testes não executados; não confunda ausência de crítico com aderência nem análise estática com runtime.
- Atualize documentação e a issue de implementação; preserve main durante trabalho na branch estudo/portal-padroes-bc.

- Concluir as melhorias independentes e executar CI com fixtures antes de solicitar homologação real. O motor de configuração dos endpoints de mock depende de descrição/material específico futuro; não implementar regras antecipadamente.
