$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
Add-Type -Path @((Get-ChildItem -LiteralPath $runtime -Filter '*.cs' -File | Sort-Object Name).FullName)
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
    $events=@(Invoke-BcRepositoryObservation $a $b | ForEach-Object {
        if($_.event -ceq 'Pair'){[IO.File]::WriteAllText((Join-Path $b 'added.txt'),'new')}
        $_
    })
    Assert-True ($events[-1].status -ceq 'Inconclusive' -and $events[-1].revalidationB.ChangedPaths -ccontains 'added.txt') 'Mutated repository not stable'
    Write-Host 'PASS provisional streaming observation and final revalidation'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
