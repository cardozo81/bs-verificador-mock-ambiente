$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'presentation.ps1')
$fixture=& (Join-Path $PSScriptRoot 'New-HomologationFixture.ps1')
$session=$null
try{
    $session=New-BcComparisonSession -A $fixture.A -B $fixture.B -WorkspaceDirectory $fixture.workspace
    if($session.status -cne 'ObservedStable'){throw ('Fixture: '+$session.status+' '+$session.diagnostic)}
    foreach($key in $fixture.expected.Keys){
        if($session.counts[$key] -ne $fixture.expected[$key]){throw ('Unexpected fixture count: '+$key)}
    }
    if($session.store.Count -ne 11){throw 'Unexpected fixture total.'}
    $page=Get-BcPresentationPage $session -Query data.xml
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    $xml=Format-BcXmlEvidence $detail.detail
    if(-not $xml.Contains('old') -or -not $xml.Contains('new')){throw 'XML comment projection missing.'}
    $page=Get-BcPresentationPage $session -Query generic.zip
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    if(@($detail.diffSections|Where-Object {$_.label -ceq 'nested/inside.skye'}).Count -ne 1){throw 'Internal skye fixture missing.'}
    Write-Host 'PASS manual homologation fixture expected counts, XML comments and internal skye'
}finally{
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $fixture.root){Remove-Item -LiteralPath $fixture.root -Recurse -Force}
}
