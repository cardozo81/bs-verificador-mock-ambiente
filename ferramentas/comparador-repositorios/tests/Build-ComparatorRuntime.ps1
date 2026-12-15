# Engineering-only build into an explicitly supplied, empty owned directory.
# Never call after selecting A/B. No automatic installation or release publishing.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Directory)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $PSScriptRoot '../../../compartilhado/recursos-tecnicos/gerenciador.ps1')
. (Join-Path $runtime 'verified-runtime.ps1')
$target=Get-BcResourcePathObservation $Directory
if($target.status -cne 'Observed' -or -not $target.item.PSIsContainer -or
   @(Get-ChildItem -LiteralPath $target.item.FullName -Force).Count -ne 0){throw 'Existing empty local build directory required.'}
$files=@(Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File|Sort-Object Name)
if($files.Count -eq 0){throw 'Trusted sources missing.'}
$sources=@(foreach($file in $files){
    [pscustomobject]@{name=$file.Name;sha256=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()}
})
$scripts=@(foreach($script in @(Get-BcRuntimeScriptInventory)){
    [pscustomobject]@{path=$script.path;sha256=(Get-FileHash -LiteralPath $script.fullName -Algorithm SHA256).Hash.ToLowerInvariant()}
})
$dll=Join-Path $target.item.FullName 'comparator.dll'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @($files.FullName) -OutputAssembly $dll -ErrorAction Stop
foreach($source in $sources){
    if((Get-FileHash -LiteralPath (Join-Path $runtime $source.name) -Algorithm SHA256).Hash.ToLowerInvariant() -cne $source.sha256){throw 'Source changed during build.'}
}
foreach($script in @(Get-BcRuntimeScriptInventory)){
    $entry=@($scripts|Where-Object {$_.path -ceq $script.path})
    if($entry.Count -ne 1 -or (Get-FileHash -LiteralPath $script.fullName -Algorithm SHA256).Hash.ToLowerInvariant() -cne $entry[0].sha256){throw 'Script changed during build.'}
}
$manifest=[ordered]@{schemaVersion=2;toolId='comparador-repositorios';hostVersion=$PSVersionTable.PSVersion.ToString();
    edition=$PSVersionTable.PSEdition;architecture=$env:PROCESSOR_ARCHITECTURE;assembly='comparator.dll';
    size=([IO.FileInfo]::new($dll)).Length;sha256=(Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash.ToLowerInvariant();sources=$sources;scripts=$scripts}
$manifestPath=Join-Path $target.item.FullName 'runtime-manifest.json'
$bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes((ConvertTo-Json -InputObject $manifest -Depth 6 -Compress))
$stream=[IO.File]::Open($manifestPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
[pscustomobject]@{manifestPath=$manifestPath;manifestSha256=(Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant();assemblySha256=$manifest.sha256}
