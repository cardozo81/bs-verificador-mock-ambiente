$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$repo=Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$script=Join-Path $repo 'atualizar-central-bc-fase3.ps1'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($script,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Updater parse failure.'}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-update-test-'+[guid]::NewGuid().ToString('N'))
$oldProfile=$env:USERPROFILE
$oldConfig=$env:GIT_CONFIG_COUNT
$oldKey=$env:GIT_CONFIG_KEY_0
$oldValue=$env:GIT_CONFIG_VALUE_0
$origin='https://github.com/cardozo81/bs-verificador-mock-ambiente.git'
$branch='estudo/interpretacao-estrutural-definitions'
function G([string]$dir,[Parameter(ValueFromRemainingArguments=$true)][string[]]$args2){
    $out=@(& git -C $dir @args2)
    if($LASTEXITCODE -ne 0){throw ('Fixture Git failed: '+($args2 -join ' '))}
    $out
}
function Assert-Update($condition,[string]$message){if(-not $condition){throw $message}}
function Assert-Blocked([scriptblock]$action,[string]$message){
    $blocked=$false
    try{& $action | Out-Null}catch{$blocked=$true}
    Assert-Update $blocked $message
}
try{
    New-Item -ItemType Directory -Path $root | Out-Null
    $env:USERPROFILE=Join-Path $root 'profile'
    New-Item -ItemType Directory -Path $env:USERPROFILE | Out-Null
    $remote=Join-Path $root 'remote.git'
    $seed=Join-Path $root 'seed'
    $local=Join-Path $root 'local'
    G $root init --bare $remote | Out-Null
    G $root init $seed | Out-Null
    G $seed config user.email 'synthetic@example.invalid'
    G $seed config user.name 'Synthetic'
    G $seed switch -c main | Out-Null
    [IO.File]::WriteAllText((Join-Path $seed 'index.html'),'<html>synthetic</html>')
    [IO.File]::WriteAllText((Join-Path $seed '.gitignore'),"configuracoes/ambientes.psd1"+[Environment]::NewLine+"runtime/relatorios/")
    G $seed add .
    G $seed commit -m 'synthetic base' | Out-Null
    G $seed remote add origin $remote
    G $seed push origin main | Out-Null
    G $seed switch -c $branch | Out-Null
    [IO.File]::WriteAllText((Join-Path $seed 'index.html'),'<html>certified synthetic</html>')
    G $seed add .
    G $seed commit -m 'synthetic target' | Out-Null
    G $seed push origin $branch | Out-Null
    $sha=G $seed rev-parse HEAD
    G $root clone --branch main $remote $local | Out-Null
    # Use Git URL rewrite only in this disposable process; all traffic stays local.
    G $local remote set-url origin $origin
    $env:GIT_CONFIG_COUNT='1'
    $env:GIT_CONFIG_KEY_0='url.'+$remote.Replace('\','/')+'.insteadOf'
    $env:GIT_CONFIG_VALUE_0=$origin
    # get-url expands insteadOf; updater verifies raw configured origin instead.
    New-Item -ItemType Directory -Path (Join-Path $local 'configuracoes'),(Join-Path $local 'runtime/relatorios') -Force | Out-Null
    $config=Join-Path $local 'configuracoes/ambientes.psd1'
    $report=Join-Path $local 'runtime/relatorios/synthetic.html'
    [IO.File]::WriteAllText($config,'@{}')
    [IO.File]::WriteAllText($report,'synthetic report')
    $configHash=(Get-FileHash -LiteralPath $config).Hash
    $reportHash=(Get-FileHash -LiteralPath $report).Hash
    [IO.File]::WriteAllText((Join-Path $local 'dirty.txt'),'synthetic')
    Assert-Blocked {& $script -Repository $local -CertifiedSha $sha} 'Dirty worktree must block'
    Assert-Update ((G $local branch --show-current) -eq 'main') 'Dirty branch unchanged'
    Remove-Item -LiteralPath (Join-Path $local 'dirty.txt')
    Assert-Blocked {& $script -Repository $local -CertifiedSha ('0'*40)} 'Uncertified target must block'
    Assert-Update ((G $local branch --show-current) -eq 'main') 'Uncertified branch unchanged'
    & $script -Repository $local -CertifiedSha $sha
    Assert-Update ((G $local rev-parse HEAD) -eq $sha) 'Tracking checkout'
    Assert-Update ((Get-FileHash -LiteralPath $config).Hash -eq $configHash) 'Configuration preserved'
    Assert-Update ((Get-FileHash -LiteralPath $report).Hash -eq $reportHash) 'Report preserved'
    $backups=@(Get-ChildItem -LiteralPath $env:USERPROFILE -Directory)
    Assert-Update ($backups.Count -ge 3) 'External backups created'
    foreach($backup in $backups){
        Assert-Update (Test-Path -LiteralPath (Join-Path $backup.FullName 'manifest.json')) 'Manifest exists'
    }
    & $script -Repository $local -CertifiedSha $sha
    Assert-Update ((G $local rev-parse HEAD) -eq $sha) 'Idempotent update'
    Write-Host 'PASS updater synthetic local Git, backup, dirty and SHA gates'
}finally{
    $env:USERPROFILE=$oldProfile
    $env:GIT_CONFIG_COUNT=$oldConfig
    $env:GIT_CONFIG_KEY_0=$oldKey
    $env:GIT_CONFIG_VALUE_0=$oldValue
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
