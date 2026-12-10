# Roteiro operacional Fase 3

Não executar atualização até a issue #2 registrar a liberação e o SHA definitivo. O script recebe esse SHA explicitamente, não presume que o HEAD remoto esteja certificado. Não executa auditorias.

## Atualização
Obtenha atualizar-central-bc-fase3.ps1 do SHA certificado e execute em PowerShell 5.1 ou 7:
~~~powershell
.\atualizar-central-bc-fase3.ps1 -CertifiedSha '<SHA certificado na issue #2>' -OpenPortal
~~~
Em caso de divergência, alterações locais ou backup inválido, interrompa e preserve os arquivos. Não use reset/clean. O backup externo possui manifesto SHA-256.

## Atalhos locais
~~~powershell
Set-Location 'C:\IA-PROJETOS\github\bs-verificador-mock-ambiente'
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
Para homologação humana, utilizar somente artefatos sintéticos do workflow certificado, conforme link e digest registrados na issue #2. Nenhuma varredura corporativa é necessária.
