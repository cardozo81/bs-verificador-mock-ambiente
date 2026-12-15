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
        $controls.Files.SelectedIndex=0
        Assert-True ($controls.Selected.Text -ceq 'sample.skye' -and $controls.Sections.Items.Count -eq 1) "Selection event: $($controls.Status.Text)"
        Assert-True (@($controls.Split.ItemsSource|Where-Object {$_.kind -ceq 'Context'}).Count -eq 2) 'Default folded equal context'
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
    Write-Host 'PASS WPF selection, mode, search, change navigation and context events; no visual homologation'
}finally{
    if($session -and $session.store){$session.store.Dispose()}
    if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
}
