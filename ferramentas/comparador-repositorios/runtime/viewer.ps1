# Native WPF candidate. Sealed evidence; only explicit raster previews may reread hash-verified local sources.
. (Join-Path $PSScriptRoot 'presentation.ps1')
. (Join-Path $PSScriptRoot 'svg-preview.ps1')
. (Join-Path $PSScriptRoot 'bundle-export.ps1')
. (Join-Path $PSScriptRoot 'comparison-worker.ps1')
. (Join-Path $PSScriptRoot 'worker-progress.ps1')
. (Join-Path $PSScriptRoot 'directory-selection.ps1')
function Show-BcComparisonViewer {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session,[scriptblock]$EngineeringInteractionTest,[scriptblock]$EngineeringExportSelection,[scriptblock]$EngineeringClipboard,[hashtable]$ExportLimits=@{MaxUncompressedBytes=[long]1073741824;MaxEntries=100000})
    if(($EngineeringExportSelection -or $EngineeringClipboard) -and -not $EngineeringInteractionTest){throw 'Engineering overrides are restricted to interaction tests.'}
    Assert-BcReadablePresentationSession $Session
    $diagnosticOnly=$Session.status -ceq 'Partial'
    if([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'WPF requires an STA host.'}
    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
    $xaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Central BC - Comparador experimental" Width="1200" Height="780" MinWidth="800" MinHeight="540" WindowState="Maximized" Background="#ffffff" Foreground="#1f2328" FontFamily="Segoe UI" FontSize="13">
 <Window.Resources>
  <ContextMenu x:Key="FilePathMenu"><MenuItem Header="Copiar caminho absoluto — A" IsEnabled="False"/><MenuItem Header="Copiar caminho absoluto — B" IsEnabled="False"/><MenuItem Header="Copiar caminhos absolutos — A e B" IsEnabled="False"/><Separator/><MenuItem Header="Copiar caminho relativo da listagem" IsEnabled="False"/></ContextMenu>
  <ItemsPanelTemplate x:Key="DiffSegmentsPanel"><StackPanel Orientation="Horizontal"/></ItemsPanelTemplate>
  <ItemsPanelTemplate x:Key="DiffWrappedPanel"><WrapPanel Orientation="Horizontal"/></ItemsPanelTemplate>
  <Style x:Key="DiffSegmentsStyle" TargetType="ItemsControl">
   <Setter Property="ItemsPanel" Value="{StaticResource DiffSegmentsPanel}"/>
   <Style.Triggers><DataTrigger Binding="{Binding Tag,RelativeSource={RelativeSource AncestorType={x:Type DataGrid}}}" Value="Wrap"><Setter Property="ItemsPanel" Value="{StaticResource DiffWrappedPanel}"/><Setter Property="MaxWidth" Value="{Binding ActualWidth,RelativeSource={RelativeSource AncestorType={x:Type DataGridCell}}}"/></DataTrigger></Style.Triggers>
  </Style>
  <DataTemplate x:Key="DiffSegmentTemplate"><TextBlock Text="{Binding text}" FontFamily="Consolas"><TextBlock.Style><Style TargetType="TextBlock"><Style.Triggers><DataTrigger Binding="{Binding Tag,RelativeSource={RelativeSource AncestorType={x:Type DataGrid}}}" Value="Wrap"><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="MaxWidth" Value="{Binding ActualWidth,RelativeSource={RelativeSource AncestorType={x:Type DataGridCell}}}"/></DataTrigger><DataTrigger Binding="{Binding tone}" Value="Remove"><Setter Property="Background" Value="#ffb6b6"/></DataTrigger><DataTrigger Binding="{Binding tone}" Value="Add"><Setter Property="Background" Value="#aceebb"/></DataTrigger><DataTrigger Binding="{Binding filterHit}" Value="True"><Setter Property="TextDecorations" Value="Underline"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="Background" Value="#67E8F9"/><Setter Property="Foreground" Value="#000000"/></DataTrigger></Style.Triggers></Style></TextBlock.Style></TextBlock></DataTemplate>
  <DataTemplate x:Key="WorkbookFormulaSegmentTemplate"><TextBlock Text="{Binding text}" FontFamily="Consolas" TextWrapping="Wrap" MaxWidth="{Binding ActualWidth,RelativeSource={RelativeSource AncestorType={x:Type DataGridCell}}}"><TextBlock.Style><Style TargetType="TextBlock"><Style.Triggers><DataTrigger Binding="{Binding tone}" Value="Remove"><Setter Property="Background" Value="#ffb6b6"/><Setter Property="Foreground" Value="#24292f"/></DataTrigger><DataTrigger Binding="{Binding tone}" Value="Add"><Setter Property="Background" Value="#aceebb"/><Setter Property="Foreground" Value="#24292f"/></DataTrigger></Style.Triggers></Style></TextBlock.Style></TextBlock></DataTemplate>
  <Style TargetType="Button"><Setter Property="Padding" Value="10,5"/><Setter Property="Margin" Value="4"/><Setter Property="Background" Value="#f6f8fa"/><Setter Property="BorderBrush" Value="#d0d7de"/></Style>
  <Style TargetType="DataGrid"><Setter Property="AutoGenerateColumns" Value="False"/><Setter Property="IsReadOnly" Value="True"/><Setter Property="CanUserAddRows" Value="False"/><Setter Property="CanUserDeleteRows" Value="False"/><Setter Property="CanUserSortColumns" Value="False"/><Setter Property="EnableRowVirtualization" Value="True"/><Setter Property="EnableColumnVirtualization" Value="True"/><Setter Property="ScrollViewer.HorizontalScrollBarVisibility" Value="Auto"/><Setter Property="ScrollViewer.VerticalScrollBarVisibility" Value="Auto"/><Setter Property="ScrollViewer.CanContentScroll" Value="True"/><Setter Property="GridLinesVisibility" Value="Horizontal"/><Setter Property="HeadersVisibility" Value="Column"/></Style>
 </Window.Resources>
 <DockPanel Margin="16">
  <StackPanel DockPanel.Dock="Top">
   <DockPanel LastChildFill="True"><StackPanel DockPanel.Dock="Right" Orientation="Horizontal"><Button Name="ToggleSidebar" Content="Recolher arquivos" ToolTip="Ocultar ou restaurar a navegação"/><Button Name="ToggleFocus" Content="Expandir visualização" ToolTip="F11: alternar modo foco; Esc: restaurar"/></StackPanel><TextBlock FontSize="20" FontWeight="SemiBold" Text="Comparador de Repositórios" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/></DockPanel>
   <StackPanel Name="HeaderDetails"><Expander Header="Ambientes e sessão" IsExpanded="False"><TextBlock Name="Roots" TextWrapping="Wrap" Margin="0,4"/></Expander><TextBlock Name="Summary" TextWrapping="Wrap"/></StackPanel>
   <TextBlock Name="SessionNotice" Text="Experimental - evidência da sessão; prévias locais verificam o SHA-256." Foreground="#57606a" Margin="0,4"/>
   <StackPanel Name="FilterBar"><TextBlock Name="FilterInfo" Margin="0,2" Foreground="#57606a" TextWrapping="Wrap" AutomationProperties.Name="Situação dos filtros aplicados"/>
   <WrapPanel Name="GlobalFilters" Margin="0,4"><StackPanel Orientation="Horizontal"><TextBlock Text="Condição" VerticalAlignment="Center"/><ComboBox Name="Category" DisplayMemberPath="Label" SelectedValuePath="Key" AutomationProperties.Name="Condição dos arquivos" Width="300" ToolTip="Todas as divergências e pendências: inclui arquivos diferentes, exclusivos A/B, conflito de tipo e inconclusivos; exclui iguais e diretórios comuns. Arquivos diferentes: somente pares A/B com diferença binária comprovada." Margin="6,0"/></StackPanel><StackPanel Orientation="Horizontal"><TextBlock Text="Tipo" VerticalAlignment="Center"/><ComboBox Name="ContentKind" DisplayMemberPath="Label" SelectedValuePath="Key" AutomationProperties.Name="Tipo de conteúdo" Width="200" Margin="6,0"/></StackPanel><StackPanel Orientation="Horizontal"><TextBlock Text="ZIP" VerticalAlignment="Center"/><ComboBox Name="PackageFilter" DisplayMemberPath="Label" SelectedValuePath="Key" Width="165" Margin="6,0"/></StackPanel><StackPanel Orientation="Horizontal"><TextBlock Text="Revisão" VerticalAlignment="Center"/><ComboBox Name="ReviewFilter" DisplayMemberPath="Label" SelectedValuePath="Key" AutomationProperties.Name="Prioridade de revisão" Width="220" Margin="6,0"/></StackPanel><StackPanel Name="InvestigationFilterPanel" Orientation="Horizontal" Visibility="Collapsed"><TextBlock Text="Investigação" VerticalAlignment="Center"/><ComboBox Name="InvestigationFilter" DisplayMemberPath="Label" SelectedValuePath="Key" Width="190" Margin="6,0" AutomationProperties.Name="Correspondência de investigação" ToolTip="Filtra somente a evidência já capturada. Para alterar os critérios executados, inicie nova varredura."/></StackPanel><StackPanel Orientation="Horizontal"><TextBlock Text="Pesquisar" VerticalAlignment="Center"/><ComboBox Name="SearchField" Width="125" Margin="4,0"/><ComboBox Name="SearchMode" Width="115" Margin="4,0"/></StackPanel><StackPanel Orientation="Horizontal"><TextBox Name="Query" AutomationProperties.Name="Pesquisar arquivo" Width="200" Margin="6,0"/><Button Name="Apply" Content="Filtrar"/></StackPanel><StackPanel Orientation="Horizontal"><CheckBox Name="CaseSensitive" Content="Distinguir caixa" VerticalAlignment="Center" Margin="4,0"/><CheckBox Name="IncompleteOnly" Content="Somente análises incompletas" VerticalAlignment="Center" Margin="6,0"/><Button Name="ClearFilters" Content="Limpar filtros"/><Button Name="IncompleteDiagnostics" Content="Diagnóstico de incompletudes" IsEnabled="False" ToolTip="Consolidar causas dos arquivos incompletos da sessão atual"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="Export" Content="Exportar ZIP"/><Button Name="ExportList" Content="Exportar lista TXT"/><Button Name="OpenExport" Content="Abrir pasta exportada" IsEnabled="False"/></StackPanel></WrapPanel></StackPanel>
  </StackPanel>
  <TextBlock Name="Status" DockPanel.Dock="Bottom" TextWrapping="Wrap" Margin="0,6" Foreground="#57606a"/>
  <Grid>
   <Grid.ColumnDefinitions><ColumnDefinition Name="FileColumn" Width="1*" MinWidth="200"/><ColumnDefinition Name="DividerColumn" Width="6"/><ColumnDefinition Name="EvidenceColumn" Width="3*" MinWidth="360"/></Grid.ColumnDefinitions>
   <DockPanel Name="NavigationPanel" Grid.Column="0">
    <StackPanel DockPanel.Dock="Top"><WrapPanel><Button Name="BrowseRoot" Content="Raiz"/><Button Name="BrowseUp" Content="Subir"/><TextBlock Name="Directory" VerticalAlignment="Center" TextWrapping="Wrap"/></WrapPanel><CheckBox Name="FolderMode" Content="Navegar por diretório" Margin="4"/><TreeView Name="Folders" AutomationProperties.Name="Árvore de diretórios" Height="165" Margin="0,4" VirtualizingStackPanel.IsVirtualizing="True" VirtualizingStackPanel.VirtualizationMode="Recycling"/></StackPanel><WrapPanel DockPanel.Dock="Bottom"><Button Name="Previous" Content="Anterior"/><Button Name="Next" Content="Próxima"/><TextBlock Name="PageInfo" VerticalAlignment="Center"/></WrapPanel>
    <DataGrid Name="Files" SelectionMode="Single" AutomationProperties.Name="Arquivos comparados"><DataGrid.RowStyle><Style TargetType="DataGridRow"><Setter Property="ContextMenu" Value="{StaticResource FilePathMenu}"/><Setter Property="Foreground" Value="#1f2328"/><Style.Triggers><DataTrigger Binding="{Binding Category}" Value="Equal"><Setter Property="Background" Value="#f0faf2"/></DataTrigger><DataTrigger Binding="{Binding Category}" Value="Different"><Setter Property="Background" Value="#fff8df"/></DataTrigger><DataTrigger Binding="{Binding Category}" Value="OnlyA"><Setter Property="Background" Value="#fff0ee"/></DataTrigger><DataTrigger Binding="{Binding Category}" Value="OnlyB"><Setter Property="Background" Value="#edf6ff"/></DataTrigger><DataTrigger Binding="{Binding Category}" Value="Inconclusive"><Setter Property="Background" Value="#f0f2f4"/></DataTrigger><DataTrigger Binding="{Binding PackageCondition}" Value="PackagingOnly"><Setter Property="Background" Value="#f8f0ff"/></DataTrigger><Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#0969da"/><Setter Property="Foreground" Value="White"/></Trigger></Style.Triggers></Style></DataGrid.RowStyle><DataGrid.Columns><DataGridTextColumn Header="Caminho" Binding="{Binding Path}" Width="*" MinWidth="100"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Setter Property="ToolTip"><Setter.Value><ToolTip MaxWidth="720"><TextBlock Text="{Binding PlacementTarget.DataContext.Path,RelativeSource={RelativeSource AncestorType={x:Type ToolTip}}}" TextWrapping="Wrap"/></ToolTip></Setter.Value></Setter><Setter Property="ToolTipService.ShowDuration" Value="30000"/></Style></DataGridTextColumn.CellStyle></DataGridTextColumn><DataGridTextColumn Header="Condição binária" Binding="{Binding CategoryLabel}" Width="155"/><DataGridTextColumn Header="Conteúdo ZIP" Binding="{Binding PackageConditionLabel}" Width="155"/><DataGridTextColumn Header="Prioridade de revisão" Binding="{Binding ReviewPriorityLabel}" Width="205"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Style.Triggers><DataTrigger Binding="{Binding ReviewPriority}" Value="ReviewHigh"><Setter Property="Background" Value="#ffebe9"/><Setter Property="Foreground" Value="#82071e"/><Setter Property="FontWeight" Value="SemiBold"/></DataTrigger><DataTrigger Binding="{Binding ReviewPriority}" Value="ReviewIdeal"><Setter Property="Background" Value="#fff8df"/><Setter Property="Foreground" Value="#633c01"/><Setter Property="FontWeight" Value="SemiBold"/></DataTrigger><DataTrigger Binding="{Binding ReviewPriority}" Value="ReviewPoint"><Setter Property="Background" Value="#ddf4ff"/><Setter Property="Foreground" Value="#0550ae"/></DataTrigger><DataTrigger Binding="{Binding ReviewPriority}" Value="ReviewUndetermined"><Setter Property="Background" Value="#eaeef2"/><Setter Property="Foreground" Value="#424a53"/></DataTrigger><DataTrigger Binding="{Binding IsSelected,RelativeSource={RelativeSource AncestorType={x:Type DataGridRow}}}" Value="True"><Setter Property="Background" Value="#0969da"/><Setter Property="Foreground" Value="White"/></DataTrigger></Style.Triggers></Style></DataGridTextColumn.CellStyle></DataGridTextColumn><DataGridTextColumn Header="Tipo" Binding="{Binding ContentKindLabel}" Width="145"/><DataGridTextColumn Header="Investigação" Binding="{Binding ScanInvestigationLabel}" Width="165" Visibility="Collapsed"/><DataGridTextColumn Header="Correspondências" Binding="{Binding CorrespondenceLabel}" Width="250" Visibility="Collapsed"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Setter Property="ToolTip" Value="{Binding CorrespondenceLabel}"/><Style.Triggers><DataTrigger Binding="{Binding ScanInvestigation}" Value="Match"><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="#825000"/></DataTrigger><Trigger Property="IsSelected" Value="True"><Setter Property="Foreground" Value="White"/></Trigger></Style.Triggers></Style></DataGridTextColumn.CellStyle></DataGridTextColumn><DataGridCheckBoxColumn Header="Incompleto" Binding="{Binding Incomplete,Mode=OneWay}" Width="85"/><DataGridTextColumn Header="Bytes A" Binding="{Binding SizeA}" Width="80"/><DataGridTextColumn Header="Bytes B" Binding="{Binding SizeB}" Width="80"/></DataGrid.Columns></DataGrid>
   </DockPanel>
   <GridSplitter Name="PanelDivider" Grid.Column="1" HorizontalAlignment="Stretch" ResizeDirection="Columns" ResizeBehavior="PreviousAndNext" Background="#d0d7de"/>
   <DockPanel Name="EvidencePanel" Grid.Column="2" Margin="8,0,0,0">
    <TextBlock Name="Selected" DockPanel.Dock="Top" FontWeight="SemiBold" TextWrapping="Wrap"/>
    <StackPanel DockPanel.Dock="Top" Margin="0,3"><Border Name="ReviewNotice" Visibility="Collapsed" Background="#fff8df" BorderBrush="#e8d59a" BorderThickness="1" CornerRadius="4" Padding="6" Margin="0,2"><TextBlock Name="ReviewInfo" TextWrapping="Wrap" Foreground="#59430a" AutomationProperties.Name="Cobertura e revisão humana das diferenças"/></Border><WrapPanel><StackPanel Orientation="Horizontal"><Button Name="SectionPrev" Content="← Seção" ToolTip="Seção de diff anterior" IsEnabled="False"/><TextBlock Name="SectionPosition" Text="0 de 0" VerticalAlignment="Center" Margin="4"/><Button Name="SectionNext" Content="Seção →" ToolTip="Próxima seção de diff" IsEnabled="False"/></StackPanel><Button Name="MarkReviewed" Content="Marcar como revisada" IsEnabled="False" ToolTip="Confirmação humana local e reversível; não altera a evidência nem o aceite"/></WrapPanel><WrapPanel><StackPanel Orientation="Horizontal"><TextBlock Text="Diferenças" VerticalAlignment="Center"/><ComboBox Name="Sections" AutomationProperties.Name="Seção de evidência" Width="220" Margin="4"><ComboBox.ItemTemplate><DataTemplate><TextBlock Text="{Binding reviewLabel}" ToolTip="{Binding label}" TextTrimming="CharacterEllipsis"/></DataTemplate></ComboBox.ItemTemplate></ComboBox></StackPanel><StackPanel Orientation="Horizontal"><ComboBox Name="Mode" AutomationProperties.Name="Modo de comparação" Width="115" Margin="4"/><Button Name="DiffPrev" Content="Anterior"/><Button Name="DiffNext" Content="Próxima"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="ChangePrev" Content="Alt. anterior" ToolTip="Alteração anterior"/><Button Name="ChangeNext" Content="Próx. alteração" ToolTip="Próxima alteração"/></StackPanel><StackPanel Orientation="Horizontal"><TextBox Name="DiffQuery" AutomationProperties.Name="Pesquisar texto na seção" Width="120" Margin="4" ToolTip="Pesquisar texto literal na seção atual"/><Button Name="DiffFind" Content="Localizar próxima"/><CheckBox Name="FilterHighlights" Content="Highlights do filtro" IsChecked="True" VerticalAlignment="Center" Margin="6" Visibility="Collapsed" ToolTip="Destaca ocorrências literais dos critérios positivos nos lados com correspondências. Consulte Correspondências para os registros confirmados."/></StackPanel><StackPanel Orientation="Horizontal"><CheckBox Name="FoldContext" Content="Recolher contexto" IsChecked="True" VerticalAlignment="Center" Margin="6"/><Button Name="CopyLine" Content="Copiar linha" ToolTip="Copia a linha capturada selecionada, incluindo terminador"/></StackPanel><StackPanel Orientation="Horizontal"><CheckBox Name="WrapLines" IsChecked="True" Content="Quebrar linhas" VerticalAlignment="Center" Margin="6" ToolTip="Quebra apenas visual, preserva a linha original"/><Button Name="ZoomOut" Content="−" ToolTip="Reduzir fonte"/><Button Name="ZoomReset" Content="100%" ToolTip="Restaurar fonte"/><Button Name="ZoomIn" Content="+" ToolTip="Ampliar fonte"/></StackPanel></WrapPanel><TextBlock Name="DiffInfo" TextWrapping="Wrap" Foreground="#57606a"/></StackPanel>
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
       <StackPanel DockPanel.Dock="Top"><TextBlock Name="WorkbookNotice" TextWrapping="Wrap" Margin="4"/><WrapPanel><StackPanel Orientation="Horizontal"><ComboBox Name="WorkbookSource" DisplayMemberPath="label" Width="165" Margin="4" AutomationProperties.Name="Arquivo Excel"/><ComboBox Name="WorkbookSheet" DisplayMemberPath="label" SelectedValuePath="key" Width="150" Margin="4" AutomationProperties.Name="Planilha"/></StackPanel><StackPanel Orientation="Horizontal"><ComboBox Name="WorkbookCategory" DisplayMemberPath="Label" SelectedValuePath="Key" Width="245" Margin="4" AutomationProperties.Name="Categoria de diferenças Excel"/><ComboBox Name="WorkbookCondition" DisplayMemberPath="Label" SelectedValuePath="Key" Width="120" Margin="4" AutomationProperties.Name="Condição da planilha"/><ComboBox Name="WorkbookSearchMode" DisplayMemberPath="Label" SelectedValuePath="Key" Width="115" Margin="4" AutomationProperties.Name="Modo de pesquisa Excel"/><TextBox Name="WorkbookQuery" Width="145" Margin="4" AutomationProperties.Name="Pesquisar célula ou conteúdo"/><Button Name="WorkbookApply" Content="Filtrar"/><Button Name="WorkbookCellEvidence" Content="Evidência da célula" IsEnabled="False" ToolTip="Exibe todas as diferenças técnicas da célula selecionada"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="WorkbookPrev" Content="Anterior"/><Button Name="WorkbookNext" Content="Próxima"/><TextBlock Name="WorkbookInfo" VerticalAlignment="Center"/></StackPanel></WrapPanel></StackPanel>
       <DataGrid Name="WorkbookRows" Tag="Wrap" AutomationProperties.Name="Diferenças de planilha" SelectionMode="Single"><DataGrid.RowStyle><Style TargetType="DataGridRow"><Style.Triggers><DataTrigger Binding="{Binding condition}" Value="Different"><Setter Property="Background" Value="#fff8df"/></DataTrigger><DataTrigger Binding="{Binding condition}" Value="OnlyA"><Setter Property="Background" Value="#fff0ee"/></DataTrigger><DataTrigger Binding="{Binding condition}" Value="OnlyB"><Setter Property="Background" Value="#edf6ff"/></DataTrigger><Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#0969da"/><Setter Property="Foreground" Value="White"/></Trigger></Style.Triggers></Style></DataGrid.RowStyle><DataGrid.Columns><DataGridTextColumn Header="Planilha" Binding="{Binding sheet}" Width="100"/><DataGridTextColumn Header="Célula / parte" Binding="{Binding cell}" Width="120"/><DataGridTextColumn Header="Propriedade" Binding="{Binding propertyLabel}" Width="160"/><DataGridTemplateColumn Header="Conteúdo A" ClipboardContentBinding="{Binding displayA}" Width="*"><DataGridTemplateColumn.CellTemplate><DataTemplate><StackPanel VerticalAlignment="Top"><ItemsControl ItemsSource="{Binding formulaSegmentsA}" Style="{StaticResource DiffSegmentsStyle}" ItemTemplate="{StaticResource WorkbookFormulaSegmentTemplate}"/><TextBlock Text="{Binding displayDetailA}" TextWrapping="Wrap"/></StackPanel></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn><DataGridTemplateColumn Header="Conteúdo B" ClipboardContentBinding="{Binding displayB}" Width="*"><DataGridTemplateColumn.CellTemplate><DataTemplate><StackPanel VerticalAlignment="Top"><ItemsControl ItemsSource="{Binding formulaSegmentsB}" Style="{StaticResource DiffSegmentsStyle}" ItemTemplate="{StaticResource WorkbookFormulaSegmentTemplate}"/><TextBlock Text="{Binding displayDetailB}" TextWrapping="Wrap"/></StackPanel></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn><DataGridTextColumn Header="Condição" Binding="{Binding conditionLabel}" Width="90"/></DataGrid.Columns></DataGrid>
      </DockPanel></TabItem>
      <TabItem Name="ImageTab" Header="Imagem" Visibility="Collapsed"><DockPanel><StackPanel DockPanel.Dock="Top"><ComboBox Name="ImageSource" DisplayMemberPath="label" AutomationProperties.Name="Imagem capturada" Margin="8,4"/><TextBlock Name="ImageNotice" TextWrapping="Wrap" Margin="8" Foreground="#57606a"/></StackPanel><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><DockPanel Margin="6"><TextBlock Name="ImageLabelA" DockPanel.Dock="Top" FontWeight="SemiBold" TextWrapping="Wrap"/><StackPanel DockPanel.Dock="Top" Margin="0,4,0,8"><TextBlock Name="ImagePropertiesA" TextWrapping="Wrap" Foreground="#57606a" ToolTipService.ShowDuration="30000"/><TextBlock Name="ImageWarningA" TextWrapping="Wrap" Foreground="#b42318" FontWeight="SemiBold" Visibility="Collapsed"/></StackPanel><Border ClipToBounds="True"><Image Name="ImageA" Stretch="Uniform" StretchDirection="DownOnly" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border></DockPanel><DockPanel Grid.Column="1" Margin="6"><TextBlock Name="ImageLabelB" DockPanel.Dock="Top" FontWeight="SemiBold" TextWrapping="Wrap"/><StackPanel DockPanel.Dock="Top" Margin="0,4,0,8"><TextBlock Name="ImagePropertiesB" TextWrapping="Wrap" Foreground="#57606a" ToolTipService.ShowDuration="30000"/><TextBlock Name="ImageWarningB" TextWrapping="Wrap" Foreground="#b42318" FontWeight="SemiBold" Visibility="Collapsed"/></StackPanel><Border ClipToBounds="True"><Image Name="ImageB" Stretch="Uniform" StretchDirection="DownOnly" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border></DockPanel></Grid></DockPanel></TabItem>
      <TabItem Name="ConfirmedMatchesTab" Header="Correspondências" Visibility="Collapsed"><DockPanel><TextBlock Name="ConfirmedMatchesNotice" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="8" Foreground="#57606a"/><StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="8,0,8,4"><Button Name="MatchesPrev" Content="Anterior" IsEnabled="False"/><Button Name="MatchesNext" Content="Próxima" IsEnabled="False" Margin="6,0,0,0"/><TextBlock Name="MatchesPage" Margin="8,0,0,0" VerticalAlignment="Center"/></StackPanel><DataGrid Name="ConfirmedMatches" AutomationProperties.Name="Campos confirmados pela investigação"><DataGrid.Columns><DataGridTextColumn Header="Lado" Binding="{Binding side}" Width="55"/><DataGridTextColumn Header="Documento" Binding="{Binding path}" Width="180"/><DataGridTextColumn Header="Registro / posição" Binding="{Binding record}" Width="115"/><DataGridTextColumn Header="Campo" Binding="{Binding field}" Width="175"/><DataGridTextColumn Header="Evidência" Binding="{Binding value}" Width="*"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Style.Triggers><DataTrigger Binding="{Binding highlight}" Value="True"><Setter Property="Background" Value="#67E8F9"/><Setter Property="Foreground" Value="#000000"/><Setter Property="FontWeight" Value="SemiBold"/></DataTrigger><Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#0969da"/><Setter Property="Foreground" Value="White"/></Trigger></Style.Triggers></Style></DataGridTextColumn.CellStyle></DataGridTextColumn></DataGrid.Columns></DataGrid></DockPanel></TabItem><TabItem Name="OverviewTab" Header="Resumo"><TextBox Name="Overview" AutomationProperties.Name="Resumo da evidência" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" AcceptsReturn="True"/></TabItem>
     <TabItem Name="MembersTab" Header="ZIP" Visibility="Collapsed"><DockPanel><WrapPanel DockPanel.Dock="Top" Margin="0,4"><StackPanel Orientation="Horizontal"><TextBox Name="MemberQuery" Width="190" Margin="4" AutomationProperties.Name="Pesquisar caminho interno ZIP"/><ComboBox Name="MemberCondition" DisplayMemberPath="Label" SelectedValuePath="Key" Width="120" Margin="4" AutomationProperties.Name="Condição do membro ZIP"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="MemberApply" Content="Filtrar"/><Button Name="MemberPrev" Content="Anterior"/><Button Name="MemberNext" Content="Próxima"/><TextBlock Name="MemberInfo" VerticalAlignment="Center"/></StackPanel></WrapPanel><Grid><Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="*"/></Grid.RowDefinitions>
       <DataGrid Name="Members" AutomationProperties.Name="Entradas do ZIP"><DataGrid.Columns><DataGridTextColumn Header="Entrada" Binding="{Binding path}" Width="*" MinWidth="100"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Setter Property="ToolTip"><Setter.Value><ToolTip MaxWidth="720"><TextBlock Text="{Binding PlacementTarget.DataContext.path,RelativeSource={RelativeSource AncestorType={x:Type ToolTip}}}" TextWrapping="Wrap"/></ToolTip></Setter.Value></Setter><Setter Property="ToolTipService.ShowDuration" Value="30000"/></Style></DataGridTextColumn.CellStyle></DataGridTextColumn><DataGridTextColumn Header="Papel" Binding="{Binding roleLabel}" Width="110"/><DataGridTextColumn Header="Condição" Binding="{Binding conditionLabel}" Width="100"/><DataGridTextColumn Header="Bytes A" Binding="{Binding sizeA}" Width="75"/><DataGridTextColumn Header="Bytes B" Binding="{Binding sizeB}" Width="75"/></DataGrid.Columns></DataGrid>
       <TextBox Name="MemberEvidence" Grid.Row="1" AutomationProperties.Name="Evidência da entrada ZIP" IsReadOnly="True" FontFamily="Consolas" TextWrapping="NoWrap" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" AcceptsReturn="True"/></Grid></DockPanel></TabItem>
     <TabItem Name="StructureTab" Header="Estrutura XML" Visibility="Collapsed"><TextBox Name="Structure" AutomationProperties.Name="Estrutura XML e comentários" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" AcceptsReturn="True"/></TabItem><TabItem Name="UuidTab" Header="UUID" Visibility="Collapsed"><DockPanel>
       <WrapPanel DockPanel.Dock="Top" Margin="0,4"><StackPanel Orientation="Horizontal"><TextBlock Text="Valor, campo ou posição" VerticalAlignment="Center"/><TextBox Name="UuidQuery" Width="175" Margin="4" AutomationProperties.Name="Pesquisar UUID"/></StackPanel><StackPanel Orientation="Horizontal"><ComboBox Name="UuidSide" Width="85" DisplayMemberPath="Label" SelectedValuePath="Key" Margin="4" AutomationProperties.Name="Lado UUID"/><ComboBox Name="UuidResolution" Width="160" DisplayMemberPath="Label" SelectedValuePath="Key" Margin="4" AutomationProperties.Name="Resolução candidata"/></StackPanel><StackPanel Orientation="Horizontal"><Button Name="UuidApply" Content="Filtrar"/><Button Name="UuidPrev" Content="Anterior"/><Button Name="UuidNext" Content="Próxima"/><TextBlock Name="UuidInfo" VerticalAlignment="Center"/></StackPanel></WrapPanel>
       <TextBlock DockPanel.Dock="Top" Text="Ocorrências literais candidatas; não são erros nem pareamento de arquivos." TextWrapping="Wrap" Margin="4"/>
       <DataGrid Name="UuidRows" AutomationProperties.Name="Inventário de UUIDs" IsReadOnly="True" AutoGenerateColumns="False" EnableRowVirtualization="True"><DataGrid.Columns><DataGridTextColumn Header="Lado" Binding="{Binding side}" Width="48"/><DataGridTextColumn Header="Campo" Binding="{Binding name}" Width="110"/><DataGridTextColumn Header="Valor" Binding="{Binding value}" Width="*"/><DataGridTextColumn Header="Posição" Binding="{Binding position}" Width="125"/><DataGridTextColumn Header="Contexto" Binding="{Binding ownerPosition}" Width="125"/><DataGridTextColumn Header="Resolução" Binding="{Binding resolutionLabel}" Width="95"/><DataGridTextColumn Header="Declarações" Binding="{Binding declarationCount}" Width="85"/><DataGridTextColumn Header="Declaração única" Binding="{Binding uniqueDeclarationPosition}" Width="125"/></DataGrid.Columns></DataGrid>
     </DockPanel></TabItem><TabItem Name="RawTab" Header="Evidência JSON"><DockPanel><StackPanel DockPanel.Dock="Top" Margin="4"><WrapPanel><ComboBox Name="RawSource" DisplayMemberPath="label" Width="360" Margin="4" AutomationProperties.Name="Origem da evidência JSON"/><Button Name="RawPrev" Content="Anterior" IsEnabled="False"/><Button Name="RawNext" Content="Próxima" IsEnabled="False"/><TextBox Name="RawPage" Width="75" Margin="4" AutomationProperties.Name="Número da página JSON"/><Button Name="RawGo" Content="Ir à página" IsEnabled="False"/></WrapPanel><TextBlock Name="RawInfo" TextWrapping="Wrap" Margin="4"/></StackPanel><TextBox Name="Raw" AutomationProperties.Name="Evidência JSON integral" IsReadOnly="True" TextWrapping="NoWrap" FontFamily="Consolas" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" AcceptsReturn="True"/></DockPanel></TabItem>
    </TabControl>
   </DockPanel>
  </Grid>
 </DockPanel>
</Window>
'@
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($xaml))
    try{$window=[Windows.Markup.XamlReader]::Load($reader)}finally{$reader.Dispose()}
    $controls=@{}
    foreach($name in @('Roots','Summary','Category','ContentKind','Query','Apply','Status','Previous','Next','PageInfo','Files','Selected','Sections','Mode','DiffPrev','DiffNext','DiffInfo','Split','Unified','Raw','RawTab','RawSource','RawPrev','RawNext','RawPage','RawGo','RawInfo','Export','BrowseRoot','BrowseUp','Directory','FolderMode','ChangePrev','ChangeNext','Folders','Overview','Members','MemberEvidence','MembersTab','MemberQuery','MemberCondition','MemberApply','MemberPrev','MemberNext','MemberInfo','DiffQuery','DiffFind','FilterHighlights','FoldContext','CopyLine','IncompleteOnly','IncompleteDiagnostics','SessionNotice','StructureTab','Structure','EvidenceTabs','OverviewTab','ConfirmedMatchesTab','ConfirmedMatches','ConfirmedMatchesNotice','MatchesPrev','MatchesNext','MatchesPage','NoDiff','UuidTab','UuidQuery','UuidSide','UuidResolution','UuidApply','UuidPrev','UuidNext','UuidInfo','UuidRows','OpenExport','PackageFilter','ReviewFilter','InvestigationFilterPanel','InvestigationFilter','SearchField','SearchMode','CaseSensitive','ClearFilters','ExportList','WorkbookTab','WorkbookNotice','WorkbookSource','WorkbookSheet','WorkbookCategory','WorkbookCondition','WorkbookSearchMode','WorkbookQuery','WorkbookApply','WorkbookCellEvidence','WorkbookPrev','WorkbookNext','WorkbookInfo','WorkbookRows','ToggleSidebar','ToggleFocus','HeaderDetails','GlobalFilters','FileColumn','DividerColumn','EvidenceColumn','NavigationPanel','PanelDivider','EvidencePanel','WrapLines','ZoomOut','ZoomReset','ZoomIn','FilterBar','FilterInfo','ReviewNotice','ReviewInfo','SectionPrev','SectionNext','SectionPosition','MarkReviewed','ImageTab','ImageSource','ImageNotice','ImageLabelA','ImageLabelB','ImagePropertiesA','ImagePropertiesB','ImageWarningA','ImageWarningB','ImageA','ImageB')){
        $controls[$name]=$window.FindName($name)
        if($null -eq $controls[$name]){throw "Missing viewer control: $name"}
    }
    $controls.FilePathMenu=$window.FindResource('FilePathMenu')
    $state=[pscustomobject]@{offset=0;diffOffset=0;limit=100;total=0;diffTotal=0;directory='';changeIndex=-1;contextIndex=$null;splitFolded=$null;splitFull=$null;noTextDiffMessage='Selecione um arquivo para consultar a evidência.';package=$null;uuidOffset=0;uuidTotal=0;lastExportDirectory=$null;workbookOffset=0;workbookTotal=0;workbookQuery='';workbookSearchMode='Auto';workbookRefreshing=$false;appliedFilter=$null;memberEntries=@();memberOffset=0;memberTotal=0;memberQuery='';memberCondition='';sidebarHidden=$false;focusMode=$false;navigationWidth=[Windows.GridLength]::new(1,[Windows.GridUnitType]::Star);evidenceWidth=[Windows.GridLength]::new(3,[Windows.GridUnitType]::Star);evidenceFont=13.0;reviewRecordId=0;reviewed=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal);reviewRefresh=$false;loadingRecord=$false;selectedView=$null;matchesOffset=0;loadedDiffSection=$null;pagedDiffReady=$false;switchingDiffMode=$false;rawLoaded=$false;rawUpdating=$false;rawPageIndex=0;rawPageCount=0;structureLoaded=$false;uuidLoaded=$false;reviewableCount=0;memberPendingCount=0;memberWithoutText=0;exportListBusy=$false;resettingFilters=$false}
    $presentationMetrics=[pscustomobject]@{selections=0;selectionTotalMs=0.0;selectionMaxMs=0.0;storeReadMs=0.0;jsonParseMs=0.0;projectionMs=0.0;remainingUiMs=0.0;largestRawUtf16Chars=0;selectionAttempts=0;selectionFailures=0;lastSelectionFailurePhase='';lastSelectionFailureType='';lastSelectionRecordLogicalBytes=0L;lastSelectionProjectedBytes=0L;largestProjectedBytes=0L;rawTabReads=0;rawTabTotalMs=0.0;xmlTabLoads=0;xmlTabTotalMs=0.0;uuidTabLoads=0;uuidTabTotalMs=0.0;diffPagedReads=0;diffPagedTotalMs=0.0;diffPagedMaxMs=0.0}
    $controls.Roots.Text="A: $($Session.initial.rootA)"+[Environment]::NewLine+"B: $($Session.initial.rootB)"+[Environment]::NewLine+"Sessão: $($Session.id)"
    $controls.Summary.Text=(@($Session.counts.Keys|Sort-Object|ForEach-Object {"$(Get-BcFileConditionLabel $_): $($Session.counts[$_])"}) -join ' | ')
    if($Session.initial.scanScope){
        $controls.Roots.Text+=[Environment]::NewLine+('Escopo executado: '+$Session.initial.scanScope.summary)
        $controls.Summary.Text+=' | '+(Get-BcExecutedScanCoverageText $Session)
    }
    if($diagnosticOnly){
        $window.Title='Central BC - DIAGNÓSTICO PARCIAL - não homologado'
        $controls.SessionNotice.Text='DIAGNÓSTICO PARCIAL: evidências observadas, comparação incompleta; não substitui a sessão válida. Exportação ZIP e cópia de conteúdo desabilitadas; cópia de caminhos observados disponível. TXT somente de registros completos, marcado como diagnóstico.'
        $controls.SessionNotice.Foreground=[Windows.Media.Brushes]::DarkRed
        $controls.Export.IsEnabled=$false;$controls.CopyLine.IsEnabled=$false
        $controls.Summary.Text='Pares incompletos: '+$Session.incompleteCount+' | Contagens diagnósticas: '+$controls.Summary.Text
    }
    $controls.IncompleteDiagnostics.IsEnabled=$true
    if(-not $diagnosticOnly){$controls.IncompleteDiagnostics.Content='Execução e log técnico';$controls.IncompleteDiagnostics.ToolTip='Consultar métricas e exportar log técnico da sessão'}
    if($Session.final.timings){
        $duration=[TimeSpan]::FromMilliseconds([double]$Session.final.timings.totalMs)
        $controls.Summary.Text+=' | Tempo: '+([TimeSpan]::FromSeconds([Math]::Floor($duration.TotalSeconds))).ToString('c')
        $controls.Roots.Text+=[Environment]::NewLine+('Início UTC: {0} | Fim UTC: {1}' -f $Session.initial.startedUtc,$Session.final.finishedUtc)+[Environment]::NewLine+('Itens: {0} | Pares revalidados: {1} | Workers solicitados/iniciais/pico: {2}/{3}/{4} | Serialização: {5} | Armazenamento: {6}' -f $Session.observedCount,$Session.final.revalidatedPairs,$Session.initial.parameters.maxWorkers,$Session.initial.initialWorkerLimit,$Session.final.timings.peakActiveWorkers,$(if($Session.initial.serializationInWorker){'Workers'}else{'Coordinator'}),$Session.storageMode)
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
    Update-BcDiffColumnLayout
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
        $controls.MarkReviewed.IsEnabled=$null -ne $section -and $section.reviewable -and (-not $section.lazyKey -or $null -ne $section.rows -or ($state.pagedDiffReady -and (Test-BcViewerPagedDiff $section)))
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
            if($section.lazyKey){$reviewable=[bool]$section.indexedReviewable}
            elseif($section.status -cne 'LiteralPreview'){foreach($line in $section.rows){if($null -ne $line -and $line.Kind -cne 'Equal'){$reviewable=$true;break}}}
            $section|Add-Member -NotePropertyName reviewable -NotePropertyValue $reviewable -Force
            if($reviewable){$state.reviewableCount++;[void]$ids.Add([int]$section.id)}
            $prefix=if($section.status -ceq 'LiteralPreview'){'[Prévia sem diff] '}elseif(-not $reviewable){'[Sem diff] '}elseif($state.reviewed.Contains((Get-BcReviewKey $section))){'[Revisada] '}else{'[Pendente] '}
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
            if($section.lazyKey -and $null -eq $section.rows){
                if(-not $state.pagedDiffReady -or -not (Test-BcViewerPagedDiff $section)){return}
                if(-not $state.reviewed.Contains($key) -and (Find-BcDeferredDiffMatch $Session ([int]$state.reviewRecordId) $section -Change) -lt 0){throw 'Deferred member reviewability mismatch.'}
            }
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
    $controls.ReviewFilter.ItemsSource=@(New-BcViewerChoices @('ReviewRelevant','ReviewDisregarded','ReviewHigh','ReviewIdeal','ReviewPoint','ReviewRecommendedVersion','ReviewRecommendedEol','ReviewRecommendedVersionEol','ReviewUndetermined','NoReviewTrigger'))
    $controls.ReviewFilter.SelectedIndex=0
    if($Session.initial.scanScope.coverage -cne 'SelectedInvestigation' -and ($Session.initial.scanScope.effective.ReviewEol -ceq 'Disregard' -or $Session.initial.scanScope.effective.ReviewVersion -ceq 'Disregard')){$controls.ReviewFilter.SelectedValue='ReviewRelevant'}
    $controls.InvestigationFilter.ItemsSource=@(New-BcViewerChoices @('Match','NoMatch','Indeterminate','NotApplicable'))
    $controls.InvestigationFilter.SelectedIndex=0
    if($Session.initial.scanScope.coverage -ceq 'SelectedInvestigation'){
        $controls.InvestigationFilterPanel.Visibility='Visible'
        $controls.InvestigationFilter.SelectedValue='Match'
        foreach($column in $controls.Files.Columns){if($column.Header -ceq 'Investigação'){$column.Visibility='Visible'}}
    }
    if($Session.initial.scanScope.coverage -ceq 'SelectedInvestigation' -or $Session.initial.scanScope.effective.ReviewEol -ceq 'Disregard' -or $Session.initial.scanScope.effective.ReviewVersion -ceq 'Disregard'){
        foreach($column in $controls.Files.Columns){if($column.Header -ceq 'Correspondências'){$column.Visibility='Visible'}}
    }
    $controls.SearchField.ItemsSource=@('Caminho','Nome do arquivo');$controls.SearchField.SelectedIndex=0
    $controls.SearchMode.ItemsSource=@('Contém','Exatamente','Começa com','Termina com');$controls.SearchMode.SelectedIndex=0
    $controls.Mode.ItemsSource=@('Lado a lado','Unificado')
    $controls.Category.SelectedIndex=if($Session.initial.scanScope.coverage -ceq 'SelectedInvestigation'){0}else{$controls.Category.Items.Count-1};$controls.ContentKind.SelectedIndex=0;$controls.Mode.SelectedIndex=0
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
        $page=Get-BcUuidEvidencePage -Package $state.package -Query $controls.UuidQuery.Text -Side ([string]$controls.UuidSide.SelectedValue) -Resolution ([string]$controls.UuidResolution.SelectedValue) -Offset $state.uuidOffset -Limit 100 -Session $Session -Id ([int]$state.reviewRecordId)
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
    $controls.WorkbookSearchMode.ItemsSource=@([pscustomobject]@{Key='Auto';Label='Automático'},[pscustomobject]@{Key='Address';Label='Endereço exato'},[pscustomobject]@{Key='Text';Label='Texto'})
    $controls.WorkbookSearchMode.SelectedValue='Auto'
    function Update-BcWorkbookCategories([string]$Preferred){
        $source=$controls.WorkbookSource.SelectedItem
        if($null -eq $source){$controls.WorkbookCategory.ItemsSource=$null;return}
        $prior=$state.workbookRefreshing;$state.workbookRefreshing=$true
        try{
            $choices=@(Get-BcWorkbookCategoryChoices $source.evidence ([string]$controls.WorkbookSheet.SelectedValue))
            $controls.WorkbookCategory.ItemsSource=$choices
            if(-not $Preferred){$Preferred=if($source.evidence.contentStatus -ceq 'Observed'){'Content'}else{'All'}}
            $controls.WorkbookCategory.SelectedValue=$Preferred
            $controls.WorkbookNotice.ToolTip=$source.evidence.diagnostic
            if($source.evidence.contentStatus -cne 'Observed'){
                $controls.WorkbookNotice.Text='Projeção de conteúdo indisponível; evidência técnica preservada. '+$source.evidence.contentDiagnostic
            }else{
                $pending=@($choices|Where-Object {$_.Key -ceq 'Pending'})[0]
                $controls.WorkbookNotice.Text='Conteúdo e cache separados; sem recálculo. Pendências de interpretação: '+$pending.Count+'. Contadores da planilha selecionada (ou arquivo inteiro), antes da pesquisa/condição; conteúdo em células, técnica em campos.'
                if($source.evidence.exclusiveSide -cin @('A','B')){
                    $otherSide=if($source.evidence.exclusiveSide -ceq 'A'){'B'}else{'A'}
                    $controls.WorkbookNotice.Text=('Presente apenas em {0}; lado {1} ausente. ' -f $source.evidence.exclusiveSide,$otherSide)+$controls.WorkbookNotice.Text
                }
            }
        }finally{$state.workbookRefreshing=$prior}
    }
    function Update-BcWorkbookPage {
        $source=$controls.WorkbookSource.SelectedItem
        if($null -eq $source){$controls.WorkbookRows.ItemsSource=$null;$controls.WorkbookInfo.Text='';$state.workbookTotal=0;return}
        $page=Get-BcWorkbookPage -Evidence $source.evidence -Sheet ([string]$controls.WorkbookSheet.SelectedValue) -Query $state.workbookQuery -Offset $state.workbookOffset -Condition ([string]$controls.WorkbookCondition.SelectedItem.Key) -Category $(if($controls.WorkbookCategory.SelectedValue){[string]$controls.WorkbookCategory.SelectedValue}else{'All'}) -ExactCell:($state.workbookSearchMode -ceq 'Address' -or ($state.workbookSearchMode -ceq 'Auto' -and $state.workbookQuery -match '^\$?[A-Za-z]{1,3}\$?[1-9][0-9]{0,6}$'))
        $state.workbookTotal=$page.total;$controls.WorkbookRows.ItemsSource=@($page.rows)
        $controls.WorkbookInfo.Text=Format-BcViewerRange $page.offset $page.rows.Count $page.total
        $controls.WorkbookPrev.IsEnabled=$state.workbookOffset -gt 0;$controls.WorkbookNext.IsEnabled=$state.workbookOffset+100 -lt $page.total
    }
    $controls.WorkbookSource.Add_SelectionChanged({
        try{
            $state.workbookRefreshing=$true;$state.workbookOffset=0;$source=$controls.WorkbookSource.SelectedItem
            $choices=New-Object 'System.Collections.Generic.List[object]';$choices.Add([pscustomobject]@{key='';label='Todas as planilhas / partes'})
            if($source){
                $names=[Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
                foreach($row in $source.evidence.rows){if($row.sheet){[void]$names.Add([string]$row.sheet)}}
                foreach($row in $source.evidence.contentRows){if($row.sheet){[void]$names.Add([string]$row.sheet)}}
                foreach($name in $names){$choices.Add([pscustomobject]@{key=$name;label=$name})}
            }else{$controls.WorkbookNotice.Text='';$controls.WorkbookNotice.ToolTip=$null}
            $controls.WorkbookSheet.ItemsSource=$choices.ToArray();$controls.WorkbookSheet.SelectedIndex=0
            Update-BcWorkbookCategories ''
        }catch{$controls.Status.Text=$_.Exception.Message}
        finally{$state.workbookRefreshing=$false}
        try{Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.WorkbookCategory.Add_SelectionChanged({if($state.workbookRefreshing){return};try{$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookCondition.Add_SelectionChanged({if($state.workbookRefreshing){return};try{$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookSheet.Add_SelectionChanged({
        if($state.workbookRefreshing){return}
        try{$state.workbookOffset=0;Update-BcWorkbookCategories ([string]$controls.WorkbookCategory.SelectedValue);Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.WorkbookRows.Add_SelectionChanged({
        $row=$controls.WorkbookRows.SelectedItem
        $controls.WorkbookCellEvidence.IsEnabled=[bool]($row -and $row.sheet -and $row.cell -cmatch '^[A-Z]{1,3}[1-9][0-9]{0,6}$')
    })
    $controls.WorkbookCellEvidence.Add_Click({
        try{
            $row=$controls.WorkbookRows.SelectedItem
            if(-not $row -or -not $row.sheet -or $row.cell -cnotmatch '^[A-Z]{1,3}[1-9][0-9]{0,6}$'){return}
            $state.workbookRefreshing=$true
            try{
                $controls.WorkbookSheet.SelectedValue=$row.sheet
                Update-BcWorkbookCategories 'All'
                $controls.WorkbookCondition.SelectedValue=''
                $controls.WorkbookSearchMode.SelectedValue='Address';$state.workbookSearchMode='Address'
                $controls.WorkbookQuery.Text=$row.cell;$state.workbookQuery=$row.cell;$state.workbookOffset=0
            }finally{$state.workbookRefreshing=$false}
            Update-BcWorkbookPage
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.WorkbookApply.Add_Click({try{$state.workbookQuery=$controls.WorkbookQuery.Text;$state.workbookSearchMode=[string]$controls.WorkbookSearchMode.SelectedValue;$state.workbookOffset=0;Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookQuery.Add_KeyDown({param($sender,$e) if($e.Key -eq [Windows.Input.Key]::Enter){try{$state.workbookQuery=$controls.WorkbookQuery.Text;$state.workbookSearchMode=[string]$controls.WorkbookSearchMode.SelectedValue;$state.workbookOffset=0;Update-BcWorkbookPage;$e.Handled=$true}catch{$controls.Status.Text=$_.Exception.Message}}})
    $controls.WorkbookPrev.Add_Click({try{$state.workbookOffset=[Math]::Max(0,$state.workbookOffset-100);Update-BcWorkbookPage}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.WorkbookNext.Add_Click({try{if($state.workbookOffset+100 -lt $state.workbookTotal){$state.workbookOffset+=100;Update-BcWorkbookPage}}catch{$controls.Status.Text=$_.Exception.Message}})
    function Test-BcViewerPagedDiff($section){
        return ($null -ne $section -and $section.lazyKey -and
            $null -ne (Get-BcDeferredDiffIndexInfo $Session ([int]$state.reviewRecordId) $section))
    }
    function Test-BcViewerFoldContext($section){
        return ($controls.FoldContext.IsChecked -and -not ($controls.FilterHighlights.IsChecked -and
            (Test-BcSectionHasPositiveInvestigation $section $state.package $Session.initial.scanScope.effective)))
    }
    function Get-BcActiveDiffIndex($section){
        if(Test-BcViewerPagedDiff $section){
            $id=[int]$state.reviewRecordId
            if(Test-BcViewerFoldContext $section){
                if($controls.Mode.SelectedIndex -eq 1){
                    if($null -eq $state.contextIndex){$state.contextIndex=New-BcDeferredDiffLayout $Session $id $section -Fold}
                    return $state.contextIndex
                }
                if($null -eq $state.splitFolded){$state.splitFolded=New-BcDeferredDiffLayout $Session $id $section -Fold -Split}
                return $state.splitFolded
            }
            if($controls.Mode.SelectedIndex -eq 1){return $null}
            if($null -eq $state.splitFull){$state.splitFull=New-BcDeferredDiffLayout $Session $id $section -Split}
            return $state.splitFull
        }
        if(Test-BcViewerFoldContext $section){
            if($null -eq $state.contextIndex){$state.contextIndex=@(Get-BcDiffContextIndex -Rows $section.rows)}
            if($controls.Mode.SelectedIndex -eq 1){return ,$state.contextIndex}
            if($null -eq $state.splitFolded){$state.splitFolded=@(Get-BcSplitIndex -Rows $section.rows -ContextIndex $state.contextIndex)}
            return ,$state.splitFolded
        }
        if($controls.Mode.SelectedIndex -eq 1){return $null}
        if($null -eq $state.splitFull){$state.splitFull=@(Get-BcSplitIndex -Rows $section.rows)}
        return ,$state.splitFull
    }
    function Update-BcViewerDiff {
        $section=$controls.Sections.SelectedItem
        $state.pagedDiffReady=$false
        $positive=$null -ne $section -and $controls.FilterHighlights.IsChecked -and (Test-BcSectionHasPositiveInvestigation $section $state.package $Session.initial.scanScope.effective)
        $controls.FoldContext.IsEnabled=-not $positive
        $controls.FoldContext.ToolTip=if($positive){'Contexto aberto para não ocultar correspondências do filtro.'}else{'Recolher linhas iguais fora do contexto de alterações.'}
        $controls.ChangePrev.IsEnabled=$null -ne $section -and $section.status -cne 'LiteralPreview'
        $controls.ChangeNext.IsEnabled=$controls.ChangePrev.IsEnabled
        if($null -ne $state.loadedDiffSection -and -not [object]::ReferenceEquals($section,$state.loadedDiffSection)){
            $state.loadedDiffSection.rows=$null;$state.loadedDiffSection=$null
            $controls.Split.ItemsSource=$null;$controls.Unified.ItemsSource=$null
        }
        if($null -eq $section){
            $controls.Split.ItemsSource=$null;$controls.Unified.ItemsSource=$null
            $controls.DiffInfo.Text='Sem diff textual';$state.diffTotal=0
            $controls.NoDiff.Text=$state.noTextDiffMessage;$controls.NoDiff.Visibility='Visible'
            $controls.DiffPrev.IsEnabled=$false;$controls.DiffNext.IsEnabled=$false;return
        }
        if(Test-BcViewerPagedDiff $section){
            if($state.loadedDiffSection){
                $state.loadedDiffSection.rows=$null;$state.loadedDiffSection=$null
                $state.contextIndex=$null;$state.splitFolded=$null;$state.splitFull=$null
            }
            $controls.Split.ItemsSource=$null;$controls.Unified.ItemsSource=$null
            $state.diffTotal=0;$controls.DiffPrev.IsEnabled=$false;$controls.DiffNext.IsEnabled=$false
            $timer=[Diagnostics.Stopwatch]::StartNew()
            try{
                $layout=Get-BcActiveDiffIndex $section
                $page=if($null -eq $layout){Get-BcDeferredDiffPage $Session ([int]$state.reviewRecordId) $section -Offset $state.diffOffset -Limit $state.limit}
                    else{Get-BcDeferredProjectedDiffPage $Session ([int]$state.reviewRecordId) $section $layout -Split:($controls.Mode.SelectedIndex -eq 0) -Offset $state.diffOffset -Limit $state.limit}
                if($controls.FilterHighlights.IsChecked){Set-BcConfirmedCommentHighlights $page $section $state.package $Session.initial.scanScope.effective ($controls.Mode.SelectedIndex -eq 0);Set-BcHistoryTextHighlights $page $section $state.package $Session.initial.scanScope.effective ($controls.Mode.SelectedIndex -eq 0)}
                if($controls.Mode.SelectedIndex -eq 1){
                    $controls.Unified.ItemsSource=@($page.rows|Select-Object *,@{Name='kindLabel';Expression={if($_.eolOnly){'Somente EOL'}else{Get-BcPresentationLabel $_.kind}}})
                }else{$controls.Split.ItemsSource=@($page.rows)}
                $controls.NoDiff.Visibility='Collapsed';$state.diffTotal=$page.total;$state.pagedDiffReady=$true
                $controls.DiffInfo.Text=(Format-BcViewerRange $page.offset $page.rows.Count $page.total)+" itens | $($section.rowCount) linhas de evidência | consulta paginada | "+(Get-BcInlinePresentationLabel $section.inlineStatus)
                $controls.DiffPrev.IsEnabled=$state.diffOffset -gt 0
                $controls.DiffNext.IsEnabled=($state.diffOffset+$state.limit) -lt $state.diffTotal
                $elapsed=$timer.Elapsed.TotalMilliseconds
                $presentationMetrics.diffPagedReads++;$presentationMetrics.diffPagedTotalMs+=$elapsed
                $presentationMetrics.diffPagedMaxMs=[Math]::Max($presentationMetrics.diffPagedMaxMs,$elapsed)
            }catch{
                $controls.NoDiff.Text='Não foi possível consultar a página da evidência. Ausência de linhas não comprova igualdade.'
                $controls.NoDiff.Visibility='Visible';Update-BcReviewNotice;throw
            }
            Update-BcReviewNotice
            return
        }
        if($section.lazyKey -and $null -eq $section.rows){
            $controls.Split.ItemsSource=$null;$controls.Unified.ItemsSource=$null
            $state.diffTotal=0;$controls.DiffPrev.IsEnabled=$false;$controls.DiffNext.IsEnabled=$false
            $controls.DiffInfo.Text='Carregando evidência do membro...'
            try{
                $section.rows=Get-BcDeferredMemberDiffRows $Session ([int]$state.reviewRecordId) $section
                $state.loadedDiffSection=$section
            }catch{
                $controls.NoDiff.Text='Não foi possível consultar a evidência deste membro. Ausência de linhas não comprova igualdade.'
                $controls.NoDiff.Visibility='Visible';Update-BcReviewNotice
                throw
            }
        }
        $controls.NoDiff.Visibility='Collapsed'
        $index=Get-BcActiveDiffIndex $section
        if($controls.Mode.SelectedIndex -eq 1){
            if(Test-BcViewerFoldContext $section){$page=Get-BcDiffContextPage -Rows $section.rows -Index $index -Offset $state.diffOffset -Limit $state.limit}
            else{$page=Get-BcDiffPresentationPage -Rows $section.rows -Offset $state.diffOffset -Limit $state.limit}
            if($controls.FilterHighlights.IsChecked){Set-BcConfirmedCommentHighlights $page $section $state.package $Session.initial.scanScope.effective $false;Set-BcHistoryTextHighlights $page $section $state.package $Session.initial.scanScope.effective $false}
            $controls.Unified.ItemsSource=@($page.rows|Select-Object *,@{Name='kindLabel';Expression={if($_.eolOnly){'Somente EOL'}else{Get-BcPresentationLabel $_.kind}}});$controls.Split.ItemsSource=$null
        }else{
            $page=Get-BcSplitPresentationPage -Rows $section.rows -Index $index -Offset $state.diffOffset -Limit $state.limit
            if($controls.FilterHighlights.IsChecked){Set-BcConfirmedCommentHighlights $page $section $state.package $Session.initial.scanScope.effective $true;Set-BcHistoryTextHighlights $page $section $state.package $Session.initial.scanScope.effective $true}
            $controls.Split.ItemsSource=@($page.rows);$controls.Unified.ItemsSource=$null
        }
        $state.diffTotal=$page.total
        $controls.DiffInfo.Text=(Format-BcViewerRange $page.offset $page.rows.Count $page.total)+" itens | $($section.rows.Count) linhas de evidência | "+$(if($section.status -ceq 'LiteralPreview'){'Prévia literal; alinhamento indisponível'}else{Get-BcInlinePresentationLabel $section.inlineStatus})
        $controls.DiffPrev.IsEnabled=$state.diffOffset -gt 0
        $controls.DiffNext.IsEnabled=($state.diffOffset+$state.limit) -lt $state.diffTotal
    }
    function Move-BcViewerToOriginal([int]$Index){
        $section=$controls.Sections.SelectedItem
        if($null -eq $section -or $Index -lt 0){return}
        $paged=Test-BcViewerPagedDiff $section
        if(-not $paged -and $section.lazyKey -and $null -eq $section.rows){$state.diffOffset=0;Update-BcViewerDiff}
        $count=if($paged){[int]$section.rowCount}else{$section.rows.Count}
        if($Index -ge $count){return}
        $state.changeIndex=$Index;$displayIndex=$Index
        $projection=Get-BcActiveDiffIndex $section
        if($null -ne $projection){
            $j=if($paged){$projection.Find($Index)}else{Find-BcProjectedIndex -Index $projection -OriginalIndex $Index}
            if($j -lt 0){throw 'Original line is missing from the projection.'}
            $entry=if($paged){$projection.Get($j)}else{$projection[$j]}
            if($entry.kind -ceq 'Context'){
                $controls.FoldContext.IsChecked=$false
                $projection=Get-BcActiveDiffIndex $section
                if($null -ne $projection){
                    $displayIndex=if($paged){$projection.Find($Index)}else{Find-BcProjectedIndex -Index $projection -OriginalIndex $Index}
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
                $kind=if($paged){(Get-BcDeferredDiffPage $Session ([int]$state.reviewRecordId) $section -Offset $Index -Limit 1).rows[0].kind}else{$section.rows[$Index].Kind}
                $column=if($kind -cin @('Add','LiteralB')){$active.Columns[4]}else{$active.Columns[1]}
                $active.CurrentCell=[Windows.Controls.DataGridCellInfo]::new($item,$column)
                $active.SelectedCells.Clear();$active.SelectedCells.Add($active.CurrentCell)
                $active.ScrollIntoView($item,$column)
            }else{$active.SelectedIndex=$position;$active.ScrollIntoView($item)}
        }
    }
    function Get-BcViewerFilter {
        @{
            Category=[string]$controls.Category.SelectedItem.Key;ContentKind=[string]$controls.ContentKind.SelectedItem.Key
            PackageCondition=[string]$controls.PackageFilter.SelectedItem.Key;ReviewPriority=[string]$controls.ReviewFilter.SelectedItem.Key;ScanInvestigation=[string]$controls.InvestigationFilter.SelectedItem.Key;Query=$controls.Query.Text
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
        $controls.Files.ItemsSource=@($page.rows|Select-Object *,@{Name='CategoryLabel';Expression={Get-BcFileConditionLabel $_.Category}},@{Name='ContentKindLabel';Expression={Get-BcPresentationLabel $_.ContentKind}},@{Name='PackageConditionLabel';Expression={Get-BcPresentationLabel $_.PackageCondition}},@{Name='ReviewPriorityLabel';Expression={Get-BcPresentationLabel $_.ReviewPriority}},@{Name='ScanInvestigationLabel';Expression={Get-BcPresentationLabel $_.ScanInvestigation}},@{Name='CorrespondenceLabel';Expression={
            $parts=@(if($_.ScanCorrespondence){$_.ScanCorrespondence};switch($_.ReviewPriority){'ReviewRecommendedVersion'{'Somente versão'} 'ReviewRecommendedEol'{'Somente EOL'} 'ReviewRecommendedVersionEol'{'Versão + EOL'}})
            $parts -join ' | '
        }})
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
    # The placement target is the row actually clicked, even if another
    # file was selected. No diff projection or file read is required.
    $controls.FilePathMenu.Add_Opened({
        param($sender,$e)
        foreach($item in $sender.Items){if($item -is [Windows.Controls.MenuItem]){$item.Tag=$null;$item.IsEnabled=$false}}
        try{
            $target=$sender.PlacementTarget
            if($target -isnot [Windows.Controls.DataGridRow] -or $null -eq $target.DataContext -or
               -not $controls.Files.Items.Contains($target.DataContext)){return}
            $choices=Get-BcFilePathCopyOptions $Session $target.DataContext
            $sender.Items[0].Tag=$choices.A
            $sender.Items[1].Tag=$choices.B
            $sender.Items[2].Tag=$choices.Both
            $sender.Items[4].Tag=$choices.Relative
            foreach($item in $sender.Items){if($item -is [Windows.Controls.MenuItem]){$item.IsEnabled=-not [string]::IsNullOrEmpty([string]$item.Tag)}}
        }catch{$controls.Status.Text='Não foi possível preparar a cópia do caminho: '+$_.Exception.Message}
    })
    foreach($item in $controls.FilePathMenu.Items){
        if($item -isnot [Windows.Controls.MenuItem]){continue}
        $item.Add_Click({
            param($sender,$e)
            if(-not $sender.IsEnabled -or [string]::IsNullOrEmpty([string]$sender.Tag)){return}
            try{
                $literal=[string]$sender.Tag
                if($EngineeringClipboard){& $EngineeringClipboard $literal}
                else{[Windows.Clipboard]::SetText($literal,[Windows.TextDataFormat]::UnicodeText)}
                $controls.Status.Text='Caminho copiado para a área de transferência.'
            }catch{$controls.Status.Text='Falha ao copiar o caminho: '+$_.Exception.Message}
        })
    }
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
            $index=if(Test-BcViewerPagedDiff $section){Find-BcDeferredDiffMatch $Session ([int]$state.reviewRecordId) $section -Query $controls.DiffQuery.Text -Index $state.changeIndex}else{Find-BcDiffLine -Rows $section.rows -Query $controls.DiffQuery.Text -After $state.changeIndex}
            if($index -lt 0){$controls.Status.Text='Nenhuma ocorrência posterior nesta seção.';return}
            Move-BcViewerToOriginal $index
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.DiffQuery.Add_TextChanged({$state.changeIndex=-1})
    $controls.FoldContext.Add_Click({try{$state.diffOffset=0;Update-BcViewerDiff;Update-BcReviewNotice}catch{$controls.Status.Text=$_.Exception.Message}})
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
            $index=if(Test-BcViewerPagedDiff $section){
                if($controls.Mode.SelectedIndex -eq 0){(Get-BcActiveDiffIndex $section).NextChanged($state.changeIndex,$true,[Threading.CancellationToken]::None)}
                else{Find-BcDeferredDiffMatch $Session ([int]$state.reviewRecordId) $section -Index $state.changeIndex -Change -Previous}
            }elseif($controls.Mode.SelectedIndex -eq 0){Get-BcProjectedDifference -Rows $section.rows -Index (Get-BcActiveDiffIndex $section) -OriginalIndex $state.changeIndex -Previous}else{Get-BcNextDifference -Rows $section.rows -Index $state.changeIndex -Previous}
            if($index -ge 0){Move-BcViewerToOriginal $index}
        }}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.ChangeNext.Add_Click({
        try{$section=$controls.Sections.SelectedItem;if($section){
            $index=if(Test-BcViewerPagedDiff $section){
                if($controls.Mode.SelectedIndex -eq 0){(Get-BcActiveDiffIndex $section).NextChanged($state.changeIndex,$false,[Threading.CancellationToken]::None)}
                else{Find-BcDeferredDiffMatch $Session ([int]$state.reviewRecordId) $section -Index $state.changeIndex -Change}
            }elseif($controls.Mode.SelectedIndex -eq 0){Get-BcProjectedDifference -Rows $section.rows -Index (Get-BcActiveDiffIndex $section) -OriginalIndex $state.changeIndex}else{Get-BcNextDifference -Rows $section.rows -Index $state.changeIndex}
            if($index -ge 0){Move-BcViewerToOriginal $index}
        }}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Query.Add_TextChanged({Update-BcFilterInfo})
    $controls.Query.Add_KeyDown({param($sender,$e) if($e.Key -eq [Windows.Input.Key]::Enter){try{$state.offset=0;Update-BcViewerList;$e.Handled=$true}catch{$controls.Status.Text=$_.Exception.Message}}})
    $controls.IncompleteDiagnostics.Add_Click({
        try{
            $path=Show-BcIncompleteDiagnostics $Session $window -PresentationMetrics $presentationMetrics -AppliedFilter $state.appliedFilter
            if($path){
                $state.resettingFilters=$true
                try{
                    $controls.Category.SelectedIndex=0;$controls.ContentKind.SelectedIndex=0;$controls.PackageFilter.SelectedIndex=0;$controls.ReviewFilter.SelectedIndex=0;$controls.InvestigationFilter.SelectedIndex=0
                    $controls.SearchField.SelectedIndex=0;$controls.SearchMode.SelectedIndex=1;$controls.Query.Text=$path
                    $controls.CaseSensitive.IsChecked=$true;$controls.IncompleteOnly.IsChecked=$true;$controls.FolderMode.IsChecked=$false
                }finally{$state.resettingFilters=$false}
                $state.offset=0;Update-BcViewerList
                if($controls.Files.Items.Count -eq 1){$controls.Files.SelectedIndex=0}
            }
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.IncompleteOnly.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Apply.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    foreach($selector in @($controls.Category,$controls.ContentKind,$controls.PackageFilter,$controls.ReviewFilter,$controls.InvestigationFilter,$controls.SearchField,$controls.SearchMode)){
        $selector.Add_SelectionChanged({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    }
    $controls.CaseSensitive.Add_Click({try{$state.offset=0;Update-BcViewerList}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.ClearFilters.Add_Click({
        try{
            $state.resettingFilters=$true
            try{
                $controls.Category.SelectedIndex=0;$controls.ContentKind.SelectedIndex=0;$controls.PackageFilter.SelectedIndex=0;$controls.ReviewFilter.SelectedIndex=0;$controls.InvestigationFilter.SelectedIndex=0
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
    function Assert-BcImageDimensions([int]$Width,[int]$Height){
        if($Width -lt 1 -or $Height -lt 1 -or $Width -gt 4096 -or $Height -gt 4096 -or ([long]$Width*$Height) -gt 16777216L){
            throw [ArgumentOutOfRangeException]::new('dimensions','Dimensões acima do limite seguro de prévia.')
        }
    }
    function Convert-BcWicImageFrame([byte[]]$Bytes){
        $stream=[IO.MemoryStream]::new($Bytes,$false)
        try{
            $opts=[Windows.Media.Imaging.BitmapCreateOptions]::IgnoreColorProfile
            $decoder=[Windows.Media.Imaging.BitmapDecoder]::Create($stream,$opts,[Windows.Media.Imaging.BitmapCacheOption]::OnDemand)
            if($decoder.Frames.Count -lt 1 -or $decoder.Frames.Count -gt 256){throw [ArgumentOutOfRangeException]::new('frames','Quantidade de quadros fora do limite de prévia.')}
            $frame=$decoder.Frames[0]
            Assert-BcImageDimensions $frame.PixelWidth $frame.PixelHeight
            # Preserve native pixel format (including indexed PNG palettes).
            $native=$frame.Format
            $stride=[int][Math]::Ceiling(([long]$frame.PixelWidth*$native.BitsPerPixel)/8.0)
            if($stride -lt 1 -or ([long]$stride*$frame.PixelHeight) -gt 134217728L){throw [ArgumentOutOfRangeException]::new('pixels','Formato de pixel fora do limite de prévia.')}
            $pixels=[byte[]]::new($stride*$frame.PixelHeight)
            $frame.CopyPixels($pixels,$stride,0)
            $image=[Windows.Media.Imaging.BitmapSource]::Create($frame.PixelWidth,$frame.PixelHeight,96,96,$native,$frame.Palette,$pixels,$stride)
            $image.Freeze();return $image
        }finally{$stream.Dispose()}
    }
    # Alternative local decoder for traditional rasters. No external
    # processes, codec installation, source writes or unverified bytes.
    function Convert-BcDrawingImageFrame([byte[]]$Bytes){
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $stream=[IO.MemoryStream]::new($Bytes,$false)
        $original=$null;$bitmap=$null;$graphics=$null;$locked=$null
        try{
            $original=[Drawing.Image]::FromStream($stream,$false,$false)
            Assert-BcImageDimensions $original.Width $original.Height
            foreach($dimension in $original.FrameDimensionsList){
                if($original.GetFrameCount([Drawing.Imaging.FrameDimension]::new($dimension)) -gt 256){throw [ArgumentOutOfRangeException]::new('frames','Quantidade de quadros fora do limite de prévia.')}
            }
            $format=[Drawing.Imaging.PixelFormat]::Format32bppArgb
            $bitmap=[Drawing.Bitmap]::new($original.Width,$original.Height,$format)
            $graphics=[Drawing.Graphics]::FromImage($bitmap)
            $graphics.CompositingMode=[Drawing.Drawing2D.CompositingMode]::SourceCopy
            $graphics.DrawImage($original,0,0,$original.Width,$original.Height)
            $graphics.Dispose();$graphics=$null
            $rect=[Drawing.Rectangle]::new(0,0,$bitmap.Width,$bitmap.Height)
            $locked=$bitmap.LockBits($rect,[Drawing.Imaging.ImageLockMode]::ReadOnly,$format)
            $stride=4*$bitmap.Width;$pixels=[byte[]]::new($stride*$bitmap.Height)
            if([Math]::Abs([long]$locked.Stride) -lt $stride){throw 'Passo de pixel inválido.'}
            for($y=0;$y -lt $bitmap.Height;$y++){
                $row=[IntPtr]::Add($locked.Scan0,$y*$locked.Stride)
                [Runtime.InteropServices.Marshal]::Copy($row,$pixels,$y*$stride,$stride)
            }
            $image=[Windows.Media.Imaging.BitmapSource]::Create($bitmap.Width,$bitmap.Height,96,96,[Windows.Media.PixelFormats]::Bgra32,$null,$pixels,$stride)
            $image.Freeze();return $image
        }finally{
            if($locked -and $bitmap){$bitmap.UnlockBits($locked)}
            if($graphics){$graphics.Dispose()}
            if($bitmap){$bitmap.Dispose()}
            if($original){$original.Dispose()}
            $stream.Dispose()
        }
    }
    function Get-BcImageDecodeFailure($ErrorRecord){
        $cause=$ErrorRecord.Exception
        while($cause.InnerException){$cause=$cause.InnerException}
        [pscustomobject]@{message=$cause.Message;code=('0x{0:X8}' -f $cause.HResult);policy=($cause -is [ArgumentOutOfRangeException] -or $cause -is [OutOfMemoryException])}
    }
    function Get-BcLocalImageFrame($Source,[string]$Side){
        $bytes=Get-BcVerifiedLocalImageBytes $Session $Source $Side
        $format=[CentralBC.Comparator.RasterPreview]::DetectFormat($bytes)
        if($format -ceq 'SVG'){
            $svg=Convert-BcSafeSvgPreview $bytes
            return [pscustomobject]@{frame=$svg.frame;format='SVG';decoder='WPF vetorial';width=$svg.width;height=$svg.height}
        }
        if($format -cin @('Unknown','GZip')){throw ('Formato binário não reconhecido ou não renderizável como raster: '+$format)}
        try{
            $image=Convert-BcWicImageFrame $bytes
            return [pscustomobject]@{frame=$image;format=$format;decoder='WIC';width=$image.PixelWidth;height=$image.PixelHeight}
        }catch{
            $first=Get-BcImageDecodeFailure $_
            if($first.policy){throw}
            if($format -cin @('PNG','JPEG','GIF','BMP','TIFF','ICO')){
                try{
                    $image=Convert-BcDrawingImageFrame $bytes
                    return [pscustomobject]@{frame=$image;format=$format;decoder='GDI+';width=$image.PixelWidth;height=$image.PixelHeight}
                }catch{
                    $second=Get-BcImageDecodeFailure $_
                    throw ('Falha de decodificação '+$format+' | WIC '+$first.code+' ('+$first.message+') | GDI+ '+$second.code+' ('+$second.message+')')
                }
            }
            throw ('Formato '+$format+' reconhecido, mas não decodificado pelo WIC deste Windows. Codec ausente ou conteúdo inválido. '+$first.code+' ('+$first.message+')')
        }
    }
    function Format-BcImageByteSize([long]$Bytes){
        # Decimal units: the exact byte count remains available in the tooltip.
        if($Bytes -ge 1000000000L){return ('{0:N2} GB' -f ($Bytes/1000000000.0))}
        if($Bytes -ge 1000000L){return ('{0:N2} MB' -f ($Bytes/1000000.0))}
        if($Bytes -ge 1000L){return ('{0:N2} KB' -f ($Bytes/1000.0))}
        return ('{0:N0} bytes' -f $Bytes)
    }
    function Reset-BcImageSide([string]$Side){
        $controls[('Image'+$Side)].Source=$null
        $controls[('ImageLabel'+$Side)].Text=''
        $props=$controls[('ImageProperties'+$Side)]
        $props.Text='';$props.ToolTip=$null
        $warning=$controls[('ImageWarning'+$Side)]
        $warning.Text='';$warning.Visibility='Collapsed'
    }
    function Set-BcImageWarning([string]$Side,[string]$Message){
        $warning=$controls[('ImageWarning'+$Side)]
        $warning.Text=$Message
        $warning.Visibility=if($Message){'Visible'}else{'Collapsed'}
    }
    function Set-BcImageProperties([string]$Side,$Source,$Decoded){
        $extension=[IO.Path]::GetExtension([string]$Source.path)
        $props=$controls[('ImageProperties'+$Side)]
        $lines=[Collections.Generic.List[string]]::new()
        $details=[Collections.Generic.List[string]]::new()
        $lines.Add(('Extensão: {0} | Tamanho: {1}' -f $extension,(Format-BcImageByteSize ([long]$Source.size))))
        $details.Add(('Caminho relativo: {0}' -f $Source.path))
        $details.Add(('Tamanho exato: {0:N0} bytes' -f [long]$Source.size))
        $details.Add(('SHA-256: {0}' -f $Source.sha256))
        if($Decoded){
            $dimensions=('{0:0.###} × {1:0.###} px' -f $Decoded.width,$Decoded.height)
            $lines.Add(('Formato real: {0} | Dimensões: {1}' -f $Decoded.format,$dimensions))
            $details.Add(('Formato real: {0} | Dimensões: {1}' -f $Decoded.format,$dimensions))
            $details.Add(('Decodificador: {0}' -f $Decoded.decoder))
            $allowed=switch -CaseSensitive ($Decoded.format){
                'SVG' {@('.svg')}
                'PNG' {@('.png','.apng')}
                'JPEG' {@('.jpg','.jpeg','.jpe','.jfif')}
                'GIF' {@('.gif')}
                'BMP' {@('.bmp')}
                'TIFF' {@('.tif','.tiff')}
                'ICO' {@('.ico')}
                'WebP' {@('.webp')}
                'AVIF' {@('.avif')}
                'HEIF' {@('.heic','.heif')}
                'JPEG XL' {@('.jxl')}
                default {@()}
            }
            if($allowed.Count -and $extension -notin $allowed){
                Set-BcImageWarning $Side ('Extensão incompatível: '+$extension+' contém '+$Decoded.format+'.')
            }
        }
        $props.Text=($lines -join [Environment]::NewLine)
        $props.ToolTip=($details -join [Environment]::NewLine)
    }
    $controls.ImageSource.Add_SelectionChanged({
        foreach($side in @('A','B')){Reset-BcImageSide $side}
        $controls.ImageNotice.Text=''
        $section=$controls.ImageSource.SelectedItem
        if($null -eq $section){return}
        if($section.localSources){
            foreach($side in @('A','B')){
                $label=$controls[('ImageLabel'+$side)]
                $source=$section.localSources[$side]
                if($null -eq $source){$label.Text=$side+' — arquivo inexistente';continue}
                Set-BcImageProperties $side $source $null
                try{
                    $decoded=Get-BcLocalImageFrame $source $side
                    $controls[('Image'+$side)].Source=$decoded.frame
                    $label.Text=('{0} — {1} | {2}' -f $side,$decoded.format,$decoded.decoder)
                    Set-BcImageProperties $side $source $decoded
                }catch{
                    $label.Text=$side+' — prévia indisponível'
                    Set-BcImageWarning $side $_.Exception.Message
                }
            }
            $controls.ImageNotice.Text='Prévia local somente leitura; SHA-256 e tamanho conferidos antes de renderizar. Sem comparação de pixels. Passe o mouse sobre as propriedades para consultar os detalhes.'
            return
        }
        $image=$section.preview
        try{
            $bytes=[CentralBC.Comparator.RasterPreview]::Open($image.base64,$section.sha256,[int]$image.maxBytes,[Threading.CancellationToken]::None)
            $frame=Convert-BcWicImageFrame $bytes
            if($frame.PixelWidth -ne $image.width -or $frame.PixelHeight -ne $image.height){throw 'Dimensões da prévia não conferem.'}
            $controls[('Image'+$image.side)].Source=$frame
            $controls.ImageLabelA.Text=if($image.side -ceq 'A'){'A — imagem capturada'}else{'A — arquivo inexistente'}
            $controls.ImageLabelB.Text=if($image.side -ceq 'B'){'B — imagem capturada'}else{'B — arquivo inexistente'}
            Set-BcImageProperties $image.side ([pscustomobject]@{path=$section.label;size=$bytes.Length;sha256=$section.sha256}) ([pscustomobject]@{format='PNG';width=$image.width;height=$image.height;decoder='WIC'})
            $controls.ImageNotice.Text='Prévia PNG capturada na comparação. Sem comparação de pixels. Passe o mouse sobre as propriedades para consultar os detalhes.'
        }catch{
            $controls[('ImageLabel'+$image.side)].Text=$image.side+' — prévia indisponível'
            Set-BcImageWarning $image.side $_.Exception.Message
            $controls.ImageNotice.Text='Evidência binária preservada.'
        }
    })
    function Update-BcRawPage {
        if($state.rawUpdating -or $state.reviewRecordId -lt 1){return}
        $state.rawUpdating=$true
        try{
            $id=[int]$state.reviewRecordId
            if($null -eq $controls.RawSource.SelectedItem){
                $sources=[Collections.Generic.List[object]]::new()
                $sources.Add([pscustomobject]@{label='JSON integral';key=''})
                foreach($key in $Session.store.DeferredHistoryLiteralKeys($id)){$sources.Add([pscustomobject]@{label=$key;key=$key})}
                $controls.RawSource.ItemsSource=$sources.ToArray();$controls.RawSource.SelectedIndex=0
            }
            $key=[string]$controls.RawSource.SelectedItem.key
            $bytes=if($key){$Session.store.SegmentLogicalBytes($id,$key)}else{$Session.store.RecordLogicalBytes($id)}
            if(-not $key -and $bytes -le 4MB){
                $controls.Raw.Text=$Session.store.Read($id)
                $state.rawPageIndex=0;$state.rawPageCount=1
                $controls.RawInfo.Text=('JSON integral autenticado: {0:N0} bytes.' -f $bytes)
            }else{
                $page=$Session.store.ReadEvidenceTextPage($id,$key,[int]$state.rawPageIndex,[Threading.CancellationToken]::None)
                $controls.Raw.Text=$page.Text
                $state.rawPageCount=$page.PageCount
                $controls.RawInfo.Text=('JSON original em páginas autenticadas. Página {0:N0}/{1:N0} | bytes {2:N0}–{3:N0} de {4:N0}. Fragmentos consecutivos formam a evidência integral; não são documentos JSON isolados.' -f ($page.PageIndex+1),$page.PageCount,($page.StartByte+1),$page.EndByte,$page.TotalBytes)
            }
            $controls.RawPage.Text=[string]($state.rawPageIndex+1)
            $controls.RawPrev.IsEnabled=$state.rawPageIndex -gt 0
            $controls.RawNext.IsEnabled=$state.rawPageIndex+1 -lt $state.rawPageCount
            $controls.RawGo.IsEnabled=$state.rawPageCount -gt 1
            $state.rawLoaded=$true
        }catch{
            $state.rawLoaded=$false
            $controls.Raw.Text='Falha na leitura autenticada do JSON: '+$_.Exception.Message
            $controls.RawInfo.Text='Consulta não concluída; não interpretar como evidência vazia.'
            $controls.RawPrev.IsEnabled=$false;$controls.RawNext.IsEnabled=$false;$controls.RawGo.IsEnabled=$false
            $controls.Status.Text=$controls.Raw.Text
            throw
        }finally{$state.rawUpdating=$false}
    }
    $controls.RawSource.Add_SelectionChanged({
        if($state.loadingRecord -or $state.rawUpdating){return}
        $state.rawPageIndex=0;try{Update-BcRawPage}catch{}
    })
    $controls.RawPrev.Add_Click({if($state.rawPageIndex -gt 0){$state.rawPageIndex--;try{Update-BcRawPage}catch{}}})
    $controls.RawNext.Add_Click({if($state.rawPageIndex+1 -lt $state.rawPageCount){$state.rawPageIndex++;try{Update-BcRawPage}catch{}}})
    $controls.RawGo.Add_Click({
        [int]$number=0
        if([int]::TryParse($controls.RawPage.Text,[ref]$number) -and $number -ge 1 -and $number -le $state.rawPageCount){
            $state.rawPageIndex=$number-1;try{Update-BcRawPage}catch{}
        }else{$controls.RawInfo.Text='Informe uma página entre 1 e '+$state.rawPageCount+'.'}
    })
    function Update-BcDeferredEvidence {
        if($state.loadingRecord){return}
        $tab=$controls.EvidenceTabs.SelectedItem
        $clock=[Diagnostics.Stopwatch]::StartNew()
        if($tab -eq $controls.RawTab -and -not $state.rawLoaded -and $state.reviewRecordId -gt 0){
            Update-BcRawPage
            $presentationMetrics.rawTabReads++;$presentationMetrics.rawTabTotalMs+=$clock.Elapsed.TotalMilliseconds
        }
        elseif($null -eq $state.selectedView){return}
        elseif($tab -eq $controls.ConfirmedMatchesTab -and $null -eq $controls.ConfirmedMatches.ItemsSource){
            Update-BcConfirmedMatchesPage
            $controls.ConfirmedMatchesNotice.Text='Campos de registros confirmados (50 registros por lado por página; comentários: até 256 ocorrências por membro na primeira página). Ciano identifica valores positivos; exclusões não são ocorrências textuais. O realce literal no diff não comprova a combinação de critérios no mesmo registro. O histórico integral e seus índices permanecem na evidência JSON.'
        }
        elseif($tab -eq $controls.StructureTab -and -not $state.structureLoaded){$controls.Structure.Text=Format-BcXmlEvidence $state.selectedView.detail -Session $Session -Id ([int]$state.reviewRecordId);$state.structureLoaded=$true;$presentationMetrics.xmlTabLoads++;$presentationMetrics.xmlTabTotalMs+=$clock.Elapsed.TotalMilliseconds}
        elseif($tab -eq $controls.UuidTab -and -not $state.uuidLoaded){Update-BcUuidPage;$state.uuidLoaded=$true;$presentationMetrics.uuidTabLoads++;$presentationMetrics.uuidTabTotalMs+=$clock.Elapsed.TotalMilliseconds}
    }
    $controls.EvidenceTabs.Add_SelectionChanged({param($sender,$e)
        if($e.OriginalSource -ne $controls.EvidenceTabs){return}
        try{Update-BcDeferredEvidence}catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Files.Add_SelectionChanged({
        if($state.loadingRecord){return}
        $selectionClock=[Diagnostics.Stopwatch]::StartNew()
        $state.loadingRecord=$true;$phase='Reset'
        $row=$controls.Files.SelectedItem
        if($null -ne $row){$presentationMetrics.selectionAttempts++}
        try{
            if($state.loadedDiffSection){$state.loadedDiffSection.rows=$null}
            $state.matchesOffset=0;$controls.ConfirmedMatches.ItemsSource=$null;$controls.ConfirmedMatchesTab.Visibility='Collapsed';$controls.ConfirmedMatchesNotice.Text=''
            $state.selectedView=$null;$state.loadedDiffSection=$null;$state.rawLoaded=$false;$state.rawPageIndex=0;$state.rawPageCount=0;$controls.RawSource.ItemsSource=$null;$controls.RawInfo.Text='';$controls.RawPage.Text='';$controls.RawPrev.IsEnabled=$false;$controls.RawNext.IsEnabled=$false;$controls.RawGo.IsEnabled=$false;$state.structureLoaded=$false;$state.uuidLoaded=$false
            $state.changeIndex=-1;$state.contextIndex=$null;$state.splitFolded=$null;$state.splitFull=$null
            $row=$controls.Files.SelectedItem
            $state.reviewRecordId=if($null -ne $row){[int]$row.Id}else{0}
            $state.reviewableCount=0;$state.memberPendingCount=0;$state.memberWithoutText=0
            $controls.WorkbookSource.ItemsSource=$null;$controls.WorkbookQuery.Clear();$state.workbookQuery='';$state.workbookSearchMode='Auto';$controls.WorkbookSearchMode.SelectedValue='Auto';$controls.WorkbookCondition.SelectedIndex=0;$controls.WorkbookTab.Visibility='Collapsed';$state.package=$null;$state.uuidOffset=0;$controls.UuidTab.Visibility='Collapsed';Update-BcUuidPage
            $controls.ImageSource.ItemsSource=$null;foreach($side in @('A','B')){Reset-BcImageSide $side};$controls.ImageTab.Visibility='Collapsed';$controls.ImageNotice.Text=''
            $state.diffOffset=0;$state.noTextDiffMessage='Selecione um arquivo para consultar a evidência.';$controls.Sections.ItemsSource=$null;$controls.Raw.Text='';$controls.Selected.Text='';$controls.Overview.Text='';$state.memberEntries=@();$controls.MemberQuery.Clear();$controls.MemberCondition.SelectedIndex=0;Apply-BcMemberFilter;$controls.MembersTab.Visibility='Collapsed';$controls.StructureTab.Visibility='Collapsed';$controls.Structure.Text=''
            if($null -ne $row){
                $controls.Selected.Text=$row.Path
                $controls.Overview.Text=('Carregando evidência autenticada: '+$row.Path)
                $controls.NoDiff.Text='Carregando evidência do arquivo selecionado...';$controls.NoDiff.Visibility='Visible'
                $controls.Split.ItemsSource=$null;$controls.Unified.ItemsSource=$null
                $controls.DiffInfo.Text='Carregando...';$controls.Status.Text='Carregando detalhes e índices de evidência...'
                $controls.EvidenceTabs.SelectedItem=$controls.OverviewTab
                $controls.Files.IsEnabled=$false
                $window.Dispatcher.Invoke([Action]{},[Windows.Threading.DispatcherPriority]::Render)
                $phase='DetailProjection'
                $presentationMetrics.lastSelectionRecordLogicalBytes=$Session.store.RecordLogicalBytes([int]$row.Id)
                $presentationMetrics.lastSelectionProjectedBytes=$Session.store.DetailProjectionLogicalBytes([int]$row.Id,$true)
                $presentationMetrics.largestProjectedBytes=[Math]::Max($presentationMetrics.largestProjectedBytes,$presentationMetrics.lastSelectionProjectedBytes)
                $view=Get-BcPresentationDetail $Session $row.Id -OmitRawJson -LazySupplementary
                $phase='DetailBinding'
                $state.selectedView=$view;$controls.Selected.Text=$row.Path
                $controls.Overview.Text=$view.overview.summary
                if($view.detail.package.scanInvestigationDecision -ceq 'Match'){$controls.ConfirmedMatchesTab.Visibility='Visible'}
                $images=@(Get-BcViewerImageSections $view)
                $controls.ImageSource.ItemsSource=$images
                if($images.Count){
                    $controls.ImageTab.Visibility='Visible';$controls.ImageSource.SelectedIndex=0
                }
                $state.noTextDiffMessage=$view.noTextDiffMessage
                $books=@(Get-BcWorkbookSections $view.detail)
                if($books.Count){$controls.WorkbookTab.Visibility='Visible';$controls.WorkbookSource.ItemsSource=$books;$controls.WorkbookSource.SelectedIndex=0}
                $state.package=$view.detail.package
                if($state.package.definitionA.inventory -or $state.package.definitionB.inventory){$controls.UuidTab.Visibility='Visible'}
                if($null -ne $view.detail.xmlStructure -or $null -ne $view.detail.package.xmlStructure -or $null -ne $view.detail.package.definitionA.inventory -or $null -ne $view.detail.package.definitionB.inventory){$controls.StructureTab.Visibility='Visible'}
                $state.memberEntries=@($view.overview.entries);Apply-BcMemberFilter
                if($null -ne $view.detail.package){$controls.MembersTab.Visibility='Visible'}
                Initialize-BcReviewSections $view
                $firstWithRows=-1
                for($i=0;$i -lt $view.diffSections.Count;$i++){
                    if($view.diffSections[$i].lazyKey -and $view.diffSections[$i].rowCount -gt 0){$firstWithRows=$i;break}
                    foreach($line in $view.diffSections[$i].rows){if($null -ne $line){$firstWithRows=$i;break}}
                    if($firstWithRows -ge 0){break}
                }
                # Prefer a section with positive evidence over an unrelated diff.
                for($i=0;$i -lt $view.diffSections.Count;$i++){
                    $candidate=$view.diffSections[$i]
                    if((Test-BcSectionHasPositiveInvestigation $candidate $state.package $Session.initial.scanScope.effective) -and ($candidate.rowCount -gt 0 -or $candidate.rows.Count -gt 0)){$firstWithRows=$i;break}
                }
                if($firstWithRows -ge 0){
                    $controls.Sections.SelectedIndex=$firstWithRows
                    if($view.detail.file.TextPolicy -ceq 'DetectedSvgContent' -and $controls.ImageTab.Visibility -eq 'Visible'){$controls.EvidenceTabs.SelectedItem=$controls.ImageTab}
                    else{$controls.EvidenceTabs.SelectedIndex=0}
                }
                elseif($books.Count){$controls.EvidenceTabs.SelectedItem=$controls.WorkbookTab}
                elseif($controls.ImageTab.Visibility -eq 'Visible'){$controls.EvidenceTabs.SelectedItem=$controls.ImageTab}
                else{$controls.EvidenceTabs.SelectedItem=$controls.OverviewTab}
            }
            $phase='DiffPage'
            $state.loadingRecord=$false
            if($null -ne $row -and $controls.Sections.SelectedItem){
                $controls.DiffInfo.Text='Carregando página de diferenças...'
                $window.Dispatcher.Invoke([Action]{},[Windows.Threading.DispatcherPriority]::Render)
            }
            Update-BcViewerDiff;Update-BcReviewNotice
            $phase='SupplementaryTab';Update-BcDeferredEvidence
            if($null -ne $row){$controls.Status.Text='Evidência do arquivo selecionado carregada.'}
            if($null -ne $state.selectedView){
                $ms=$selectionClock.Elapsed.TotalMilliseconds;$phases=$state.selectedView.timings
                $presentationMetrics.selections++;$presentationMetrics.selectionTotalMs+=$ms;$presentationMetrics.selectionMaxMs=[Math]::Max($presentationMetrics.selectionMaxMs,$ms)
                $presentationMetrics.storeReadMs+=$phases.storeReadMs;$presentationMetrics.jsonParseMs+=$phases.jsonParseMs;$presentationMetrics.projectionMs+=$phases.projectionMs
                $presentationMetrics.remainingUiMs+=[Math]::Max(0,$ms-$phases.storeReadMs-$phases.jsonParseMs-$phases.projectionMs)
                $presentationMetrics.largestRawUtf16Chars=[Math]::Max($presentationMetrics.largestRawUtf16Chars,$phases.rawUtf16Chars)
            }
        }catch{
            $presentationMetrics.selectionFailures++
            $presentationMetrics.lastSelectionFailurePhase=$phase
            $cause=$_.Exception;while($cause.InnerException){$cause=$cause.InnerException}
            $presentationMetrics.lastSelectionFailureType=$cause.GetType().Name
            $message=('Falha na consulta da evidência ({0}): {1}' -f $phase,$cause.Message)
            $controls.Status.Text=$message
            if($null -ne $row){$controls.Selected.Text=$row.Path}
            if($null -eq $state.selectedView){
                $controls.Overview.Text=$message+"`r`n"+'A classificação na lista não confirma que a evidência foi carregada. Não interpretar esta falha como igualdade.'
                $controls.EvidenceTabs.SelectedItem=$controls.OverviewTab
                $controls.NoDiff.Text=$message;$controls.NoDiff.Visibility='Visible'
                $controls.DiffInfo.Text='Consulta de detalhes não concluída; Evidência JSON disponível independentemente.'
                $controls.Raw.Text='Selecione esta aba para consultar o JSON original em páginas autenticadas.'
                $controls.Split.ItemsSource=$null;$controls.Unified.ItemsSource=$null
                $controls.MarkReviewed.IsEnabled=$false
            }
        }
        finally{$state.loadingRecord=$false;$controls.Files.IsEnabled=$true}
    })
    $controls.Members.Add_SelectionChanged({
        try{
            $entry=$controls.Members.SelectedItem;$controls.MemberEvidence.Text=''
            if($null -ne $entry){$controls.MemberEvidence.Text=Format-BcEntryEvidence $entry -Session $Session -Id ([int]$state.reviewRecordId) -ScanHistory $state.package.scanHistory}
        }catch{$controls.Status.Text=$_.Exception.Message}
    })
    $controls.Sections.Add_SelectionChanged({if($state.reviewRefresh -or $state.loadingRecord){return};try{$state.diffOffset=0;$state.changeIndex=-1;$state.contextIndex=$null;$state.splitFolded=$null;$state.splitFull=$null;Update-BcViewerDiff;Update-BcReviewNotice}catch{$controls.Status.Text=$_.Exception.Message}})
    function Update-BcConfirmedMatchesPage {
        if($null -eq $state.selectedView){return}
        $controls.ConfirmedMatches.ItemsSource=@(Get-BcConfirmedMatchRows $state.selectedView $Session -SkipPerSide $state.matchesOffset)
        $total=0
        foreach($side in $state.selectedView.detail.package.scanHistory.sides){$total=[Math]::Max($total,@($side.matchedIndexes).Count)}
        $controls.MatchesPrev.IsEnabled=$state.matchesOffset -gt 0
        $controls.MatchesNext.IsEnabled=($state.matchesOffset+50) -lt $total
        $controls.MatchesPage.Text=('Histórico: página {0} de {1}' -f (1+[int]($state.matchesOffset/50)),[Math]::Max(1,[Math]::Ceiling($total/50.0)))
    }
    $controls.MatchesPrev.Add_Click({$state.matchesOffset=[Math]::Max(0,$state.matchesOffset-50);Update-BcConfirmedMatchesPage})
    $controls.MatchesNext.Add_Click({$state.matchesOffset+=50;Update-BcConfirmedMatchesPage})
    $controls.FilterHighlights.Add_Click({try{$state.diffOffset=0;$state.changeIndex=-1;Update-BcViewerDiff}catch{$controls.Status.Text=$_.Exception.Message}})
    if('Only' -cin @($Session.initial.scanScope.effective.CommentOperator,$Session.initial.scanScope.effective.HistoryTextOperator,$Session.initial.scanScope.effective.UserOperator,$Session.initial.scanScope.effective.AttributeOperator,$Session.initial.scanScope.effective.PeriodOperator)){$controls.FilterHighlights.Visibility='Visible'}
    $controls.DiffPrev.Add_Click({try{$state.diffOffset=[Math]::Max(0,$state.diffOffset-$state.limit);Update-BcViewerDiff}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.DiffNext.Add_Click({try{if(($state.diffOffset+$state.limit) -lt $state.diffTotal){$state.diffOffset+=$state.limit;Update-BcViewerDiff}}catch{$controls.Status.Text=$_.Exception.Message}})
    $controls.Mode.Add_SelectionChanged({
        if($controls.Mode.SelectedIndex -eq 1){$controls.Split.Visibility='Collapsed';$controls.Unified.Visibility='Visible'}
        else{$controls.Split.Visibility='Visible';$controls.Unified.Visibility='Collapsed'}
        if($state.switchingDiffMode -or $state.loadingRecord){return}
        try{if($state.changeIndex -ge 0){Move-BcViewerToOriginal $state.changeIndex}else{$state.diffOffset=0;Update-BcViewerDiff};Update-BcReviewNotice}catch{$controls.Status.Text=$_.Exception.Message}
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


# Local read-only modal. Cause selection filters the modal's paths; main navigation remains explicit.
function Show-BcIncompleteDiagnostics {
    param($Session,$Owner,[scriptblock]$EngineeringInteractionTest,$PresentationMetrics,[hashtable]$AppliedFilter)
    $summary=Get-BcIncompleteSummary $Session
    $diagnosticXaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Title="Central BC - Diagnóstico de incompletudes" Width="1100" Height="680" MinWidth="780" MinHeight="480" WindowStartupLocation="CenterOwner" Background="#ffffff" FontFamily="Segoe UI" FontSize="13">
 <Window.Resources>
  <Style TargetType="Button"><Setter Property="Padding" Value="12,5"/><Setter Property="Margin" Value="4"/></Style>
  <Style TargetType="DataGrid"><Setter Property="AutoGenerateColumns" Value="False"/><Setter Property="IsReadOnly" Value="True"/><Setter Property="CanUserAddRows" Value="False"/><Setter Property="CanUserDeleteRows" Value="False"/><Setter Property="EnableRowVirtualization" Value="True"/><Setter Property="SelectionMode" Value="Single"/><Setter Property="GridLinesVisibility" Value="Horizontal"/></Style>
 </Window.Resources>
 <Grid Margin="16">
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="2*"/><RowDefinition Height="Auto"/><RowDefinition Height="2*"/><RowDefinition Height="2*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <StackPanel Margin="0,0,0,8"><TextBlock FontSize="20" FontWeight="SemiBold" Text="Diagnóstico de incompletudes"/><TextBlock Name="Totals" Margin="0,4" TextWrapping="Wrap"/><TextBlock Foreground="#57606a" TextWrapping="Wrap" Text="Causas reconhecidas no diagnóstico original; um arquivo pode ter mais de uma causa. Valores em unidades do parâmetro (bytes, linhas, nós etc.); — = indisponível. Sugestões não são aplicadas automaticamente."/></StackPanel>
  <DataGrid Name="Causes" Grid.Row="1">
   <DataGrid.Columns><DataGridTextColumn Header="Causa" Binding="{Binding Label}" Width="2*"/><DataGridTextColumn Header="Arquivos" Binding="{Binding Files}" Width="70"/><DataGridTextColumn Header="Parâmetro" Binding="{Binding Parameter}" Width="155"/><DataGridTextColumn Header="Efetivo" Binding="{Binding Effective}" Width="100"/><DataGridTextColumn Header="Observado (máx.)" Binding="{Binding Observed}" Width="125"/><DataGridTextColumn Header="Ajuste sugerido" Binding="{Binding Suggested}" Width="2*"/><DataGridTextColumn Header="Configurável" Binding="{Binding Configurable}" Width="145"/></DataGrid.Columns>
  </DataGrid>
  <DockPanel Grid.Row="2" Margin="0,10,0,4"><TextBlock Name="Affected" FontWeight="SemiBold" VerticalAlignment="Center"/></DockPanel>
  <DataGrid Name="Paths" Grid.Row="3">
   <DataGrid.Columns><DataGridTextColumn Header="Caminho relativo" Binding="{Binding Path}" Width="*"><DataGridTextColumn.CellStyle><Style TargetType="DataGridCell"><Setter Property="ToolTip" Value="{Binding Path}"/></Style></DataGridTextColumn.CellStyle></DataGridTextColumn><DataGridTextColumn Header="Tipo" Binding="{Binding ContentKind}" Width="150"/><DataGridTextColumn Header="Observado" Binding="{Binding ObservedLabel}" Width="130"/></DataGrid.Columns>
  </DataGrid>
  <DockPanel Grid.Row="4" Margin="0,8,0,0"><TextBlock DockPanel.Dock="Top" FontWeight="SemiBold" Text="Evidência causal do arquivo selecionado"/><TextBox Name="CauseDetail" IsReadOnly="True" TextWrapping="Wrap" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" AutomationProperties.Name="Detalhamento técnico de causas"/></DockPanel>
  <StackPanel Grid.Row="5" Orientation="Horizontal" HorizontalAlignment="Right"><Button Name="ExportDiagnostic" Content="Exportar log técnico"/><Button Name="Locate" Content="Localizar arquivo no comparador" IsEnabled="False"/><Button Name="Close" Content="Fechar"/></StackPanel>
 </Grid>
</Window>
'@
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($diagnosticXaml))
    try{$dialog=[Windows.Markup.XamlReader]::Load($reader)}finally{$reader.Dispose()}
    if($Owner){$dialog.Owner=$Owner}
    $dc=@{};foreach($name in @('Totals','Causes','Affected','Paths','CauseDetail','ExportDiagnostic','Locate','Close')){$dc[$name]=$dialog.FindName($name)}
    $selection=[pscustomobject]@{Path=$null}
    $dc.Totals.Text=('{0} arquivos com análise física incompleta | {1} ocorrências consolidadas (arquivo × causa)' -f $summary.UniqueFiles,$summary.Occurrences)
    $investigationNotices=@($Session.supplementaryDiagnostics|Where-Object {$_.kind -ceq 'InvestigationCoverageIncomplete'})
    if($investigationNotices.Count){$dc.Totals.Text+=' | '+$investigationNotices.Count+' investigações incompletas (filtre Somente análises incompletas ou exporte o log técnico).'} 
    if($Session.status -ceq 'ObservedStable'){$dialog.Title='Central BC - Execução e log técnico'}
    if($Session.final.timings){
        $t=$Session.final.timings
        $dc.Totals.Text += [Environment]::NewLine+('Total: {0:N2} s | Inventário: {1:N2} s | Pareamento: {2:N2} s | Comparação e armazenamento: {3:N2} s | SHA-256 final: {4:N2} s | Inventário final: {5:N2} s' -f ($t.totalMs/1000),($t.inventoryMs/1000),($t.pairingMs/1000),($t.comparisonAndConsumerMs/1000),($t.rehashMs/1000),($t.finalInventoryMs/1000))
    }
    $dc.Causes.Add_SelectionChanged({
        $group=$dc.Causes.SelectedItem
        $dc.Paths.ItemsSource=@(if($group){$group.Rows|Select-Object Path,ContentKind,@{Name='ObservedLabel';Expression={if($null -eq $_.Observed){'—'}else{$(if($_.LowerBound){'≥ '})+[string]$_.Observed}}}})
        $dc.Affected.Text=if($group){'Arquivos afetados: '+$group.Files+' | '+$group.Label}else{'Selecione uma causa'}
        $dc.Locate.IsEnabled=$false;$dc.CauseDetail.Text=''
    })
    $dc.Paths.Add_SelectionChanged({
        $selected=$dc.Paths.SelectedItem
        $dc.Locate.IsEnabled=($null -ne $selected);$dc.CauseDetail.Text=''
        if($null -eq $selected){return}
        $issue=@($Session.allIncompleteDiagnostics|Where-Object {[string]::Equals($_.path,$selected.Path,[StringComparison]::Ordinal)}|Select-Object -First 1)[0]
        if($null -eq $issue){return}
        $cause=$dc.Causes.SelectedItem.Cause
        $detail=@(foreach($item in $issue.memberDiagnostics){
            if($item.cause -cne $cause){continue}
            ('{0} | lado {1} | motor {2}' -f $(if($item.member){$item.member}else{'Arquivo'}),$item.side,$item.engine)
            if($item.diagnostic){$item.diagnostic}
            ''
        })
        if(-not $detail.Count){$detail=@($issue.diagnostic)+@($issue.details)}
        $dc.CauseDetail.Text=$detail -join [Environment]::NewLine
    })
    $dc.Locate.Add_Click({if($dc.Paths.SelectedItem){$selection.Path=[string]$dc.Paths.SelectedItem.Path;$dialog.Close()}})
    $dc.ExportDiagnostic.Add_Click({
        try{
            $dest=$Session.workspaceDirectory
            if(-not $dest){
                $choice=Show-BcDirectorySelection -Mode Export -ExportFormat TXT -ExportSummary 'Log técnico de execução (não é relatório de comparação).' -RootA $Session.initial.rootA -RootB $Session.initial.rootB -Owner $dialog
                if(-not $choice){return}
                $dest=$choice.Directory
            }
            $result=Export-BcIncompleteDiagnosticLog $Session $dest -PresentationMetrics $PresentationMetrics -AppliedFilter $AppliedFilter
            [void][Windows.MessageBox]::Show($dialog,('Log técnico salvo em:'+[Environment]::NewLine+$result.Path),'Central BC','OK','Information')
        }catch{[void][Windows.MessageBox]::Show($dialog,$_.Exception.Message,'Falha ao exportar diagnóstico','OK','Error')}
    })
    $dc.Close.Add_Click({$dialog.Close()})
    $dialog.Add_KeyDown({param($sender,$eventArgs) if($eventArgs.Key -eq [Windows.Input.Key]::Escape){$eventArgs.Handled=$true;$dialog.Close()}})
    $dc.Causes.ItemsSource=@($summary.Groups)
    if($summary.Groups.Count){$dc.Causes.SelectedIndex=0}
    if($EngineeringInteractionTest){try{& $EngineeringInteractionTest $dialog $dc $summary}finally{$dialog.Close()}}
    else{[void]$dialog.ShowDialog()}
    return $selection.Path
}
