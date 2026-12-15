# Native WPF candidate. Read-only, same-process sealed session, no source reads.
. (Join-Path $PSScriptRoot 'presentation.ps1')
function Show-BcComparisonViewer {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session)
    Assert-BcSealedPresentationSession $Session
    if([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'WPF requires an STA host.'}
    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
    $xaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Central BC - Comparador experimental" Width="1200" Height="780" MinWidth="800" MinHeight="540" Background="#ffffff" Foreground="#1f2328" FontFamily="Segoe UI" FontSize="13">
 <Window.Resources>
  <Style TargetType="Button"><Setter Property="Padding" Value="10,5"/><Setter Property="Margin" Value="4"/><Setter Property="Background" Value="#f6f8fa"/><Setter Property="BorderBrush" Value="#d0d7de"/></Style>
  <Style TargetType="DataGrid"><Setter Property="AutoGenerateColumns" Value="False"/><Setter Property="IsReadOnly" Value="True"/><Setter Property="CanUserAddRows" Value="False"/><Setter Property="CanUserDeleteRows" Value="False"/><Setter Property="CanUserSortColumns" Value="False"/><Setter Property="EnableRowVirtualization" Value="True"/><Setter Property="EnableColumnVirtualization" Value="True"/><Setter Property="GridLinesVisibility" Value="Horizontal"/><Setter Property="HeadersVisibility" Value="Column"/></Style>
 </Window.Resources>
 <DockPanel Margin="16">
  <StackPanel DockPanel.Dock="Top">
   <TextBlock FontSize="20" FontWeight="SemiBold" Text="Comparador de Repositórios"/>
   <TextBlock Name="Roots" TextWrapping="Wrap" Margin="0,6"/>
   <TextBlock Name="Summary" TextWrapping="Wrap"/>
   <TextBlock Text="Experimental - sessão atual, sem nova leitura das fontes." Foreground="#57606a" Margin="0,4"/>
   <WrapPanel Margin="0,8"><TextBlock Text="Condição" VerticalAlignment="Center"/><ComboBox Name="Category" Width="140" Margin="6,0"/><TextBlock Text="Tipo" VerticalAlignment="Center"/><ComboBox Name="ContentKind" Width="145" Margin="6,0"/><TextBlock Text="Pesquisar caminho" VerticalAlignment="Center"/><TextBox Name="Query" Width="220" Margin="6,0"/><Button Name="Apply" Content="Filtrar"/></WrapPanel>
  </StackPanel>
  <TextBlock Name="Status" DockPanel.Dock="Bottom" TextWrapping="Wrap" Margin="0,6" Foreground="#57606a"/>
  <Grid>
   <Grid.ColumnDefinitions><ColumnDefinition Width="2*"/><ColumnDefinition Width="6"/><ColumnDefinition Width="3*"/></Grid.ColumnDefinitions>
   <DockPanel Grid.Column="0">
    <WrapPanel DockPanel.Dock="Bottom"><Button Name="Previous" Content="Anterior"/><Button Name="Next" Content="Próxima"/><TextBlock Name="PageInfo" VerticalAlignment="Center"/></WrapPanel>
    <DataGrid Name="Files" SelectionMode="Single"><DataGrid.Columns><DataGridTextColumn Header="Caminho" Binding="{Binding Path}" Width="*"/><DataGridTextColumn Header="Condição" Binding="{Binding Category}" Width="105"/><DataGridTextColumn Header="Tipo" Binding="{Binding ContentKind}" Width="110"/></DataGrid.Columns></DataGrid>
   </DockPanel>
   <GridSplitter Grid.Column="1" HorizontalAlignment="Stretch" Background="#d0d7de"/>
   <DockPanel Grid.Column="2" Margin="8,0,0,0">
    <TextBlock Name="Selected" DockPanel.Dock="Top" FontWeight="SemiBold" TextWrapping="Wrap"/>
    <WrapPanel DockPanel.Dock="Top" Margin="0,5"><TextBlock Text="Diferenças" VerticalAlignment="Center"/><ComboBox Name="Sections" DisplayMemberPath="label" Width="180" Margin="4"/><ComboBox Name="Mode" Width="115" Margin="4"/><Button Name="DiffPrev" Content="Anterior"/><Button Name="DiffNext" Content="Próxima"/><TextBlock Name="DiffInfo" VerticalAlignment="Center"/></WrapPanel>
    <TabControl>
     <TabItem Header="Diff"><Grid>
       <DataGrid Name="Split">
        <DataGrid.RowStyle><Style TargetType="DataGridRow"><Style.Triggers><DataTrigger Binding="{Binding kind}" Value="Remove"><Setter Property="Background" Value="#ffebe9"/></DataTrigger><DataTrigger Binding="{Binding kind}" Value="Add"><Setter Property="Background" Value="#dafbe1"/></DataTrigger></Style.Triggers></Style></DataGrid.RowStyle>
        <DataGrid.Columns><DataGridTextColumn Header="A" Binding="{Binding lineA}" Width="40"/><DataGridTextColumn Header="Antes" Binding="{Binding textA}" Width="*"/><DataGridTextColumn Header="EOL" Binding="{Binding endingA}" Width="50"/><DataGridTextColumn Header="B" Binding="{Binding lineB}" Width="40"/><DataGridTextColumn Header="Depois" Binding="{Binding textB}" Width="*"/><DataGridTextColumn Header="EOL" Binding="{Binding endingB}" Width="50"/></DataGrid.Columns>
       </DataGrid>
       <DataGrid Name="Unified" Visibility="Collapsed">
        <DataGrid.RowStyle><Style TargetType="DataGridRow"><Style.Triggers><DataTrigger Binding="{Binding kind}" Value="Remove"><Setter Property="Background" Value="#ffebe9"/></DataTrigger><DataTrigger Binding="{Binding kind}" Value="Add"><Setter Property="Background" Value="#dafbe1"/></DataTrigger></Style.Triggers></Style></DataGrid.RowStyle>
        <DataGrid.Columns><DataGridTextColumn Header="A" Binding="{Binding lineA}" Width="40"/><DataGridTextColumn Header="B" Binding="{Binding lineB}" Width="40"/><DataGridTextColumn Header="Tipo" Binding="{Binding kind}" Width="75"/><DataGridTextColumn Header="Texto" Binding="{Binding text}" Width="*"/><DataGridTextColumn Header="EOL" Binding="{Binding ending}" Width="50"/></DataGrid.Columns>
       </DataGrid></Grid></TabItem>
     <TabItem Header="Evidência JSON"><TextBox Name="Raw" IsReadOnly="True" TextWrapping="NoWrap" FontFamily="Consolas" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" AcceptsReturn="True"/></TabItem>
    </TabControl>
   </DockPanel>
  </Grid>
 </DockPanel>
</Window>
'@
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($xaml))
    try{$window=[Windows.Markup.XamlReader]::Load($reader)}finally{$reader.Dispose()}
    $controls=@{}
    foreach($name in @('Roots','Summary','Category','ContentKind','Query','Apply','Status','Previous','Next','PageInfo','Files','Selected','Sections','Mode','DiffPrev','DiffNext','DiffInfo','Split','Unified','Raw')){
        $controls[$name]=$window.FindName($name)
        if($null -eq $controls[$name]){throw "Missing viewer control: $name"}
    }
    $state=[pscustomobject]@{offset=0;diffOffset=0;limit=100;total=0;diffTotal=0}
    $controls.Roots.Text="A: $($Session.initial.rootA)"+[Environment]::NewLine+"B: $($Session.initial.rootB)"
    $controls.Summary.Text=(@($Session.counts.Keys|Sort-Object|ForEach-Object {"$_ : $($Session.counts[$_])"}) -join ' | ')
    $controls.Category.ItemsSource=@('Todos','Different','Equal','OnlyA','OnlyB','Directory','TypeConflict','Inconclusive')
    $controls.ContentKind.ItemsSource=@('Todos','BinaryImage','SvgXml','BinaryDocument','Zip','DeclaredText','ExtensionlessCandidate','UnclassifiedBinary','Directory','Unclassified')
    $controls.Mode.ItemsSource=@('Split','Unified')
    $controls.Category.SelectedIndex=0;$controls.ContentKind.SelectedIndex=0;$controls.Mode.SelectedIndex=0
    function Update-BcViewerDiff {
        $section=$controls.Sections.SelectedItem
        if($null -eq $section){
            $controls.Split.ItemsSource=$null;$controls.Unified.ItemsSource=$null
            $controls.DiffInfo.Text='Sem diff textual';$state.diffTotal=0
            $controls.DiffPrev.IsEnabled=$false;$controls.DiffNext.IsEnabled=$false;return
        }
        $page=Get-BcDiffPresentationPage -Rows @($section.rows) -Offset $state.diffOffset -Limit $state.limit
        $state.diffTotal=$page.total
        $controls.Split.ItemsSource=@($page.rows);$controls.Unified.ItemsSource=@($page.rows)
        $controls.DiffInfo.Text="$($page.offset) / $($page.total)"
        $controls.DiffPrev.IsEnabled=$state.diffOffset -gt 0
        $controls.DiffNext.IsEnabled=($state.diffOffset+$state.limit) -lt $state.diffTotal
    }
    function Update-BcViewerList {
        $category=if($controls.Category.SelectedIndex -gt 0){[string]$controls.Category.SelectedItem}else{''}
        $kind=if($controls.ContentKind.SelectedIndex -gt 0){[string]$controls.ContentKind.SelectedItem}else{''}
        $page=Get-BcPresentationPage $Session -Category $category -ContentKind $kind -Query $controls.Query.Text -Offset $state.offset -Limit $state.limit
        $state.total=$page.total
        $controls.Files.ItemsSource=@($page.rows)
        $controls.PageInfo.Text="$($page.offset) / $($page.total)"
        $controls.Previous.IsEnabled=$state.offset -gt 0
        $controls.Next.IsEnabled=($state.offset+$state.limit) -lt $state.total
    }
    $controls.Apply.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Previous.Add_Click({try{$state.offset=[Math]::Max(0,$state.offset-$state.limit);Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Next.Add_Click({try{if(($state.offset+$state.limit) -lt $state.total){$state.offset+=$state.limit;Update-BcViewerList}}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Files.Add_SelectionChanged({
        try{
            $row=$controls.Files.SelectedItem
            $state.diffOffset=0;$controls.Sections.ItemsSource=$null;$controls.Raw.Text='';$controls.Selected.Text=''
            if($null -ne $row){
                $view=Get-BcPresentationDetail $Session $row.Id
                $controls.Selected.Text=$row.Path;$controls.Raw.Text=$view.json
                $controls.Sections.ItemsSource=@($view.diffSections)
                if($view.diffSections.Count -gt 0){$controls.Sections.SelectedIndex=0}
            }
            Update-BcViewerDiff
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Sections.Add_SelectionChanged({try{$state.diffOffset=0;Update-BcViewerDiff}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.DiffPrev.Add_Click({try{$state.diffOffset=[Math]::Max(0,$state.diffOffset-$state.limit);Update-BcViewerDiff}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.DiffNext.Add_Click({try{if(($state.diffOffset+$state.limit) -lt $state.diffTotal){$state.diffOffset+=$state.limit;Update-BcViewerDiff}}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Mode.Add_SelectionChanged({
        if($controls.Mode.SelectedIndex -eq 1){$controls.Split.Visibility='Collapsed';$controls.Unified.Visibility='Visible'}
        else{$controls.Split.Visibility='Visible';$controls.Unified.Visibility='Collapsed'}
    })
    Update-BcViewerList
    [void]$window.ShowDialog()
}
