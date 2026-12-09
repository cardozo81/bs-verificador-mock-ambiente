[CmdletBinding()]
param()
$root = Split-Path -Parent $PSScriptRoot
& (Join-Path $root 'ferramentas\verificador-mock\runtime\verificar-mock.ps1') -Legacy
exit $LASTEXITCODE
