# Preparation/development only: compile trusted code BEFORE source selection.
# The compiler/host may write temporary files. Never invoke during scanning.
[CmdletBinding()]
param([string]$RuntimeManifest,[string]$ExpectedManifestSha256)
$ErrorActionPreference='Stop'
if([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT){throw 'Windows required.'}
if('CentralBC.Comparator.IndexedEvidenceStore' -as [type]){throw 'Types already loaded. Use a fresh PowerShell process for a different version.'}
. (Join-Path $PSScriptRoot 'resource-preflight.ps1')
$resources=Get-BcComparatorResourcePreflight
if($resources.status -cne 'NoDependencies'){throw ('Comparator resource preflight blocked: '+$resources.status)}
if($PSBoundParameters.ContainsKey('RuntimeManifest') -or $PSBoundParameters.ContainsKey('ExpectedManifestSha256')){
    if([string]::IsNullOrWhiteSpace($RuntimeManifest) -or [string]::IsNullOrWhiteSpace($ExpectedManifestSha256)){throw 'Both trusted manifest path and expected hash are required.'}
    . (Join-Path $PSScriptRoot 'verified-runtime.ps1')
    Write-Progress -Id 8 -Activity 'Preparing comparator runtime' -Status 'Verifying pinned manifest, assembly and functional probe' -PercentComplete -1
    try{Import-BcVerifiedComparatorRuntime -ManifestPath $RuntimeManifest -ExpectedManifestSha256 $ExpectedManifestSha256}
    finally{Write-Progress -Id 8 -Activity 'Preparing comparator runtime' -Completed}
    return
}
$files=@((Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cs' -File|Sort-Object Name).FullName)
if($files.Count -eq 0){throw 'Trusted runtime source not found.'}
Write-Progress -Id 8 -Activity 'Preparing comparator runtime' -Status 'Compiling local trusted source before repository selection' -PercentComplete -1
. (Join-Path $PSScriptRoot 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
try{Add-Type @compilerOptions -Path $files -ErrorAction Stop}
finally{Write-Progress -Id 8 -Activity 'Preparing comparator runtime' -Completed}
[pscustomobject]@{status='PreparedExperimental';runtimeFiles=$files.Count;hostVersion=$PSVersionTable.PSVersion.ToString();publishable=$false}
