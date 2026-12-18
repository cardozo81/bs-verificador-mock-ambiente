$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
. (Join-Path $runtime 'compiler-options.ps1')
$compilerOptions=Get-BcRuntimeCompilerOptions
Add-Type @compilerOptions -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
. (Join-Path $runtime 'observe-repositories.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-observe-'+[guid]::NewGuid().ToString('N'))
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B'
    foreach($dir in @($a,$b)){[void][IO.Directory]::CreateDirectory($dir)}
    [IO.File]::WriteAllText((Join-Path $a 'source.skye'),'A')
    [IO.File]::WriteAllText((Join-Path $b 'source.skye'),'B')
    $events=@(Invoke-BcRepositoryObservation $a $b)
    Assert-True ($events.Count -eq 3 -and $events[0].event -ceq 'Initial' -and $events[1].provisional -and $events[2].event -ceq 'Final') 'Observation protocol'
    Assert-True ($events[1].file.TextStatus -ceq 'Different' -and $events[2].status -ceq 'ObservedStable' -and -not $events[2].publishable) 'No certified publication'
    $limited=@(Invoke-BcRepositoryObservation $a $b -MaxCells 1)
    Assert-True ($limited[-1].status -ceq 'Partial' -and $limited[1].file.LiteralPreview.A.Text -ceq 'A' -and $limited[1].file.LiteralPreview.B.Text -ceq 'B' -and $limited[1].file.Diff.Rows.Length -eq 0) 'External literal fallback retains incomplete status'
    $events=@(Invoke-BcRepositoryObservation $a $b | ForEach-Object {
        if($_.event -ceq 'Pair'){[IO.File]::WriteAllText((Join-Path $b 'added.txt'),'new')}
        $_
    })
    Assert-True ($events[-1].status -ceq 'Inconclusive' -and $events[-1].revalidationB.ChangedPaths -ccontains 'added.txt') 'Mutated repository not stable'
    [IO.File]::Delete((Join-Path $b 'added.txt'))
    $file=Join-Path $b 'source.skye'
    $stamp=[IO.File]::GetLastWriteTimeUtc($file)
    $events=@(Invoke-BcRepositoryObservation $a $b | ForEach-Object {
        if($_.event -ceq 'Pair'){
            [IO.File]::WriteAllText($file,'C')
            [IO.File]::SetLastWriteTimeUtc($file,$stamp)
        }
        $_
    })
    Assert-True ($events[-1].status -ceq 'Inconclusive' -and @($events[-1].contentRevalidationChanges).Count -eq 1) 'Same-size mutation detected by second hash'
    [IO.File]::WriteAllText((Join-Path $a 'data.xml'),'<r a="1"><x/></r>')
    [IO.File]::WriteAllText((Join-Path $b 'data.xml'),'<r a="2"><x/></r>')
    [IO.File]::WriteAllText((Join-Path $a 'README'),'first')
    [IO.File]::WriteAllText((Join-Path $b 'README'),'second')
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $xml=@($events|Where-Object {$_.event -ceq 'Pair' -and $_.file.RelativePath -ceq 'data.xml'})[0]
    Assert-True ($xml.xmlStructure.status -ceq 'Different' -and $xml.file.TextStatus -ceq 'Different') 'External XML original and structure'
    $plain=@($events|Where-Object {$_.event -ceq 'Pair' -and $_.file.RelativePath -ceq 'README'})[0]
    Assert-True ($plain.file.TextStatus -ceq 'Different' -and $plain.file.TextPolicy -ceq 'ExtensionlessStrictDecodeCandidate') 'Extensionless strict policy'
    [IO.File]::WriteAllText((Join-Path $a 'terminal.txt'),'same'+[char]10)
    [IO.File]::WriteAllText((Join-Path $b 'terminal.txt'),'same')
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $terminal=@($events|Where-Object {$_.event -ceq 'Pair' -and $_.file.RelativePath -ceq 'terminal.txt'})[0]
    Assert-True ($terminal.file.FileReview -ceq 'ReviewHigh' -and $terminal.file.EolConventionOnly -eq $false) 'Final terminator presence is substantive, not EOL-only review'
    [IO.File]::WriteAllText((Join-Path $b 'data.xml'),'<!DOCTYPE r [<!ENTITY e SYSTEM "file:///C:/not-read">]><r>&e;</r>')
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $xml=@($events|Where-Object {$_.event -ceq 'Pair' -and $_.file.RelativePath -ceq 'data.xml'})[0]
    Assert-True ($xml.xmlStructure.status -ceq 'Inconclusive' -and $events[-1].status -ceq 'Partial') 'External DTD blocked'
    # SVG standard external declaration is literal metadata; no DTD is fetched or evaluated.
    [IO.File]::Delete((Join-Path $a 'data.xml'));[IO.File]::Delete((Join-Path $b 'data.xml'))
    $svg='<?xml version="1.0" standalone="no"?>'+[char]10+'<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.0//EN"'+[char]10+'"http://www.w3.org/TR/2001/REC-SVG-20010904/DTD/svg10.dtd">'+[char]10+'<svg xmlns="http://www.w3.org/2000/svg"><g/></svg>'+[char]10
    [IO.File]::WriteAllText((Join-Path $a 'vector.svg'),$svg)
    [IO.File]::WriteAllText((Join-Path $b 'vector.svg'),$svg.Replace("`n","`r`n"))
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $vector=@($events|Where-Object {$_.file.RelativePath -ceq 'vector.svg'})[0]
    Assert-True ($vector.file.FileReview -ceq 'ReviewIdeal' -and $vector.xmlStructure.status -ceq 'Equal' -and $events[-1].status -ceq 'ObservedStable') 'Standard SVG external DTD with EOL-only difference is fully observed'
    $dated=$svg.Replace('SVG 1.0//EN','SVG 20010904//EN')
    [IO.File]::WriteAllText((Join-Path $a 'vector.svg'),$dated)
    [IO.File]::WriteAllText((Join-Path $b 'vector.svg'),$dated.Replace("`n","`r`n"))
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $vector=@($events|Where-Object {$_.file.RelativePath -ceq 'vector.svg'})[0]
    Assert-True ($vector.file.FileReview -ceq 'ReviewIdeal' -and $vector.xmlStructure.status -ceq 'Equal' -and $events[-1].status -ceq 'ObservedStable') 'Dated SVG public identifier: EOL-only, complete'
    [IO.File]::WriteAllText((Join-Path $b 'vector.svg'),$dated.Replace('<g/>','<g id="changed"/>'))
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $vector=@($events|Where-Object {$_.file.RelativePath -ceq 'vector.svg'})[0]
    Assert-True ($vector.file.FileReview -ceq 'ReviewHigh' -and $vector.xmlStructure.status -ceq 'Different' -and $events[-1].status -ceq 'ObservedStable') 'Dated SVG public identifier: actual XML change'
    [IO.File]::WriteAllText((Join-Path $b 'vector.svg'),$dated.Replace('svg10.dtd','other.dtd'))
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $vector=@($events|Where-Object {$_.file.RelativePath -ceq 'vector.svg'})[0]
    Assert-True ($vector.xmlStructure.status -ceq 'Equal' -and $vector.xmlStructure.doctypeIgnored.B -and $vector.file.TextStatus -ceq 'Different' -and $events[-1].status -ceq 'ObservedStable') 'External URI not resolved or validated; text difference retained'
    $variant="<!-- synthetic prolog -->`n<!DOCTYPE svg PUBLIC '-//EXAMPLE//DTD SVG 9.9//EN' 'file:///C:/not-read'>`n<svg xmlns='http://www.w3.org/2000/svg'><g/></svg>"
    [IO.File]::WriteAllText((Join-Path $b 'vector.svg'),$variant)
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $vector=@($events|Where-Object {$_.file.RelativePath -ceq 'vector.svg'})[0]
    Assert-True ($vector.xmlStructure.status -cne 'Inconclusive' -and $vector.xmlStructure.doctypeIgnored.B -and $events[-1].status -ceq 'ObservedStable') 'Flexible external public identifier and single quotes; no external file required'
    [IO.File]::WriteAllText((Join-Path $b 'vector.svg'),"<!DOCTYPE svg SYSTEM 'file:///C:/not-read'><svg>&unresolved;</svg>")
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $vector=@($events|Where-Object {$_.file.RelativePath -ceq 'vector.svg'})[0]
    Assert-True ($vector.xmlStructure.status -ceq 'Inconclusive' -and $vector.file.Diff.Status -ceq 'Complete') 'Unresolved entity is not expanded; literal comparison remains'
    [IO.File]::WriteAllText((Join-Path $b 'vector.svg'),'<!DOCTYPE svg [<!ENTITY e SYSTEM "file:///C:/not-read">]><svg xmlns="http://www.w3.org/2000/svg">&e;</svg>')
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $vector=@($events|Where-Object {$_.file.RelativePath -ceq 'vector.svg'})[0]
    Assert-True ($vector.xmlStructure.status -ceq 'Inconclusive' -and $events[-1].status -ceq 'Partial') 'SVG internal entity remains blocked'
    [IO.File]::Delete((Join-Path $a 'vector.svg'));[IO.File]::Delete((Join-Path $b 'vector.svg'))
    $cancel=[System.Threading.CancellationTokenSource]::new()
    try{
        $events=@(Invoke-BcRepositoryObservation $a $b -CancellationToken $cancel.Token | ForEach-Object {
            if($_.event -ceq 'Pair'){$cancel.Cancel()}
            $_
        })
        Assert-True ($events[-1].status -ceq 'Cancelled' -and -not $events[-1].publishable -and @($events|Where-Object {$_.event -ceq 'Pair'}).Count -eq 1) 'Cancel between pair observations'
    }finally{$cancel.Dispose()}
    [IO.Directory]::CreateDirectory((Join-Path $a 'left'))|Out-Null
    [IO.Directory]::CreateDirectory((Join-Path $b 'right'))|Out-Null
    [IO.File]::WriteAllText((Join-Path $a 'left/same.zip'),'not a zip')
    [IO.File]::WriteAllText((Join-Path $b 'right/same.zip'),'not a zip')
    $events=@(Invoke-BcRepositoryObservation $a $b)
    $homonyms=@($events|Where-Object {$_.event -ceq 'Pair' -and $_.exclusiveFile.path -like '*same.zip'})
    Assert-True ($homonyms.Count -eq 2 -and @($homonyms|Where-Object {$null -ne $_.package -or $null -ne $_.file -or $_.exclusiveFile.status -cne 'Observed'}).Count -eq 0) 'Exclusive homonymous ZIPs remain independent; optional preview never creates a paired package'
    Write-Host 'PASS provisional streaming observation and final revalidation'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
