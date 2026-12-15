# Shared module-specific preflight, based on the existing GRT.
. (Join-Path $PSScriptRoot '../../../compartilhado/recursos-tecnicos/gerenciador.ps1')
function Get-BcComparatorResourcePreflight {
    param([string]$ProjectDirectory=([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))),
          [string]$ProcessArchitecture=$env:PROCESSOR_ARCHITECTURE)
    $arch=switch -CaseSensitive ($ProcessArchitecture){'AMD64'{'x64'} 'ARM64'{'arm64'} 'x86'{'x86'} default{throw 'Unsupported process architecture.'}}
    Write-Progress -Id 3 -Activity 'Verificando recursos técnicos' -Status 'Manifesto local do comparador' -PercentComplete -1
    try{Get-BcResourcePlan -ProjectDirectory $ProjectDirectory -ToolId comparador-repositorios -Architecture $arch}
    finally{Write-Progress -Id 3 -Activity 'Verificando recursos técnicos' -Completed}
}
