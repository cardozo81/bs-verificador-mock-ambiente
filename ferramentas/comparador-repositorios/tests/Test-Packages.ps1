$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
Add-Type -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
. (Join-Path $runtime 'compare-package.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
function New-FixtureZip([string]$Path,[object[]]$Entries,[int]$Day=1){
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        foreach($spec in $Entries){
            $entry=$archive.CreateEntry($spec.name,[IO.Compression.CompressionLevel]::NoCompression)
            $entry.LastWriteTime=[DateTimeOffset]::new(2024,1,$Day,0,0,0,[TimeSpan]::Zero)
            $entryStream=$entry.Open()
            try{
                [byte[]]$bytes=[Text.Encoding]::UTF8.GetBytes($spec.text)
                $entryStream.Write($bytes,0,$bytes.Length)
            }finally{$entryStream.Dispose()}
        }
    }finally{if($null -ne $archive){$archive.Dispose()}else{$stream.Dispose()}}
}
function Entry([string]$name,[string]$text){[pscustomobject]@{name=$name;text=$text}}
function Compare-Fixture([string]$name,[int]$limit=1000000){
    $ia=[CentralBC.Comparator.Discovery]::Inventory($a,100)
    $ib=[CentralBC.Comparator.Discovery]::Inventory($b,100)
    $pair=[CentralBC.Comparator.Pairing]::Plan($ia,$ib)|Where-Object {$_.Condition -ceq 'PairedFile' -and $_.A[0].RelativePath -ceq $name}
    $captured=[CentralBC.Comparator.PairCoordinator]::CaptureFile($ia,$ib,$pair,1000000)
    Assert-True ($captured.Evidence.BinaryStatus -ceq 'Different') "Fixture must differ externally: $name"
    $result=Compare-BcCapturedPackage -Captured $captured -MaxEntryBytes $limit
    return $result
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-packages-'+[guid]::NewGuid().ToString('N'))
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B'
    foreach($dir in @($a,$b)){[void][IO.Directory]::CreateDirectory($dir)}
    Assert-True ([CentralBC.Comparator.ZipIntegrity]::Crc([Text.Encoding]::ASCII.GetBytes('123456789')) -eq [uint32]3421780262) 'CRC reference vector'
    $common=@((Entry 'nested/' ''),(Entry 'nested/value.skye' 'same'),(Entry 'resource.txt' 'raw'))
    New-FixtureZip (Join-Path $a 'generic.zip') $common 1
    New-FixtureZip (Join-Path $b 'generic.zip') $common 2
    $r=Compare-Fixture 'generic.zip'
    Assert-True ($r.status -ceq 'ObservedInternalBytes' -and $r.packageCondition -ceq 'PackagingOnly' -and $r.entries.Count -eq 3) "Packaging-only: $($r.diagnostic)"
    Assert-True ($r.definitionA.status -ceq 'NotRecognized') 'Generic ZIP is not an invalid Definition'
    $xmlA='<Product name="Synthetic" modelType="api"><n xmlns="urn:a" id="one"> a </n><!--old--><![CDATA[value]]></Product>'
    $xmlB='<Product name="Synthetic" modelType="api"><n xmlns="urn:b" id="one"> b </n><!--new--><![CDATA[other]]></Product>'
    New-FixtureZip (Join-Path $a 'definition.zip') @((Entry 'Definition_Synthetic.xml' $xmlA),(Entry 'Editor/History.log' ('record 1'+[char]10+'record 2')),(Entry 'nested/inside.skye' 'one'),(Entry 'only-a.txt' 'left'))
    New-FixtureZip (Join-Path $b 'definition.zip') @((Entry 'Definition_Synthetic.xml' $xmlB),(Entry 'Editor/History.log' ('record 1'+[char]10+'record 3')),(Entry 'nested/inside.skye' 'two'),(Entry 'only-b.txt' 'right'))
    $r=Compare-Fixture 'definition.zip'
    Assert-True ($r.status -ceq 'ObservedInternalBytes' -and $r.packageCondition -ceq 'InternalContentDifferent') "Definition comparison: $($r.diagnostic)"
    Assert-True ($r.definitionA.status -ceq 'Recognized' -and $r.definitionA.metadata.name -ceq 'Synthetic') 'Shared reader metadata'
    Assert-True ($r.xmlStructure.status -ceq 'Different') 'Structural difference'
    Assert-True (@($r.entries|Where-Object {$_.path -ceq 'Editor/History.log' -and $_.role -ceq 'HistoryRaw' -and $_.textStatus -ceq 'Different'}).Count -eq 1) 'Full raw history diff'
    Assert-True (@($r.entries|Where-Object {$_.path -ceq 'nested/inside.skye' -and $_.textStatus -ceq 'Different'}).Count -eq 1) 'Internal skye diff'
    Assert-True (@($r.entries|Where-Object {$_.condition -ceq 'OnlyA'}).Count -eq 1 -and @($r.entries|Where-Object {$_.condition -ceq 'OnlyB'}).Count -eq 1) 'Complete internal coverage'
    $r=Compare-Fixture 'definition.zip' 5
    Assert-True ($r.status -ceq 'Inconclusive' -and $r.packageCondition -ceq 'NotEstablished') 'Expansion bound'
    foreach($case in @('duplicate','traversal','case','conflict')){
        $bad=switch($case){
            'duplicate' {@((Entry 'x.txt' 'one'),(Entry 'x.txt' 'two'))}
            'traversal' {@((Entry '../escape.txt' 'no'))}
            'case' {@((Entry 'Foo/a.txt' 'one'),(Entry 'foo/b.txt' 'two'))}
            'conflict' {@((Entry 'folder' 'one'),(Entry 'folder/b.txt' 'two'))}
        }
        New-FixtureZip (Join-Path $a ($case+'.zip')) $common
        New-FixtureZip (Join-Path $b ($case+'.zip')) $bad
        $r=Compare-Fixture ($case+'.zip')
        Assert-True ($r.status -ceq 'Inconclusive' -and $r.packageCondition -ceq 'NotEstablished' -and $r.entries.Count -eq 0) "Reject $case"
    }
    New-FixtureZip (Join-Path $a 'crc.zip') @((Entry 'x.txt' 'hello')) 1
    New-FixtureZip (Join-Path $b 'crc.zip') @((Entry 'x.txt' 'hello')) 2
    # Corrupt declared CRC in both directory headers; native decompression alone
    # must not certify the member. No need to know the compressed byte offset.
    $path=Join-Path $b 'crc.zip'
    $bytes=[IO.File]::ReadAllBytes($path)
    for($i=0;$i -le $bytes.Length-46;$i++){
        if($bytes[$i] -eq 80 -and $bytes[$i+1] -eq 75 -and $bytes[$i+2] -eq 1 -and $bytes[$i+3] -eq 2){
            $bytes[$i+16]=$bytes[$i+16] -bxor 1;break
        }
    }
    $bytes[14]=$bytes[14] -bxor 1
    [IO.File]::WriteAllBytes($path,$bytes)
    $r=Compare-Fixture 'crc.zip'
    Assert-True ($r.status -ceq 'Inconclusive' -and $r.packageCondition -ceq 'NotEstablished') 'Reject corrupted CRC'
    New-FixtureZip (Join-Path $a 'dtd.zip') @((Entry 'Definition_X.xml' '<Product name="A" modelType="api"/>'))
    New-FixtureZip (Join-Path $b 'dtd.zip') @((Entry 'Definition_X.xml' '<!DOCTYPE Product [<!ENTITY x "x">]><Product name="A" modelType="api">&x;</Product>'))
    $r=Compare-Fixture 'dtd.zip'
    Assert-True ($r.status -ceq 'Partial' -and $r.definitionB.status -ceq 'Inconclusive' -and $r.packageCondition -ceq 'InternalContentDifferent') 'DTD blocked, verified binary evidence retained'
    Write-Host 'PASS package evidence, shared Definition reader, original text and hostile fixtures'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
