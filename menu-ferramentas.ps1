[CmdletBinding()]
param([switch]$ListOnly)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$catalog=New-Object 'System.Collections.Generic.List[object]'
$catalog.Add([pscustomobject]@{Id='portal';Label='Central BC - portal e manuais';Path=(Join-Path $root 'iniciar.ps1')})
foreach($folder in @(Get-ChildItem -LiteralPath (Join-Path $root 'ferramentas') -Directory | Sort-Object Name)){
    $descriptor=Join-Path $folder.FullName 'launcher.psd1'
    if(-not (Test-Path -LiteralPath $descriptor -PathType Leaf)){continue}
    $data=Import-PowerShellDataFile -LiteralPath $descriptor
    if($data.Count -ne 2 -or $data.Label -isnot [string] -or [string]::IsNullOrWhiteSpace($data.Label) -or $data.Script -isnot [string] -or $data.Script -notmatch '^runtime/[a-zA-Z0-9._-]+\.ps1$'){throw ('Descritor inválido: '+$folder.Name)}
    $path=Join-Path $folder.FullName $data.Script
    if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw ('Inicializador ausente: '+$folder.Name)}
    $catalog.Add([pscustomobject]@{Id=$folder.Name;Label=$data.Label;Path=$path})
}
if($ListOnly){return $catalog.ToArray()}
$hostExe=(Get-Process -Id $PID).Path
do{
    Write-Host ''
    Write-Host 'Central BC - Ferramentas disponíveis' -ForegroundColor Cyan
    for($i=0;$i -lt $catalog.Count;$i++){Write-Host ('{0}. {1}' -f ($i+1),$catalog[$i].Label)}
    Write-Host '0. Sair'
    $choice=Read-Host 'Escolha uma opção'
    $n=0
    if(-not [int]::TryParse($choice,[ref]$n) -or $n -lt 0 -or $n -gt $catalog.Count){Write-Host 'Opção inválida.' -ForegroundColor Yellow;continue}
    if($n -eq 0){break}
    Push-Location -LiteralPath $root
    try{& $hostExe -NoProfile -STA -File $catalog[$n-1].Path;if($LASTEXITCODE -ne 0){Write-Host ('Código de saída: '+$LASTEXITCODE) -ForegroundColor Yellow}}
    finally{Pop-Location}
}while($true)
