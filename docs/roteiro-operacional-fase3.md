# Roteiro operacional da Central BC

## Atualização

O procedimento vigente está em [Instalação e atualização](../instalacao/index.html). Faça backup externo das configurações e dos relatórios, verifique a integridade da cópia e o estado do Git, e atualize somente a branch autorizada por fast-forward. Não descarte alterações locais nem sobrescreva configurações efetivas. Para checkout do comparador, confira o SHA liberado na Issue #4 antes de executar. A atualização não executa auditorias.

## Atalhos locais
~~~powershell
Set-Location '<caminho local do repositório>'
Invoke-Item .\index.html
Invoke-Item .\manuais\utilizacao-mocks\index.html
Invoke-Item .\manuais\configuracao-endpoints-mock\index.html
Invoke-Item .\glossario\index.html
Invoke-Item .\configuracoes\index.html
Invoke-Item .\ferramentas\verificador-mock\index.html
Invoke-Item .\configuracoes\ambientes.psd1
Invoke-Item .\ferramentas\verificador-mock\runtime\config.psd1
Invoke-Item .\ferramentas\verificador-mock\runtime\relatorios
~~~
Os arquivos de configuração e diretórios de relatórios podem ainda não existir; consulte os modelos versionados e não sobrescreva arquivos locais.

## Comandos (ambiente autorizado, substituir DEV)
~~~powershell
$run='.\ferramentas\verificador-mock\runtime\verificar-mock.ps1'
& $run
& $run -Environment DEV -Scope Utilizacao
& $run -Environment DEV -Scope Endpoints
& $run -Environment DEV -Scope Ambos -Discovery Recursiva
& $run -Environment DEV -Scope Ambos -ValidatePathsOnly
& $run -Environment DEV -Scope Ambos -NoOpen
~~~
Para testes de regressão, utilize fixtures sintéticas. Análises de fontes reais exigem autorização e checkout certificado; análise estática não substitui validação funcional.
