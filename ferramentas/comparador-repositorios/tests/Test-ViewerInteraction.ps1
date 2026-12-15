# Synthetic WPF event integration, no source or clipboard interaction by automation.
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
& (Join-Path $runtime 'initialize-comparator.ps1')|Out-Null
. (Join-Path $runtime 'comparison-session.ps1')
. (Join-Path $runtime 'viewer.ps1')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-wpf-'+[guid]::NewGuid().ToString('N'))
$session=$null
try{
    $a=Join-Path $root 'A';$b=Join-Path $root 'B'
    foreach($dir in @($a,$b)){[void][IO.Directory]::CreateDirectory($dir)}
    $prefix=-join @(1..12|ForEach-Object {"common-$_"+[char]10})
    $suffix=-join @(13..24|ForEach-Object {"common-$_"+[char]10})
    [IO.File]::WriteAllText((Join-Path $a 'sample.skye'),($prefix+'before'+[char]10+$suffix))
    [IO.File]::WriteAllText((Join-Path $b 'sample.skye'),($prefix+'after'+[char]10+$suffix))
    $session=New-BcComparisonSession -A $a -B $b
    Assert-True ($session.status -ceq 'ObservedStable') 'WPF fixture stable'
    Show-BcComparisonViewer $session -EngineeringInteractionTest {
        param($window,$controls)
        Assert-True ($controls.Category.Items[1].Key -ceq 'Different' -and $controls.Category.Items[1].Label -ceq 'Diferente') 'Translated filter label retains contract key'
        Assert-True ($controls.ContentKind.Items[5].Key -ceq 'DeclaredText' -and $controls.ContentKind.Items[5].Label -ceq 'Texto') 'Content filter label retains key'
        $controls.Category.SelectedIndex=2
        $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Files.Items.Count -eq 0) 'Equal filter uses key, not translated value'
        $controls.Category.SelectedIndex=1
        $controls.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Assert-True ($controls.Files.Items.Count -eq 1 -and $controls.Files.Items[0].Category -ceq 'Different' -and $controls.Files.Items[0].CategoryLabel -ceq 'Diferente') 'Localized row retains official category'
        Assert-True ($controls.Files.Items[0].ContentKindLabel -ceq 'Texto' -and $controls.Summary.Text.Contains('Diferente: 1') -and $controls.PageInfo.Text -ceq '1-1 de 1') 'Localized summary and page range'
        $controls.Files.SelectedIndex=0
        Assert-True ($controls.Selected.Text -ceq 'sample.skye' -and $controls.Sections.Items.Count -eq 1) "Selection event: $($controls.Status.Text)"
        Assert-True (@($controls.Split.ItemsSource|Where-Object {$_.kind -ceq 'Context'}).Count -eq 2) 'Default folded equal context'
        $aligned=@($controls.Split.ItemsSource|Where-Object {$_.kind -ceq 'Aligned'})
        Assert-True ($aligned.Count -eq 1 -and $aligned[0].textA -ceq 'before' -and $aligned[0].textB -ceq 'after') 'Native split official aligned pair'
        Assert-True (-not $controls.Split.CanUserReorderColumns) 'Split columns fixed to preserve side identity'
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
    }
    [IO.File]::WriteAllText((Join-Path $a 'invalid.skye'),'valid')
    [IO.File]::WriteAllBytes((Join-Path $b 'invalid.skye'),[byte[]]@(255))
    $diagnostic=New-BcComparisonSession -A $a -B $b -RetainDiagnosticPartial
    try{
        Assert-True ($diagnostic.status -ceq 'Partial' -and $diagnostic.diagnosticOnly) 'Diagnostic fixture'
        Show-BcComparisonViewer $diagnostic -EngineeringInteractionTest {
            param($window,$controls)
            Assert-True (-not $controls.Export.IsEnabled -and -not $controls.CopyLine.IsEnabled -and $controls.SessionNotice.Text.Contains('PARCIAL')) 'Diagnostic warning and action restrictions'
            $controls.IncompleteOnly.IsChecked=$true
            $controls.IncompleteOnly.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            Assert-True ($controls.Files.Items.Count -eq 1 -and $controls.Files.Items[0].Incomplete) 'Diagnostic filter event'
        }
    }finally{if($diagnostic.store){$diagnostic.store.Dispose()}}
    Write-Host 'PASS WPF localized labels, filter keys, selection, mode, search, navigation and context; no visual homologation'
}finally{
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
