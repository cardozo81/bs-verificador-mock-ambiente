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
function Write-FixtureArchive([string]$Path,$Members){
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        foreach($name in $Members.Keys){
            $entry=$archive.CreateEntry($name,[IO.Compression.CompressionLevel]::NoCompression)
            $entry.LastWriteTime=[DateTimeOffset]::new(2024,1,1,0,0,0,[TimeSpan]::Zero)
            $bytes=$utf8.GetBytes($Members[$name]);$member=$entry.Open()
            try{$member.Write($bytes,0,$bytes.Length)}finally{$member.Dispose()}
        }
    }finally{if($archive){$archive.Dispose()}else{$stream.Dispose()}}
}
function Write-FixtureZip([string]$Path,[string]$Value,[switch]$Definition){
    $members=[ordered]@{'nested/inside.skye'=$Value}
    if($Definition){
        $members['Definition_Synthetic.xml']='<Product name="Synthetic" modelType="api"><Item value="'+$Value+'"/><!--'+$Value+'--></Product>'
        $members['Editor/History.log']='<History><Entry Prop="DefaultValue" User="synthetic" Timestamp="2024-01-01T10:00:00Z" NewStr="'+$Value+'"><Node Name="Control" Type="Attribute"><Parent Name="Synthetic"/></Node></Entry></History>'
    }
    Write-FixtureArchive $Path $members
}
# Minimal real PDF 1.4, one page. All bytes are ASCII, offsets measured in bytes.
function Write-FixturePdf([string]$Path,[ValidateRange(1,2)][int]$Value){
    $lf=[string][char]10
    $content='BT /F1 12 Tf 20 100 Td (Synthetic '+$Value+') Tj ET'+$lf
    $objects=@(
        '<< /Type /Catalog /Pages 2 0 R >>',
        '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        ('<< /Length '+$content.Length+' >>'+$lf+'stream'+$lf+$content+'endstream')
    )
    $pdf=[Text.StringBuilder]::new()
    [void]$pdf.Append('%PDF-1.4'+$lf)
    $offsets=New-Object 'System.Collections.Generic.List[int]'
    for($i=0;$i -lt $objects.Count;$i++){
        $offsets.Add($pdf.Length)
        [void]$pdf.Append(($i+1).ToString([Globalization.CultureInfo]::InvariantCulture)+' 0 obj'+$lf+$objects[$i]+$lf+'endobj'+$lf)
    }
    $xref=$pdf.Length
    [void]$pdf.Append('xref'+$lf+'0 6'+$lf+'0000000000 65535 f '+$lf)
    foreach($offset in $offsets){[void]$pdf.Append($offset.ToString('D10',[Globalization.CultureInfo]::InvariantCulture)+' 00000 n '+$lf)}
    [void]$pdf.Append('trailer'+$lf+'<< /Size 6 /Root 1 0 R >>'+$lf+'startxref'+$lf+$xref.ToString([Globalization.CultureInfo]::InvariantCulture)+$lf+'%%EOF'+$lf)
    Write-FixtureText $Path $pdf.ToString()
}
# Minimal real OPC/OOXML workbook, A1 numeric difference and B1 formula difference with equal cache.
function Write-FixtureWorkbook([string]$Path,[ValidateRange(1,2)][int]$Value){
    $formula=if($Value -eq 1){'1+1'}else{'2*1'}
    $members=[ordered]@{
        '[Content_Types].xml'='<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>'
        '_rels/.rels'='<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'
        'xl/workbook.xml'='<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Synthetic" sheetId="1" r:id="rId1"/></sheets></workbook>'
        'xl/_rels/workbook.xml.rels'='<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'
        'xl/worksheets/sheet1.xml'=('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="n"><v>'+$Value+'</v></c><c r="B1"><f>'+$formula+'</f><v>2</v></c></row></sheetData></worksheet>')
    }
    Write-FixtureArchive $Path $members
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
    Write-FixturePdf (Join-Path $a 'valid.pdf') 1
    Write-FixturePdf (Join-Path $b 'valid.pdf') 2
    Write-FixtureWorkbook (Join-Path $a 'valid.xlsx') 1
    Write-FixtureWorkbook (Join-Path $b 'valid.xlsx') 2
    # Encoded 16x16 synthetic images generated offline; no product codec dependency.
    $images=[ordered]@{
        'png'=@('iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAF0lEQVR4nGP8z0AaYCJR/aiGUQ1DSAMAQC4BH2bjRnMAAAAASUVORK5CYII=','iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAGUlEQVR4nGNkYPjPQApgIkn1qIZRDUNKAwA+MAEfWiW9ygAAAABJRU5ErkJggg==')
        'jpg'=@('/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAQABADASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAb/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFQEBAQAAAAAAAAAAAAAAAAAABgf/xAAUEQEAAAAAAAAAAAAAAAAAAAAA/9oADAMBAAIRAxEAPwCLAGVxf//Z','/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAQABADASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAf/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFQEBAQAAAAAAAAAAAAAAAAAABQf/xAAUEQEAAAAAAAAAAAAAAAAAAAAA/9oADAMBAAIRAxEAPwCOALiMf//Z')
        'gif'=@('R0lGODdhEAAQAIEAAP8AAAAAAAAAAAAAACwAAAAAEAAQAEAIHQABCBxIsKDBgwgTKlzIsKHDhxAjSpxIsaLFgQEBADs=','R0lGODdhEAAQAIEAAAAA/wAAAAAAAAAAACwAAAAAEAAQAEAIHQABCBxIsKDBgwgTKlzIsKHDhxAjSpxIsaLFgQEBADs=')
        'webp'=@('UklGRjwAAABXRUJQVlA4IDAAAADQAQCdASoQABAAAUAmJaACdLoB+AADsAD+8ut//NgVzXPv9//S4P0uD9Lg/9KQAAA=','UklGRjoAAABXRUJQVlA4IC4AAACQAQCdASoQABAAAUAmJaACdLoAA5gA/vtV4/+lwf/S4P/pcH/pcH8bss4bpAAA')
        'ico'=@('AAABAAEAEBAAAAAAIABQAAAAFgAAAIlQTkcNChoKAAAADUlIRFIAAAAQAAAAEAgCAAAAkJFoNgAAABdJREFUeJxj/M9AGmAiUf2ohlENQ0gDAEAuAR9m40ZzAAAAAElFTkSuQmCC','AAABAAEAEBAAAAAAIABSAAAAFgAAAIlQTkcNChoKAAAADUlIRFIAAAAQAAAAEAgCAAAAkJFoNgAAABlJREFUeJxjZGD4z0AKYCJJ9aiGUQ1DSgMAPjABH1olvcoAAAAASUVORK5CYII=')
        'avif'=@('AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAADrbWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAOcGl0bQAAAAAAAQAAAB5pbG9jAAAAAEQAAAEAAQAAAAEAAAETAAAAKwAAAChpaW5mAAAAAAABAAAAGmluZmUCAAAAAAEAAGF2MDFDb2xvcgAAAABqaXBycAAAAEtpcGNvAAAAFGlzcGUAAAAAAAAAEAAAABAAAAAQcGl4aQAAAAADCAgIAAAADGF2MUOBAAwAAAAAE2NvbHJuY2x4AAEADQAGgAAAABdpcG1hAAAAAAAAAAEAAQQBAoMEAAAAM21kYXQSAAoJGAz/2iAhoNCAMhwUx4eGZQIIIJ5QAAAAOtxBfmJJrQdEWgPNL5ao','AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAADrbWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAOcGl0bQAAAAAAAQAAAB5pbG9jAAAAAEQAAAEAAQAAAAEAAAETAAAAKwAAAChpaW5mAAAAAAABAAAAGmluZmUCAAAAAAEAAGF2MDFDb2xvcgAAAABqaXBycAAAAEtpcGNvAAAAFGlzcGUAAAAAAAAAEAAAABAAAAAQcGl4aQAAAAADCAgIAAAADGF2MUOBAAwAAAAAE2NvbHJuY2x4AAEADQAGgAAAABdpcG1hAAAAAAAAAAEAAQQBAoMEAAAAM21kYXQSAAoJGAz/2iAhoNCAMhwUx4eGZQIIIJ5QAAAAOtxBfmJIya4wuDPFbwcg')
    }
    $sides=@($a,$b)
    foreach($extension in $images.Keys){
        $name='valid.'+$extension
        for($i=0;$i -lt 2;$i++){
            $bytes=[Convert]::FromBase64String($images[$extension][$i])
            $file=[IO.File]::Open((Join-Path $sides[$i] $name),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try{$file.Write($bytes,0,$bytes.Length)}finally{$file.Dispose()}
        }
    }
    Write-FixtureZip (Join-Path $a 'generic.zip') 'one'
    Write-FixtureZip (Join-Path $b 'generic.zip') 'two'
    Write-FixtureZip (Join-Path $a 'definition.zip') 'one' -Definition
    Write-FixtureZip (Join-Path $b 'definition.zip') 'two' -Definition
    Write-FixtureText (Join-Path $a 'icon.svg') '<svg xmlns="http://www.w3.org/2000/svg"><rect width="1"/></svg>'
    Write-FixtureText (Join-Path $b 'icon.svg') '<svg xmlns="http://www.w3.org/2000/svg"><rect width="2"/></svg>'
    Write-FixtureText (Join-Path $a 'only-a.txt') 'A only'
    Write-FixtureText (Join-Path $b 'only-b.txt') 'B only'
    [pscustomobject]@{root=$root;A=$a;B=$b;workspace=$output;expected=@{Equal=1;Different=18;OnlyA=1;OnlyB=1;Directory=1};synthetic=$true}
}catch{
    throw ('Fixture creation failed at '+$root+': '+$_.Exception.Message)
}
