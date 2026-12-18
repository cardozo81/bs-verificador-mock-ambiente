# Native STA interaction fixtures. No file scans are initiated.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../runtime/scan-scope-window.ps1')
function Assert-BcScopeUi($Condition,[string]$Message){if(-not $Condition){throw $Message}}
function Invoke-BcScopeUiClick($Control){
    $Control.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent,$Control))
}
function Select-BcScopeUiChoice($Control,[string]$Key){
    foreach($item in $Control.Items){if($item.Tag -eq $Key){$Control.SelectedItem=$item;return}}
    throw ('Missing choice: '+$Key)
}
$result=Show-BcScanScopeWindow -EngineeringInteractionTest {
    param($window,$controls,$state,$categories,$formats,$components)
    Assert-BcScopeUi ($state.effective.FormatOperator -eq 'All') 'Default scope.'
    Assert-BcScopeUi (-not $controls.Formats.IsEnabled) 'All disables selection.'
    Select-BcScopeUiChoice $controls.ReviewEol 'Disregard'
    Assert-BcScopeUi ($state.effective.ReviewEol -ceq 'Disregard') 'Independent opt-in EOL policy.'
    Select-BcScopeUiChoice $controls.FormatOperator 'Only'
    Assert-BcScopeUi (-not $controls.Apply.IsEnabled) 'Empty only cannot apply.'
    $categories['Imagens'].IsChecked=$true
    Invoke-BcScopeUiClick $categories['Imagens']
    Assert-BcScopeUi ($formats.webp.IsChecked -eq $true -and $formats.svg.IsChecked -eq $true) 'Category selects children.'
    $formats.webp.IsChecked=$false
    Invoke-BcScopeUiClick $formats.webp
    Assert-BcScopeUi ($null -eq $categories['Imagens'].IsChecked) 'Mixed state.'
    $controls.Search.Text='CSS'
    Assert-BcScopeUi ($formats.svg.IsChecked -eq $true -and $formats.webp.IsChecked -eq $false) 'Search preserves selections.'
    Assert-BcScopeUi (-not $controls.Definitions.IsEnabled) 'Only images cannot apply Definition criteria.'
    Assert-BcScopeUi (-not $controls.ReviewVersion.IsEnabled -and $controls.ReviewEol.IsEnabled) 'EOL remains available independently of Definitions.'
    $formats['zip-definition'].IsChecked=$true
    Invoke-BcScopeUiClick $formats['zip-definition']
    Assert-BcScopeUi $controls.Definitions.IsEnabled 'ZIP Definitions enables tab.'
    Select-BcScopeUiChoice $controls.ComponentOperator 'Only'
    $components.History.IsChecked=$true
    Invoke-BcScopeUiClick $components.History
    Assert-BcScopeUi ($controls.HistorySection.IsEnabled -and -not $controls.VersionSection.IsEnabled -and -not $controls.CommentSection.IsEnabled) 'Component applicability.'
    Select-BcScopeUiChoice $controls.UserOperator 'Only'
    Assert-BcScopeUi (-not $controls.Apply.IsEnabled) 'Empty user criterion.'
    $controls.UserText.Text='João'
    Assert-BcScopeUi $controls.Apply.IsEnabled 'Valid criterion.'
    Invoke-BcScopeUiClick $controls.Apply
}
Assert-BcScopeUi ($null -ne $result -and $result.Effective.UserText -eq 'João') 'Applied effective state.'
Assert-BcScopeUi ('webp' -notin $result.Effective.FormatKeys -and 'svg' -in $result.Effective.FormatKeys) 'Partial selection preserved.'
$cancelled=Show-BcScanScopeWindow -PreviousDraft $result.Draft -EngineeringInteractionTest {
    param($window,$controls,$state,$categories,$formats,$components)
    Assert-BcScopeUi ($controls.UserText.Text -eq 'João') 'Reopen preserves applied draft.'
    Invoke-BcScopeUiClick $controls.Reset
    Assert-BcScopeUi (Test-BcScanScopeComplete $state.effective) 'Restore complete comparison.'
    Invoke-BcScopeUiClick $controls.Cancel
}
Assert-BcScopeUi ($null -eq $cancelled -and $result.Draft.UserText -eq 'João') 'Cancel discards changes.'
'Scan scope WPF interaction fixtures passed.'
