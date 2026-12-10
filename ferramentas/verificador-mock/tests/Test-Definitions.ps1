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

function New-StructuralFixture([object[]]$Items){
    $file=Join-Path ([IO.Path]::GetTempPath()) (([guid]::NewGuid().ToString())+'.zip')
    $a=[IO.Compression.ZipFile]::Open($file,[IO.Compression.ZipArchiveMode]::Create)
    try{
        foreach($item in $Items){
            $writer=New-Object IO.StreamWriter($a.CreateEntry($item.name).Open())
            try{$writer.Write($item.value)}finally{$writer.Dispose()}
        }
    }finally{$a.Dispose()}
    return $file
}
$cases=@(
    @{xml='<Product/>';status='Read';warnings=2},
    @{xml='<Product name="" modelType=""/>';status='Read';warnings=2},
    @{xml='<Product name="  MixedCase  " modelType="generic" extra="value"/>';status='Read';warnings=0},
    @{xml='<Other/>';status='Failed';warnings=0},
    @{xml='<Product>';status='Failed';warnings=0},
    @{xml='<!DOCTYPE Product [<!ENTITY e SYSTEM "file:///synthetic-not-present">]><Product>&e;</Product>';status='Failed';warnings=0}
)
foreach($case in $cases){
    $file=New-StructuralFixture @(@{name='Definition_1.xml';value=$case.xml})
    try{
        $p=Read-BcDefinitionPackage $file
        Assert-Structural ($p.diagnostics.status -eq $case.status) ('Unexpected status: '+$case.xml)
        Assert-Structural ($p.diagnostics.warnings.Count -eq $case.warnings) 'Identity diagnostics'
        if($case.xml -like '*MixedCase*'){
            Assert-Structural ($p.definition.name -ceq '  MixedCase  ') 'Literal identity'
            Assert-Structural (@($p.definition.metadata | Where-Object {$_.name -eq 'extra' -and $_.value -eq 'value'}).Count -eq 1) 'Unknown metadata'
        }
    }finally{Remove-Item -LiteralPath $file -Force}
}
foreach($names in @(@('nested/Definition_1.xml'),@('Definition_1.xml','definition_1.xml'),@('Definition_1.xml','Definition_2.xml'))){
    $file=New-StructuralFixture @(foreach($name in $names){@{name=$name;value='<Product name="P" modelType="api"/>'}})
    try{Assert-Structural ((Read-BcDefinitionPackage $file).diagnostics.status -eq 'Failed') 'Reject missing or ambiguous main XML'}
    finally{Remove-Item -LiteralPath $file -Force}
}
$file=New-StructuralFixture @(@{name='Definition_1.xml';value='<Product name="P" modelType="api"/>'},@{name='Editor/History.log';value='a'},@{name='editor/history.log';value='b'},@{name='../outside';value='x'},@{name='empty';value=''})
try{
    $p=Read-BcDefinitionPackage $file
    Assert-Structural ($p.diagnostics.warnings.Count -eq 2) 'Inventory diagnostics'
    foreach($internal in @('Editor/History.log','../outside')){
        $blocked=$false
        try{Read-BcComplementaryBytes $file $internal}catch{$blocked=$true}
        Assert-Structural $blocked 'Reject ambiguous or anomalous access'
    }
    $empty=Read-BcComplementaryBytes $file 'empty'
    Assert-Structural ($null -ne $empty -and $empty.Length -eq 0) 'Empty is distinct from absent'
    Assert-Structural ((Read-BcDefinitionPackage $file -MaxBytes 8).diagnostics.status -eq 'Failed') 'XML byte limit'
    Assert-Structural ((Read-BcDefinitionPackage $file -MaxCharacters 8).diagnostics.status -eq 'Failed') 'XML character limit'
}finally{Remove-Item -LiteralPath $file -Force}
$file=New-StructuralFixture @(@{name='Definition_1.xml';value='<Product name="P" modelType="api"><ProductBrick uuid="a"/></Product>'})
try{
    $clock=[Diagnostics.Stopwatch]::StartNew()
    for($i=0;$i -lt 200;$i++){Assert-Structural ((Read-BcDefinitionPackage $file).diagnostics.status -eq 'Read') 'Repeated read'}
    $clock.Stop()
    Write-Host ('STRUCTURAL PERF 200 reads ms='+$clock.ElapsedMilliseconds)
}finally{Remove-Item -LiteralPath $file -Force}
Write-Host 'PASS structural security and identity matrix'

