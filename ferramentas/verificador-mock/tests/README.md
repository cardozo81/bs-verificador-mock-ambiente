# Testes de regressão

Execute na raiz, em Windows PowerShell 5.1:

```powershell
.\ferramentas\verificador-mock\tests\Test-Auditoria.ps1
```

Repita em PowerShell 7. O teste cria ZIPs e configurações sintéticos em diretório temporário; não lê config real, não abre navegador e remove somente seu próprio diretório temporário. Verifica parse, estados, regras de IF, erros, descoberta, resolução e equivalência do payload entre entrada nova e modo legado. A comparação direta com o commit baseline original e casos adicionais (histórico, UUIDs, DTD, injeção, UNC real, permissões, junctions, browser/teclado) ainda exigem complemento. A existência de testes não significa que foram executados.

## Regressão expandida

A suíte compara resultados com as funções extraídas por AST do commit original f088e188, exigindo que ele esteja disponível no histórico Git local (clone normal ou fetch completo). Cobre UUID, histórico, DTD, injeção e migrador PSD1. O job browser gera uma V2 sintética e usa Playwright apenas como dependência de teste da CI, com Edge instalado no runner. O portal e a auditoria não precisam de Node/npm nem internet. Consulte o resultado do workflow para confirmar execução; não confundir testes implementados com homologação do BC.
