# Native WPF candidate. Read-only, same-process sealed session, no source reads.
. (Join-Path $PSScriptRoot 'presentation.ps1')
. (Join-Path $PSScriptRoot 'bundle-export.ps1')
. (Join-Path $PSScriptRoot 'comparison-worker.ps1')
. (Join-Path $PSScriptRoot 'worker-progress.ps1')
. (Join-Path $PSScriptRoot 'directory-selection.ps1')
function Show-BcComparisonViewer {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session,[scriptblock]$EngineeringInteractionTest,[scriptblock]$EngineeringExportSelection,[hashtable]$ExportLimits=@{MaxUncompressedBytes=[long]1073741824;MaxEntries=100000})
    if($EngineeringExportSelection -and -not $EngineeringInteractionTest){throw 'Export selection override is restricted to interaction tests.'}
    Assert-BcReadablePresentationSession $Session
    $diagnosticOnly=$Session.status -ceq 'Partial'
    if([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'WPF requires an STA host.'}
    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
    $xaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Central BC - Comparador experimental" Width="1200" Height="780" MinWidth="800" MinHeight="540" WindowState="Maximized" Background="#ffffff" Foreground="#1f2328" FontFamily="Segoe UI" FontSize="13">
 <Window.Resources>
  <ItemsPanelTemplate x:Key="DiffSegmentsPanel"><StackPanel Orientation="Horizontal"/></ItemsPanelTemplate>
  <ItemsPanelTemplate x:Key="DiffWrappedPanel"><WrapPanel Orientation="Horizontal"/></ItemsPanelTemplate>
  <Style x:Key="DiffSegmentsStyle" TargetType="ItemsControl">
   <Setter Property="ItemsPanel" Value="{StaticResource DiffSegmentsPanel}"/>
   <Style.Triggers><DataTrigger Binding="{Binding Tag,RelativeSource={RelativeSource AncestorType={x:Type DataGrid}}}" Value="Wrap"><Setter Property="ItemsPanel" Value="{StaticResource DiffWrappedPanel}"/><Setter Property="MaxWidth" Value="{Binding ActualWidth,RelativeSource={RelativeSource AncestorType={x:Type DataGridCell}}}"/></DataTrigger></Style.Triggers>
  </Style>
  <DataTemplate x:Key="DiffSegmentTemplate"><TextBlock Text="{Binding text}" FontFamily="Consolas"><TextBlock.Style><Style TargetType="TextBlock"><Style.Triggers><DataTrigger Binding="{Binding Tag,RelativeSource={RelativeSource AncestorType={x:Type DataGrid}}}" Value="Wrap"><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="MaxWidth" Value="{Binding ActualWidth,RelativeSource={RelativeSource AncestorType={x:Type DataGridCell}}}"/></DataTrigger><DataTrigger Binding="{Binding tone}" Value="Remove"><Setter Property="Background" Value="#ffb6b6"/></DataTrigger><DataTrigger Binding="{Binding tone}" Value="Add"><Setter Property="Background" Value="#aceebb"/></DataTrigger></Style.Triggers></Style></TextBlock.Style></TextBlock></DataTemplate>
  <Style TargetType="Button"><Setter Property="Padding" Value="10,5"/><Setter Property="Margin" Value="4"/><Setter Property="Background" Value="#f6f8fa"/><Setter Property="BorderBrush" Value="#d0d7de"/></Style>
  <Style TargetType="DataGrid"><Setter Property="AutoGenerateColumns" Value="False"/><Setter Property="IsReadOnly" Value="True"/><Setter Property="CanUserAddRows" Value="False"/><Setter Property="CanUserDeleteRows" Value="False"/><Setter Property="CanUserSortColumns" Value="False"/><Setter Property="EnableRowVirtualization" Value="True"/><Setter Property="EnableColumnVirtualization" Value="True"/><Setter Property="ScrollViewer.HorizontalScrollBarVisibility" Value="Auto"/><Setter Property="ScrollViewer.VerticalScrollBarVisibility" Value="Auto"/><Setter Property="ScrollViewer.CanContentScroll" Value="True"/><Setter Property="GridLinesVisibility" Value="Horizontal"/><Setter Property="HeadersVisibility" Value="Column"/></Style>
 </Window.Resources>
 <DockPanel Margin="16">
  <StackPanel DockPanel.Dock="Top">
   <DockPanel LastChildFill="True"><StackPanel DockPanel.Dock="Right" Orientation="Horizontal"><Button Name="ToggleSidebar" Content="Recolher arquivos" ToolTip="Ocultar ou restaurar a navegação"/><Button Name="ToggleFocus" Content="Expandir visualização" ToolTip="F11: alternar modo foco; Esc: restaurar"/></StackPanel><TextBlock FontSize="20" FontWeight="SemiBold" Text="Comparador de Repositórios" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/></DockPanel>
   <StackPanel Name="HeaderDetails"><Expander Header="Ambientes e sessão" IsExpanded="False"><TextBlock Name="Roots" TextWrapping="Wrap" Margin="0,4"/></Expander><TextBlock Name="Summary" TextWrapping="Wrap"/></StackPanel>
   <TextBlock Name="SessionNotice" Text="Experimental - sessão atual, sem nova leitura das fontes." Foreground="#57606a" Margin="0,4"/>
   <StackPanel Name="FilterBar"><TextBlock Name="FilterInfo" Margin="0,2" Foreground="#57606a" TextWrapping="Wrap" AutomationProperties.Name="Situação dos filtros aplicados"/>
   <WrapPanel Name="GlobalFilters" Margin="0,4"><StackPanel Orientation="Horizontal"><TextBlock Text="Condição" VerticalAlignment="Center"/><ComboBox Name="Category" DisplayMemberPath="Label" SelectedValuePath="Key" AutomationProperties.Name="Condição dos arquivos" Width="300" ToolTip="Todas as divergências e pendências: inclui arquivos diferentes, exclusivos A/B, conflito de tipo e inconclusivos; exclui iguais e diretórios comuns. Arquivos diferentes: somente pares A/B com diferença binária comprovada." Margin="6,0"/></StackPanel><StackPanel Orientation="Horizontal"><TextBlock Text="Tipo" VerticalAlignment="Center"/><ComboBox Name="ContentKind" DisplayMemberPath="Label" SelectedValuePath="Key" AutomationProperties.Name="Tipo de conteúdo" Width="200" Margin="6,0"/></StackPanel><StackPanel Orientation="Horizontal"><TextBlock Text="ZIP" VerticalAlignment="Center"/><ComboBox Name="PackageFilter" DisplayMemberPath="Label" SelectedValuePath="Key" Width="165" Margin="6,0"/></StackPanel><StackPanel Orientation="Horizontal"><TextBlock Text="Pesquisar" VerticalAlignment="Center"/><ComboBox Name="SearchField" Width="125" Margin="4,0"/><ComboBox Name="SearchMode" Width="115" Margin="4,0"/></StackPanel><StackPanel Orientation="Horizontal"><TextBox Name="Query" AutomationProperties.Name="Pesquisar arquivo" Width="200" Margin="6,0"/><Button Name="Apply" Content="Filtrar"/></StackPanel><StackPanel Orientation="Horizontal"><CheckBox Name="CaseSensitive" Content="Distinguir caixa" VerticalAlignment="Center" Margin="4,0"/><CheckBox Name="IncompleteOnly" Content="Somente análises incompletas" VerticalAlignment="Center" Margin="6,0"/><Button Name="ClearFilters" Content="Limpar filtros"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="Export" Content="Exportar ZIP"/><Button Name="ExportList" Content="Exportar lista TXT"/><Button Name="OpenExport" Content="Abrir pasta exportada" IsEnabled="False"/></StackPanel></WrapPanel></StackPanel>
  </StackPanel>
  <TextBlock Name="Status" DockPanel.Dock="Bottom" TextWrapping="Wrap" Margin="0,6" Foreground="#57606a"/>
  <Grid>
   <Grid.ColumnDefinitions><ColumnDefinition Name="FileColumn" Width="1*" MinWidth="200"/><ColumnDefinition Name="DividerColumn" Width="6"/><ColumnDefinition Name="EvidenceColumn" Width="3*" MinWidth="360"/></Grid.ColumnDefinitions>
   <DockPanel Name="NavigationPanel" Grid.Column="0">
    <StackPanel DockPanel.Dock="Top"><WrapPanel><Button Name="BrowseRoot" Content="Raiz"/><Button Name="BrowseUp" Content="Subir"/><TextBlock Name="Directory" VerticalAlignment="Center" TextWrapping="Wrap"/></WrapPanel><CheckBox Name="FolderMode" Content="Navegar por diretório" Margin="4"/><TreeView Name="Folders" AutomationProperties.Name="Árvore de diretórios" Height="165" Margin="0,4" VirtualizingStackPanel.IsVirtualizing="True" VirtualizingStackPanel.VirtualizationMode="Recycling"/></StackPanel><WrapPanel DockPanel.Dock="Bottom"><Button Name="Previous" Content="Anterior"/><Button Name="Next" Content="Próxima"/><TextBlock Name="PageInfo" VerticalAlignment="Center"/></WrapPanel>
    <DataGrid Name="Files" SelectionMode="Single" AutomationProperties.Name="Arquivos comparados"><DataGrid.RowStyle><Style TargetType="DataGridRow"><Setter Property="Foreground" Value="#1f2328"/><Style.Triggers><DataTrigger Binding="{Binding Category}" Value="Equal"><Setter Property="Background" Value="#f0faf2"/></DataTrigger><DataTrigger Binding="{Binding Category}" Value="Different"><Setter Property="Background" Value="#fff8df"/></DataTrigger><DataTrigger Binding="{Binding Category}" Value="OnlyA"><Setter Property="Background" Value="#fff0ee"/></DataTrigger><DataTrigger Binding="{Binding Category}" Value="OnlyB"><Setter Property="Background" Value="#edf6ff"/></DataTrigger><DataTrigger Binding="{Binding Category}" Value="Inconclusive"><Setter Property="Background" Value="#f0f2f4"/></DataTrigger><DataTrigger Binding="{Binding PackageCondition}" Value="PackagingOnly"><Setter Property="Background" Value="#f8f0ff"/></DataTrigger><Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#0969da"/><Setter Property="Foreground" Value="White"/></Trigger></Style.Triggers></Style></DataGrid.RowStyle><DataGrid.Columns><DataGridTextColumn Header="Caminho" Binding="{Binding Path}" Width="*" MinWidth="100"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Setter Property="ToolTip"><Setter.Value><ToolTip MaxWidth="720"><TextBlock Text="{Binding PlacementTarget.DataContext.Path,RelativeSource={RelativeSource AncestorType={x:Type ToolTip}}}" TextWrapping="Wrap"/></ToolTip></Setter.Value></Setter><Setter Property="ToolTipService.ShowDuration" Value="30000"/></Style></DataGridTextColumn.CellStyle></DataGridTextColumn><DataGridTextColumn Header="Condição binária" Binding="{Binding CategoryLabel}" Width="155"/><DataGridTextColumn Header="Conteúdo ZIP" Binding="{Binding PackageConditionLabel}" Width="155"/><DataGridTextColumn Header="Tipo" Binding="{Binding ContentKindLabel}" Width="145"/><DataGridCheckBoxColumn Header="Incompleto" Binding="{Binding Incomplete,Mode=OneWay}" Width="85"/><DataGridTextColumn Header="Bytes A" Binding="{Binding SizeA}" Width="80"/><DataGridTextColumn Header="Bytes B" Binding="{Binding SizeB}" Width="80"/></DataGrid.Columns></DataGrid>
   </DockPanel>
   <GridSplitter Name="PanelDivider" Grid.Column="1" HorizontalAlignment="Stretch" ResizeDirection="Columns" ResizeBehavior="PreviousAndNext" Background="#d0d7de"/>
   <DockPanel Name="EvidencePanel" Grid.Column="2" Margin="8,0,0,0">
    <TextBlock Name="Selected" DockPanel.Dock="Top" FontWeight="SemiBold" TextWrapping="Wrap"/>
    <StackPanel DockPanel.Dock="Top" Margin="0,3"><Border Name="ReviewNotice" Visibility="Collapsed" Background="#fff8df" BorderBrush="#e8d59a" BorderThickness="1" CornerRadius="4" Padding="6" Margin="0,2"><TextBlock Name="ReviewInfo" TextWrapping="Wrap" Foreground="#59430a" AutomationProperties.Name="Cobertura e revisão humana das diferenças"/></Border><WrapPanel><StackPanel Orientation="Horizontal"><Button Name="SectionPrev" Content="← Seção" ToolTip="Seção de diff anterior" IsEnabled="False"/><TextBlock Name="SectionPosition" Text="0 de 0" VerticalAlignment="Center" Margin="4"/><Button Name="SectionNext" Content="Seção →" ToolTip="Próxima seção de diff" IsEnabled="False"/></StackPanel><Button Name="MarkReviewed" Content="Marcar como revisada" IsEnabled="False" ToolTip="Confirmação humana local e reversível; não altera a evidência nem o aceite"/></WrapPanel><WrapPanel><StackPanel Orientation="Horizontal"><TextBlock Text="Diferenças" VerticalAlignment="Center"/><ComboBox Name="Sections" AutomationProperties.Name="Seção de evidência" Width="220" Margin="4"><ComboBox.ItemTemplate><DataTemplate><TextBlock Text="{Binding reviewLabel}" ToolTip="{Binding label}" TextTrimming="CharacterEllipsis"/></DataTemplate></ComboBox.ItemTemplate></ComboBox></StackPanel><StackPanel Orientation="Horizontal"><ComboBox Name="Mode" AutomationProperties.Name="Modo de comparação" Width="115" Margin="4"/><Button Name="DiffPrev" Content="Anterior"/><Button Name="DiffNext" Content="Próxima"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="ChangePrev" Content="Alt. anterior" ToolTip="Alteração anterior"/><Button Name="ChangeNext" Content="Próx. alteração" ToolTip="Próxima alteração"/></StackPanel><StackPanel Orientation="Horizontal"><TextBox Name="DiffQuery" AutomationProperties.Name="Pesquisar texto na seção" Width="120" Margin="4" ToolTip="Pesquisar texto literal na seção atual"/><Button Name="DiffFind" Content="Localizar próxima"/></StackPanel><StackPanel Orientation="Horizontal"><CheckBox Name="FoldContext" Content="Recolher contexto" IsChecked="True" VerticalAlignment="Center" Margin="6"/><Button Name="CopyLine" Content="Copiar linha" ToolTip="Copia a linha capturada selecionada, incluindo terminador"/></StackPanel><StackPanel Orientation="Horizontal"><CheckBox Name="WrapLines" Content="Quebrar linhas" VerticalAlignment="Center" Margin="6" ToolTip="Quebra apenas visual, preserva a linha original"/><Button Name="ZoomOut" Content="−" ToolTip="Reduzir fonte"/><Button Name="ZoomReset" Content="100%" ToolTip="Restaurar fonte"/><Button Name="ZoomIn" Content="+" ToolTip="Ampliar fonte"/></StackPanel></WrapPanel><TextBlock Name="DiffInfo" TextWrapping="Wrap" Foreground="#57606a"/></StackPanel>
    <TabControl Name="EvidenceTabs">
     <TabItem Header="Diff"><Grid>
       <TextBlock Name="NoDiff" Visibility="Collapsed" TextWrapping="Wrap" Margin="20" Foreground="#57606a" FontSize="14" Panel.ZIndex="2"/>
       <DataGrid Name="Split" Tag="Scroll" SelectionMode="Single" SelectionUnit="CellOrRowHeader" CanUserReorderColumns="False" AutomationProperties.Name="Comparação lado a lado A e B">
        <DataGrid.RowStyle><Style TargetType="DataGridRow"><Style.Triggers><DataTrigger Binding="{Binding kind}" Value="Remove"><Setter Property="Background" Value="#ffebe9"/></DataTrigger><DataTrigger Binding="{Binding kind}" Value="Add"><Setter Property="Background" Value="#dafbe1"/></DataTrigger></Style.Triggers></Style></DataGrid.RowStyle>
        <DataGrid.Columns><DataGridTextColumn Header="A" Binding="{Binding lineA}" Width="40"/><DataGridTemplateColumn Header="Conteúdo A" Width="SizeToCells" MinWidth="140"><DataGridTemplateColumn.CellStyle><Style TargetType="DataGridCell"><Style.Triggers><DataTrigger Binding="{Binding toneA}" Value="Remove"><Setter Property="Background" Value="#ffebe9"/></DataTrigger></Style.Triggers></Style></DataGridTemplateColumn.CellStyle><DataGridTemplateColumn.CellTemplate><DataTemplate><ItemsControl ItemsSource="{Binding segmentsA}" Style="{StaticResource DiffSegmentsStyle}" ItemTemplate="{StaticResource DiffSegmentTemplate}"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn><DataGridTextColumn Header="EOL" Binding="{Binding endingA}" Width="55"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Style.Triggers><DataTrigger Binding="{Binding eolOnly}" Value="True"><Setter Property="Background" Value="#fff1c2"/><Setter Property="ToolTip" Value="Somente a quebra de linha mudou"/></DataTrigger></Style.Triggers></Style></DataGridTextColumn.CellStyle></DataGridTextColumn><DataGridTextColumn Header="B" Binding="{Binding lineB}" Width="40"/><DataGridTemplateColumn Header="Conteúdo B" Width="SizeToCells" MinWidth="140"><DataGridTemplateColumn.CellStyle><Style TargetType="DataGridCell"><Style.Triggers><DataTrigger Binding="{Binding toneB}" Value="Add"><Setter Property="Background" Value="#dafbe1"/></DataTrigger></Style.Triggers></Style></DataGridTemplateColumn.CellStyle><DataGridTemplateColumn.CellTemplate><DataTemplate><ItemsControl ItemsSource="{Binding segmentsB}" Style="{StaticResource DiffSegmentsStyle}" ItemTemplate="{StaticResource DiffSegmentTemplate}"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn><DataGridTextColumn Header="EOL" Binding="{Binding endingB}" Width="55"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Style.Triggers><DataTrigger Binding="{Binding eolOnly}" Value="True"><Setter Property="Background" Value="#fff1c2"/><Setter Property="ToolTip" Value="Somente a quebra de linha mudou"/></DataTrigger></Style.Triggers></Style></DataGridTextColumn.CellStyle></DataGridTextColumn></DataGrid.Columns>
       </DataGrid>
       <DataGrid Name="Unified" Tag="Scroll" Visibility="Collapsed" SelectionMode="Single" AutomationProperties.Name="Comparação unificada">
        <DataGrid.RowStyle><Style TargetType="DataGridRow"><Style.Triggers><DataTrigger Binding="{Binding kind}" Value="Remove"><Setter Property="Background" Value="#ffebe9"/></DataTrigger><DataTrigger Binding="{Binding kind}" Value="Add"><Setter Property="Background" Value="#dafbe1"/></DataTrigger></Style.Triggers></Style></DataGrid.RowStyle>
        <DataGrid.Columns><DataGridTextColumn Header="A" Binding="{Binding lineA}" Width="40"/><DataGridTextColumn Header="B" Binding="{Binding lineB}" Width="40"/><DataGridTextColumn Header="Tipo" Binding="{Binding kindLabel}" Width="85"/><DataGridTemplateColumn Header="Texto" Width="SizeToCells" MinWidth="140"><DataGridTemplateColumn.CellTemplate><DataTemplate><ItemsControl ItemsSource="{Binding segments}" Style="{StaticResource DiffSegmentsStyle}" ItemTemplate="{StaticResource DiffSegmentTemplate}"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn><DataGridTextColumn Header="EOL" Binding="{Binding ending}" Width="50"/></DataGrid.Columns>
       </DataGrid></Grid></TabItem>
     <TabItem Name="WorkbookTab" Header="Planilhas" Visibility="Collapsed"><DockPanel>
       <StackPanel DockPanel.Dock="Top"><TextBlock Name="WorkbookNotice" TextWrapping="Wrap" Margin="4"/><WrapPanel><StackPanel Orientation="Horizontal"><ComboBox Name="WorkbookSource" DisplayMemberPath="label" Width="165" Margin="4" AutomationProperties.Name="Arquivo Excel"/><ComboBox Name="WorkbookSheet" DisplayMemberPath="label" SelectedValuePath="key" Width="150" Margin="4" AutomationProperties.Name="Planilha"/></StackPanel><StackPanel Orientation="Horizontal"><ComboBox Name="WorkbookCategory" DisplayMemberPath="Label" SelectedValuePath="Key" Width="245" Margin="4" AutomationProperties.Name="Categoria de diferenças Excel"/><ComboBox Name="WorkbookCondition" DisplayMemberPath="Label" SelectedValuePath="Key" Width="120" Margin="4" AutomationProperties.Name="Condição da planilha"/><TextBox Name="WorkbookQuery" Width="145" Margin="4" AutomationProperties.Name="Pesquisar célula ou conteúdo"/><Button Name="WorkbookApply" Content="Filtrar"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="WorkbookPrev" Content="Anterior"/><Button Name="WorkbookNext" Content="Próxima"/><TextBlock Name="WorkbookInfo" VerticalAlignment="Center"/></StackPanel></WrapPanel></StackPanel>
       <DataGrid Name="WorkbookRows" AutomationProperties.Name="Diferenças de planilha" SelectionMode="Single"><DataGrid.RowStyle><Style TargetType="DataGridRow"><Style.Triggers><DataTrigger Binding="{Binding condition}" Value="Different"><Setter Property="Background" Value="#fff8df"/></DataTrigger><DataTrigger Binding="{Binding condition}" Value="OnlyA"><Setter Property="Background" Value="#fff0ee"/></DataTrigger><DataTrigger Binding="{Binding condition}" Value="OnlyB"><Setter Property="Background" Value="#edf6ff"/></DataTrigger><Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#0969da"/><Setter Property="Foreground" Value="White"/></Trigger></Style.Triggers></Style></DataGrid.RowStyle><DataGrid.Columns><DataGridTextColumn Header="Planilha" Binding="{Binding sheet}" Width="100"/><DataGridTextColumn Header="Célula / parte" Binding="{Binding cell}" Width="120"/><DataGridTextColumn Header="Propriedade" Binding="{Binding propertyLabel}" Width="160"/><DataGridTextColumn Header="Conteúdo A" Binding="{Binding displayA}" Width="*"><DataGridTextColumn.ElementStyle><Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="VerticalAlignment" Value="Top"/></Style></DataGridTextColumn.ElementStyle></DataGridTextColumn><DataGridTextColumn Header="Conteúdo B" Binding="{Binding displayB}" Width="*"><DataGridTextColumn.ElementStyle><Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="VerticalAlignment" Value="Top"/></Style></DataGridTextColumn.ElementStyle></DataGridTextColumn><DataGridTextColumn Header="Condição" Binding="{Binding conditionLabel}" Width="90"/></DataGrid.Columns></DataGrid>
      </DockPanel></TabItem>
      <TabItem Name="OverviewTab" Header="Resumo"><TextBox Name="Overview" AutomationProperties.Name="Resumo da evidência" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" AcceptsReturn="True"/></TabItem>
     <TabItem Name="MembersTab" Header="ZIP" Visibility="Collapsed"><DockPanel><WrapPanel DockPanel.Dock="Top" Margin="0,4"><StackPanel Orientation="Horizontal"><TextBox Name="MemberQuery" Width="190" Margin="4" AutomationProperties.Name="Pesquisar caminho interno ZIP"/><ComboBox Name="MemberCondition" DisplayMemberPath="Label" SelectedValuePath="Key" Width="120" Margin="4" AutomationProperties.Name="Condição do membro ZIP"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="MemberApply" Content="Filtrar"/><Button Name="MemberPrev" Content="Anterior"/><Button Name="MemberNext" Content="Próxima"/><TextBlock Name="MemberInfo" VerticalAlignment="Center"/></StackPanel></WrapPanel><Grid><Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="*"/></Grid.RowDefinitions>
       <DataGrid Name="Members" AutomationProperties.Name="Entradas do ZIP"><DataGrid.Columns><DataGridTextColumn Header="Entrada" Binding="{Binding path}" Width="*" MinWidth="100"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Setter Property="ToolTip"><Setter.Value><ToolTip MaxWidth="720"><TextBlock Text="{Binding PlacementTarget.DataContext.path,RelativeSource={RelativeSource AncestorType={x:Type ToolTip}}}" TextWrapping="Wrap"/></ToolTip></Setter.Value></Setter><Setter Property="ToolTipService.ShowDuration" Value="30000"/></Style></DataGridTextColumn.CellStyle></DataGridTextColumn><DataGridTextColumn Header="Papel" Binding="{Binding roleLabel}" Width="110"/><DataGridTextColumn Header="Condição" Binding="{Binding conditionLabel}" Width="100"/><DataGridTextColumn Header="Bytes A" Binding="{Binding sizeA}" Width="75"/><DataGridTextColumn Header="Bytes B" Binding="{Binding sizeB}" Width="75"/></DataGrid.Columns></DataGrid>
       <TextBox Name="MemberEvidence" Grid.Row="1" AutomationProperties.Name="Evidência da entrada ZIP" IsReadOnly="True" FontFamily="Consolas" TextWrapping="NoWrap" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" AcceptsReturn="True"/></Grid></DockPanel></TabItem>
     <TabItem Name="StructureTab" Header="Estrutura XML" Visibility="Collapsed"><TextBox Name="Structure" AutomationProperties.Name="Estrutura XML e comentários" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" AcceptsReturn="True"/></TabItem><TabItem Name="UuidTab" Header="UUID" Visibility="Collapsed"><DockPanel>
       <WrapPanel DockPanel.Dock="Top" Margin="0,4"><StackPanel Orientation="Horizontal"><TextBlock Text="Valor, campo ou posição" VerticalAlignment="Center"/><TextBox Name="UuidQuery" Width="175" Margin="4" AutomationProperties.Name="Pesquisar UUID"/></StackPanel><StackPanel Orientation="Horizontal"><ComboBox Name="UuidSide" Width="85" DisplayMemberPath="Label" SelectedValuePath="Key" Margin="4" AutomationProperties.Name="Lado UUID"/><ComboBox Name="UuidResolution" Width="160" DisplayMemberPath="Label" SelectedValuePath="Key" Margin="4" AutomationProperties.Name="Resolução candidata"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="UuidApply" Content="Filtrar"/><Button Name="UuidPrev" Content="Anterior"/><Button Name="UuidNext" Content="Próxima"/><TextBlock Name="UuidInfo" VerticalAlignment="Center"/></StackPanel></WrapPanel>
       <TextBlock DockPanel.Dock="Top" Text="Ocorrências literais candidatas; não são erros nem pareamento de arquivos." TextWrapping="Wrap" Margin="4"/>
       <DataGrid Name="UuidRows" AutomationProperties.Name="Inventário de UUIDs" IsReadOnly="True" AutoGenerateColumns="False" EnableRowVirtualization="True"><DataGrid.Columns><DataGridTextColumn Header="Lado" Binding="{Binding side}" Width="48"/><DataGridTextColumn Header="Campo" Binding="{Binding name}" Width="110"/><DataGridTextColumn Header="Valor" Binding="{Binding value}" Width="*"/><DataGridTextColumn Header="Posição" Binding="{Binding position}" Width="125"/><DataGridTextColumn Header="Contexto" Binding="{Binding ownerPosition}" Width="125"/><DataGridTextColumn Header="Resolução" Binding="{Binding resolutionLabel}" Width="95"/><DataGridTextColumn Header="Declarações" Binding="{Binding declarationCount}" Width="85"/><DataGridTextColumn Header="Declaração única" Binding="{Binding uniqueDeclarationPosition}" Width="125"/></DataGrid.Columns></DataGrid>
     </DockPanel></TabItem><TabItem Header="Evidência JSON"><TextBox Name="Raw" AutomationProperties.Name="Evidência JSON integral" IsReadOnly="True" TextWrapping="NoWrap" FontFamily="Consolas" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" AcceptsReturn="True"/></TabItem>
    </TabControl>
   </DockPanel>
  </Grid>
 </DockPanel>
</Window>
'@
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($xaml))
    try{$window=[Windows.Markup.XamlReader]::Load($reader)}finally{$reader.Dispose()}
    $controls=@{}
    foreach($name in @('Roots','Summary','Category','ContentKind','Query','Apply','Status','Previous','Next','PageInfo','Files','Selected','Sections','Mode','DiffPrev','DiffNext','DiffInfo','Split','Unified','Raw','Export','BrowseRoot','BrowseUp','Directory','FolderMode','ChangePrev','ChangeNext','Folders','Overview','Members','MemberEvidence','MembersTab','MemberQuery','MemberCondition','MemberApply','MemberPrev','MemberNext','MemberInfo','DiffQuery','DiffFind','FoldContext','CopyLine','IncompleteOnly','SessionNotice','StructureTab','Structure','EvidenceTabs','OverviewTab','NoDiff','UuidTab','UuidQuery','UuidSide','UuidResolution','UuidApply','UuidPrev','UuidNext','UuidInfo','UuidRows','OpenExport','PackageFilter','SearchField','SearchMode','CaseSensitive','ClearFilters','ExportList','WorkbookTab','WorkbookNotice','WorkbookSource','WorkbookSheet','WorkbookCategory','WorkbookCondition','WorkbookQuery','WorkbookApply','WorkbookPrev','WorkbookNext','WorkbookInfo','WorkbookRows','ToggleSidebar','ToggleFocus','HeaderDetails','GlobalFilters','FileColumn','DividerColumn','EvidenceColumn','NavigationPanel','PanelDivider','EvidencePanel','WrapLines','ZoomOut','ZoomReset','ZoomIn','FilterBar','FilterInfo','ReviewNotice','ReviewInfo','SectionPrev','SectionNext','SectionPosition','MarkReviewed')){
        $controls[$name]=$window.FindName($name)
        if($null -eq $controls[$name]){throw "Missing viewer control: $name"}
    }
    $state=[pscustomobject]@{offset=0;diffOffset=0;limit=100;total=0;diffTotal=0;directory='';changeIndex=-1;contextIndex=$null;splitFolded=$null;splitFull=$null;noTextDiffMessage='Selecione um arquivo para consultar a evidência.';package=$null;uuidOffset=0;uuidTotal=0;lastExportDirectory=$null;workbookOffset=0;workbookTotal=0;workbookQuery='';appliedFilter=$null;memberEntries=@();memberOffset=0;memberTotal=0;memberQuery='';memberCondition='';sidebarHidden=$false;focusMode=$false;navigationWidth=[Windows.GridLength]::new(1,[Windows.GridUnitType]::Star);evidenceWidth=[Windows.GridLength]::new(3,[Windows.GridUnitType]::Star);evidenceFont=13.0;reviewRecordId=0;reviewed=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal);reviewRefresh=$false;reviewableCount=0;memberPendingCount=0;memberWithoutText=0;exportListBusy=$false;resettingFilters=$false}
    $controls.Roots.Text="A: $($Session.initial.rootA)"+[Environment]::NewLine+"B: $($Session.initial.rootB)"+[Environment]::NewLine+"Sessão: $($Session.id)"
    $controls.Summary.Text=(@($Session.counts.Keys|Sort-Object|ForEach-Object {"$(Get-BcFileConditionLabel $_): $($Session.counts[$_])"}) -join ' | ')
    if($diagnosticOnly){
        $window.Title='Central BC - DIAGNÓSTICO PARCIAL - não homologado'
        $controls.SessionNotice.Text='DIAGNÓSTICO PARCIAL: evidências observadas, comparação incompleta; não substitui a sessão válida. Exportação ZIP e cópia desabilitadas; TXT somente de registros completos, marcado como diagnóstico.'
        $controls.SessionNotice.Foreground=[Windows.Media.Brushes]::DarkRed
        $controls.Export.IsEnabled=$false;$controls.CopyLine.IsEnabled=$false
        $controls.Summary.Text='Pares incompletos: '+$Session.incompleteCount+' | Contagens diagnósticas: '+$controls.Summary.Text
    }
    # Layout-only state. Never rebuild the evidence or replace ItemsSource here.
    function Update-BcEvidenceLayout {
        $hide=$state.sidebarHidden -or $state.focusMode
        if($hide -and $controls.NavigationPanel.Visibility -eq [Windows.Visibility]::Visible){
            $state.navigationWidth=$controls.FileColumn.Width;$state.evidenceWidth=$controls.EvidenceColumn.Width
        }
        if($hide){
            $controls.NavigationPanel.Visibility='Collapsed';$controls.PanelDivider.Visibility='Collapsed'
            $controls.FileColumn.MinWidth=0;$controls.FileColumn.Width=[Windows.GridLength]::new(0)
            $controls.DividerColumn.Width=[Windows.GridLength]::new(0)
            $controls.EvidenceColumn.Width=[Windows.GridLength]::new(1,[Windows.GridUnitType]::Star)
            $controls.EvidencePanel.Margin=[Windows.Thickness]::new(0)
        }else{
            $controls.FileColumn.MinWidth=200;$controls.FileColumn.Width=$state.navigationWidth
            $controls.DividerColumn.Width=[Windows.GridLength]::new(6)
            $controls.EvidenceColumn.Width=$state.evidenceWidth
            $controls.NavigationPanel.Visibility='Visible';$controls.PanelDivider.Visibility='Visible'
            $controls.EvidencePanel.Margin=[Windows.Thickness]::new(8,0,0,0)
        }
        $controls.HeaderDetails.Visibility=if($state.focusMode){'Collapsed'}else{'Visible'}
        $controls.FilterBar.Visibility=if($state.focusMode){'Collapsed'}else{'Visible'}
        $controls.GlobalFilters.Visibility=if($state.focusMode){'Collapsed'}else{'Visible'}
        # Keep diagnostic-only warning visible, even in focus mode.
        $controls.SessionNotice.Visibility=if($state.focusMode -and -not $diagnosticOnly){'Collapsed'}else{'Visible'}
        $controls.ToggleSidebar.IsEnabled=-not $state.focusMode
        $controls.ToggleSidebar.Content=if($state.sidebarHidden){'Mostrar arquivos'}else{'Recolher arquivos'}
        $controls.ToggleFocus.Content=if($state.focusMode){'Restaurar visualização'}else{'Expandir visualização'}
    }
    function Update-BcDiffColumnLayout {
        foreach($grid in @($controls.Split,$controls.Unified)){
            $columns=if($grid -eq $controls.Split){@($grid.Columns[1],$grid.Columns[4])}else{@($grid.Columns[3])}
            $fixed=if($grid -eq $controls.Split){190}else{215}
            $min=[Math]::Max(140,[Math]::Floor(($grid.ActualWidth-$fixed-28)/$columns.Count))
            foreach($column in $columns){
                if($controls.WrapLines.IsChecked){
                    $column.MinWidth=140;$column.Width=[Windows.Controls.DataGridLength]::new(1,[Windows.Controls.DataGridLengthUnitType]::Star)
                }else{
                    $column.MinWidth=$min;$column.Width=[Windows.Controls.DataGridLength]::new(1,[Windows.Controls.DataGridLengthUnitType]::SizeToCells)
                }
            }
            $grid.Tag=if($controls.WrapLines.IsChecked){'Wrap'}else{'Scroll'}
        }
    }
    function Set-BcEvidenceFont([double]$Size){
        $state.evidenceFont=[Math]::Max(10,[Math]::Min(24,$Size))
        foreach($control in @($controls.Split,$controls.Unified,$controls.WorkbookRows,$controls.Members,$controls.MemberEvidence,$controls.UuidRows,$controls.Overview,$controls.Structure,$controls.Raw)){$control.FontSize=$state.evidenceFont}
        $controls.ZoomReset.Content=('{0:0}%' -f (100*$state.evidenceFont/13))
    }
    $controls.ToggleSidebar.Add_Click({$state.sidebarHidden=-not $state.sidebarHidden;Update-BcEvidenceLayout})
    $controls.ToggleFocus.Add_Click({$state.focusMode=-not $state.focusMode;Update-BcEvidenceLayout})
    $window.Add_PreviewKeyDown({param($sender,$e)
        if($e.Key -eq [Windows.Input.Key]::F11 -or ($state.focusMode -and $e.Key -eq [Windows.Input.Key]::Escape)){
            $state.focusMode=if($e.Key -eq [Windows.Input.Key]::Escape){$false}else{-not $state.focusMode};Update-BcEvidenceLayout;$e.Handled=$true
        }
    })
    $controls.WrapLines.Add_Click({Update-BcDiffColumnLayout})
    $controls.Split.Add_SizeChanged({Update-BcDiffColumnLayout})
    $controls.Unified.Add_SizeChanged({Update-BcDiffColumnLayout})
    $controls.ZoomOut.Add_Click({Set-BcEvidenceFont ($state.evidenceFont-1)})
    $controls.ZoomIn.Add_Click({Set-BcEvidenceFont ($state.evidenceFont+1)})
    $controls.ZoomReset.Add_Click({Set-BcEvidenceFont 13})
    $controls.EvidencePanel.Add_PreviewMouseWheel({param($sender,$e)
        if(([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control) -ne 0){
            Set-BcEvidenceFont ($state.evidenceFont+[Math]::Sign($e.Delta));$e.Handled=$true
        }
    })
    # Review marks are UI state only, not official evidence.
    function Get-BcReviewKey($Section){return ('{0}/{1}' -f $state.reviewRecordId,$Section.id)}
    function Update-BcReviewNotice {
        $count=$controls.Sections.Items.Count;$index=$controls.Sections.SelectedIndex;$section=$controls.Sections.SelectedItem
        $marked=0
        foreach($item in $controls.Sections.Items){if($item.reviewable -and $state.reviewed.Contains((Get-BcReviewKey $item))){$marked++}}
        $controls.SectionPosition.Text=if($index -ge 0){('{0} de {1}' -f ($index+1),$count)}else{('0 de {0}' -f $count)}
        $controls.SectionPrev.IsEnabled=$index -gt 0
        $controls.SectionNext.IsEnabled=$index -ge 0 -and ($index+1) -lt $count
        $controls.MarkReviewed.IsEnabled=$null -ne $section -and $section.reviewable
        $controls.MarkReviewed.Content=if($null -ne $section -and $state.reviewed.Contains((Get-BcReviewKey $section))){'Desmarcar revisão'}else{'Marcar como revisada'}
        $controls.ReviewNotice.Visibility=if($null -ne $state.package -or $count -gt 0){'Visible'}else{'Collapsed'}
        $message=if($null -ne $state.package){'Membros ZIP não iguais/pendentes capturados (inclui contêineres aninhados): '+$state.memberPendingCount+' | Sem diff textual consultável: '+$state.memberWithoutText+' (consulte ZIP e demais abas). '}else{''}
        $message+='Seções de diff: '+$count+' | Revisadas manualmente: '+$marked+'/'+$state.reviewableCount+'.'
        if($state.reviewableCount -gt $marked){$message+=' Restam '+($state.reviewableCount-$marked)+' seções com diferenças textuais para revisar.'}
        $controls.ReviewInfo.Text=$message+' Marcas locais não equivalem a aceite.'
    }
    function Initialize-BcReviewSections($View){
        $state.reviewableCount=0;$state.memberPendingCount=0;$state.memberWithoutText=0
        $ids=[Collections.Generic.HashSet[int]]::new()
        foreach($section in @($View.diffSections)){
            $reviewable=$false
            foreach($line in @($section.rows)){if($null -ne $line -and $line.Kind -cne 'Equal'){$reviewable=$true;break}}
            $section|Add-Member -NotePropertyName reviewable -NotePropertyValue $reviewable -Force
            if($reviewable){$state.reviewableCount++;[void]$ids.Add([int]$section.id)}
            $prefix=if(-not $reviewable){'[Sem diff] '}elseif($state.reviewed.Contains((Get-BcReviewKey $section))){'[Revisada] '}else{'[Pendente] '}
            $section|Add-Member -NotePropertyName reviewLabel -NotePropertyValue ($prefix+$section.label) -Force
        }
        for($i=0;$i -lt $state.memberEntries.Count;$i++){
            if($state.memberEntries[$i].condition -ceq 'Equal'){continue}
            $state.memberPendingCount++
            if(-not $ids.Contains($i+1)){$state.memberWithoutText++}
        }
        $controls.Sections.ItemsSource=@($View.diffSections)
        Update-BcReviewNotice
    }
    $controls.SectionPrev.Add_Click({if($controls.Sections.SelectedIndex -gt 0){$controls.Sections.SelectedIndex--}})
    $controls.SectionNext.Add_Click({if($controls.Sections.SelectedIndex -ge 0 -and $controls.Sections.SelectedIndex+1 -lt $controls.Sections.Items.Count){$controls.Sections.SelectedIndex++}})
    $controls.MarkReviewed.Add_Click({
        try{
            $section=$controls.Sections.SelectedItem
            if($null -eq $section -or -not $section.reviewable){return}
            $key=Get-BcReviewKey $section
            if($state.reviewed.Contains($key)){[void]$state.reviewed.Remove($key);$section.reviewLabel='[Pendente] '+$section.label}
            else{[void]$state.reviewed.Add($key);$section.reviewLabel='[Revisada] '+$section.label}
            $index=$controls.Sections.SelectedIndex;$state.reviewRefresh=$true
            try{$controls.Sections.Items.Refresh();$controls.Sections.SelectedIndex=$index}finally{$state.reviewRefresh=$false}
            Update-BcReviewNotice
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    # Keep filter keys independent of the translated labels and never alter evidence.
    function New-BcViewerChoices([string[]]$Keys){
        [pscustomobject]@{Key='';Label='Todos'}
        foreach($key in $Keys){[pscustomobject]@{Key=$key;Label=(Get-BcPresentationLabel $key)}}
    }
    function Format-BcViewerRange([int]$Offset,[int]$Count,[int]$Total){
        if($Count -le 0){return "0 de $Total"}
        "$($Offset+1)-$($Offset+$Count) de $Total"
    }
    $controls.Category.ItemsSource=@(New-BcViewerChoices @('Different','Equal','OnlyA','OnlyB','Directory','TypeConflict','Inconclusive','ExceptEqual')|ForEach-Object {
        if($_.Key){$_.Label=Get-BcFileConditionLabel $_.Key};$_
    })
    $controls.ContentKind.ItemsSource=@(New-BcViewerChoices @('BinaryImage','SvgXml','BinaryDocument','Zip','DeclaredText','ExtensionlessCandidate','UnclassifiedBinary','Directory','Unclassified'))
    $controls.PackageFilter.ItemsSource=@(New-BcViewerChoices @('PackagingOnly','InternalContentDifferent','NotEstablished'))
    $controls.PackageFilter.SelectedIndex=0
    $controls.SearchField.ItemsSource=@('Caminho','Nome do arquivo');$controls.SearchField.SelectedIndex=0
    $controls.SearchMode.ItemsSource=@('Contém','Exatamente','Começa com','Termina com');$controls.SearchMode.SelectedIndex=0
    $controls.Mode.ItemsSource=@('Lado a lado','Unificado')
    $controls.Category.SelectedIndex=$controls.Category.Items.Count-1;$controls.ContentKind.SelectedIndex=0;$controls.Mode.SelectedIndex=0
    $controls.UuidSide.ItemsSource=@([pscustomobject]@{Key='Both';Label='Ambos'},[pscustomobject]@{Key='A';Label='A'},[pscustomobject]@{Key='B';Label='B'})
    $controls.UuidResolution.ItemsSource=@(
        [pscustomobject]@{Key='All';Label='Todas'},
        [pscustomobject]@{Key='Unique';Label='Única'},
        [pscustomobject]@{Key='Missing';Label='Não localizada'},
        [pscustomobject]@{Key='Ambiguous';Label='Ambígua'},
        [pscustomobject]@{Key='Empty';Label='Vazia'}
    )
    $controls.UuidSide.SelectedIndex=0;$controls.UuidResolution.SelectedIndex=0
    function Update-BcUuidPage {
        if($null -eq $state.package){$controls.UuidRows.ItemsSource=$null;$controls.UuidInfo.Text='';$state.uuidTotal=0;return}
        $page=Get-BcUuidEvidencePage -Package $state.package -Query $controls.UuidQuery.Text -Side ([string]$controls.UuidSide.SelectedValue) -Resolution ([string]$controls.UuidResolution.SelectedValue) -Offset $state.uuidOffset -Limit 100
        $state.uuidTotal=$page.total
        $controls.UuidRows.ItemsSource=@($page.rows|Select-Object *,@{Name='resolutionLabel';Expression={switch -CaseSensitive ($_.resolution){'Unique'{'Única'} 'Missing'{'Não localizada'} 'Ambiguous'{'Ambígua'} 'Empty'{'Vazia'} default{$_.resolution}}}})
        $controls.UuidInfo.Text=Format-BcViewerRange $page.offset $page.rows.Count $page.total
        $controls.UuidPrev.IsEnabled=$state.uuidOffset -gt 0
        $controls.UuidNext.IsEnabled=($state.uuidOffset+100) -lt $state.uuidTotal
    }
    $controls.UuidApply.Add_Click({try{$state.uuidOffset=0;Update-BcUuidPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.UuidPrev.Add_Click({try{$state.uuidOffset=[Math]::Max(0,$state.uuidOffset-100);Update-BcUuidPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.UuidNext.Add_Click({try{if($state.uuidOffset+100 -lt $state.uuidTotal){$state.uuidOffset+=100;Update-BcUuidPage}}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.MemberCondition.ItemsSource=@(New-BcViewerChoices @('Different','Equal','OnlyA','OnlyB','ExceptEqual'))
    $controls.MemberCondition.SelectedIndex=0
    function Update-BcMemberPage {
        $page=Get-BcPackageMemberPage -Entries $state.memberEntries -Query $state.memberQuery -Condition $state.memberCondition -Offset $state.memberOffset
        $state.memberTotal=$page.total
        $controls.Members.ItemsSource=@($page.rows|Select-Object *,@{Name='roleLabel';Expression={Get-BcPresentationLabel $_.role}},@{Name='conditionLabel';Expression={Get-BcPresentationLabel $_.condition}})
        $controls.MemberEvidence.Text=''
        $controls.MemberInfo.Text=Format-BcViewerRange $page.offset $page.rows.Count $page.total
        $controls.MemberPrev.IsEnabled=$state.memberOffset -gt 0
        $controls.MemberNext.IsEnabled=$state.memberOffset+100 -lt $page.total
    }
    function Apply-BcMemberFilter {
        $state.memberOffset=0;$state.memberQuery=$controls.MemberQuery.Text
        $state.memberCondition=[string]$controls.MemberCondition.SelectedItem.Key
        Update-BcMemberPage
    }
    $controls.MemberApply.Add_Click({try{Apply-BcMemberFilter}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.MemberCondition.Add_SelectionChanged({try{Apply-BcMemberFilter}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.MemberQuery.Add_KeyDown({param($sender,$e) if($e.Key -eq [Windows.Input.Key]::Enter){try{Apply-BcMemberFilter;$e.Handled=$true}catch{$controls.Status.Text=$_.Exception.Message}}})
    $controls.MemberPrev.Add_Click({try{$state.memberOffset=[Math]::Max(0,$state.memberOffset-100);Update-BcMemberPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.MemberNext.Add_Click({try{if($state.memberOffset+100 -lt $state.memberTotal){$state.memberOffset+=100;Update-BcMemberPage}}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookCondition.ItemsSource=@(New-BcViewerChoices @('Different','OnlyA','OnlyB','Inconclusive'));$controls.WorkbookCondition.SelectedIndex=0
    function Update-BcWorkbookPage {
        $source=$controls.WorkbookSource.SelectedItem
        if($null -eq $source){$controls.WorkbookRows.ItemsSource=$null;$controls.WorkbookInfo.Text='';$state.workbookTotal=0;return}
        $page=Get-BcWorkbookPage -Evidence $source.evidence -Sheet ([string]$controls.WorkbookSheet.SelectedValue) -Query $state.workbookQuery -Offset $state.workbookOffset -Condition ([string]$controls.WorkbookCondition.SelectedItem.Key) -Category $(if($controls.WorkbookCategory.SelectedValue){[string]$controls.WorkbookCategory.SelectedValue}else{'All'}) -ExactCell:($state.workbookQuery -match '^\$?[A-Za-z]{1,3}\$?[1-9][0-9]{0,6}
        $state.workbookTotal=$page.total;$controls.WorkbookRows.ItemsSource=@($page.rows)
        $controls.WorkbookInfo.Text=Format-BcViewerRange $page.offset $page.rows.Count $page.total
        $controls.WorkbookPrev.IsEnabled=$state.workbookOffset -gt 0;$controls.WorkbookNext.IsEnabled=$state.workbookOffset+100 -lt $page.total
    }
    $controls.WorkbookSource.Add_SelectionChanged({
        try{
            $state.workbookOffset=0;$source=$controls.WorkbookSource.SelectedItem
            $choices=New-Object 'System.Collections.Generic.List[object]';$choices.Add([pscustomobject]@{key='';label='Todas as planilhas / partes'})
            if($source){
                foreach($name in @($source.evidence.rows|ForEach-Object {$_.sheet}|Where-Object {$_}|Sort-Object -CaseSensitive -Unique)){$choices.Add([pscustomobject]@{key=$name;label=$name})}
                $controls.WorkbookNotice.Text='Fórmula e valor em cache são evidências distintas; não há recálculo. XLS mostra tokens BIFF quando não há expressão reconstruída. '+$source.evidence.diagnostic
            }else{$controls.WorkbookNotice.Text=''}
            if($source){
                $controls.WorkbookCategory.ItemsSource=@(Get-BcWorkbookCategoryChoices $source.evidence)
                $controls.WorkbookCategory.SelectedValue=if($source.evidence.contentStatus -ceq 'Observed'){'Content'}else{'All'}
                if($source.evidence.contentStatus -cne 'Observed'){$controls.WorkbookNotice.Text+=' | Projeção de conteúdo indisponível: '+$source.evidence.contentDiagnostic}
                else{$controls.WorkbookNotice.Text+=' | Conteúdo: células únicas; categorias técnicas: campos. Pendências não significam alteração comprovada.'}
            }else{$controls.WorkbookCategory.ItemsSource=$null}
            $controls.WorkbookSheet.ItemsSource=$choices.ToArray();$controls.WorkbookSheet.SelectedIndex=0;Update-BcWorkbookPage
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.WorkbookCategory.Add_SelectionChanged({try{$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookCondition.Add_SelectionChanged({try{$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookSheet.Add_SelectionChanged({try{$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookApply.Add_Click({try{$state.workbookQuery=$controls.WorkbookQuery.Text;$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookQuery.Add_KeyDown({param($sender,$e) if($e.Key -eq [Windows.Input.Key]::Enter){try{$state.workbookQuery=$controls.WorkbookQuery.Text;$state.workbookOffset=0;Update-BcWorkbookPage;$e.Handled=$true}catch{$controls.Status.Text=$_.Exception.Message}}})
    $controls.WorkbookPrev.Add_Click({try{$state.workbookOffset=[Math]::Max(0,$state.workbookOffset-100);Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookNext.Add_Click({try{if($state.workbookOffset+100 -lt $state.workbookTotal){$state.workbookOffset+=100;Update-BcWorkbookPage}}catch{$controls.Status.Text=$_.Exception.Message}})
    function Get-BcActiveDiffIndex($section){
        if($controls.FoldContext.IsChecked){
            if($null -eq $state.contextIndex){$state.contextIndex=@(Get-BcDiffContextIndex -Rows @($section.rows))}
            if($controls.Mode.SelectedIndex -eq 1){return ,$state.contextIndex}
            if($null -eq $state.splitFolded){$state.splitFolded=@(Get-BcSplitIndex -Rows @($section.rows) -ContextIndex $state.contextIndex)}
            return ,$state.splitFolded
        }
        if($controls.Mode.SelectedIndex -eq 1){return $null}
        if($null -eq $state.splitFull){$state.splitFull=@(Get-BcSplitIndex -Rows @($section.rows))}
        return ,$state.splitFull
    }
    function Update-BcViewerDiff {
        $section=$controls.Sections.SelectedItem
        if($null -eq $section){
            $controls.Split.ItemsSource=$null;$controls.Unified.ItemsSource=$null
            $controls.DiffInfo.Text='Sem diff textual';$state.diffTotal=0
            $controls.NoDiff.Text=$state.noTextDiffMessage;$controls.NoDiff.Visibility='Visible'
            $controls.DiffPrev.IsEnabled=$false;$controls.DiffNext.IsEnabled=$false;return
        }
        $controls.NoDiff.Visibility='Collapsed'
        $index=Get-BcActiveDiffIndex $section
        if($controls.Mode.SelectedIndex -eq 1){
            if($controls.FoldContext.IsChecked){$page=Get-BcDiffContextPage -Rows @($section.rows) -Index $index -Offset $state.diffOffset -Limit $state.limit}
            else{$page=Get-BcDiffPresentationPage -Rows @($section.rows) -Offset $state.diffOffset -Limit $state.limit}
            $controls.Unified.ItemsSource=@($page.rows|Select-Object *,@{Name='kindLabel';Expression={if($_.eolOnly){'Somente EOL'}else{Get-BcPresentationLabel $_.kind}}});$controls.Split.ItemsSource=$null
        }else{
            $page=Get-BcSplitPresentationPage -Rows @($section.rows) -Index $index -Offset $state.diffOffset -Limit $state.limit
            $controls.Split.ItemsSource=@($page.rows);$controls.Unified.ItemsSource=$null
        }
        $state.diffTotal=$page.total
        $controls.DiffInfo.Text=(Format-BcViewerRange $page.offset $page.rows.Count $page.total)+" itens | $(@($section.rows).Count) linhas de evidência | "+(Get-BcPresentationLabel $section.inlineStatus)
        $controls.DiffPrev.IsEnabled=$state.diffOffset -gt 0
        $controls.DiffNext.IsEnabled=($state.diffOffset+$state.limit) -lt $state.diffTotal
    }
    function Move-BcViewerToOriginal([int]$Index){
        $section=$controls.Sections.SelectedItem
        if($null -eq $section -or $Index -lt 0 -or $Index -ge @($section.rows).Count){return}
        $state.changeIndex=$Index;$displayIndex=$Index
        $projection=Get-BcActiveDiffIndex $section
        if($null -ne $projection){
            $j=Find-BcProjectedIndex -Index $projection -OriginalIndex $Index
            if($j -lt 0){throw 'Original line is missing from the projection.'}
            if($projection[$j].kind -ceq 'Context'){
                $controls.FoldContext.IsChecked=$false
                $projection=Get-BcActiveDiffIndex $section
                if($null -ne $projection){
                    $displayIndex=Find-BcProjectedIndex -Index $projection -OriginalIndex $Index
                    if($displayIndex -lt 0){throw 'Original line is missing from the expanded projection.'}
                }
            }else{$displayIndex=$j}
        }
        $state.diffOffset=[int]([Math]::Floor($displayIndex/$state.limit)*$state.limit)
        Update-BcViewerDiff
        $active=if($controls.Mode.SelectedIndex -eq 1){$controls.Unified}else{$controls.Split}
        $position=$displayIndex-$state.diffOffset
        if($position -ge 0 -and $position -lt $active.Items.Count){
            $item=$active.Items[$position]
            if($controls.Mode.SelectedIndex -eq 0){
                $column=if($section.rows[$Index].Kind -ceq 'Add'){$active.Columns[4]}else{$active.Columns[1]}
                $active.CurrentCell=[Windows.Controls.DataGridCellInfo]::new($item,$column)
                $active.SelectedCells.Clear();$active.SelectedCells.Add($active.CurrentCell)
                $active.ScrollIntoView($item,$column)
            }else{$active.SelectedIndex=$position;$active.ScrollIntoView($item)}
        }
    }
    function Get-BcViewerFilter {
        @{
            Category=[string]$controls.Category.SelectedItem.Key;ContentKind=[string]$controls.ContentKind.SelectedItem.Key
            PackageCondition=[string]$controls.PackageFilter.SelectedItem.Key;Query=$controls.Query.Text
            IncompleteOnly=[bool]$controls.IncompleteOnly.IsChecked;FolderOnly=[bool]$controls.FolderMode.IsChecked;Directory=$state.directory
            NameOnly=($controls.SearchField.SelectedIndex -eq 1);SearchMode=@('Contains','Exact','Starts','Ends')[$controls.SearchMode.SelectedIndex]
            CaseSensitive=[bool]$controls.CaseSensitive.IsChecked
        }
    }
    function Update-BcFilterInfo {
        if($null -eq $state.appliedFilter){return}
        $controls.FilterInfo.Text=Get-BcExportFilterSummary $state.appliedFilter $state.total
        if($controls.Query.Text -cne [string]$state.appliedFilter.Query){$controls.FilterInfo.Text+=' | Pesquisa editada: clique Filtrar ou pressione Enter para aplicar.'}
    }
    function Update-BcViewerList {
        param([switch]$UseAppliedFilter)
        if($state.exportListBusy -or $state.resettingFilters){return}
        $filter=if($UseAppliedFilter -and $state.appliedFilter){$state.appliedFilter.Clone()}else{Get-BcViewerFilter}
        $controls.Directory.Text=if($filter.FolderOnly){if($state.directory){$state.directory}else{'Raiz'}}else{'Pesquisa global'}
        $page=Get-BcPresentationPage $Session @filter -Offset $state.offset -Limit $state.limit
        $state.total=$page.total;$state.appliedFilter=$filter.Clone()
        $controls.Files.ItemsSource=@($page.rows|Select-Object *,@{Name='CategoryLabel';Expression={Get-BcFileConditionLabel $_.Category}},@{Name='ContentKindLabel';Expression={Get-BcPresentationLabel $_.ContentKind}},@{Name='PackageConditionLabel';Expression={Get-BcPresentationLabel $_.PackageCondition}})
        $controls.PageInfo.Text=Format-BcViewerRange $page.offset $page.rows.Count $page.total
        $controls.Next.IsEnabled=($state.offset+$state.limit) -lt $state.total
        $controls.Previous.IsEnabled=$state.offset -gt 0
        Update-BcFilterInfo
    }
    function New-BcTreeFolder([string]$Directory,[string]$Label){
        $node=[Windows.Controls.TreeViewItem]::new()
        $node.Header=$Label;$node.Tag=[pscustomobject]@{kind='Folder';directory=$Directory;loaded=$false}
        $placeholder=[Windows.Controls.TreeViewItem]::new();$placeholder.Header='...';$placeholder.IsEnabled=$false
        [void]$node.Items.Add($placeholder)
        $node.Add_Expanded({
            param($sender,$eventArgs)
            if(-not [object]::ReferenceEquals($eventArgs.OriginalSource,$sender) -or $sender.Tag.loaded){return}
            try{
                $sender.Items.Clear()
                Add-BcTreeFolderPage $sender 0
                $sender.Tag.loaded=$true
            }catch{$controls.Status.Text=$_.Exception.Message}
        })
        $node
    }
    function Add-BcTreeFolderPage($Parent,[int]$Offset){
        $page=Get-BcFolderPresentationPage $Session -Directory $Parent.Tag.directory -Offset $Offset -Limit 100
        foreach($row in $page.rows){
            $last=$row.Path.LastIndexOf([char]92)
            $label=$row.Path.Substring($last+1)
            [void]$Parent.Items.Add((New-BcTreeFolder $row.Path $label))
        }
        $next=$Offset+$page.rows.Count
        if($next -lt $page.total){
            $more=[Windows.Controls.TreeViewItem]::new()
            $more.Header='Carregar mais...';$more.Tag=[pscustomobject]@{kind='More';parent=$Parent;offset=$next}
            [void]$Parent.Items.Add($more)
        }
    }
    $controls.Folders.Add_SelectedItemChanged({
        try{
            $node=$controls.Folders.SelectedItem
            if($null -eq $node -or $null -eq $node.Tag){return}
            if($node.Tag.kind -ceq 'More'){
                $parent=$node.Tag.parent;$offset=$node.Tag.offset
                Add-BcTreeFolderPage $parent $offset
                $parent.Items.Remove($node);return
            }
            if($node.Tag.kind -ceq 'Folder'){
                $state.directory=$node.Tag.directory;$state.offset=0;$controls.FolderMode.IsChecked=$true;Update-BcViewerList
            }
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.FolderMode.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.BrowseRoot.Add_Click({try{$state.directory='';$state.offset=0;$controls.FolderMode.IsChecked=$true;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.BrowseUp.Add_Click({try{$index=$state.directory.LastIndexOf([char]92);$state.directory=if($index -ge 0){$state.directory.Substring(0,$index)}else{''};$state.offset=0;$controls.FolderMode.IsChecked=$true;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Files.Add_MouseDoubleClick({
        try{
            $row=$controls.Files.SelectedItem
            if($null -ne $row -and $row.HasDirectory){
                $state.directory=$row.Path;$state.offset=0;$controls.FolderMode.IsChecked=$true;Update-BcViewerList
            }
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Export.Add_Click({
        if($diagnosticOnly){return}
        # Explicit destination and warning; never automatic or inside a source.
        try{
            $filter=$state.appliedFilter.Clone()
            $scope=Get-BcExportFilterSummary $filter $state.total
            $selection=Show-BcDirectorySelection -Mode Export -ExportSummary $scope -RootA $Session.initial.rootA -RootB $Session.initial.rootB -Owner $window -PreviousSelection $(if($state.lastExportDirectory){@{Directory=$state.lastExportDirectory}})
            if($null -eq $selection){return}
            $dest=$selection.Directory
            $controls.Export.IsEnabled=$false
            $worker=Start-BcExportWorker -Session $Session -Directory $dest -Filter $filter @ExportLimits
            $result=Show-BcWorkerProgress -Worker $worker -Title 'Exportação em execução' -InitialMessage 'Preparando pacote...' -Owner $window
            if($result.status -ceq 'ExportedExperimental'){$controls.Status.Text='ZIP exportado: '+$result.path+' | Sessão: '+$Session.id+' | SHA-256: '+$result.sha256;$state.lastExportDirectory=[IO.Path]::GetDirectoryName($result.path);$controls.OpenExport.IsEnabled=$true}
            else{$controls.Status.Text='Exportação não concluída: '+(Get-BcPresentationLabel $result.status)+' | '+$result.diagnostic}
        }catch{$controls.Status.Text=$_.Exception.Message}
        finally{$controls.Export.IsEnabled=$true}
    })
    $controls.OpenExport.Add_Click({
        if($diagnosticOnly -or -not $state.lastExportDirectory){return}
        try{
            $dest=Resolve-BcSelectedFolder $state.lastExportDirectory 'Pasta exportada'
            $check=[CentralBC.Comparator.DestinationPolicy]::Observe($Session.initial.rootA,$Session.initial.rootB,$dest)
            if($check.Status -cne 'ObservedDisjoint'){throw 'Destino não está mais validado.'}
            $info=[Diagnostics.ProcessStartInfo]::new();$info.FileName=$dest;$info.UseShellExecute=$true
            $opened=[Diagnostics.Process]::Start($info);if($opened){$opened.Dispose()}
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.DiffFind.Add_Click({
        try{
            $section=$controls.Sections.SelectedItem
            if($null -eq $section -or [string]::IsNullOrEmpty($controls.DiffQuery.Text)){return}
            $index=Find-BcDiffLine -Rows @($section.rows) -Query $controls.DiffQuery.Text -After $state.changeIndex
            if($index -lt 0){$controls.Status.Text='Nenhuma ocorrência posterior nesta seção.';return}
            Move-BcViewerToOriginal $index
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.DiffQuery.Add_TextChanged({$state.changeIndex=-1})
    $controls.FoldContext.Add_Click({try{$state.diffOffset=0;Update-BcViewerDiff}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.CopyLine.Add_Click({
        if($diagnosticOnly){return}
        try{
            $active=if($controls.Mode.SelectedIndex -eq 1){$controls.Unified}else{$controls.Split}
            $literal=if($controls.Mode.SelectedIndex -eq 1){
                if($null -eq $active.SelectedItem){throw 'Selecione uma linha de evidência.'}
                Get-BcCapturedLineForCopy $active.SelectedItem
            }else{
                if(-not $active.CurrentCell.IsValid -or $active.SelectedCells.Count -ne 1){throw 'Selecione uma célula A ou B.'}
                $side=if($active.CurrentColumn.DisplayIndex -lt 3){'A'}else{'B'}
                Get-BcSplitCapturedLineForCopy $active.CurrentCell.Item -Side $side
            }
            if($literal.Length -eq 0){throw 'Linha sem conteúdo copiável.'}
            [Windows.Clipboard]::SetText($literal,[Windows.TextDataFormat]::UnicodeText)
            $controls.Status.Text='Linha capturada copiada. O aplicativo de destino pode normalizar terminadores.'
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.ChangePrev.Add_Click({
        try{$section=$controls.Sections.SelectedItem;if($section){
            $index=if($controls.Mode.SelectedIndex -eq 0){Get-BcProjectedDifference -Rows @($section.rows) -Index (Get-BcActiveDiffIndex $section) -OriginalIndex $state.changeIndex -Previous}else{Get-BcNextDifference -Rows @($section.rows) -Index $state.changeIndex -Previous}
            if($index -ge 0){Move-BcViewerToOriginal $index}
        }}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.ChangeNext.Add_Click({
        try{$section=$controls.Sections.SelectedItem;if($section){
            $index=if($controls.Mode.SelectedIndex -eq 0){Get-BcProjectedDifference -Rows @($section.rows) -Index (Get-BcActiveDiffIndex $section) -OriginalIndex $state.changeIndex}else{Get-BcNextDifference -Rows @($section.rows) -Index $state.changeIndex}
            if($index -ge 0){Move-BcViewerToOriginal $index}
        }}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Query.Add_TextChanged({Update-BcFilterInfo})
    $controls.Query.Add_KeyDown({param($sender,$e) if($e.Key -eq [Windows.Input.Key]::Enter){try{$state.offset=0;Update-BcViewerList;$e.Handled=$true}catch{$controls.Status.Text=$_.Exception.Message}}})
    $controls.IncompleteOnly.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Apply.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    foreach($selector in @($controls.Category,$controls.ContentKind,$controls.PackageFilter,$controls.SearchField,$controls.SearchMode)){
        $selector.Add_SelectionChanged({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    }
    $controls.CaseSensitive.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.ClearFilters.Add_Click({
        try{
            $state.resettingFilters=$true
            try{
                $controls.Category.SelectedIndex=0;$controls.ContentKind.SelectedIndex=0;$controls.PackageFilter.SelectedIndex=0
                $controls.SearchField.SelectedIndex=0;$controls.SearchMode.SelectedIndex=0;$controls.Query.Clear()
                $controls.CaseSensitive.IsChecked=$false;$controls.IncompleteOnly.IsChecked=$false
            }finally{$state.resettingFilters=$false}
            $state.offset=0;Update-BcViewerList
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.ExportList.Add_Click({
        if($state.exportListBusy){return}
        $wasEnabled=$controls.GlobalFilters.IsEnabled
        try{
            $filter=$state.appliedFilter.Clone()
            $scope=(Get-BcExportFilterSummary $filter $state.total)+' TXT: somente registros completos das condições Arquivos diferentes/Somente A/Somente B; demais itens não são incluídos.'
            $selection=if($EngineeringExportSelection){& $EngineeringExportSelection $scope}else{Show-BcDirectorySelection -Mode Export -ExportFormat TXT -ExportSummary $scope -RootA $Session.initial.rootA -RootB $Session.initial.rootB -Owner $window}
            if($null -eq $selection){return}
            $state.exportListBusy=$true;$controls.GlobalFilters.IsEnabled=$false
            $worker=Start-BcListExportWorker -Session $Session -Directory $selection.Directory -Filter $filter
            $owner=if($window.IsVisible){$window}else{$null}
            $result=Show-BcWorkerProgress -Worker $worker -Title 'Exportação TXT em execução' -InitialMessage 'Preparando lista filtrada...' -Owner $owner
            if($result.status -ceq 'ListExported'){$controls.Status.Text='TXT exportado: '+$result.path+' | Arquivos: '+$result.records}
            else{$controls.Status.Text='Exportação TXT não concluída: '+(Get-BcPresentationLabel $result.status)+' | '+$result.diagnostic}
        }catch{$controls.Status.Text='Falha na exportação TXT: '+$_.Exception.Message}
        finally{
            $state.exportListBusy=$false;$controls.GlobalFilters.IsEnabled=$wasEnabled
            Update-BcFilterInfo
            if($window.IsVisible){[void]$controls.Apply.Focus()}
        }
    })
    $controls.Previous.Add_Click({try{$state.offset=[Math]::Max(0,$state.offset-$state.limit);Update-BcViewerList -UseAppliedFilter}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Next.Add_Click({try{if(($state.offset+$state.limit) -lt $state.total){$state.offset+=$state.limit;Update-BcViewerList -UseAppliedFilter}}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Files.Add_SelectionChanged({
        try{
            $row=$controls.Files.SelectedItem
            $state.reviewRecordId=if($null -ne $row){[int]$row.Id}else{0}
            $state.reviewableCount=0;$state.memberPendingCount=0;$state.memberWithoutText=0
            $controls.WorkbookSource.ItemsSource=$null;$controls.WorkbookQuery.Clear();$state.workbookQuery='';$controls.WorkbookCondition.SelectedIndex=0;$controls.WorkbookTab.Visibility='Collapsed';$state.package=$null;$state.uuidOffset=0;$controls.UuidTab.Visibility='Collapsed';Update-BcUuidPage
            $state.diffOffset=0;$state.noTextDiffMessage='Selecione um arquivo para consultar a evidência.';$controls.Sections.ItemsSource=$null;$controls.Raw.Text='';$controls.Selected.Text='';$controls.Overview.Text='';$state.memberEntries=@();$controls.MemberQuery.Clear();$controls.MemberCondition.SelectedIndex=0;Apply-BcMemberFilter;$controls.MembersTab.Visibility='Collapsed';$controls.StructureTab.Visibility='Collapsed';$controls.Structure.Text=''
            if($null -ne $row){
                $view=Get-BcPresentationDetail $Session $row.Id
                $controls.Selected.Text=$row.Path;$controls.Raw.Text=$view.json
                $controls.Overview.Text=$view.overview.summary
                $state.noTextDiffMessage=$view.noTextDiffMessage
                $books=@(Get-BcWorkbookSections $view.detail)
                if($books.Count){$controls.WorkbookTab.Visibility='Visible';$controls.WorkbookSource.ItemsSource=$books;$controls.WorkbookSource.SelectedIndex=0}
                $state.package=$view.detail.package
                if($state.package.definitionA.inventory -or $state.package.definitionB.inventory){$controls.UuidTab.Visibility='Visible';Update-BcUuidPage}
                if($null -ne $view.detail.xmlStructure -or $null -ne $view.detail.package.xmlStructure -or $null -ne $view.detail.package.definitionA.inventory -or $null -ne $view.detail.package.definitionB.inventory){$controls.Structure.Text=Format-BcXmlEvidence $view.detail;$controls.StructureTab.Visibility='Visible'}
                $state.memberEntries=@($view.overview.entries);Apply-BcMemberFilter
                if($null -ne $view.detail.package){$controls.MembersTab.Visibility='Visible'}
                Initialize-BcReviewSections $view
                $firstWithRows=-1
                for($i=0;$i -lt $view.diffSections.Count;$i++){if(@($view.diffSections[$i].rows|Where-Object {$null -ne $_}).Count -gt 0){$firstWithRows=$i;break}}
                if($firstWithRows -ge 0){$controls.Sections.SelectedIndex=$firstWithRows;$controls.EvidenceTabs.SelectedIndex=0}
                elseif($books.Count){$controls.EvidenceTabs.SelectedItem=$controls.WorkbookTab}
                else{$controls.EvidenceTabs.SelectedItem=$controls.OverviewTab}
            }
            Update-BcViewerDiff;Update-BcReviewNotice
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Members.Add_SelectionChanged({
        try{
            $entry=$controls.Members.SelectedItem;$controls.MemberEvidence.Text=''
            if($null -ne $entry){$controls.MemberEvidence.Text=Format-BcEntryEvidence $entry}
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Sections.Add_SelectionChanged({if($state.reviewRefresh){return};try{$state.diffOffset=0;$state.changeIndex=-1;$state.contextIndex=$null;$state.splitFolded=$null;$state.splitFull=$null;Update-BcViewerDiff;Update-BcReviewNotice}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.DiffPrev.Add_Click({try{$state.diffOffset=[Math]::Max(0,$state.diffOffset-$state.limit);Update-BcViewerDiff}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.DiffNext.Add_Click({try{if(($state.diffOffset+$state.limit) -lt $state.diffTotal){$state.diffOffset+=$state.limit;Update-BcViewerDiff}}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Mode.Add_SelectionChanged({
        if($controls.Mode.SelectedIndex -eq 1){$controls.Split.Visibility='Collapsed';$controls.Unified.Visibility='Visible'}
        else{$controls.Split.Visibility='Visible';$controls.Unified.Visibility='Collapsed'}
        try{if($state.changeIndex -ge 0){Move-BcViewerToOriginal $state.changeIndex}else{$state.diffOffset=0;Update-BcViewerDiff}}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $rootNode=New-BcTreeFolder '' 'Raiz'
    [void]$controls.Folders.Items.Add($rootNode)
    $rootNode.IsExpanded=$true
    Update-BcViewerList
    if($null -ne $EngineeringInteractionTest){
        try{& $EngineeringInteractionTest $window $controls $state}
        finally{$window.Close()}
    }else{[void]$window.ShowDialog()}
}
)
        $state.workbookTotal=$page.total;$controls.WorkbookRows.ItemsSource=@($page.rows)
        $controls.WorkbookInfo.Text=Format-BcViewerRange $page.offset $page.rows.Count $page.total
        $controls.WorkbookPrev.IsEnabled=$state.workbookOffset -gt 0;$controls.WorkbookNext.IsEnabled=$state.workbookOffset+100 -lt $page.total
    }
    $controls.WorkbookSource.Add_SelectionChanged({
        try{
            $state.workbookOffset=0;$source=$controls.WorkbookSource.SelectedItem
            $choices=New-Object 'System.Collections.Generic.List[object]';$choices.Add([pscustomobject]@{key='';label='Todas as planilhas / partes'})
            if($source){
                foreach($name in @($source.evidence.rows|ForEach-Object {$_.sheet}|Where-Object {$_}|Sort-Object -CaseSensitive -Unique)){$choices.Add([pscustomobject]@{key=$name;label=$name})}
                $controls.WorkbookNotice.Text='Fórmula e valor em cache são evidências distintas; não há recálculo. XLS mostra tokens BIFF quando não há expressão reconstruída. '+$source.evidence.diagnostic
            }else{$controls.WorkbookNotice.Text=''}
            $controls.WorkbookSheet.ItemsSource=$choices.ToArray();$controls.WorkbookSheet.SelectedIndex=0;Update-BcWorkbookPage
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.WorkbookCondition.Add_SelectionChanged({try{$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookSheet.Add_SelectionChanged({try{$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookApply.Add_Click({try{$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookQuery.Add_KeyDown({param($sender,$e) if($e.Key -eq [Windows.Input.Key]::Enter){try{$state.workbookOffset=0;Update-BcWorkbookPage;$e.Handled=$true}catch{$controls.Status.Text=$_.Exception.Message}}})
    $controls.WorkbookPrev.Add_Click({try{$state.workbookOffset=[Math]::Max(0,$state.workbookOffset-100);Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookNext.Add_Click({try{if($state.workbookOffset+100 -lt $state.workbookTotal){$state.workbookOffset+=100;Update-BcWorkbookPage}}catch{$controls.Status.Text=$_.Exception.Message}})
    function Get-BcActiveDiffIndex($section){
        if($controls.FoldContext.IsChecked){
            if($null -eq $state.contextIndex){$state.contextIndex=@(Get-BcDiffContextIndex -Rows @($section.rows))}
            if($controls.Mode.SelectedIndex -eq 1){return ,$state.contextIndex}
            if($null -eq $state.splitFolded){$state.splitFolded=@(Get-BcSplitIndex -Rows @($section.rows) -ContextIndex $state.contextIndex)}
            return ,$state.splitFolded
        }
        if($controls.Mode.SelectedIndex -eq 1){return $null}
        if($null -eq $state.splitFull){$state.splitFull=@(Get-BcSplitIndex -Rows @($section.rows))}
        return ,$state.splitFull
    }
    function Update-BcViewerDiff {
        $section=$controls.Sections.SelectedItem
        if($null -eq $section){
            $controls.Split.ItemsSource=$null;$controls.Unified.ItemsSource=$null
            $controls.DiffInfo.Text='Sem diff textual';$state.diffTotal=0
            $controls.NoDiff.Text=$state.noTextDiffMessage;$controls.NoDiff.Visibility='Visible'
            $controls.DiffPrev.IsEnabled=$false;$controls.DiffNext.IsEnabled=$false;return
        }
        $controls.NoDiff.Visibility='Collapsed'
        $index=Get-BcActiveDiffIndex $section
        if($controls.Mode.SelectedIndex -eq 1){
            if($controls.FoldContext.IsChecked){$page=Get-BcDiffContextPage -Rows @($section.rows) -Index $index -Offset $state.diffOffset -Limit $state.limit}
            else{$page=Get-BcDiffPresentationPage -Rows @($section.rows) -Offset $state.diffOffset -Limit $state.limit}
            $controls.Unified.ItemsSource=@($page.rows|Select-Object *,@{Name='kindLabel';Expression={if($_.eolOnly){'Somente EOL'}else{Get-BcPresentationLabel $_.kind}}});$controls.Split.ItemsSource=$null
        }else{
            $page=Get-BcSplitPresentationPage -Rows @($section.rows) -Index $index -Offset $state.diffOffset -Limit $state.limit
            $controls.Split.ItemsSource=@($page.rows);$controls.Unified.ItemsSource=$null
        }
        $state.diffTotal=$page.total
        $controls.DiffInfo.Text=(Format-BcViewerRange $page.offset $page.rows.Count $page.total)+" itens | $(@($section.rows).Count) linhas de evidência | "+(Get-BcPresentationLabel $section.inlineStatus)
        $controls.DiffPrev.IsEnabled=$state.diffOffset -gt 0
        $controls.DiffNext.IsEnabled=($state.diffOffset+$state.limit) -lt $state.diffTotal
    }
    function Move-BcViewerToOriginal([int]$Index){
        $section=$controls.Sections.SelectedItem
        if($null -eq $section -or $Index -lt 0 -or $Index -ge @($section.rows).Count){return}
        $state.changeIndex=$Index;$displayIndex=$Index
        $projection=Get-BcActiveDiffIndex $section
        if($null -ne $projection){
            $j=Find-BcProjectedIndex -Index $projection -OriginalIndex $Index
            if($j -lt 0){throw 'Original line is missing from the projection.'}
            if($projection[$j].kind -ceq 'Context'){
                $controls.FoldContext.IsChecked=$false
                $projection=Get-BcActiveDiffIndex $section
                if($null -ne $projection){
                    $displayIndex=Find-BcProjectedIndex -Index $projection -OriginalIndex $Index
                    if($displayIndex -lt 0){throw 'Original line is missing from the expanded projection.'}
                }
            }else{$displayIndex=$j}
        }
        $state.diffOffset=[int]([Math]::Floor($displayIndex/$state.limit)*$state.limit)
        Update-BcViewerDiff
        $active=if($controls.Mode.SelectedIndex -eq 1){$controls.Unified}else{$controls.Split}
        $position=$displayIndex-$state.diffOffset
        if($position -ge 0 -and $position -lt $active.Items.Count){
            $item=$active.Items[$position]
            if($controls.Mode.SelectedIndex -eq 0){
                $column=if($section.rows[$Index].Kind -ceq 'Add'){$active.Columns[4]}else{$active.Columns[1]}
                $active.CurrentCell=[Windows.Controls.DataGridCellInfo]::new($item,$column)
                $active.SelectedCells.Clear();$active.SelectedCells.Add($active.CurrentCell)
                $active.ScrollIntoView($item,$column)
            }else{$active.SelectedIndex=$position;$active.ScrollIntoView($item)}
        }
    }
    function Get-BcViewerFilter {
        @{
            Category=[string]$controls.Category.SelectedItem.Key;ContentKind=[string]$controls.ContentKind.SelectedItem.Key
            PackageCondition=[string]$controls.PackageFilter.SelectedItem.Key;Query=$controls.Query.Text
            IncompleteOnly=[bool]$controls.IncompleteOnly.IsChecked;FolderOnly=[bool]$controls.FolderMode.IsChecked;Directory=$state.directory
            NameOnly=($controls.SearchField.SelectedIndex -eq 1);SearchMode=@('Contains','Exact','Starts','Ends')[$controls.SearchMode.SelectedIndex]
            CaseSensitive=[bool]$controls.CaseSensitive.IsChecked
        }
    }
    function Update-BcFilterInfo {
        if($null -eq $state.appliedFilter){return}
        $controls.FilterInfo.Text=Get-BcExportFilterSummary $state.appliedFilter $state.total
        if($controls.Query.Text -cne [string]$state.appliedFilter.Query){$controls.FilterInfo.Text+=' | Pesquisa editada: clique Filtrar ou pressione Enter para aplicar.'}
    }
    function Update-BcViewerList {
        param([switch]$UseAppliedFilter)
        if($state.exportListBusy -or $state.resettingFilters){return}
        $filter=if($UseAppliedFilter -and $state.appliedFilter){$state.appliedFilter.Clone()}else{Get-BcViewerFilter}
        $controls.Directory.Text=if($filter.FolderOnly){if($state.directory){$state.directory}else{'Raiz'}}else{'Pesquisa global'}
        $page=Get-BcPresentationPage $Session @filter -Offset $state.offset -Limit $state.limit
        $state.total=$page.total;$state.appliedFilter=$filter.Clone()
        $controls.Files.ItemsSource=@($page.rows|Select-Object *,@{Name='CategoryLabel';Expression={Get-BcFileConditionLabel $_.Category}},@{Name='ContentKindLabel';Expression={Get-BcPresentationLabel $_.ContentKind}},@{Name='PackageConditionLabel';Expression={Get-BcPresentationLabel $_.PackageCondition}})
        $controls.PageInfo.Text=Format-BcViewerRange $page.offset $page.rows.Count $page.total
        $controls.Next.IsEnabled=($state.offset+$state.limit) -lt $state.total
        $controls.Previous.IsEnabled=$state.offset -gt 0
        Update-BcFilterInfo
    }
    function New-BcTreeFolder([string]$Directory,[string]$Label){
        $node=[Windows.Controls.TreeViewItem]::new()
        $node.Header=$Label;$node.Tag=[pscustomobject]@{kind='Folder';directory=$Directory;loaded=$false}
        $placeholder=[Windows.Controls.TreeViewItem]::new();$placeholder.Header='...';$placeholder.IsEnabled=$false
        [void]$node.Items.Add($placeholder)
        $node.Add_Expanded({
            param($sender,$eventArgs)
            if(-not [object]::ReferenceEquals($eventArgs.OriginalSource,$sender) -or $sender.Tag.loaded){return}
            try{
                $sender.Items.Clear()
                Add-BcTreeFolderPage $sender 0
                $sender.Tag.loaded=$true
            }catch{$controls.Status.Text=$_.Exception.Message}
        })
        $node
    }
    function Add-BcTreeFolderPage($Parent,[int]$Offset){
        $page=Get-BcFolderPresentationPage $Session -Directory $Parent.Tag.directory -Offset $Offset -Limit 100
        foreach($row in $page.rows){
            $last=$row.Path.LastIndexOf([char]92)
            $label=$row.Path.Substring($last+1)
            [void]$Parent.Items.Add((New-BcTreeFolder $row.Path $label))
        }
        $next=$Offset+$page.rows.Count
        if($next -lt $page.total){
            $more=[Windows.Controls.TreeViewItem]::new()
            $more.Header='Carregar mais...';$more.Tag=[pscustomobject]@{kind='More';parent=$Parent;offset=$next}
            [void]$Parent.Items.Add($more)
        }
    }
    $controls.Folders.Add_SelectedItemChanged({
        try{
            $node=$controls.Folders.SelectedItem
            if($null -eq $node -or $null -eq $node.Tag){return}
            if($node.Tag.kind -ceq 'More'){
                $parent=$node.Tag.parent;$offset=$node.Tag.offset
                Add-BcTreeFolderPage $parent $offset
                $parent.Items.Remove($node);return
            }
            if($node.Tag.kind -ceq 'Folder'){
                $state.directory=$node.Tag.directory;$state.offset=0;$controls.FolderMode.IsChecked=$true;Update-BcViewerList
            }
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.FolderMode.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.BrowseRoot.Add_Click({try{$state.directory='';$state.offset=0;$controls.FolderMode.IsChecked=$true;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.BrowseUp.Add_Click({try{$index=$state.directory.LastIndexOf([char]92);$state.directory=if($index -ge 0){$state.directory.Substring(0,$index)}else{''};$state.offset=0;$controls.FolderMode.IsChecked=$true;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Files.Add_MouseDoubleClick({
        try{
            $row=$controls.Files.SelectedItem
            if($null -ne $row -and $row.HasDirectory){
                $state.directory=$row.Path;$state.offset=0;$controls.FolderMode.IsChecked=$true;Update-BcViewerList
            }
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Export.Add_Click({
        if($diagnosticOnly){return}
        # Explicit destination and warning; never automatic or inside a source.
        try{
            $filter=$state.appliedFilter.Clone()
            $scope=Get-BcExportFilterSummary $filter $state.total
            $selection=Show-BcDirectorySelection -Mode Export -ExportSummary $scope -RootA $Session.initial.rootA -RootB $Session.initial.rootB -Owner $window -PreviousSelection $(if($state.lastExportDirectory){@{Directory=$state.lastExportDirectory}})
            if($null -eq $selection){return}
            $dest=$selection.Directory
            $controls.Export.IsEnabled=$false
            $worker=Start-BcExportWorker -Session $Session -Directory $dest -Filter $filter @ExportLimits
            $result=Show-BcWorkerProgress -Worker $worker -Title 'Exportação em execução' -InitialMessage 'Preparando pacote...' -Owner $window
            if($result.status -ceq 'ExportedExperimental'){$controls.Status.Text='ZIP exportado: '+$result.path+' | Sessão: '+$Session.id+' | SHA-256: '+$result.sha256;$state.lastExportDirectory=[IO.Path]::GetDirectoryName($result.path);$controls.OpenExport.IsEnabled=$true}
            else{$controls.Status.Text='Exportação não concluída: '+(Get-BcPresentationLabel $result.status)+' | '+$result.diagnostic}
        }catch{$controls.Status.Text=$_.Exception.Message}
        finally{$controls.Export.IsEnabled=$true}
    })
    $controls.OpenExport.Add_Click({
        if($diagnosticOnly -or -not $state.lastExportDirectory){return}
        try{
            $dest=Resolve-BcSelectedFolder $state.lastExportDirectory 'Pasta exportada'
            $check=[CentralBC.Comparator.DestinationPolicy]::Observe($Session.initial.rootA,$Session.initial.rootB,$dest)
            if($check.Status -cne 'ObservedDisjoint'){throw 'Destino não está mais validado.'}
            $info=[Diagnostics.ProcessStartInfo]::new();$info.FileName=$dest;$info.UseShellExecute=$true
            $opened=[Diagnostics.Process]::Start($info);if($opened){$opened.Dispose()}
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.DiffFind.Add_Click({
        try{
            $section=$controls.Sections.SelectedItem
            if($null -eq $section -or [string]::IsNullOrEmpty($controls.DiffQuery.Text)){return}
            $index=Find-BcDiffLine -Rows @($section.rows) -Query $controls.DiffQuery.Text -After $state.changeIndex
            if($index -lt 0){$controls.Status.Text='Nenhuma ocorrência posterior nesta seção.';return}
            Move-BcViewerToOriginal $index
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.DiffQuery.Add_TextChanged({$state.changeIndex=-1})
    $controls.FoldContext.Add_Click({try{$state.diffOffset=0;Update-BcViewerDiff}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.CopyLine.Add_Click({
        if($diagnosticOnly){return}
        try{
            $active=if($controls.Mode.SelectedIndex -eq 1){$controls.Unified}else{$controls.Split}
            $literal=if($controls.Mode.SelectedIndex -eq 1){
                if($null -eq $active.SelectedItem){throw 'Selecione uma linha de evidência.'}
                Get-BcCapturedLineForCopy $active.SelectedItem
            }else{
                if(-not $active.CurrentCell.IsValid -or $active.SelectedCells.Count -ne 1){throw 'Selecione uma célula A ou B.'}
                $side=if($active.CurrentColumn.DisplayIndex -lt 3){'A'}else{'B'}
                Get-BcSplitCapturedLineForCopy $active.CurrentCell.Item -Side $side
            }
            if($literal.Length -eq 0){throw 'Linha sem conteúdo copiável.'}
            [Windows.Clipboard]::SetText($literal,[Windows.TextDataFormat]::UnicodeText)
            $controls.Status.Text='Linha capturada copiada. O aplicativo de destino pode normalizar terminadores.'
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.ChangePrev.Add_Click({
        try{$section=$controls.Sections.SelectedItem;if($section){
            $index=if($controls.Mode.SelectedIndex -eq 0){Get-BcProjectedDifference -Rows @($section.rows) -Index (Get-BcActiveDiffIndex $section) -OriginalIndex $state.changeIndex -Previous}else{Get-BcNextDifference -Rows @($section.rows) -Index $state.changeIndex -Previous}
            if($index -ge 0){Move-BcViewerToOriginal $index}
        }}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.ChangeNext.Add_Click({
        try{$section=$controls.Sections.SelectedItem;if($section){
            $index=if($controls.Mode.SelectedIndex -eq 0){Get-BcProjectedDifference -Rows @($section.rows) -Index (Get-BcActiveDiffIndex $section) -OriginalIndex $state.changeIndex}else{Get-BcNextDifference -Rows @($section.rows) -Index $state.changeIndex}
            if($index -ge 0){Move-BcViewerToOriginal $index}
        }}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Query.Add_TextChanged({Update-BcFilterInfo})
    $controls.Query.Add_KeyDown({param($sender,$e) if($e.Key -eq [Windows.Input.Key]::Enter){try{$state.offset=0;Update-BcViewerList;$e.Handled=$true}catch{$controls.Status.Text=$_.Exception.Message}}})
    $controls.IncompleteOnly.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Apply.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    foreach($selector in @($controls.Category,$controls.ContentKind,$controls.PackageFilter,$controls.SearchField,$controls.SearchMode)){
        $selector.Add_SelectionChanged({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    }
    $controls.CaseSensitive.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.ClearFilters.Add_Click({
        try{
            $state.resettingFilters=$true
            try{
                $controls.Category.SelectedIndex=0;$controls.ContentKind.SelectedIndex=0;$controls.PackageFilter.SelectedIndex=0
                $controls.SearchField.SelectedIndex=0;$controls.SearchMode.SelectedIndex=0;$controls.Query.Clear()
                $controls.CaseSensitive.IsChecked=$false;$controls.IncompleteOnly.IsChecked=$false
            }finally{$state.resettingFilters=$false}
            $state.offset=0;Update-BcViewerList
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.ExportList.Add_Click({
        if($state.exportListBusy){return}
        $wasEnabled=$controls.GlobalFilters.IsEnabled
        try{
            $filter=$state.appliedFilter.Clone()
            $scope=(Get-BcExportFilterSummary $filter $state.total)+' TXT: somente registros completos das condições Arquivos diferentes/Somente A/Somente B; demais itens não são incluídos.'
            $selection=if($EngineeringExportSelection){& $EngineeringExportSelection $scope}else{Show-BcDirectorySelection -Mode Export -ExportFormat TXT -ExportSummary $scope -RootA $Session.initial.rootA -RootB $Session.initial.rootB -Owner $window}
            if($null -eq $selection){return}
            $state.exportListBusy=$true;$controls.GlobalFilters.IsEnabled=$false
            $worker=Start-BcListExportWorker -Session $Session -Directory $selection.Directory -Filter $filter
            $owner=if($window.IsVisible){$window}else{$null}
            $result=Show-BcWorkerProgress -Worker $worker -Title 'Exportação TXT em execução' -InitialMessage 'Preparando lista filtrada...' -Owner $owner
            if($result.status -ceq 'ListExported'){$controls.Status.Text='TXT exportado: '+$result.path+' | Arquivos: '+$result.records}
            else{$controls.Status.Text='Exportação TXT não concluída: '+(Get-BcPresentationLabel $result.status)+' | '+$result.diagnostic}
        }catch{$controls.Status.Text='Falha na exportação TXT: '+$_.Exception.Message}
        finally{
            $state.exportListBusy=$false;$controls.GlobalFilters.IsEnabled=$wasEnabled
            Update-BcFilterInfo
            if($window.IsVisible){[void]$controls.Apply.Focus()}
        }
    })
    $controls.Previous.Add_Click({try{$state.offset=[Math]::Max(0,$state.offset-$state.limit);Update-BcViewerList -UseAppliedFilter}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Next.Add_Click({try{if(($state.offset+$state.limit) -lt $state.total){$state.offset+=$state.limit;Update-BcViewerList -UseAppliedFilter}}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Files.Add_SelectionChanged({
        try{
            $row=$controls.Files.SelectedItem
            $state.reviewRecordId=if($null -ne $row){[int]$row.Id}else{0}
            $state.reviewableCount=0;$state.memberPendingCount=0;$state.memberWithoutText=0
            $controls.WorkbookSource.ItemsSource=$null;$controls.WorkbookQuery.Clear();$controls.WorkbookCondition.SelectedIndex=0;$controls.WorkbookTab.Visibility='Collapsed';$state.package=$null;$state.uuidOffset=0;$controls.UuidTab.Visibility='Collapsed';Update-BcUuidPage
            $state.diffOffset=0;$state.noTextDiffMessage='Selecione um arquivo para consultar a evidência.';$controls.Sections.ItemsSource=$null;$controls.Raw.Text='';$controls.Selected.Text='';$controls.Overview.Text='';$state.memberEntries=@();$controls.MemberQuery.Clear();$controls.MemberCondition.SelectedIndex=0;Apply-BcMemberFilter;$controls.MembersTab.Visibility='Collapsed';$controls.StructureTab.Visibility='Collapsed';$controls.Structure.Text=''
            if($null -ne $row){
                $view=Get-BcPresentationDetail $Session $row.Id
                $controls.Selected.Text=$row.Path;$controls.Raw.Text=$view.json
                $controls.Overview.Text=$view.overview.summary
                $state.noTextDiffMessage=$view.noTextDiffMessage
                $books=@(Get-BcWorkbookSections $view.detail)
                if($books.Count){$controls.WorkbookTab.Visibility='Visible';$controls.WorkbookSource.ItemsSource=$books;$controls.WorkbookSource.SelectedIndex=0}
                $state.package=$view.detail.package
                if($state.package.definitionA.inventory -or $state.package.definitionB.inventory){$controls.UuidTab.Visibility='Visible';Update-BcUuidPage}
                if($null -ne $view.detail.xmlStructure -or $null -ne $view.detail.package.xmlStructure -or $null -ne $view.detail.package.definitionA.inventory -or $null -ne $view.detail.package.definitionB.inventory){$controls.Structure.Text=Format-BcXmlEvidence $view.detail;$controls.StructureTab.Visibility='Visible'}
                $state.memberEntries=@($view.overview.entries);Apply-BcMemberFilter
                if($null -ne $view.detail.package){$controls.MembersTab.Visibility='Visible'}
                Initialize-BcReviewSections $view
                $firstWithRows=-1
                for($i=0;$i -lt $view.diffSections.Count;$i++){if(@($view.diffSections[$i].rows|Where-Object {$null -ne $_}).Count -gt 0){$firstWithRows=$i;break}}
                if($firstWithRows -ge 0){$controls.Sections.SelectedIndex=$firstWithRows;$controls.EvidenceTabs.SelectedIndex=0}
                elseif($books.Count){$controls.EvidenceTabs.SelectedItem=$controls.WorkbookTab}
                else{$controls.EvidenceTabs.SelectedItem=$controls.OverviewTab}
            }
            Update-BcViewerDiff;Update-BcReviewNotice
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Members.Add_SelectionChanged({
        try{
            $entry=$controls.Members.SelectedItem;$controls.MemberEvidence.Text=''
            if($null -ne $entry){$controls.MemberEvidence.Text=Format-BcEntryEvidence $entry}
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Sections.Add_SelectionChanged({if($state.reviewRefresh){return};try{$state.diffOffset=0;$state.changeIndex=-1;$state.contextIndex=$null;$state.splitFolded=$null;$state.splitFull=$null;Update-BcViewerDiff;Update-BcReviewNotice}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.DiffPrev.Add_Click({try{$state.diffOffset=[Math]::Max(0,$state.diffOffset-$state.limit);Update-BcViewerDiff}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.DiffNext.Add_Click({try{if(($state.diffOffset+$state.limit) -lt $state.diffTotal){$state.diffOffset+=$state.limit;Update-BcViewerDiff}}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Mode.Add_SelectionChanged({
        if($controls.Mode.SelectedIndex -eq 1){$controls.Split.Visibility='Collapsed';$controls.Unified.Visibility='Visible'}
        else{$controls.Split.Visibility='Visible';$controls.Unified.Visibility='Collapsed'}
        try{if($state.changeIndex -ge 0){Move-BcViewerToOriginal $state.changeIndex}else{$state.diffOffset=0;Update-BcViewerDiff}}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $rootNode=New-BcTreeFolder '' 'Raiz'
    [void]$controls.Folders.Items.Add($rootNode)
    $rootNode.IsExpanded=$true
    Update-BcViewerList
    if($null -ne $EngineeringInteractionTest){
        try{& $EngineeringInteractionTest $window $controls $state}
        finally{$window.Close()}
    }else{[void]$window.ShowDialog()}
}
