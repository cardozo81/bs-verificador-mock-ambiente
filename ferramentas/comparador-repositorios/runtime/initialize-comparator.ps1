# Preparation/development only: compile trusted code BEFORE source selection.
# The compiler/host may write temporary files. Never invoke during scanning.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
if([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT){throw 'Windows required.'}
if('CentralBC.Comparator.IndexedEvidenceStore' -as [type]){throw 'Types already loaded. Use a fresh PowerShell process for a different version.'}
$files=@((Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cs' -File|Sort-Object Name).FullName)
if($files.Count -eq 0){throw 'Trusted runtime source not found.'}
Write-Progress -Id 8 -Activity 'Preparing comparator runtime' -Status 'Compiling local trusted source before repository selection' -PercentComplete -1
try{Add-Type -Path $files -ErrorAction Stop}
finally{Write-Progress -Id 8 -Activity 'Preparing comparator runtime' -Completed}
[pscustomobject]@{status='PreparedExperimental';runtimeFiles=$files.Count;hostVersion=$PSVersionTable.PSVersion.ToString();publishable=$false}
