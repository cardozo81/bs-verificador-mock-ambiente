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
    if($session.store.Count -ne 14){throw 'Unexpected fixture total.'}
    $page=Get-BcPresentationPage $session -Query data.xml
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    $xml=Format-BcXmlEvidence $detail.detail
    if(-not $xml.Contains('old') -or -not $xml.Contains('new')){throw 'XML comment projection missing.'}
    $page=Get-BcPresentationPage $session -Query generic.zip
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    if(@($detail.diffSections|Where-Object {$_.label -ceq 'nested/inside.skye'}).Count -ne 1){throw 'Internal skye fixture missing.'}
    $page=Get-BcPresentationPage $session -Query definition.zip
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    if($detail.detail.package.definitionA.metadata.name -cne 'Synthetic' -or $detail.detail.package.xmlStructure.status -cne 'Different'){throw 'Definition fixture missing.'}
    $history=@($detail.detail.package.entries|Where-Object {$_.role -ceq 'HistoryRaw'})[0]
    if($history.historyA.records[0].newValue -cne 'one' -or $history.historyB.records[0].newValue -cne 'two'){throw 'History fixture mismatch.'}
    $page=Get-BcPresentationPage $session -Query icon.svg
    $detail=Get-BcPresentationDetail $session $page.rows[0].Id
    if($detail.detail.xmlStructure.status -cne 'Different'){throw 'SVG structural fixture mismatch.'}
    Write-Host 'PASS practical fixture counts, XML, SVG, Definitions, history and internal skye'
}finally{
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $fixture.root){Remove-Item -LiteralPath $fixture.root -Recurse -Force}
}
