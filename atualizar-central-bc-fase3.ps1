[CmdletBinding()]
param(
    [string]$Repository='C:\IA-PROJETOS\github\bs-verificador-mock-ambiente',
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{40}$')][string]$CertifiedSha,
    [switch]$OpenPortal
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$branch='estudo/interpretacao-estrutural-definitions'
$null=Get-Command git -ErrorAction Stop
function Invoke-Git {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$Arguments)
    $output=@(& git -C $Repository @Arguments)
    if($LASTEXITCODE -ne 0){throw ('Git failed: '+($Arguments -join ' '))}
    $output
}
$Repository=[IO.Path]::GetFullPath($Repository).TrimEnd([char]92,[char]47)
$top=(Invoke-Git rev-parse --show-toplevel | Select-Object -First 1)
if([IO.Path]::GetFullPath($top).TrimEnd([char]92,[char]47) -ine $Repository){throw 'Unexpected repository root.'}
$origin=(Invoke-Git config --get remote.origin.url | Select-Object -First 1)
if($origin -notmatch '^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)cardozo81/bs-verificador-mock-ambiente(\.git)?$'){throw 'Unexpected origin.'}
$current=Invoke-Git branch --show-current
Write-Host ('Current branch: '+$current)
$dirty=@(Invoke-Git status --porcelain --untracked-files=all)
$backup=Join-Path $env:USERPROFILE ('bc-backup-fase3-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N'))
$backup=[IO.Path]::GetFullPath($backup)
if($backup.StartsWith(($Repository+[IO.Path]::DirectorySeparatorChar),[StringComparison]::OrdinalIgnoreCase)){throw 'Backup must be outside repository.'}
New-Item -ItemType Directory -Path $backup | Out-Null
$preserve=@('runtime\config.json','runtime\relatorios','configuracoes\ambientes.psd1','ferramentas\verificador-mock\runtime\config.psd1','ferramentas\verificador-mock\runtime\relatorios')
function Get-BackupManifest([string]$Root,[string]$Relative){
    $source=Join-Path $Root $Relative
    if(-not (Test-Path -LiteralPath $source)){return}
    $item=Get-Item -LiteralPath $source -Force
    if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Reparse point in backup source.'}
    if($item.PSIsContainer){
        foreach($child in Get-ChildItem -LiteralPath $source -Force){Get-BackupManifest $Root (Join-Path $Relative $child.Name)}
    }else{
        [pscustomobject]@{path=$Relative;sha256=(Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash}
    }
}
$manifest=@(foreach($relative in $preserve){Get-BackupManifest $Repository $relative})
foreach($relative in $preserve){
    $source=Join-Path $Repository $relative
    if(Test-Path -LiteralPath $source){
        $destination=Join-Path $backup $relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath $source -Destination $destination -Recurse -Force
    }
}
foreach($entry in $manifest){
    if((Get-FileHash -LiteralPath (Join-Path $backup $entry.path) -Algorithm SHA256).Hash -cne $entry.sha256){throw 'Backup verification failed.'}
}
ConvertTo-Json -InputObject $manifest -Depth 4 | Set-Content -LiteralPath (Join-Path $backup 'manifest.json') -Encoding UTF8
Write-Host ('Verified backup: '+$backup)
if($dirty.Count){$dirty | Write-Host;throw 'Local changes detected. No checkout or update performed.'}
Invoke-Git fetch origin
$remoteRef='refs/remotes/origin/'+$branch
$remoteSha=Invoke-Git rev-parse $remoteRef
if($remoteSha -ine $CertifiedSha){throw 'Remote HEAD differs from certified SHA.'}
$localRef='refs/heads/'+$branch
& git -C $Repository show-ref --verify --quiet $localRef
$exists=$LASTEXITCODE -eq 0
if($exists){
    & git -C $Repository merge-base --is-ancestor $localRef $remoteRef
    if($LASTEXITCODE -ne 0){throw 'Local target branch diverges from certified remote.'}
    Invoke-Git switch --no-overwrite-ignore $branch
    Invoke-Git merge --ff-only --no-overwrite-ignore $remoteRef
}else{
    Invoke-Git switch --no-overwrite-ignore --track ('origin/'+$branch)
}
if((Invoke-Git rev-parse HEAD) -ine $CertifiedSha){throw 'Final SHA mismatch.'}
foreach($entry in $manifest){
    $destination=Join-Path $Repository $entry.path
    if(-not (Test-Path -LiteralPath $destination)){
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $backup $entry.path) -Destination $destination
    }
    if((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -cne $entry.sha256){throw ('Local file differs; backup retained: '+$entry.path)}
}
Write-Host ('Certified SHA: '+$CertifiedSha)
if($OpenPortal){Start-Process -FilePath (Join-Path $Repository 'index.html')}
