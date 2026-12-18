$ErrorActionPreference='Stop'
if([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'STA required'}
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
$path=Join-Path $PSScriptRoot '../runtime/viewer.ps1'
$tokens=$null;$errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
if($errors.Count -ne 0){throw 'Viewer parse failed'}
$assignment=$ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
    $node.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and $node.Left.VariablePath.UserPath -ceq 'xaml'
},$true)
if($null -eq $assignment){throw 'Static XAML missing'}
$literal=$assignment.Right.Find({param($node) $node -is [System.Management.Automation.Language.StringConstantExpressionAst]},$true)
if($null -eq $literal -or -not $literal.Value.StartsWith('<Window')){throw 'Static XAML literal missing'}
$reader=[Xml.XmlReader]::Create([IO.StringReader]::new($literal.Value))
try{$window=[Windows.Markup.XamlReader]::Load($reader)}finally{$reader.Dispose()}
foreach($name in @('Files','Split','Unified','Export','BrowseRoot','FolderMode','ChangeNext','Raw','Folders','Overview','Members','MemberEvidence','MembersTab','MemberQuery','MemberCondition','MemberApply','MemberPrev','MemberNext','MemberInfo','DiffQuery','DiffFind','FoldContext','CopyLine','ToggleSidebar','ToggleFocus','GlobalFilters','FileColumn','DividerColumn','EvidenceColumn','NavigationPanel','EvidencePanel','WrapLines','ZoomIn','ZoomOut','ZoomReset','FilterBar','FilterInfo','IncompleteDiagnostics','ReviewNotice','ReviewInfo','SectionPrev','SectionNext','SectionPosition','MarkReviewed','ImageTab','ImageSource','ImageNotice','ImageLabelA','ImageLabelB','ImageA','ImageB')){
    if($null -eq $window.FindName($name)){throw "Missing native control $name"}
}
if($window.WindowState -ne [Windows.WindowState]::Maximized){throw 'Expected maximized startup'}
foreach($name in @('Split','Unified','WorkbookRows','Members','UuidRows')){
    $grid=$window.FindName($name)
    if([Windows.Controls.ScrollViewer]::GetHorizontalScrollBarVisibility($grid) -ne [Windows.Controls.ScrollBarVisibility]::Auto -or [Windows.Controls.ScrollViewer]::GetVerticalScrollBarVisibility($grid) -ne [Windows.Controls.ScrollBarVisibility]::Auto -or -not $grid.EnableRowVirtualization){throw "Local auto scrolling and row virtualization missing: $name"}
}
foreach($name in @('Files','Members')){
    if($null -eq $window.FindName($name).Columns[0].CellStyle){throw "Missing full path tooltip: $name"}
}
$window.Close()
Write-Host 'PASS static WPF XAML construction (not interactive or visual homologation)'
