# Fresh synthetic data only; no input repository paths, no overwrite.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-homologacao-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $root){throw 'Synthetic destination already exists.'}
[void][IO.Directory]::CreateDirectory($root)
$a=Join-Path $root 'A';$b=Join-Path $root 'B';$output=Join-Path $root 'Output'
$utf8=[Text.UTF8Encoding]::new($false,$true)
function Write-FixtureText([string]$Path,[string]$Value){
    $bytes=$utf8.GetBytes($Value)
    $file=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$file.Write($bytes,0,$bytes.Length)}finally{$file.Dispose()}
}
function Write-FixtureZip([string]$Path,[string]$Value,[switch]$Definition){
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        $members=[ordered]@{'nested/inside.skye'=$Value}
        if($Definition){
            $members['Definition_Synthetic.xml']='<Product name="Synthetic" modelType="api"><Item value="'+$Value+'"/><!--'+$Value+'--></Product>'
            $members['Editor/History.log']='<History><Entry Prop="DefaultValue" User="synthetic" Timestamp="2024-01-01T10:00:00Z" NewStr="'+$Value+'"><Node Name="Control" Type="Attribute"><Parent Name="Synthetic"/></Node></Entry></History>'
        }
        foreach($name in $members.Keys){
            $entry=$archive.CreateEntry($name,[IO.Compression.CompressionLevel]::NoCompression)
            $entry.LastWriteTime=[DateTimeOffset]::new(2024,1,1,0,0,0,[TimeSpan]::Zero)
            $bytes=$utf8.GetBytes($members[$name]);$member=$entry.Open()
            try{$member.Write($bytes,0,$bytes.Length)}finally{$member.Dispose()}
        }
    }finally{if($archive){$archive.Dispose()}else{$stream.Dispose()}}
}
try{
    foreach($dir in @($a,$b,$output,(Join-Path $a 'empty'),(Join-Path $b 'empty'))){[void][IO.Directory]::CreateDirectory($dir)}
    Write-FixtureText (Join-Path $a 'same.txt') 'same'
    Write-FixtureText (Join-Path $b 'same.txt') 'same'
    Write-FixtureText (Join-Path $a 'root.skye') ('before'+[char]13+[char]10)
    Write-FixtureText (Join-Path $b 'root.skye') ('after'+[char]10)
    Write-FixtureText (Join-Path $a 'data.csv') ('id,value'+[char]10+'1,A')
    Write-FixtureText (Join-Path $b 'data.csv') ('id,value'+[char]10+'1,B')
    Write-FixtureText (Join-Path $a 'data.xml') '<root id="A"><!--old--></root>'
    Write-FixtureText (Join-Path $b 'data.xml') '<root id="B"><!--new--></root>'
    foreach($name in @('sample.pdf','sample.xls','sample.xlsx','sample.webp')){
        # Synthetic binary bytes, not valid document/image encodings.
        Write-FixtureText (Join-Path $a $name) 'A'
        Write-FixtureText (Join-Path $b $name) 'B'
    }
    Write-FixtureZip (Join-Path $a 'generic.zip') 'one'
    Write-FixtureZip (Join-Path $b 'generic.zip') 'two'
    Write-FixtureZip (Join-Path $a 'definition.zip') 'one' -Definition
    Write-FixtureZip (Join-Path $b 'definition.zip') 'two' -Definition
    Write-FixtureText (Join-Path $a 'icon.svg') '<svg xmlns="http://www.w3.org/2000/svg"><rect width="1"/></svg>'
    Write-FixtureText (Join-Path $b 'icon.svg') '<svg xmlns="http://www.w3.org/2000/svg"><rect width="2"/></svg>'
    Write-FixtureText (Join-Path $a 'only-a.txt') 'A only'
    Write-FixtureText (Join-Path $b 'only-b.txt') 'B only'
    [pscustomobject]@{root=$root;A=$a;B=$b;workspace=$output;expected=@{Equal=1;Different=10;OnlyA=1;OnlyB=1;Directory=1};synthetic=$true}
}catch{
    throw ('Fixture creation failed at '+$root+': '+$_.Exception.Message)
}
