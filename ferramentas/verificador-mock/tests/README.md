# Testes de regressão e homologação técnica

Execute a partir da raiz em Windows PowerShell 5.1 e PowerShell 7:

```powershell
.\ferramentas\verificador-mock\tests\Test-Auditoria.ps1
```

O teste cria ZIPs e configurações sintéticos em diretório temporário; não lê config real, não abre navegador e remove somente seu próprio diretório temporário. Precisa do commit baseline f088e188 no histórico Git local (clone normal ou fetch completo).

Cobertura: parse, estados, IF, erros, histórico, UUIDs, DTD, injeção, paths absolutos/relativos, UNC sintático, reparse points (junction local), descoberta, overrides, motor isolado, migração segura PSD1 e comparação direta com funções do baseline. Confere payloads equivalentes legado/novo e geração de um único HTML de auditoria.

O job browser gera um relatório sintético e usa Playwright apenas como dependência de teste da CI, com Edge instalado no runner. Cobre navegação file://, filtros, links de ajuda, glossário, hover/foco/Escape/toque e viewport móvel. O portal e a auditoria não precisam de Node/npm nem internet. Consulte o run associado ao commit efetivamente utilizado.

Pendências de homologação: UNC real e permissões corporativas, abertura automática no ambiente do operador, revisão visual humana, validação funcional no BC e política organizacional. Os testes sintéticos não certificam esses pontos.
