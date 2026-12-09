# Testes de regressão

Execute na raiz, em Windows PowerShell 5.1:

```powershell
.\ferramentas\verificador-mock\tests\Test-Auditoria.ps1
```

Repita em PowerShell 7. O teste cria ZIPs e configurações sintéticos em diretório temporário; não lê config real, não abre navegador e remove somente seu próprio diretório temporário. Verifica parse, estados, regras de IF, erros, descoberta, resolução e equivalência do payload entre entrada nova e modo legado. A comparação direta com o commit baseline original e casos adicionais (histórico, UUIDs, DTD, injeção, UNC real, permissões, junctions, browser/teclado) ainda exigem complemento. A existência de testes não significa que foram executados.
