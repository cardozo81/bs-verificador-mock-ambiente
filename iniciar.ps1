[CmdletBinding()]
param([switch]$Comparador)
if($Comparador){
    $launcher=Join-Path $PSScriptRoot 'ferramentas/comparador-repositorios/runtime/iniciar-comparador.ps1'
    $hostExe=(Get-Process -Id $PID).Path
    & $hostExe -NoProfile -STA -File $launcher
    return
}
Start-Process -FilePath (Join-Path $PSScriptRoot 'index.html')
