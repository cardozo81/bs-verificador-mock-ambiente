# Explicit heavy synthetic regression. No original repository files or exports.
[CmdletBinding()]
param([ValidateRange(1,8)][int]$MaxWorkers=4,[ValidateSet('Coordinator','Workers')][string]$SerializationMode='Workers',[switch]$IncludeViewer)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'comparison-session.ps1')
$limits=Get-BcComparatorLimits -Path (Join-Path $runtime 'config.homologacao.example.psd1')
$limits.Remove('ExportLimits');$limits.MaxWorkers=$MaxWorkers;$limits.SerializationMode=$SerializationMode
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-limit-recovery-'+[guid]::NewGuid().ToString('N'))
$drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))
if($drive.AvailableFreeSpace -lt 10GB){throw 'Synthetic capacity gate requires 10 GiB free space.'}
[void][IO.Directory]::CreateDirectory($root)
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
function Write-Zip([string]$Path,[System.Collections.IDictionary]$Members){
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        foreach($name in $Members.Keys){
            $entry=$archive.CreateEntry($name,[IO.Compression.CompressionLevel]::Optimal)
            $entry.LastWriteTime=[DateTimeOffset]::new(2024,1,1,0,0,0,[TimeSpan]::Zero)
            $member=$entry.Open()
            try{
                $writer=[IO.StreamWriter]::new($member,[Text.UTF8Encoding]::new($false),65536,$true)
                try{$writer.Write([string]$Members[$name])}finally{$writer.Dispose()}
            }finally{$member.Dispose()}
        }
    }finally{if($archive){$archive.Dispose()}else{$stream.Dispose()}}
}
$a=Join-Path $root 'A';$b=Join-Path $root 'B';$workspace=Join-Path $root 'Output'
$session=$null;$token=[Threading.CancellationToken]::None
try{
    foreach($dir in @($a,$b,$workspace)){[void][IO.Directory]::CreateDirectory($dir)}
    # Case 1: 1,000,005 XML nodes per side, one changed root attribute.
    $xml='<Product name="LargeA" modelType="api">'+('<x/>'*1000001)+'</Product>'
    Write-Zip (Join-Path $a '01-xml.zip') ([ordered]@{'Definition_Dense.xml'=$xml})
    Write-Zip (Join-Path $b '01-xml.zip') ([ordered]@{'Definition_Dense.xml'=$xml.Replace('LargeA','LargeB')})
    $xml=$null
    # Case 2: valid history XML, over one million literal lines; one record.
    $history="<History>`n"+("`n"*1000001)+'<Entry Prop="Value" User="fixture" NewStr="old"><Node Name="Item" Type="Attribute"/></Entry>'+"`n</History>"
    $definition='<Product name="HistoryFixture" modelType="api"/>'
    Write-Zip (Join-Path $a '02-history.zip') ([ordered]@{'Definition_History.xml'=$definition;'Editor/History.log'=$history})
    Write-Zip (Join-Path $b '02-history.zip') ([ordered]@{'Definition_History.xml'=$definition;'Editor/History.log'=$history.Replace('NewStr="old"','NewStr="new"')})
    $history=$null
    # Case 3: two disjoint alternating literal alphabets in reversed order.
    # The exact optimum keeps one 24,000-line block and changes 48,000 rows.
    $one=("<a/>`n<b/>`n"*12000);$two=("<c/>`n<d/>`n"*12000)
    $open="<Product name=`"WorkFixture`" modelType=`"api`">`n"
    Write-Zip (Join-Path $a '03-work.zip') ([ordered]@{'Definition_Exact.xml'=($open+$one+$two+'</Product>')})
    Write-Zip (Join-Path $b '03-work.zip') ([ordered]@{'Definition_Exact.xml'=($open+$two+$one+'</Product>')})
    $one=$null;$two=$null
    # Case 4: competing material/context and structural evidence in ONE ZIP.
    # 100,001 rows each containing ten nodes, plus a 1.224M-line history.
    $nodes=(("<x/>"*10)+"`n")*100001
    $xmlA="<Product name=`"CombinedA`" modelType=`"api`">`n"+$nodes+'</Product>'
    $xmlB=$xmlA.Replace('CombinedA','CombinedB')
    # Changes at both ends of the 1.224M-line interior: equal context
    # cannot be rescued merely by trimming common prefix/suffix.
    # A missing Prop is deliberately a valid, partially recognized record.
    # Production preserves literalText on both sides in this situation.
    $entry='<Entry User="fixture" NewStr="old"><Node Name="Item" Type="Attribute"/></Entry>'
    # Match the actual pressure source: many large literal history attributes
    # duplicated in the structured record, not just millions of blank lines.
    $richEntry='<Entry Prop="Value" User="fixture" NewStr="'+('\'*32768)+'"><Node Name="Item" Type="Attribute"/></Entry>'+"`n"
    $richHistory=$richEntry*4096
    $historyA="<History>`n"+$entry+"`n"+$richHistory+("`n"*1224120)+$entry+"`n</History>"
    $richHistory=$null;$richEntry=$null
    $historyB=$historyA.Replace('NewStr="old"','NewStr="new"')
    Write-Zip (Join-Path $a '04-combined.zip') ([ordered]@{'Definition_Combined.xml'=$xmlA;'Editor/History.log'=$historyA})
    Write-Zip (Join-Path $b '04-combined.zip') ([ordered]@{'Definition_Combined.xml'=$xmlB;'Editor/History.log'=$historyB})
    $nodes=$null;$xmlA=$null;$xmlB=$null;$historyA=$null;$historyB=$null
    $arguments=@{A=$a;B=$b;WorkspaceDirectory=$workspace}
    foreach($key in $limits.Keys){$arguments[$key]=$limits[$key]}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $session=New-BcComparisonSession @arguments
    $clock.Stop()
    Assert-True ($session.status -ceq 'ObservedStable' -and $session.incompleteCount -in @($null,0) -and $session.counts.Different -eq 4 -and $session.final.revalidatedFiles -eq 8) ('Capacity session incomplete: '+$session.status+' '+$session.diagnostic+' '+($session.incompleteDiagnostics|ConvertTo-Json -Compress -Depth 6))
    $cases=@(
        [pscustomobject]@{id=1;name='XML';key='/package/definitionA/independentNodes';minimum=1000005;expected=1000005}
        [pscustomobject]@{id=2;name='History';key='/package/entries/1/diff/rows';minimum=1000001;expected=$null}
        [pscustomobject]@{id=3;name='Exact work';key='/package/entries/0/diff/rows';minimum=72002;expected=72002}
        [pscustomobject]@{id=4;name='Combined inventory';key='/package/definitionA/independentNodes';minimum=1000000;expected=$null}
        [pscustomobject]@{id=4;name='Combined history';key='/package/entries/1/diff/rows';minimum=1224120;expected=$null}
    )
    $evidence=@(foreach($case in $cases){
        $segment=$session.store.GetArraySegment($case.id,$case.key)
        Assert-True ($segment -and $segment.RowCount -ge $case.minimum -and ($null -eq $case.expected -or $segment.RowCount -eq $case.expected)) ('Unexpected authenticated rows: '+$case.name)
        $first=ConvertFrom-Json -InputObject ($session.store.ReadArrayChunk($case.id,$case.key,0,$token))
        $last=ConvertFrom-Json -InputObject ($session.store.ReadArrayChunk($case.id,$case.key,$segment.ChunkCount-1,$token))
        Assert-True (@($first).Count -gt 0 -and @($last).Count -gt 0) ('Empty authenticated page: '+$case.name)
        $project=ConvertFrom-Json -InputObject ($session.store.ReadDetailProjection($case.id,$true,$token))
        Assert-True ($project.package.status -ceq 'ObservedInternalBytes') ('Projection status: '+$case.name)
        # Verify every byte without materializing the full giant record.
        $digest=$session.store.CopyRecordTo($case.id,[IO.Stream]::Null,$token)
        Assert-True ($digest -cmatch '^[a-f0-9]{64}$') ('Record digest missing: '+$case.name)
        [pscustomobject]@{case=$case.name;rows=$segment.RowCount;chunks=$segment.ChunkCount;logicalBytes=$session.store.RecordLogicalBytes($case.id);sha256=$digest}
    })
    # Inspect both distant material blocks and the intervening context.
    $historyKey='/package/entries/1/diff/rows'
    $historySegment=$session.store.GetArraySegment(4,$historyKey)
    $headRows=@(ConvertFrom-Json -InputObject ($session.store.ReadArrayChunk(4,$historyKey,0,$token)))
    $tailRows=@(ConvertFrom-Json -InputObject ($session.store.ReadArrayChunk(4,$historyKey,$historySegment.ChunkCount-1,$token)))
    $middleRows=@(ConvertFrom-Json -InputObject ($session.store.ReadArrayChunk(4,$historyKey,[int][Math]::Floor($historySegment.ChunkCount/2),$token)))
    foreach($block in @($headRows,$tailRows)){
        Assert-True (@($block|Where-Object {$_.Kind -ceq 'Remove' -and $_.Text -like '*NewStr="old"*'}).Count -eq 1 -and @($block|Where-Object {$_.Kind -ceq 'Add' -and $_.Text -like '*NewStr="new"*'}).Count -eq 1) 'Both distant history changes must be present'
    }
    Assert-True ($middleRows.Count -gt 0 -and @($middleRows|Where-Object {$_.Kind -cne 'Equal'}).Count -eq 0) 'Proved interior remains navigable'
    $combined=ConvertFrom-Json -InputObject ($session.store.ReadDetailProjection(4,$true,$token))
    $budget=$combined.package.nestedBudget
    Assert-True ($combined.package.xmlStructure.status -ceq 'Different' -and $budget.retainedMainXmlRows -gt 0 -and $budget.remainingRegularRows -gt 0 -and $budget.retainedCompactContextRows -eq 1000000) 'Independent aggregate structural and context budgets'
    . (Join-Path $runtime 'presentation.ps1')
    $navigationEvidence=@(foreach($id in 1..4){
        $view=Get-BcPresentationDetail $session $id -OmitRawJson -LazySupplementary
        $projectedBytes=$session.store.DetailProjectionLogicalBytes($id,$true)
        Assert-True ($view.overview.entries.Count -gt 0 -and $view.diffSections.Count -gt 0 -and $projectedBytes -lt 1MB) ('Bounded full detail for large record '+$id+'; projectedBytes='+$projectedBytes)
        foreach($section in $view.diffSections){
            if(-not $section.lazyKey){continue}
            $layout=$session.store.GetDiffNavigationLayout($id,$section.lazyKey,$true,$true,3,$token)
            Assert-True ($layout -and $layout.OriginalTotal -eq $section.rowCount) ('Large member must have compact navigation index: '+$id)
            $page=Get-BcDeferredProjectedDiffPage $session $id $section $layout -Split -Limit 100
            Assert-True ($page.rows.Count -gt 0 -and $page.total -eq $layout.Count) ('Large member first split page '+$id)
        }
        [pscustomobject]@{id=$id;logicalBytes=$session.store.RecordLogicalBytes($id);projectedBytes=$projectedBytes;sections=$view.diffSections.Count}
    })
    Assert-True ($session.store.RecordLogicalBytes(4) -gt [CentralBC.Comparator.IndexedEvidenceStore]::MaxMaterializedEvidenceBytes) 'Combined history exceeds monolithic materialization limit'
    # The canonical wire follows the current PowerShell host's JSON escaping.
    # Windows PowerShell can escape markup as \u003c/\u003e, unlike pwsh.
    # Compare exact serialized string boundaries, not decoded XML fragments.
    $encodedOpen=ConvertTo-Json -InputObject '<History>' -Compress -ErrorAction Stop
    $encodedClose=ConvertTo-Json -InputObject '</History>' -Compress -ErrorAction Stop
    $expectedOpen=$encodedOpen.Substring(0,$encodedOpen.Length-1)
    $expectedClose=$encodedClose.Substring(1)
    foreach($side in @('A','B')){
        $key='/package/entries/1/history'+$side+'/records'
        $records=$session.store.GetArraySegment(4,$key)
        Assert-True ($records -and $records.RowCount -eq 4098) 'Large structured history is independently paged'
        $literalKey='/package/entries/1/history'+$side+'/literalText'
        Assert-True ($session.store.HasSegment(4,$literalKey) -and $session.store.SegmentLogicalBytes(4,$literalKey) -gt 256MB) 'Large partially recognized history literal independently indexed'
        $firstLiteral=$session.store.ReadEvidenceTextPage(4,$literalKey,0,$token)
        Assert-True ($firstLiteral.Text.StartsWith($expectedOpen,[StringComparison]::Ordinal) -and $firstLiteral.StartByte -eq 0 -and $firstLiteral.PageCount -gt 1) 'Literal history paged directly'
        $lastLiteral=$session.store.ReadEvidenceTextPage(4,$literalKey,$firstLiteral.PageCount-1,$token)
        Assert-True ($lastLiteral.Text.EndsWith($expectedClose,[StringComparison]::Ordinal) -and $lastLiteral.EndByte -eq $firstLiteral.TotalBytes) 'Literal history tail authenticated'
    }
    $deferredLiteralBytes=[long]0
    foreach($key in $session.store.DeferredHistoryLiteralKeys(4)){$deferredLiteralBytes+=$session.store.SegmentLogicalBytes(4,$key)}
    Assert-True ($deferredLiteralBytes -gt [CentralBC.Comparator.IndexedEvidenceStore]::MaxMaterializedEvidenceBytes) 'The two literal strings alone reproduce the former projection failure'
    if($IncludeViewer){
        . (Join-Path $runtime 'viewer.ps1')
        Show-BcComparisonViewer $session -EngineeringInteractionTest {
            param($window,$controls,$viewerState)
            Assert-True ($controls.Files.Items.Count -eq 4 -and $controls.Mode.SelectedIndex -eq 0) 'All four capacity ZIPs and split default'
            for($i=0;$i -lt 4;$i++){
                $controls.Files.SelectedIndex=$i
                Assert-True ($viewerState.selectedView -and $viewerState.selectedView.id -eq $controls.Files.SelectedItem.Id -and $controls.Selected.Text -ceq $controls.Files.SelectedItem.Path -and $controls.Overview.Text.Length -gt 0 -and $controls.MembersTab.Visibility -eq 'Visible' -and $controls.Sections.Items.Count -gt 0 -and @($controls.Split.ItemsSource).Count -gt 0) ('Actual WPF selection of capacity ZIP '+$i+': '+$controls.Status.Text)
                $controls.EvidenceTabs.SelectedItem=$controls.MembersTab
                $controls.Members.SelectedIndex=0
                Assert-True ($controls.MemberEvidence.Text.Length -gt 0) 'Member evidence loads'
                $controls.EvidenceTabs.SelectedItem=$controls.StructureTab
                Assert-True ($controls.Structure.Text.Length -gt 0) 'XML structure loads'
            }
            Assert-True ($viewerState.selectedView.id -eq 4 -and $session.store.RecordLogicalBytes([int]$viewerState.selectedView.id) -gt [CentralBC.Comparator.IndexedEvidenceStore]::MaxMaterializedEvidenceBytes) 'Oversized record remains selected'
            $controls.EvidenceTabs.SelectedItem=$controls.RawTab
            Assert-True ($viewerState.rawLoaded -and $controls.Raw.Text.StartsWith('{') -and $viewerState.rawPageCount -gt 1 -and $controls.RawSource.Items.Count -eq 3) ('Oversized raw tab exposes canonical JSON and both literal segments; status='+$controls.Status.Text)
            $controls.RawSource.SelectedIndex=1
            Assert-True ($controls.Raw.Text.StartsWith($expectedOpen,[StringComparison]::Ordinal) -and $viewerState.rawPageCount -gt 1) 'History A literal can be opened directly'
            $controls.RawPage.Text=[string]$viewerState.rawPageCount
            $controls.RawGo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.Raw.Text.EndsWith($expectedClose,[StringComparison]::Ordinal)) 'History literal can jump to last page'
            $controls.RawSource.SelectedIndex=2
            Assert-True ($controls.Raw.Text.StartsWith($expectedOpen,[StringComparison]::Ordinal) -and $viewerState.rawPageIndex -eq 0) 'History B resets page and retains literal'
            $controls.Mode.SelectedIndex=1;$controls.Files.SelectedIndex=0
            Assert-True ($controls.Mode.SelectedIndex -eq 1 -and @($controls.Unified.ItemsSource).Count -gt 0) 'User mode persists across heavy ZIPs'
        }
    }
    $result=[pscustomobject]@{status='SyntheticCapacityObserved';host=$PSVersionTable.PSVersion.ToString();workers=$MaxWorkers;serializationMode=$SerializationMode;elapsedMs=$clock.Elapsed.TotalMilliseconds;physicalBytes=$session.payloadBytes;logicalBytes=$session.logicalPayloadBytes;evidence=$evidence;navigation=$navigationEvidence;viewerExercised=[bool]$IncludeViewer;timings=$session.final.timings;memory=[CentralBC.Comparator.WorkerCapacity]::SampleMemory()}
    $session.store.Dispose();$session=$null
    Assert-True (@(Get-ChildItem -LiteralPath $workspace -Force).Count -eq 0) 'Capacity workspace not discarded'
    $result|ConvertTo-Json -Depth 12
}finally{
    if($session.store){$session.store.Dispose()}
    if([IO.Directory]::Exists($root)){Remove-Item -LiteralPath $root -Recurse -Force}
}
