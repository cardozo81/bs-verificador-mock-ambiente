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
foreach($name in @('Files','Split','Unified','Export','BrowseRoot','FolderMode','ChangeNext','Raw','Folders','Overview','Members','MemberEvidence','MembersTab','MemberQuery','MemberCondition','MemberApply','MemberPrev','MemberNext','MemberInfo','DiffQuery','DiffFind','FoldContext','CopyLine')){
    if($null -eq $window.FindName($name)){throw "Missing native control $name"}
}
$window.Close()
Write-Host 'PASS static WPF XAML construction (not interactive or visual homologation)'