$file=New-StructuralFixture @(@{name='Definition_1.xml';value='<Product name="P" modelType="api"><ProductBrick uuid="a"><ProductPolicyAttribute name="Mock"><DefinitionValueRelation><DefinitionValueUUID>u1</DefinitionValueUUID></DefinitionValueRelation></ProductPolicyAttribute></ProductBrick><ProductValue><UUID>u1</UUID></ProductValue><ProductValue><UUID>u1</UUID></ProductValue><Unknown id="B"/></Product>'})
try{
    $p=Read-BcDefinitionPackage $file
    $brick=Find-BcDefinitionReferences -Package $p -XPath '//ProductBrick' -AttributeName uuid -Value a
    Assert-Structural ($brick.status -eq 'Unique' -and $brick.matches[0].ParentNode.PSBase.Name -ceq 'Product') 'Identifier and hierarchy'
    $relation=Get-BcDefinitionNodes -Package $p -XPath '//DefinitionValueRelation/DefinitionValueUUID'
    $targets=Find-BcDefinitionReferences -Package $p -XPath '//ProductValue/UUID' -Value $relation.InnerText
    Assert-Structural ($targets.status -eq 'Ambiguous' -and $targets.matches.Count -eq 2) 'Ambiguous literal reference'
    Assert-Structural ((Find-BcDefinitionReferences -Package $p -XPath '//Unknown' -AttributeName id -Value b).status -eq 'Missing') 'Ordinal reference comparison'
    Assert-Structural ((Find-BcDefinitionReferences -Package $p -XPath '//Unknown' -AttributeName id -Value B).status -eq 'Unique') 'Unknown identifier'
}finally{Remove-Item -LiteralPath $file -Force}
Write-Host 'PASS structural reference queries'

$file=New-StructuralFixture @(@{name='Definition_other.xml';value='<Product name="ExactName" modelType="api" subModelType="custom" skyeEditorVersion="1" lastChanged="literal"/>'},@{name='Editor/History.log';value='<!DOCTYPE History [<!ENTITY x SYSTEM "file:///synthetic-not-present">]><History>&x;</History>'})
try{
    $hash=(Get-FileHash -LiteralPath $file).Hash
    $archive=[IO.Compression.ZipFile]::OpenRead($file)
    try{
        $p=Read-BcDefinitionPackage -Path $file -Archive $archive
        Assert-Structural ($p.diagnostics.status -eq 'Read' -and $p.definition.name -ceq 'ExactName' -and $p.definition.subModelType -ceq 'custom' -and $p.definition.skyeEditorVersion -ceq '1' -and $p.definition.lastChanged -ceq 'literal') 'Literal metadata and lazy read'
        $entry=Get-BcPackageEntry -Archive $archive -InternalPath 'Editor/History.log'
        $blocked=$false
        try{Read-BcDefinitionXmlEntry -Entry $entry | Out-Null}catch{$blocked=$true}
        Assert-Structural $blocked 'Complement XML DTD rejected only when requested'
    }finally{$archive.Dispose()}
    $exclusive=[IO.File]::Open($file,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $exclusive.Dispose()
    Assert-Structural ((Get-FileHash -LiteralPath $file).Hash -ceq $hash) 'Hash and resource release'
}finally{Remove-Item -LiteralPath $file -Force}
$file=New-StructuralFixture @(@{name='Definition_bad:entry.xml';value='<Product name="P" modelType="api"/>'})
try{Assert-Structural ((Read-BcDefinitionPackage $file).diagnostics.status -eq 'Failed') 'Reject anomalous selected entry'}
finally{Remove-Item -LiteralPath $file -Force}
Write-Host 'PASS lazy complement, metadata and resource release'

# Characterize the explicitly authorized consumer-specific legacy policy.
# The same synthetic XML crosses the homologated endpoint limit.
$file=New-StructuralFixture @(@{name='Definition_large.xml';value=('<Product name="SyntheticLarge" modelType="generic"><Unknown>'+('x'*33554432)+'</Unknown></Product>')})
try{
    $hash=(Get-FileHash -LiteralPath $file).Hash
    $bounded=Read-BcDefinitionPackage -Path $file
    Assert-Structural ($bounded.diagnostics.status -eq 'Failed') 'Endpoint XML limit preserved'
    $legacy=Read-BcDefinitionPackage -Path $file -MaxBytes 0 -MaxCharacters 0 -AllowQualifiedProduct -LegacyDiagnostics
    Assert-Structural ($legacy.diagnostics.status -eq 'Read' -and $legacy.definition.name -ceq 'SyntheticLarge') 'Legacy usage XML policy preserved'
    Assert-Structural ((Get-FileHash -LiteralPath $file).Hash -ceq $hash) 'Large package unchanged'
    $legacy=$null
}finally{Remove-Item -LiteralPath $file -Force}
Write-Host 'PASS consumer-specific XML limit compatibility'
