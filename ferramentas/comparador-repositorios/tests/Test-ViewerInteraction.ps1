# Synthetic WPF event integration, no source or clipboard interaction by automation.
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'viewer.ps1')
. (Join-Path $runtime 'current-comparison.ps1')
. (Join-Path $runtime 'comparison-worker.ps1')
. (Join-Path $runtime 'worker-progress.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
# Drive the actual owned ShowDialog from the directory selection button.
function Invoke-BcScopeModalFixture($ParentWindow,$ConfigureButton,[string]$Action){
    $modalFixture=[pscustomobject]@{Seen=$false;Error=$null}
    $modalTimer=[Windows.Threading.DispatcherTimer]::new()
    $modalTimer.Interval=[TimeSpan]::FromMilliseconds(50)
    $modalDeadline=[DateTime]::UtcNow.AddSeconds(10)
    $modalTimer.Add_Tick({
        $child=$null
        try{
            foreach($candidate in $ParentWindow.OwnedWindows){
                if($candidate.IsVisible -and $candidate.FindName('FormatOperator')){$child=$candidate;break}
            }
            if($null -eq $child){
                if([DateTime]::UtcNow -lt $modalDeadline){return}
                throw 'Owned scan scope dialog did not become visible'
            }
            $modalTimer.Stop()
            $modalFixture.Seen=$true
            if($Action -eq 'ApplyRestricted'){
                $format=$child.FindName('FormatOperator')
                foreach($item in $format.Items){if($item.Tag -eq 'Only'){$format.SelectedItem=$item;break}}
                $child.FindName('ExtraExtensions').Text='css'
                $policy=$child.FindName('ReviewEol')
                foreach($item in $policy.Items){if($item.Tag -eq 'Disregard'){$policy.SelectedItem=$item;break}}
            }else{
                $child.FindName('Reset').RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            }
            $button=if($Action -eq 'CancelReset'){$child.FindName('Cancel')}else{$child.FindName('Apply')}
            if(-not $button.IsEnabled){throw 'Modal action disabled'}
            $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            if($child.IsVisible){throw 'Modal action did not close dialog'}
        }catch{
            $modalFixture.Error=$_.Exception.Message
            $modalTimer.Stop()
            if($child -and $child.IsVisible){$child.Close()}
            else{foreach($owned in @($ParentWindow.OwnedWindows)){if($owned.IsVisible){$owned.Close()}}}
        }
    }.GetNewClosure())
    try{
        $modalTimer.Start()
        $ConfigureButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }finally{$modalTimer.Stop()}
    Assert-True ($modalFixture.Seen -and -not $modalFixture.Error) ('Actual scan scope modal: '+$modalFixture.Error)
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-wpf-'+[guid]::NewGuid().ToString('N'))
$session=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B'
    foreach($dir in @($a,$b)){[void][IO.Directory]::CreateDirectory($dir)}
    # Same path input and submit handlers as the modal UI; no real clipboard access.
    $workspace=Join-Path $root 'Pasta temporaria com espacos'
    $output=Join-Path $root 'Resultado com espacos'
    foreach($dir in @($workspace,$output)){[void][IO.Directory]::CreateDirectory($dir)}
    $selection=Show-BcDirectorySelection -Mode Compare -EngineeringInteractionTest {
        param($window,$controls,$state)
        Assert-True ($controls.PathA -is [Windows.Controls.TextBox] -and -not $controls.PathA.IsReadOnly -and -not $controls.PathB.IsReadOnly -and -not $controls.PathDestination.IsReadOnly) 'All paths editable'
        Assert-True ($controls.Disk.IsChecked -and $controls.Destination.IsEnabled) 'Temporary file suggested; explicit workspace required'
        $controls.PathA.Text='"'+$a+'"'
        $controls.PathB.Text=$b
        $controls.Swap.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.PathA.Text -ceq $b -and $controls.PathB.Text -ceq ('"'+$a+'"')) 'Swap preserves literal paths'
        $controls.Swap.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        $drop=[Windows.DataObject]::new();$drop.SetData([Windows.DataFormats]::FileDrop,[string[]]@($workspace))
        Assert-True ((Get-BcDroppedFolder $drop) -ceq $workspace -and $controls.PathA.AllowDrop -and $controls.PathDestination.AllowDrop) 'Single folder drop'
        $controls.PathDestination.Text=$a
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($null -eq $state.selection -and $controls.Validation.Text.Contains('recusada')) 'Workspace overlap rejected without closing'
        $controls.PathDestination.Text='"'+$workspace+'"'
        $controls.PathB.Text='relative'
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($null -eq $state.selection -and $controls.Validation.Text.Contains('Repositório B') -and $controls.PathA.Text -ceq ('"'+$a+'"')) 'Invalid literal B rejected; preserve other fields'
        $controls.PathB.Text=$b
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($state.selection.WorkspaceDirectory -ceq $workspace -and $state.selection.A -ceq $a -and $state.selection.B -ceq $b -and -not $controls.Validation.Text) 'Quoted path accepted literally'
        $controls.Quota.Text='512'
        $controls.Ram.IsChecked=$true
        Assert-True (-not $controls.Destination.IsEnabled) 'RAM disables workspace'
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($state.selection -and -not $state.selection.ContainsKey('WorkspaceDirectory') -and $state.selection.MaxEvidenceBytes -eq 64MB) 'RAM ignores disabled workspace'
        $controls.Quota.Text='257'
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($null -eq $state.selection) 'RAM quota maximum enforced'
        $controls.Quota.Text='64'
        $controls.Disk.IsChecked=$true
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }
    Assert-True ($selection.WorkspaceDirectory -ceq $workspace -and $selection.A -ceq $a -and $selection.B -ceq $b -and $selection.MaxEvidenceBytes -eq 512MB) 'Compare input result and per-mode quota'
    $remembered=Show-BcDirectorySelection -Mode Compare -PreviousSelection $selection -EngineeringInteractionTest {
        param($window,$controls,$state)
        Assert-True ($controls.PathA.Text -ceq $a -and $controls.PathDestination.Text -ceq $workspace -and $controls.Quota.Text -ceq '512') 'Session-only paths and quota restored'
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }
    Assert-True ($remembered.MaxEvidenceBytes -eq 512MB) 'Remembered quota accepted'
    $selection=Show-BcDirectorySelection -Mode Export -RootA $a -RootB $b -EngineeringInteractionTest {
        param($window,$controls,$state)
        Assert-True ($controls.Sources.Visibility -eq [Windows.Visibility]::Collapsed -and $controls.ScanSetup.Visibility -eq [Windows.Visibility]::Collapsed -and $controls.Accept.Content -ceq 'Exportar ZIP') 'Export reuses input without A/B controls'
        $controls.PathDestination.Text=$root
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($null -eq $state.selection -and $controls.Validation.Text.Contains('recusada')) 'Export ancestor of sources blocked'
        $controls.PathDestination.Text=$output
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }
    Assert-True ($selection.Directory -ceq $output) 'Export destination accepted'
    $selection=Show-BcDirectorySelection -Mode Compare -EngineeringInteractionTest {
        param($window,$controls,$state)
        $controls.Cancel.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }
    Assert-True ($null -eq $selection -and @(Get-ChildItem -LiteralPath $workspace -Force).Count -eq 0 -and @(Get-ChildItem -LiteralPath $output -Force).Count -eq 0) 'Cancel and selection never create files'
    Write-Host 'PASS WPF editable comparison and export paths, quotes, validation, storage and cancel'
    # Check the same catalog/launcher route and setup function used by iniciar.cmd.
    $repoRoot=Join-Path $PSScriptRoot '../../..'
    $catalog=@(& (Join-Path $repoRoot 'menu-ferramentas.ps1') -ListOnly)
    $entry=@($catalog|Where-Object {$_.Id -ceq 'comparador-repositorios'})
    Assert-True ($entry.Count -eq 1 -and (Get-Item -LiteralPath $entry[0].Path).FullName -eq (Get-Item -LiteralPath (Join-Path $runtime 'iniciar-comparador.ps1')).FullName) 'Official menu resolves comparator launcher'
    [IO.File]::WriteAllText((Join-Path $a 'scope.css'),'a')
    [IO.File]::WriteAllText((Join-Path $b 'scope.css'),'b')
    [IO.File]::WriteAllText((Join-Path $a 'scope.js'),'a')
    [IO.File]::WriteAllText((Join-Path $b 'scope.js'),'b')
    $configured=Show-BcDirectorySelection -Mode Compare -RootA $a -RootB $b -EngineeringInteractionTest {
        param($window,$controls,$state)
        $window.Show();$window.UpdateLayout()
        Assert-True ($controls.ConfigureScan.IsVisible -and $controls.ConfigureScan.IsEnabled -and $controls.ScanSummary.Text -eq 'Comparação completa') 'Scope action visible before path entry'
        Invoke-BcScopeModalFixture $window $controls.ConfigureScan 'ApplyRestricted'
        Assert-True ($state.scanScope.FormatOperator -eq 'Only' -and $state.scanScope.ReviewEol -eq 'Disregard' -and $controls.ScanSummary.Text.Contains('.css')) 'Applied scope shown on setup'
        $summaryBeforeCancel=$controls.ScanSummary.Text
        Invoke-BcScopeModalFixture $window $controls.ConfigureScan 'CancelReset'
        Assert-True ($controls.ScanSummary.Text -eq $summaryBeforeCancel -and $state.scanScope.FormatOperator -eq 'Only') 'Cancel retains applied scope'
        Invoke-BcScopeModalFixture $window $controls.ConfigureScan 'ApplyReset'
        Assert-True ($controls.ScanSummary.Text -eq 'Comparação completa') 'Apply reset restores complete scope'
        Invoke-BcScopeModalFixture $window $controls.ConfigureScan 'ApplyRestricted'
        $controls.Ram.IsChecked=$true
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }
    Assert-True ($configured.ScanScope.FormatOperator -eq 'Only' -and $configured.ScanScope.ReviewEol -eq 'Disregard') 'Setup returns selected draft to launcher'
    $rememberedScope=Show-BcDirectorySelection -Mode Compare -PreviousSelection $configured -EngineeringInteractionTest {
        param($window,$controls,$state)
        Assert-True ($state.scanScope.FormatOperator -eq 'Only' -and $controls.ScanSummary.Text.Contains('.css')) 'New comparison restores session scope'
        $controls.Accept.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }
    Assert-True ($rememberedScope.ScanScope.ReviewEol -eq 'Disregard') 'Session selection preserves policy'
    # Persistence exercises only a synthetic file, never the user's real preferences.
    $preferencePath=Join-Path $output 'preferences-test.json'
    try{
        Assert-True ($null -eq (Read-BcComparatorPreferences -Path $preferencePath)) 'First launch without preferences'
        $persisted=$configured.Clone();$persisted.WorkspaceDirectory=$workspace
        Save-BcComparatorPreferences $persisted -Path $preferencePath
        $loaded=Read-BcComparatorPreferences -Path $preferencePath
        Assert-True ($loaded.A -eq $a -and $loaded.B -eq $b -and $loaded.WorkspaceDirectory -eq $workspace -and $loaded.ScanScope.ReviewEol -eq 'Disregard') 'Preference round trip'
        $persisted.A=$b;Save-BcComparatorPreferences $persisted -Path $preferencePath
        Assert-True ((Read-BcComparatorPreferences -Path $preferencePath).A -eq $b) 'Atomic replacement'
        $raw=ConvertFrom-Json ([IO.File]::ReadAllText($preferencePath))
        Assert-True ($raw.schemaVersion -eq 1 -and $raw.lastStartedUtc -and -not $raw.PSObject.Properties['MaxEvidenceBytes']) 'Versioned preferences exclude technical limits'
        $raw.scanScope|Add-Member -NotePropertyName UnknownFutureField -NotePropertyValue 'ignored'
        [IO.File]::WriteAllText($preferencePath,(ConvertTo-Json $raw -Depth 8))
        Assert-True (-not (Read-BcComparatorPreferences -Path $preferencePath).ScanScope.ContainsKey('UnknownFutureField')) 'Unknown field ignored'
        [IO.File]::WriteAllText($preferencePath,'{broken')
        Assert-True ($null -eq (Read-BcComparatorPreferences -Path $preferencePath)) 'Corrupt preferences recover defaults'
        Clear-BcComparatorPreferences -Path $preferencePath
        Assert-True (-not [IO.File]::Exists($preferencePath)) 'Explicit clear'
    }finally{Clear-BcComparatorPreferences -Path $preferencePath}
    $scopeController=New-BcCurrentComparisonController
    $scopeWorker=$null
    try{
        # Same splatting contract used by iniciar-comparador.ps1.
        $scopeWorker=Start-BcComparisonWorker -Controller $scopeController -MaxWorkers 2 -SerializationMode Workers @configured
        $scopeAttempt=Show-BcWorkerProgress $scopeWorker
        Assert-True ($scopeAttempt.replaced -and $scopeController.current.status -ceq 'ObservedStable') 'UI selected scope reaches worker'
        $scopeSession=$scopeController.current
        Assert-True ($scopeSession.observedCount -eq 1 -and $scopeSession.initial.scanScope.excludedPairs -eq 1) 'Only CSS compared; JS excluded'
        Show-BcComparisonViewer $scopeSession -EngineeringInteractionTest {
            param($w,$c)
            Assert-True ($c.Roots.Text.Contains('Escopo executado') -and $c.Files.Items.Count -eq 1) 'Results display the executed scope'
        }
        $scopeStream=[IO.MemoryStream]::new()
        try{
            $builtScope=Export-BcComparisonBundleToStream $scopeSession $scopeStream
            $verifiedScope=Test-BcComparisonBundleStream $scopeStream $scopeSession.id
            Assert-True ($builtScope.status -ceq 'BuiltExperimental' -and $verifiedScope.records -eq 1) 'Scoped result exports one record'
        }finally{$scopeStream.Dispose()}
    }finally{
        if($scopeWorker -and -not $scopeWorker.completed){
            Stop-BcComparisonWorker $scopeWorker
            [void]$scopeWorker.async.AsyncWaitHandle.WaitOne()
            try{[void](Complete-BcComparisonWorker $scopeWorker)}catch{}
        }
        Close-BcCurrentComparisonController $scopeController
        foreach($dir in @($a,$b)){foreach($name in @('scope.css','scope.js')){[IO.File]::Delete((Join-Path $dir $name))}}
    }
    Write-Host 'PASS scan scope modal, session, worker, viewer and export'
    $prefix=-join @(1..12|ForEach-Object {"common-$_"+[char]10})
    $suffix=-join @(13..24|ForEach-Object {"common-$_"+[char]10})
    [IO.File]::WriteAllText((Join-Path $a 'sample.skye'),($prefix+'before'+[char]10+$suffix))
    [IO.File]::WriteAllText((Join-Path $b 'sample.skye'),($prefix+'after'+[char]10+$suffix))
    # Exercise the actual modal progress path (not just the worker or XAML).
    # Synthetic files only; no interaction, clipboard, or real repositories.
    $controller=New-BcCurrentComparisonController
    $worker=$null
    try{
        $hashA=(Get-FileHash -LiteralPath (Join-Path $a 'sample.skye')).Hash
        $hashB=(Get-FileHash -LiteralPath (Join-Path $b 'sample.skye')).Hash
        $worker=Start-BcComparisonWorker -Controller $controller -A $a -B $b -WorkspaceDirectory $workspace
        $attempt=Show-BcWorkerProgress $worker
        Assert-True ($worker.completed -and $attempt.replaced -and -not $controller.busy -and $controller.current.status -ceq 'ObservedStable') 'Actual modal comparison completes and releases worker'
        $worker=Start-BcExportWorker -Session $controller.current -Directory $output
        $export=Show-BcWorkerProgress -Worker $worker -Title 'Exportação em execução' -InitialMessage 'Preparando pacote...'
        Assert-True ($worker.completed -and $export.status -ceq 'ExportedExperimental' -and [IO.File]::Exists($export.path) -and $export.sha256 -ceq (Get-FileHash -LiteralPath $export.path).Hash.ToLowerInvariant()) 'Actual modal export completes and releases worker'
        # A deliberately invalid owner fails before the timer is created. A
        # pre-cancelled export must still be joined and disposed by the modal.
        $source=[Threading.CancellationTokenSource]::new();$source.Cancel()
        $worker=Start-BcExportWorker -Session $controller.current -Directory $output -CancellationSource $source
        $rejected=$false
        try{Show-BcWorkerProgress -Worker $worker -Owner 'invalid owner'|Out-Null}catch{$rejected=$true}
        Assert-True ($rejected -and $worker.completed -and @(Get-ChildItem -LiteralPath $output -Force).Count -eq 1) 'Modal setup failure joins worker and publishes no additional ZIP'
        $firstId=$controller.current.id
        Show-BcComparisonViewer $controller.current -EngineeringInteractionTest {param($w,$c) Assert-True ($c.Files.Items.Count -eq 1) 'First view opened before repeat'}
        $worker=Start-BcComparisonWorker -Controller $controller -A $a -B $b -WorkspaceDirectory $workspace
        $attempt=Show-BcWorkerProgress $worker
        Assert-True ($worker.completed -and $attempt.replaced -and -not $controller.busy -and $controller.current.id -cne $firstId) 'Repeat same A/B/workspace after viewer close produces a fresh stable session'
        Show-BcComparisonViewer $controller.current -EngineeringInteractionTest {param($w,$c) Assert-True ($c.Files.Items.Count -eq 1) 'Second view reopened'}
        $failureText=$null
        try{throw [IO.IOException]::new('synthetic-repeat-failure')}catch{$failureText=Format-BcOperationFailure -Phase 'Varredura' -ErrorRecord $_}
        Assert-True ($failureText.Contains('synthetic-repeat-failure') -and $failureText.Contains('Varredura') -and $failureText.Contains('IOException')) 'Unexpected worker errors have a copyable diagnostic'
        Assert-True ((Get-FileHash -LiteralPath (Join-Path $a 'sample.skye')).Hash -ceq $hashA -and (Get-FileHash -LiteralPath (Join-Path $b 'sample.skye')).Hash -ceq $hashB) 'Modal operations preserve sources'
    }finally{
        if($worker -and -not $worker.completed){
            Stop-BcComparisonWorker $worker
            [void]$worker.async.AsyncWaitHandle.WaitOne()
            try{[void](Complete-BcComparisonWorker $worker)}catch{}
        }
        Close-BcCurrentComparisonController $controller
    }
    Assert-True (@(Get-ChildItem -LiteralPath $workspace -Force).Count -eq 0) 'Modal comparison backing disposed'
    Write-Host 'PASS actual WPF modal comparison, export, initialization failure and cleanup'
    $session=New-BcComparisonSession -A $a -B $b
    Assert-True ($session.status -ceq 'ObservedStable') 'WPF fixture stable'
    Show-BcComparisonViewer $session -EngineeringInteractionTest {
        param($window,$controls)
        Assert-True ($controls.Category.SelectedItem.Key -ceq 'ExceptEqual' -and $controls.Category.SelectedItem.Label -ceq 'Todas as divergências e pendências' -and $controls.Files.Items.Count -eq 1) 'Default ExceptEqual applied before initial display'
        Assert-True ($controls.Category.Items[1].Key -ceq 'Different' -and $controls.Category.Items[1].Label -ceq 'Arquivos diferentes') 'Translated filter label retains contract key'
        Assert-True ($controls.ContentKind.Items[5].Key -ceq 'DeclaredText' -and $controls.ContentKind.Items[5].Label -ceq 'Texto') 'Content filter label retains key'
        $controls.Category.SelectedIndex=2
        $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Files.Items.Count -eq 0) 'Equal filter uses key, not translated value'
        $controls.Category.SelectedIndex=1
        $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Files.Items.Count -eq 1 -and $controls.Files.Items[0].Category -ceq 'Different' -and $controls.Files.Items[0].CategoryLabel -ceq 'Arquivos diferentes') 'Localized row retains official category'
        Assert-True ($controls.Files.Items[0].ContentKindLabel -ceq 'Texto' -and $controls.Summary.Text.Contains('Arquivos diferentes: 1') -and $controls.PageInfo.Text -ceq '1-1 de 1') 'Localized summary and page range'
        $controls.FolderMode.IsChecked=$true
        $controls.FolderMode.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        $controls.SearchField.SelectedIndex=1;$controls.SearchMode.SelectedIndex=1;$controls.Query.Text='sample.skye'
        $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Query.IsEnabled -and $controls.Category.IsEnabled -and $controls.Files.Items.Count -eq 1) 'Exact file-name query works together with folder and category'
        $controls.Query.Text='sample'
        $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Files.Items.Count -eq 0) 'Exact query rejects substring'
        $controls.SearchMode.SelectedIndex=0
        Assert-True ($controls.Files.Items.Count -eq 1) 'Automatic contains search'
        $controls.ClearFilters.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Files.Items.Count -eq 1 -and -not $controls.Query.Text) 'Clear filters preserves current directory'
        $controls.FolderMode.IsChecked=$false
        $controls.FolderMode.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        $controls.Files.SelectedIndex=0
        Assert-True ($controls.Selected.Text -ceq 'sample.skye' -and $controls.Sections.Items.Count -eq 1) "Selection event: $($controls.Status.Text)"
        Assert-True (@($controls.Split.ItemsSource|Where-Object {$_.kind -ceq 'Context'}).Count -eq 2) 'Default folded equal context'
        $aligned=@($controls.Split.ItemsSource|Where-Object {$_.kind -ceq 'Aligned'})
        Assert-True ($aligned.Count -eq 1 -and $aligned[0].textA -ceq 'before' -and $aligned[0].textB -ceq 'after') 'Native split official aligned pair'
        Assert-True (-not $controls.Split.CanUserReorderColumns) 'Split columns fixed to preserve side identity'
        $selected=$controls.Files.SelectedItem;$source=$controls.Split.ItemsSource;$section=$controls.Sections.SelectedItem
        $controls.ToggleSidebar.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.NavigationPanel.Visibility -eq 'Collapsed' -and $controls.FileColumn.Width.Value -eq 0 -and $controls.GlobalFilters.Visibility -eq 'Visible') 'Compact layout collapses only file navigation'
        $controls.ToggleFocus.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.GlobalFilters.Visibility -eq 'Collapsed' -and $controls.HeaderDetails.Visibility -eq 'Collapsed') 'Focus removes global controls'
        $controls.ToggleFocus.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.NavigationPanel.Visibility -eq 'Collapsed' -and $controls.GlobalFilters.Visibility -eq 'Visible') 'Focus restores prior compact state'
        $controls.ToggleSidebar.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.NavigationPanel.Visibility -eq 'Visible' -and $controls.FileColumn.MinWidth -eq 200 -and [object]::ReferenceEquals($source,$controls.Split.ItemsSource) -and [object]::ReferenceEquals($selected,$controls.Files.SelectedItem) -and [object]::ReferenceEquals($section,$controls.Sections.SelectedItem)) 'Restore preserves selected file, section and evidence page'
        Assert-True ($controls.WrapLines.IsChecked -and $controls.Split.Tag -ceq 'Wrap') 'Wrap is enabled by default'
        $controls.WrapLines.IsChecked=$true;$controls.WrapLines.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Split.Tag -ceq 'Wrap' -and $controls.Split.Columns[1].Width.IsStar -and [object]::ReferenceEquals($source,$controls.Split.ItemsSource)) 'Visual wrapping does not reproject evidence'
        $controls.WrapLines.IsChecked=$false;$controls.WrapLines.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Split.Columns[1].Width.IsSizeToCells -and $controls.Split.Tag -ceq 'Scroll') 'Long line mode uses content width with local scrolling'
        $controls.ZoomIn.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Split.FontSize -eq 14 -and $controls.WorkbookRows.FontSize -eq 14) 'Evidence zoom applies across tabs'
        $controls.ZoomReset.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Split.FontSize -eq 13 -and $controls.ZoomReset.Content -ceq '100%') 'Zoom reset'
        $controls.ChangeNext.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Split.CurrentCell.IsValid -and $controls.Split.CurrentCell.Item.kind -ceq 'Aligned') "Split change navigation: $($controls.Status.Text)"
        $controls.Mode.SelectedIndex=1
        Assert-True ($controls.Unified.Visibility -eq [Windows.Visibility]::Visible -and $controls.Split.Visibility -eq [Windows.Visibility]::Collapsed) 'Mode event'
        $controls.DiffQuery.Text='common-1'
        $controls.DiffFind.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True (-not $controls.FoldContext.IsChecked -and $controls.Unified.SelectedItem.original -ceq ('common-1'+[char]10)) "Search reveals hidden context: $($controls.Status.Text)"
        $controls.ChangeNext.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Unified.SelectedItem.original -ceq ('before'+[char]10)) 'Change navigation from search hit'
        Assert-True ((Get-BcCapturedLineForCopy $controls.Unified.SelectedItem) -ceq ('before'+[char]10)) 'Clipboard projection preserves terminator (no clipboard access)'
        $controls.FoldContext.IsChecked=$true
        $controls.FoldContext.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True (@($controls.Unified.ItemsSource|Where-Object {$_.kind -ceq 'Context'}).Count -eq 2) 'Refold context event'
        $controls.Files.SelectedIndex=-1;$controls.Files.SelectedIndex=0
        Assert-True ($controls.Mode.SelectedIndex -eq 1 -and $controls.Unified.ItemsSource.Count -gt 0) 'User diff mode survives reselection'
    }
    # Isolated metadata and actual context-menu actions, without touching
    # the runner clipboard. A right-click target is intentionally not selected.
    $copyA=Join-Path $root 'copy-A';$copyB=Join-Path $root 'copy-B'
    foreach($dir in @($copyA,$copyB)){
        [void][IO.Directory]::CreateDirectory((Join-Path $dir 'nested'))
    }
    [IO.File]::WriteAllBytes((Join-Path $copyA 'nested\pair.bin'),[byte[]]@(1,2,3))
    [IO.File]::WriteAllBytes((Join-Path $copyB 'nested\pair.bin'),[byte[]]@(4,5,6))
    [IO.File]::WriteAllText((Join-Path $copyA 'only-a.txt'),'A')
    [IO.File]::WriteAllBytes((Join-Path $copyB 'only-b.png'),[byte[]]@(7,8,9))
    $copySession=New-BcComparisonSession -A $copyA -B $copyB
    $copied=[Collections.Generic.List[string]]::new()
    try{
        Assert-True ($copySession.status -ceq 'ObservedStable') 'Path-copy fixture stable'
        Show-BcComparisonViewer $copySession -EngineeringClipboard {param($value) $copied.Add($value)} -EngineeringInteractionTest {
            param($window,$controls,$viewerState)
            $menu=$controls.FilePathMenu
            $rowStyleMenu=@($controls.Files.RowStyle.Setters|Where-Object {$_.Property -eq [Windows.FrameworkElement]::ContextMenuProperty})
            Assert-True ($rowStyleMenu.Count -eq 1 -and [object]::ReferenceEquals($rowStyleMenu[0].Value,$menu)) 'File row context menu wired'
            $controls.Files.SelectedItem=@($controls.Files.Items|Where-Object {$_.Path -ceq 'only-a.txt'})[0]
            $selected=$controls.Files.SelectedItem
            $target=[Windows.Controls.DataGridRow]::new()
            $target.DataContext=@($controls.Files.Items|Where-Object {$_.Path -ceq 'nested\pair.bin'})[0]
            Assert-True ($null -ne $target.DataContext) 'Nested pair visible'
            $menu.PlacementTarget=$target
            $menu.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.ContextMenu]::OpenedEvent))
            Assert-True ($menu.Items[0].IsEnabled -and $menu.Items[1].IsEnabled -and $menu.Items[2].IsEnabled -and $menu.Items[4].IsEnabled) 'Paired path actions enabled'
            foreach($index in @(0,1,2,4)){
                $menu.Items[$index].RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.MenuItem]::ClickEvent))
            }
            $expectedA=Join-Path $copyA 'nested\pair.bin'
            $expectedB=Join-Path $copyB 'nested\pair.bin'
            Assert-True ($copied.Count -eq 4 -and $copied[0] -ceq $expectedA -and $copied[1] -ceq $expectedB -and $copied[2] -ceq ($expectedA+[Environment]::NewLine+$expectedB) -and $copied[3] -ceq 'nested\pair.bin') 'Exact absolute A/B, both and relative clipboard payloads'
            Assert-True ([object]::ReferenceEquals($controls.Files.SelectedItem,$selected)) 'Context menu does not force detail selection'
            $target.DataContext=$selected
            $menu.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.ContextMenu]::OpenedEvent))
            Assert-True ($menu.Items[0].IsEnabled -and -not $menu.Items[1].IsEnabled -and -not $menu.Items[2].IsEnabled -and $null -eq $menu.Items[1].Tag) 'Only A cannot copy nonexistent B'
            $target.DataContext=@($controls.Files.Items|Where-Object {$_.Path -ceq 'only-b.png'})[0]
            $menu.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.ContextMenu]::OpenedEvent))
            Assert-True (-not $menu.Items[0].IsEnabled -and $menu.Items[1].IsEnabled -and -not $menu.Items[2].IsEnabled -and $menu.Items[1].Tag -ceq (Join-Path $copyB 'only-b.png')) 'Only B binary image path without decoding'
            $target.DataContext=$null
            $menu.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.ContextMenu]::OpenedEvent))
            Assert-True (-not $menu.Items[0].IsEnabled -and -not $menu.Items[1].IsEnabled -and -not $menu.Items[4].IsEnabled) 'No stale clipboard target'
        }
    }finally{if($copySession.store){$copySession.store.Dispose()}}
    [IO.File]::WriteAllText((Join-Path $a 'invalid.skye'),'valid')
    [IO.File]::WriteAllBytes((Join-Path $b 'invalid.skye'),[byte[]]@(255))
    $diagnostic=New-BcComparisonSession -A $a -B $b -RetainDiagnosticPartial
    try{
        Assert-True ($diagnostic.status -ceq 'Partial' -and $diagnostic.diagnosticOnly) 'Diagnostic fixture'
        Show-BcComparisonViewer $diagnostic -EngineeringInteractionTest {
            param($window,$controls)
            Assert-True (-not $controls.Export.IsEnabled -and -not $controls.CopyLine.IsEnabled -and $controls.SessionNotice.Text.Contains('PARCIAL')) 'Diagnostic warning and action restrictions'
            Assert-True ($controls.IncompleteDiagnostics.IsEnabled) 'Incomplete summary enabled for retained partial session'
            $null=Show-BcIncompleteDiagnostics $diagnostic $null -EngineeringInteractionTest {
                param($dialog,$dc,$summary)
                Assert-True ($summary.UniqueFiles -eq 1 -and $summary.Occurrences -eq 1 -and $dc.Causes.Items.Count -eq 1 -and $dc.Paths.Items.Count -eq 1) 'Diagnostic modal counts and cause filter'
                Assert-True ($dc.ExportDiagnostic.IsEnabled) 'Explicit technical log action available'
                Assert-True ($dc.Paths.Items[0].Path -ceq 'invalid.skye' -and $dc.Causes.Items[0].Cause -cin @('Unclassified','TextEncoding')) 'Non-budget cause does not suggest increasing limits'
                $dc.Paths.SelectedIndex=0
                Assert-True ($dc.Locate.IsEnabled) 'Locate affected file available'
            }
            $controls.IncompleteOnly.IsChecked=$true
            $controls.IncompleteOnly.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.Files.Items.Count -eq 1 -and $controls.Files.Items[0].Incomplete) 'Diagnostic filter event'
        }
    }finally{if($diagnostic.store){$diagnostic.store.Dispose()}}
    # Same external length, distinct ZIP timestamps, identical internal bytes.
    foreach($side in @('A','B')){
        $dir=if($side -ceq 'A'){$a}else{$b}
        $day=if($side -ceq 'A'){1}else{2}
        $stream=[IO.File]::Open((Join-Path $dir 'packaging.zip'),[IO.FileMode]::CreateNew)
        $zip=$null
        try{
            $zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
            $entry=$zip.CreateEntry('same.txt');$entry.LastWriteTime=[DateTimeOffset]::new(2024,1,$day,0,0,0,[TimeSpan]::Zero)
            $data=$entry.Open();try{$data.WriteByte(65)}finally{$data.Dispose()}
            for($i=0;$i -lt 100;$i++){
                $extra=$zip.CreateEntry(('member-{0:D3}.txt' -f $i));$extra.LastWriteTime=[DateTimeOffset]::new(2024,1,$day,0,0,0,[TimeSpan]::Zero)
                $data=$extra.Open();try{$data.WriteByte(65)}finally{$data.Dispose()}
            }
            $entry=$zip.CreateEntry('Definition_Uuid.xml');$entry.LastWriteTime=[DateTimeOffset]::new(2024,1,$day,0,0,0,[TimeSpan]::Zero)
            $xml=[Text.Encoding]::UTF8.GetBytes('<Product name="Fixture" modelType="api"><UUID>literal</UUID><TargetUUID>literal</TargetUUID><TargetUUID>external</TargetUUID></Product>')
            $data=$entry.Open();try{$data.Write($xml,0,$xml.Length)}finally{$data.Dispose()}
        }finally{if($zip){$zip.Dispose()}else{$stream.Dispose()}}
        [IO.File]::Delete((Join-Path $dir 'invalid.skye'))
    }
    $zipSession=New-BcComparisonSession -A $a -B $b
    try{
        Assert-True ($zipSession.status -ceq 'ObservedStable') 'ZIP presentation fixture stable'
        Show-BcComparisonViewer $zipSession -EngineeringInteractionTest {
            param($window,$controls,$viewerState)
            $controls.Category.SelectedIndex=1
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.ReviewFilter.SelectedValue='NoReviewTrigger'
            Assert-True ($controls.Files.Items.Count -eq 1 -and $controls.Files.Items[0].Path -ceq 'packaging.zip' -and $viewerState.appliedFilter.ReviewPriority -ceq 'NoReviewTrigger') 'Review selector applies global filter'
            $controls.ReviewFilter.SelectedValue='ReviewHigh'
            Assert-True ($controls.Files.Items.Count -eq 1 -and $controls.Files.Items[0].ReviewPriority -ceq 'ReviewHigh') 'High review selector includes standalone text'
            $controls.ReviewFilter.SelectedIndex=0
            $row=@($controls.Files.Items|Where-Object {$_.Path -ceq 'packaging.zip'})[0]
            Assert-True ($row.SizeA -eq $row.SizeB -and $row.Category -ceq 'Different' -and $row.PackageCondition -ceq 'PackagingOnly') 'Binary difference and packaging distinction'
            Assert-True ($row.DefinitionReview -ceq 'NoReviewTrigger' -and $row.ReviewPriorityLabel -ceq 'Sem prioridade de revisão' -and @($controls.Files.Columns|Where-Object {$_.Header -ceq 'Prioridade de revisão'}).Count -eq 1) 'Review classification travels through session index to the viewer'
            $controls.Files.SelectedItem=$row
            Assert-True ($controls.Overview.Text.Contains('Revisão da Definition: Sem prioridade de revisão')) 'Review detail visible'
            Assert-True ($controls.EvidenceTabs.SelectedItem -eq $controls.OverviewTab -and $controls.NoDiff.Text.Contains('Somente empacotamento') -and $controls.Overview.Text.Contains('Entradas internas - Diferente: 0')) 'No blank diff; summary explains verified member equality'
            Assert-True (-not $viewerState.uuidLoaded -and -not $viewerState.rawLoaded -and -not $viewerState.structureLoaded) 'Hidden technical tabs are not eagerly materialized'
            $controls.EvidenceTabs.SelectedItem=$controls.UuidTab
            Assert-True ($viewerState.uuidLoaded -and $controls.UuidTab.Visibility -eq [Windows.Visibility]::Visible -and $controls.UuidRows.Items.Count -eq 6 -and -not $controls.OpenExport.IsEnabled) 'UUID grid and voluntary export-folder action'
            Assert-True ($controls.Members.Items.Count -eq 100 -and $viewerState.memberTotal -eq 102 -and $controls.MemberNext.IsEnabled) 'ZIP members bounded first page'
            $controls.MemberQuery.Text='pending-no-match'
            $controls.MemberNext.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.Members.Items.Count -eq 2 -and $viewerState.memberOffset -eq 100 -and -not $viewerState.memberQuery) 'ZIP next page preserves applied filter'
            $controls.MemberApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.Members.Items.Count -eq 0) 'ZIP no stale members'
            $controls.MemberQuery.Text='member-099'
            $controls.MemberApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.Members.Items.Count -eq 1 -and $controls.Members.Items[0].path -ceq 'member-099.txt') 'ZIP path query'
            $controls.MemberCondition.SelectedValue='ExceptEqual'
            Assert-True ($controls.Members.Items.Count -eq 0) 'ZIP combined condition filter'
            $controls.UuidSide.SelectedValue='B';$controls.UuidResolution.SelectedValue='Missing';$controls.UuidQuery.Text='external'
            $controls.UuidApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.UuidRows.Items.Count -eq 1 -and $controls.UuidRows.Items[0].side -ceq 'B' -and $controls.UuidRows.Items[0].value -ceq 'external') 'UUID filter event uses captured literal evidence'
            Assert-True ($controls.UuidRows.Items[0].resolutionLabel -ceq 'Não localizada' -and -not $controls.UuidRows.AutoGenerateColumns) 'UUID labels localized without changing literal keys or duplicating columns'
            # Page navigation must use the last applied scope, not a pending query edit.
            $viewerState.limit=1
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($viewerState.total -eq 2 -and $controls.Next.IsEnabled) 'Two filtered rows span two pages'
            $controls.Query.Text='pending-no-match'
            $controls.Next.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($viewerState.total -eq 2 -and $viewerState.offset -eq 1 -and -not $viewerState.appliedFilter.Query -and $controls.Query.Text -ceq 'pending-no-match' -and $controls.Files.Items.Count -eq 1) 'Next page preserves applied filter snapshot and pending text'
            $controls.Previous.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($viewerState.offset -eq 0 -and $viewerState.total -eq 2 -and -not $viewerState.appliedFilter.Query) 'Previous page preserves applied filter snapshot'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($viewerState.total -eq 0 -and $viewerState.appliedFilter.Query -ceq 'pending-no-match') 'Explicit Apply commits edited query'
            $viewerState.limit=100
            $controls.Query.Text='PACKAGING.ZIP'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($viewerState.total -eq 1) 'Default case-insensitive filename search'
            $controls.CaseSensitive.IsChecked=$true
            $controls.CaseSensitive.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($viewerState.total -eq 0) 'Case-sensitive search rejects different case'
            $controls.Query.Text='packaging.zip'
            $controls.ContentKind.SelectedItem=@($controls.ContentKind.Items|Where-Object {$_.Key -ceq 'Zip'})[0]
            $controls.PackageFilter.SelectedItem=@($controls.PackageFilter.Items|Where-Object {$_.Key -ceq 'PackagingOnly'})[0]
            Assert-True ($viewerState.total -eq 1 -and $viewerState.appliedFilter.PackageCondition -ceq 'PackagingOnly' -and $viewerState.appliedFilter.ContentKind -ceq 'Zip') 'Combined case, query, content and package conditions'
        }
    }finally{if($zipSession.store){$zipSession.store.Dispose()}}
    # Multi-member review and actual TXT worker/modal handler in one fresh session.
    foreach($side in @('A','B')){
        $dir=if($side -ceq 'A'){$a}else{$b}
        $stream=[IO.File]::Open((Join-Path $dir 'review.zip'),[IO.FileMode]::CreateNew)
        $zip=$null
        try{
            $zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
            foreach($name in @('one.skye','two.txt','binary.bin')){
                $entry=$zip.CreateEntry($name);$data=$entry.Open()
                try{
                    $bytes=if($name -ceq 'binary.bin'){[byte[]]@(0,255,$(if($side -ceq 'A'){1}else{2}))}else{[Text.Encoding]::UTF8.GetBytes("value=$side")}
                    $data.Write($bytes,0,$bytes.Length)
                }finally{$data.Dispose()}
            }
            if($side -ceq 'A'){$entry=$zip.CreateEntry('exclusive.txt');$data=$entry.Open();try{$data.WriteByte(65)}finally{$data.Dispose()}}
        }finally{if($zip){$zip.Dispose()}else{$stream.Dispose()}}
    }
    $reviewSession=New-BcComparisonSession -A $a -B $b -WorkspaceDirectory $workspace
    try{
        Assert-True ($reviewSession.status -ceq 'ObservedStable') 'Multi-member review fixture stable'
        $exportDir=Join-Path $root 'Review TXT';[void][IO.Directory]::CreateDirectory($exportDir)
        Show-BcComparisonViewer $reviewSession -EngineeringExportSelection {param($scope) @{Directory=$exportDir}} -EngineeringInteractionTest {
            param($window,$controls,$viewerState)
            $controls.Query.Text='review.zip'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.Files.SelectedIndex=0
            Assert-True ($viewerState.memberPendingCount -eq 4 -and $viewerState.memberWithoutText -eq 1 -and $viewerState.reviewableCount -eq 3 -and $controls.SectionPosition.Text -ceq '1 de 3') "Review coverage and initial position: $($controls.ReviewInfo.Text) / $($controls.Status.Text)"
            Assert-True ($controls.Sections.SelectedItem.label -ceq 'exclusive.txt — somente A; B inexistente' -and $controls.Sections.SelectedItem.rows.Count -eq 1 -and $controls.Sections.SelectedItem.rows[0].Kind -ceq 'Remove' -and $controls.Sections.SelectedItem.rows[0].Text -ceq 'A' -and $null -eq $controls.Sections.SelectedItem.rows[0].LineB) 'Exclusive ZIP member is a reviewable unilateral section with no invented B line'
            Assert-True ($viewerState.reviewed.Count -eq 0 -and $controls.SectionNext.IsEnabled) 'Selection is not a review'
            $controls.MarkReviewed.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($viewerState.reviewed.Count -eq 1 -and $controls.Sections.SelectedItem.reviewLabel.StartsWith('[Revisada]') -and $controls.ReviewInfo.Text.Contains('1/3')) 'Explicit mark and count'
            $controls.SectionNext.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.SectionPosition.Text -ceq '2 de 3' -and $controls.SectionPrev.IsEnabled -and $controls.SectionNext.IsEnabled -and $viewerState.reviewed.Count -eq 1) 'Sequential navigation never marks'
            $controls.SectionNext.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.SectionPosition.Text -ceq '3 de 3' -and -not $controls.SectionNext.IsEnabled -and $viewerState.reviewed.Count -eq 1) 'Third section reached without automatic review'
            $controls.SectionPrev.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.ExportList.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $txt=@(Get-ChildItem -LiteralPath $exportDir -Filter '*.txt')
            Assert-True ($txt.Count -eq 1 -and [IO.File]::ReadAllText($txt[0].FullName).Trim() -ceq 'review.zip' -and $controls.Status.Text.StartsWith('TXT exportado:') -and $controls.GlobalFilters.IsEnabled -and -not $viewerState.exportListBusy) "Actual TXT export and controls restored: $($controls.Status.Text)"
            $controls.Category.SelectedIndex=2
            Assert-True ($viewerState.total -eq 0 -and $controls.FilterInfo.Text.Contains('0 registros')) 'Change condition immediately after TXT'
            $controls.ClearFilters.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($viewerState.total -eq 3 -and $controls.Files.Items.Count -eq 3) 'Clear filters after TXT'
            $controls.Query.Text='review.zip'
            Assert-True ($controls.FilterInfo.Text.Contains('Pesquisa editada')) 'Pending query is explicit'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.Files.SelectedIndex=0
            Assert-True ($controls.ReviewInfo.Text.Contains('1/3') -and $viewerState.reviewed.Count -eq 1) 'Marks survive filter and reselection'
            $controls.MarkReviewed.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($viewerState.reviewed.Count -eq 0 -and $controls.ReviewInfo.Text.Contains('0/3')) 'Review reversible'
        }
    }finally{if($reviewSession.store){$reviewSession.store.Dispose()}}
    $imageA=Join-Path $root 'image-A';$imageB=Join-Path $root 'image-B'
    foreach($dir in @($imageA,$imageB)){[void][IO.Directory]::CreateDirectory($dir)}
    $png=[Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC')
    [IO.File]::WriteAllBytes((Join-Path $imageA 'a.png'),$png)
    [IO.File]::WriteAllBytes((Join-Path $imageB 'b.png'),$png)
    $imageSession=New-BcComparisonSession -A $imageA -B $imageB
    try{
        Assert-True ($imageSession.status -ceq 'ObservedStable') 'Unilateral PNG session stable'
        Show-BcComparisonViewer $imageSession -EngineeringInteractionTest {
            param($window,$controls)
            $controls.Files.SelectedIndex=0
            Assert-True ($controls.EvidenceTabs.SelectedItem -eq $controls.ImageTab -and $null -ne $controls.ImageA.Source -and $null -eq $controls.ImageB.Source -and $controls.ImageLabelB.Text.Contains('inexistente')) 'PNG A displays without synthetic B'
            $controls.Files.SelectedIndex=1
            Assert-True ($null -eq $controls.ImageA.Source -and $null -ne $controls.ImageB.Source -and $controls.ImageLabelA.Text.Contains('inexistente')) 'Switch to B clears previous A image'
        }
    }finally{if($imageSession.store){$imageSession.store.Dispose()}}
    # Two different valid raster bytes; normal binary comparison does not
    # embed them, WPF verifies the current disk bytes on demand.
    $gifA=[Convert]::FromBase64String('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7')
    $gifB=[Convert]::FromBase64String('R0lGODlhAQABAIAAAAD/AP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7')
    [IO.File]::WriteAllBytes((Join-Path $imageA 'paired.gif'),$gifA)
    [IO.File]::WriteAllBytes((Join-Path $imageB 'paired.gif'),$gifB)
    # Valid raster bytes under a misleading extension and unrelated cwd.
    [IO.File]::WriteAllBytes((Join-Path $imageA 'mismatch.jpg'),$png)
    [IO.File]::WriteAllBytes((Join-Path $imageB 'mismatch.jpg'),$gifB)
    # Synthetic SVG matching the required feature families, not client content.
    $svgA='<svg xmlns="http://www.w3.org/2000/svg" width="120" height="80.5" viewBox="0 0 120 80.5"><defs><clipPath id="clip"><rect width="120" height="80.5" rx="5" fill="none" stroke="#000"/></clipPath></defs><g transform="translate(-2 -3)"><g transform="translate(2 3)" clip-path="url(#clip)" opacity="0.8"><path fill="#f00" d="M0,0H120V80.5H0Z"/><path fill="none" stroke="#123456" stroke-width="2" d="M1,2C20,40 30,10 40,20A5,5,0,0,1,50,30"/></g></g></svg>'
    $svgB=$svgA.Replace('#f00','#0f0')
    [IO.File]::WriteAllText((Join-Path $imageA 'vector.png'),$svgA)
    [IO.File]::WriteAllText((Join-Path $imageB 'vector.png'),$svgB)
    $unsafe='<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><script>ignored</script></svg>'
    [IO.File]::WriteAllText((Join-Path $imageA 'unsafe.svg'),$unsafe)
    [IO.File]::WriteAllText((Join-Path $imageB 'unsafe.svg'),$unsafe.Replace('ignored','blocked'))
    [IO.File]::WriteAllBytes((Join-Path $imageA 'invalid.png'),[byte[]]@(1,2,3))
    [IO.File]::WriteAllBytes((Join-Path $imageB 'invalid.png'),[byte[]]@(4,5,6))
    $imageSession=New-BcComparisonSession -A $imageA -B $imageB
    $previousLocation=Get-Location;$previousCwd=[Environment]::CurrentDirectory
    try{
        Set-Location -LiteralPath $workspace
        [Environment]::CurrentDirectory=$workspace
        Show-BcComparisonViewer $imageSession -EngineeringInteractionTest {
            param($window,$controls,$viewerState)
            $controls.Query.Text='paired.gif'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.Files.SelectedIndex=0
            Assert-True ($controls.EvidenceTabs.SelectedItem -eq $controls.ImageTab -and $null -ne $controls.ImageA.Source -and $null -ne $controls.ImageB.Source) ('Paired binary previews: '+$controls.ImageNotice.Text+' '+$controls.Status.Text)
            [IO.File]::WriteAllBytes((Join-Path $imageA 'paired.gif'),$gifB)
            $controls.Files.SelectedIndex=-1;$controls.Files.SelectedIndex=0
            Assert-True ($null -eq $controls.ImageA.Source -and $null -ne $controls.ImageB.Source -and $controls.ImageLabelA.Text.Contains('indisponível')) 'Changed source image not presented as session evidence'
            $controls.Query.Text='mismatch.jpg'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.Files.SelectedIndex=0
            Assert-True ($null -ne $controls.ImageA.Source -and $null -ne $controls.ImageB.Source -and $controls.ImageLabelA.Text.Contains('PNG') -and $controls.ImageLabelB.Text.Contains('GIF')) ('Signature dispatch and absolute preview read independent of both working directories: '+$controls.ImageNotice.Text)
            Assert-True ($controls.Files.SelectedItem.Path -ceq 'mismatch.jpg' -and $controls.Selected.Text -ceq 'mismatch.jpg') 'Preview absolute path never replaces relative identity'
            $controls.Query.Text='invalid.png'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.Files.SelectedIndex=0
            Assert-True ($null -eq $controls.ImageA.Source -and $null -eq $controls.ImageB.Source -and $controls.ImageWarningA.Text.Contains('Unknown') -and $controls.ImageWarningA.Visibility -eq 'Visible') 'Unrecognized content is not rendered from its extension'
            $controls.Query.Text='vector.png'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.Files.SelectedIndex=0
            Assert-True ($controls.Files.SelectedItem.ContentKind -ceq 'SvgXml' -and $viewerState.selectedView.detail.file.TextPolicy -ceq 'DetectedSvgContent' -and $viewerState.selectedView.detail.xmlStructure.status -ceq 'Different' -and $controls.Sections.Items.Count -gt 0) 'Detected SVG uses original text and structure engines'
            Assert-True ($controls.EvidenceTabs.SelectedItem -eq $controls.ImageTab -and $controls.ImageA.Source -is [Windows.Media.DrawingImage] -and $controls.ImageB.Source -is [Windows.Media.DrawingImage]) ('SVG vector preview: '+$controls.ImageNotice.Text)
            Assert-True ([Math]::Abs($controls.ImageA.Source.Width-120) -lt 0.01 -and [Math]::Abs($controls.ImageA.Source.Height-80.5) -lt 0.01 -and $controls.ImageA.StretchDirection -eq 'DownOnly' -and $controls.ImageB.StretchDirection -eq 'DownOnly') 'Original viewport dimensions and proportional downscale only'
            Assert-True ($controls.ImagePropertiesA.Text.Contains('SVG') -and $controls.ImagePropertiesA.Text.Contains('.png') -and $controls.ImagePropertiesB.Text.Contains('SVG') -and $controls.ImagePropertiesA.ToolTip -match 'SHA-256: [a-f0-9]{64}') 'Separate image properties'
            Assert-True ($controls.ImageWarningA.Visibility -eq 'Visible' -and $controls.ImageWarningB.Visibility -eq 'Visible' -and $controls.ImageWarningA.Text.Contains('incompatível') -and $controls.ImageWarningA.Foreground.Color -eq [Windows.Media.ColorConverter]::ConvertFromString('#b42318')) 'Mismatch highlighted separately on each side'
            Assert-True ($controls.ImagePropertiesA.Text.Contains('bytes') -and $controls.ImagePropertiesA.ToolTip.Contains('Tamanho exato:')) 'Readable byte size and detailed tooltip'
            $controls.Query.Text='unsafe.svg'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.Files.SelectedIndex=0
            Assert-True ($controls.ImageTab.Visibility -eq 'Visible' -and $null -eq $controls.ImageA.Source -and $null -eq $controls.ImageB.Source -and $controls.ImageWarningA.Text.Contains('script') -and $controls.ImageWarningA.Visibility -eq 'Visible') 'Active SVG unsupported; no partial rendering'
        }
    }finally{Set-Location -LiteralPath $previousLocation.Path;[Environment]::CurrentDirectory=$previousCwd;if($imageSession.store){$imageSession.store.Dispose()}}
    $excelFixture=& (Join-Path $PSScriptRoot 'New-HomologationFixture.ps1')
    $excelSession=$null
    try{
        $excelSession=New-BcComparisonSession -A $excelFixture.A -B $excelFixture.B -WorkspaceDirectory $excelFixture.workspace
        Assert-True ($excelSession.status -ceq 'ObservedStable') 'Excel preview fixture stable'
        Show-BcComparisonViewer $excelSession -EngineeringInteractionTest {
            param($window,$controls,$viewerState)
            $controls.Query.Text='valid.xlsx'
            $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $controls.Files.SelectedIndex=0
            Assert-True ($controls.WorkbookTab.Visibility -eq [Windows.Visibility]::Visible -and $controls.EvidenceTabs.SelectedItem -eq $controls.WorkbookTab) "Excel preview automatically visible: $($controls.Status.Text)"
            Assert-True ($controls.WorkbookCategory.SelectedValue -ceq 'Content') 'Excel defaults to confirmed content; pending count separately visible'
            $controls.WorkbookSheet.SelectedIndex=1;$controls.WorkbookQuery.Text='A1'
            $controls.WorkbookApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.WorkbookRows.Items.Count -eq 1 -and $controls.WorkbookRows.Items[0].A -ceq '1' -and $controls.WorkbookRows.Items[0].B -ceq '2') 'Excel WPF cell filter and values'
            Assert-True (@($controls.WorkbookRows.Items[0].formulaSegmentsA|Where-Object {$_.changed -and $_.text -ceq '1' -and $_.tone -ceq 'Remove'}).Count -eq 1 -and @($controls.WorkbookRows.Items[0].formulaSegmentsB|Where-Object {$_.changed -and $_.text -ceq '2' -and $_.tone -ceq 'Add'}).Count -eq 1) 'Excel WPF literal value has exact highlight on both sides'
            $controls.WorkbookCondition.SelectedValue='OnlyA'
            Assert-True ($controls.WorkbookRows.Items.Count -eq 0) 'Excel condition filter excludes Different'
            $controls.WorkbookCondition.SelectedValue='Different'
            Assert-True ($controls.WorkbookRows.Items.Count -eq 1) 'Excel condition filter restores Different'
            $controls.WorkbookQuery.Text='not-found'
            $controls.WorkbookApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.WorkbookRows.Items.Count -eq 0) 'Excel WPF no stale rows'
            $controls.WorkbookQuery.Text='B1'
            $controls.WorkbookApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.WorkbookRows.Items.Count -eq 1 -and @($controls.WorkbookRows.Items[0].formulaSegmentsA|Where-Object {$_.changed}).Count -gt 0) 'WPF content formula has exact inline segments'
            $controls.WorkbookRows.SelectedIndex=0
            Assert-True $controls.WorkbookCellEvidence.IsEnabled 'Selected cell exposes technical evidence action'
            $controls.WorkbookCellEvidence.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.WorkbookCategory.SelectedValue -ceq 'All' -and $controls.WorkbookSearchMode.SelectedValue -ceq 'Address' -and $controls.WorkbookQuery.Text -ceq 'B1') 'Cell evidence uses exact sheet/address and full technical category'
            $controls.WorkbookQuery.Text='B1'
            $controls.WorkbookApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $formula=@($controls.WorkbookRows.Items|Where-Object {$_.property -ceq 'Formula'})[0]
            Assert-True ($formula.A -ceq '1+1' -and $formula.B -ceq '2*1' -and $formula.displayA.Contains('=1+1') -and $formula.displayB.Contains('=2*1') -and $formula.displayA.Contains('Valor em cache (sem recálculo): 2') -and $formula.displayB.Contains('Valor em cache (sem recálculo): 2')) 'WPF formula and unchanged cache on both sides'
            Assert-True (-not $viewerState.rawLoaded -and $controls.Raw.Text -ceq '' -and $null -eq $viewerState.selectedView.json) 'Workbook selection releases raw JSON and does not populate hidden control'
            $controls.EvidenceTabs.SelectedItem=$controls.RawTab
            Assert-True ($viewerState.rawLoaded -and $controls.Raw.Text -ceq $excelSession.store.Read($controls.Files.SelectedItem.Id)) 'Deferred raw tab preserves exact sealed JSON'
            $raw=ConvertFrom-Json $controls.Raw.Text
            $rawFormula=@($raw.workbook.rows|Where-Object {$_.cell -ceq 'B1' -and $_.property -ceq 'Formula'})[0]
            Assert-True ((Format-BcWorkbookSide $rawFormula A) -ceq $formula.displayA -and (Format-BcWorkbookSide $rawFormula B) -ceq $formula.displayB) 'WPF formula matches captured JSON'
            $expectedA=$formula.displayA;$expectedB=$formula.displayB;$id=$controls.Files.SelectedItem.Id
            $stream=[IO.MemoryStream]::new();$archive=$null
            try{
                Export-BcComparisonBundleToStream $excelSession $stream -Filter @{Query='valid.xlsx';SearchMode='Exact';NameOnly=$true} -PageSize 1|Out-Null
                $verified=Test-BcComparisonBundleStream $stream $excelSession.id
                Assert-True ($verified.records -eq 1) 'Filtered workbook export integrity'
                $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read,$true)
                $pages=@($archive.Entries|Where-Object {$_.FullName -cmatch ('^workbook-'+$id+'-1-[0-9]+\.html$')})
                Assert-True ($pages.Count -eq $raw.workbook.rows.Count -and $pages.Count -gt 1) 'Every workbook difference has its own page at PageSize 1'
                $html=(@(foreach($page in $pages){$reader=[IO.StreamReader]::new($page.Open());try{$reader.ReadToEnd()}finally{$reader.Dispose()}}) -join '')
                Assert-True ($html.Contains([Net.WebUtility]::HtmlEncode($expectedA)) -and $html.Contains([Net.WebUtility]::HtmlEncode($expectedB))) 'Exported HTML uses exactly WPF formula presentation'
                $contentPages=@($archive.Entries|Where-Object {$_.FullName -cmatch ('^workbook-content-'+$id+'-1-[0-9]+\.html$')})
                Assert-True ($contentPages.Count -eq $raw.workbook.contentRows.Count -and $contentPages.Count -ge 2) 'Every projected cell has an export page at PageSize 1'
                $contentHtml=(@(foreach($page in $contentPages){$reader=[IO.StreamReader]::new($page.Open());try{$reader.ReadToEnd()}finally{$reader.Dispose()}}) -join '')
                Assert-True ($contentHtml.Contains('<mark>') -and $contentHtml.Contains([Net.WebUtility]::HtmlEncode('Origem: Expressão literal armazenada'))) 'Content export shows captured inline marks and expression origin'
                $valuePageHtml=@(foreach($page in $contentPages){$reader=[IO.StreamReader]::new($page.Open());try{$pageHtml=$reader.ReadToEnd();if($pageHtml.Contains('<pre>A1</pre>')){$pageHtml}}finally{$reader.Dispose()}})
                Assert-True ($valuePageHtml.Count -eq 1 -and $valuePageHtml[0].Contains('<pre><mark>1</mark></pre>') -and $valuePageHtml[0].Contains('<pre><mark>2</mark></pre>')) 'Excel HTML literal value marks match WPF'
                $reader=[IO.StreamReader]::new($archive.GetEntry('pair-'+$id+'.html').Open())
                try{$indexHtml=$reader.ReadToEnd()}finally{$reader.Dispose()}
                foreach($page in @($pages)+@($contentPages)){Assert-True ($indexHtml.Contains('href="'+$page.FullName+'"')) 'All workbook pages reachable'}
                $reader=[IO.StreamReader]::new($archive.GetEntry('pair-'+$id+'.json').Open())
                try{$json=ConvertFrom-Json ($reader.ReadToEnd())}finally{$reader.Dispose()}
                $exported=@($json.workbook.rows|Where-Object {$_.cell -ceq 'B1' -and $_.property -ceq 'Formula'})[0]
                Assert-True ((Format-BcWorkbookSide $exported A) -ceq $expectedA -and (Format-BcWorkbookSide $exported B) -ceq $expectedB) 'Exported JSON matches WPF and HTML'
            }finally{if($archive){$archive.Dispose()};$stream.Dispose()}
        }
    }finally{
        if($excelSession -and $excelSession.store){$excelSession.store.Dispose()}
        if($excelFixture.root -and (Test-Path -LiteralPath $excelFixture.root)){Remove-Item -LiteralPath $excelFixture.root -Recurse -Force}
    }
    Write-Host 'PASS WPF localized labels, filter keys, selection, mode, search, navigation and context; no visual homologation'
}finally{
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
