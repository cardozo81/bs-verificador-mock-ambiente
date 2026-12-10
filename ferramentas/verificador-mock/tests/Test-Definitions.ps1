$ErrorActionPreference='Stop'
$repo=Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
. (Join-Path $repo 'compartilhado/definitions/leitor-definition.ps1')
function Assert-Structural($condition,[string]$message){if(-not $condition){throw $message}}
$path=Join-Path ([IO.Path]::GetTempPath()) (([guid]::NewGuid().ToString())+'.zip')
try {
    $archive=[IO.Compression.ZipFile]::Open($path,[IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach($item in @(@{name='Definition_001.xml';value='<Product name="MockProduto" modelType="API"><ProductBrick uuid="a"><Unknown id="b"/></ProductBrick></Product>'},@{name='Editor/History.log';value='synthetic'})){
            $writer=New-Object IO.StreamWriter($archive.CreateEntry($item.name).Open())
            try{$writer.Write($item.value)}finally{$writer.Dispose()}
        }
    }finally{$archive.Dispose()}
    $hash=(Get-FileHash -LiteralPath $path).Hash
    $p=Read-BcDefinitionPackage -Path $path
    Assert-Structural ($p.diagnostics.status -eq 'Read') 'Read failed'
    Assert-Structural ($p.definition.name -ceq 'MockProduto') 'XML identity'
    Assert-Structural ($p.definition.modelType -ceq 'API') 'Literal type'
    Assert-Structural ($p.package.entries.Count -eq 2) 'Inventory'
    Assert-Structural (@(Get-BcDefinitionNodes -Package $p -XPath '//*[@id="b"]').Count -eq 1) 'Unknown structure'
    $bytes=Read-BcComplementaryBytes -Path $path -InternalPath 'Editor/History.log'
    Assert-Structural ([Text.Encoding]::UTF8.GetString($bytes) -ceq 'synthetic') 'Complement'
    Assert-Structural ($null -eq (Read-BcComplementaryBytes -Path $path -InternalPath 'missing')) 'Missing entry'
    $blocked=$false
    try{Read-BcComplementaryBytes -Path $path -InternalPath 'Editor/History.log' -MaxBytes 1}catch{$blocked=$true}
    Assert-Structural $blocked 'Complement limit'
    Assert-Structural ((Get-FileHash -LiteralPath $path).Hash -ceq $hash) 'Original changed'
    Write-Host 'PASS structural package'
}finally{Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue}
