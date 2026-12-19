# Native WPF configuration dialog. Receives a draft and returns draft + effective
# scope only on Apply; does not start a scan or persist preferences.
. (Join-Path $PSScriptRoot 'scan-scope.ps1')
function Show-BcScanScopeWindow {
    [CmdletBinding()]
    param($Owner,[Collections.IDictionary]$PreviousDraft,[scriptblock]$EngineeringInteractionTest)
    if([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'WPF requer uma sessão STA.'}
    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
    $xaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Title="Central BC — Configurações de varredura" Width="790" Height="680" MinWidth="620" MinHeight="460" WindowStartupLocation="CenterOwner" ResizeMode="CanResizeWithGrip" Background="#ffffff" Foreground="#1f2328" FontFamily="Segoe UI" FontSize="13">
 <Window.Resources>
  <Style TargetType="Button"><Setter Property="Padding" Value="12,6"/><Setter Property="MinWidth" Value="100"/><Setter Property="Margin" Value="8,0,0,0"/></Style>
  <Style TargetType="TextBox"><Setter Property="Padding" Value="8,5"/><Setter Property="BorderBrush" Value="#8c959f"/></Style>
  <Style TargetType="ComboBox"><Setter Property="MinHeight" Value="29"/><Setter Property="Padding" Value="6,3"/></Style>
 </Window.Resources>
 <Grid Margin="20">
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <StackPanel Margin="0,0,0,12">
   <TextBlock Text="Configurações de varredura" FontSize="22" FontWeight="SemiBold"/>
   <TextBlock Text="Defina quais arquivos e evidências serão analisados. Aplicar não inicia a comparação." TextWrapping="Wrap" Foreground="#57606a" Margin="0,5,0,0"/>
  </StackPanel>
  <TabControl Grid.Row="1" Name="Tabs">
   <TabItem Header="_Geral">
    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
    <Grid Margin="14" MinHeight="400"><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
     <StackPanel>
      <TextBlock Text="Formatos e tipos de arquivos" FontWeight="SemiBold"/>
      <ComboBox Name="FormatOperator" HorizontalAlignment="Left" MinWidth="150" Margin="0,6,0,12" AutomationProperties.Name="Operador de formatos"/>
      <TextBlock Text="Localizar formato" Margin="0,0,0,4"/>
      <TextBox Name="Search" AutomationProperties.Name="Localizar formato" Margin="0,0,0,8"/>
     </StackPanel>
     <TreeView Grid.Row="1" Name="Formats" MinHeight="160" MaxHeight="350" AutomationProperties.Name="Categorias e formatos de arquivos" BorderBrush="#d0d7de" Padding="4" ScrollViewer.VerticalScrollBarVisibility="Auto" ScrollViewer.HorizontalScrollBarVisibility="Auto"/>
     <StackPanel Grid.Row="2" Margin="0,12,0,0">
      <TextBlock Text="Extensões adicionais" FontWeight="SemiBold"/>
      <TextBox Name="ExtraExtensions" AutomationProperties.Name="Extensões adicionais" Margin="0,4,0,0" ToolTip="Exemplos: .custom; .map; .tar.gz. ZIP representa todos os ZIPs."/>
      <TextBlock Text="Separe por ponto e vírgula. Ex.: .custom; .map; .tar.gz. ZIP inclui todos os ZIPs." TextWrapping="Wrap" Foreground="#57606a" Margin="0,4,0,0"/>
      <TextBlock Text="Relevância de revisão (originais preservados)" FontWeight="SemiBold" Margin="0,10,0,4"/>
      <ComboBox Name="ReviewVersion" AutomationProperties.Name="Política de revisão da versão do editor" Margin="0,0,0,4"/>
      <ComboBox Name="ReviewEol" AutomationProperties.Name="Política de revisão EOL"/>
     </StackPanel>
    </Grid>
    </ScrollViewer>
   </TabItem>
   <TabItem Header="_Definitions" Name="Definitions">
    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
     <StackPanel Margin="14">
      <TextBlock Text="Configurações exclusivas de ZIPs reconhecidos como Definitions do Business Canvas." TextWrapping="Wrap" Foreground="#57606a" Margin="0,0,0,12"/>
      <TextBlock Text="Componentes internos" FontWeight="SemiBold"/>
      <ComboBox Name="ComponentOperator" HorizontalAlignment="Left" MinWidth="150" Margin="0,6,0,6" AutomationProperties.Name="Operador de componentes"/>
      <StackPanel Name="Components" Margin="0,0,0,12"/>
      <Expander Name="VersionSection" Header="Versão do editor" Margin="0,0,0,8">
       <StackPanel Margin="12,8,0,4"><ComboBox Name="VersionMode" AutomationProperties.Name="Critério de versão do editor"/><TextBlock Text="A exclusividade exige evidência suficiente; o diff original não é modificado." TextWrapping="Wrap" Foreground="#57606a" Margin="0,6,0,0"/></StackPanel>
      </Expander>
      <Expander Name="CommentSection" Header="Comentários" Margin="0,0,0,8">
       <StackPanel Margin="12,8,0,4" Name="CommentFields"/>
      </Expander>
      <Expander Name="HistorySection" Header="Histórico de alterações">
       <StackPanel Margin="12,8,0,4" Name="HistoryFields"/>
      </Expander>
     </StackPanel>
    </ScrollViewer>
   </TabItem>
  </TabControl>
  <Grid Grid.Row="2" Margin="0,12,0,0">
   <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
   <ScrollViewer MaxHeight="96" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled"><TextBlock Name="Summary" TextWrapping="Wrap" AutomationProperties.Name="Resumo do escopo efetivo" Foreground="#57606a"/></ScrollViewer>
   <TextBlock Grid.Row="1" Name="Validation" Foreground="#a40e26" TextWrapping="Wrap" Margin="0,4,0,8"/>
   <DockPanel Grid.Row="2" LastChildFill="False">
    <Button DockPanel.Dock="Left" Name="Reset" Content="Restaurar padrão" Margin="0"/>
    <Button DockPanel.Dock="Right" Name="Apply" Content="Aplicar" IsDefault="True" Background="#1f883d" Foreground="White" FontWeight="SemiBold"/>
    <Button DockPanel.Dock="Right" Name="Cancel" Content="Cancelar" IsCancel="True"/>
   </DockPanel>
  </Grid>
 </Grid>
</Window>
'@
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($xaml))
    try{$window=[Windows.Markup.XamlReader]::Load($reader)}finally{$reader.Dispose()}
    if($Owner){$window.Owner=$Owner}else{$window.WindowStartupLocation='CenterScreen'}
    $workArea=[Windows.SystemParameters]::WorkArea
    $window.MinWidth=[Math]::Min($window.MinWidth,$workArea.Width)
    $window.MinHeight=[Math]::Min($window.MinHeight,$workArea.Height)
    $window.MaxWidth=$workArea.Width
    $window.MaxHeight=$workArea.Height
    $controls=@{}
    foreach($name in @('Tabs','FormatOperator','Search','Formats','ExtraExtensions','ReviewVersion','ReviewEol','Definitions','ComponentOperator','Components','VersionSection','VersionMode','CommentSection','CommentFields','HistorySection','HistoryFields','Summary','Validation','Reset','Apply','Cancel')){$controls[$name]=$window.FindName($name)}
    [Windows.Controls.ToolTipService]::SetShowOnDisabled($controls.Definitions,$true)
    foreach($name in @('VersionSection','CommentSection','HistorySection')){[Windows.Controls.ToolTipService]::SetShowOnDisabled($controls[$name],$true)}
    $operators=[ordered]@{All='Tudo';Only='Apenas';Except='Exceto'}
    $sides=[ordered]@{Both='Ambos os lados';A='Lado A';B='Lado B'}
    $versions=[ordered]@{All='Considerar todas as alterações';NoCounterpart='Definitions sem contraparte (versão disponível)';Changed='Apenas Definitions com alteração da versão';OnlyVersion='Apenas Definitions com alteração exclusiva da versão';ExceptChanged='Exceto Definitions com alteração da versão';ExceptOnlyVersion='Exceto Definitions com alteração exclusiva da versão'}
    $state=[pscustomobject]@{updating=$true;result=$null;effective=$null}
    $categoryNodes=@{};$categoryChecks=@{};$formatChecks=@{};$formatNodes=@{};$componentChecks=@{}
    $catalog=Get-BcScanFormatCatalog
    function Add-BcScopeChoices($Combo,$Choices){
        foreach($key in $Choices.Keys){
            $item=[Windows.Controls.ComboBoxItem]::new();$item.Content=$Choices[$key];$item.Tag=$key
            [void]$Combo.Items.Add($item)
        }
        $Combo.SelectedIndex=0
    }
    function Set-BcScopeChoice($Combo,[string]$Key){
        foreach($item in $Combo.Items){if($item.Tag -eq $Key){$Combo.SelectedItem=$item;return}}
        $Combo.SelectedIndex=0
    }
    function Add-BcScopeLabel($Panel,[string]$Text){
        $label=[Windows.Controls.TextBlock]::new();$label.Text=$Text;$label.Margin=[Windows.Thickness]::new(0,6,0,4)
        [void]$Panel.Children.Add($label)
    }
    function Add-BcScopeCombo($Panel,[string]$Key,[string]$Label,$Choices){
        Add-BcScopeLabel $Panel $Label
        $combo=[Windows.Controls.ComboBox]::new()
        [Windows.Automation.AutomationProperties]::SetName($combo,$Label)
        Add-BcScopeChoices $combo $Choices
        $controls[$Key]=$combo;[void]$Panel.Children.Add($combo)
    }
    function Add-BcScopeText($Panel,[string]$Key,[string]$Label){
        Add-BcScopeLabel $Panel $Label
        $box=[Windows.Controls.TextBox]::new()
        [Windows.Automation.AutomationProperties]::SetName($box,$Label)
        $controls[$Key]=$box;[void]$Panel.Children.Add($box)
    }
    function Add-BcScopeCriterion($Panel,[string]$Op,[string]$Field,[string]$Label){
        Add-BcScopeCombo $Panel $Op ($Label+' — operador') $operators
        Add-BcScopeText $Panel $Field $Label
    }
    Add-BcScopeChoices $controls.ReviewVersion ([ordered]@{Consider='Considerar alteração da versão do editor';Disregard='Desconsiderar somente alteração do valor da versão do editor'})
    Add-BcScopeChoices $controls.ReviewEol ([ordered]@{Consider='Considerar divergências EOL';Disregard='Desconsiderar somente convenção EOL'})
    Add-BcScopeChoices $controls.FormatOperator $operators
    Add-BcScopeChoices $controls.ComponentOperator $operators
    Add-BcScopeChoices $controls.VersionMode $versions
    Add-BcScopeCriterion $controls.CommentFields 'CommentOperator' 'CommentText' 'Texto do comentário'
    Add-BcScopeCombo $controls.CommentFields 'CommentSide' 'Pesquisar comentários em' $sides
    Add-BcScopeCombo $controls.HistoryFields 'UserOperator' 'Usuário — operador' ([ordered]@{All='Tudo';Only='Igual a';Except='Diferente de'})
    Add-BcScopeText $controls.HistoryFields 'UserText' 'Usuário (identificador completo)'
    Add-BcScopeCriterion $controls.HistoryFields 'AttributeOperator' 'AttributeText' 'Atributo (Parent/@Name)'
    Add-BcScopeCriterion $controls.HistoryFields 'HistoryTextOperator' 'HistoryText' 'Texto livre'
    Add-BcScopeCombo $controls.HistoryFields 'PeriodOperator' 'Período — operador' $operators
    Add-BcScopeText $controls.HistoryFields 'DateFrom' 'De (dd/mm/aaaa ou aaaa-mm-dd)'
    Add-BcScopeText $controls.HistoryFields 'DateTo' 'Até (dd/mm/aaaa ou aaaa-mm-dd)'
    $dateHelp='Compara a data de calendário registrada no atributo Timestamp do History.log. Inclui os dias inicial e final inteiros, sem converter o fuso. Datas não reconhecidas ficam inconclusivas.'
    $controls.DateFrom.ToolTip=$dateHelp;$controls.DateTo.ToolTip=$dateHelp
    Add-BcScopeLabel $controls.HistoryFields 'Período inclusivo; usa a data registrada no histórico, não a data do arquivo.'
    Add-BcScopeCombo $controls.HistoryFields 'HistorySide' 'Pesquisar histórico em' $sides
    Add-BcScopeCombo $controls.HistoryFields 'HistoryRecords' 'Registros' ([ordered]@{All='Todos os registros';Different='Somente registros divergentes'})
    function Update-BcScopeCategory([string]$Category){
        $count=0
        foreach($key in $catalog[$Category]){if($formatChecks[$key].IsChecked -eq $true){$count++}}
        $check=$categoryChecks[$Category]
        if($count -eq 0){$check.IsChecked=$false}elseif($count -eq $catalog[$Category].Count){$check.IsChecked=$true}else{$check.IsChecked=$null}
    }
    foreach($category in $catalog.Keys){
        $node=[Windows.Controls.TreeViewItem]::new()
        $check=[Windows.Controls.CheckBox]::new();$check.Content=$category;$check.Tag=$category
        # IsThreeState false prevents user cycling through a non-actionable partial
        # state; null is assigned programmatically from children.
        $node.Header=$check;$categoryNodes[$category]=$node;$categoryChecks[$category]=$check
        [void]$controls.Formats.Items.Add($node)
        foreach($key in $catalog[$category]){
            $child=[Windows.Controls.TreeViewItem]::new()
            $leaf=[Windows.Controls.CheckBox]::new();$leaf.Content=Get-BcScanFormatLabel $key;$leaf.Tag=$category
            $child.Header=$leaf;$formatChecks[$key]=$leaf;$formatNodes[$key]=$child
            [void]$node.Items.Add($child)
            $leaf.Add_Click({param($sender,$eventArgs) if(-not $state.updating){Update-BcScopeCategory ([string]$sender.Tag);Update-BcScopeWindow}})
        }
        $check.Add_Click({
            param($sender,$eventArgs)
            if($state.updating){return}
            $state.updating=$true
            try{foreach($key in $catalog[[string]$sender.Tag]){$formatChecks[$key].IsChecked=($sender.IsChecked -eq $true)};Update-BcScopeCategory ([string]$sender.Tag)}
            finally{$state.updating=$false}
            Update-BcScopeWindow
        })
    }
    $componentCatalog=Get-BcScanComponentCatalog
    foreach($key in $componentCatalog.Keys){
        $check=[Windows.Controls.CheckBox]::new();$check.Content=$componentCatalog[$key];$check.Margin=[Windows.Thickness]::new(0,4,0,0)
        $componentChecks[$key]=$check;[void]$controls.Components.Children.Add($check)
        $check.Add_Click({if(-not $state.updating){Update-BcScopeWindow}})
    }
    $choiceFields=@('FormatOperator','ReviewVersion','ReviewEol','ComponentOperator','VersionMode','CommentOperator','CommentSide','UserOperator','AttributeOperator','HistoryTextOperator','PeriodOperator','HistorySide','HistoryRecords')
    $textFields=@('ExtraExtensions','CommentText','UserText','AttributeText','HistoryText','DateFrom','DateTo')
    function Get-BcScopeWindowDraft {
        $draft=New-BcScanScopeDraft
        foreach($key in $choiceFields){$draft[$key]=[string]$controls[$key].SelectedItem.Tag}
        foreach($key in $textFields){$draft[$key]=[string]$controls[$key].Text}
        $draft.FormatKeys=@(foreach($category in $catalog.Keys){foreach($key in $catalog[$category]){if($formatChecks[$key].IsChecked -eq $true){$key}}})
        $draft.ComponentKeys=@(foreach($key in $componentCatalog.Keys){if($componentChecks[$key].IsChecked -eq $true){$key}})
        return $draft
    }
    function Set-BcScopeWindowDraft($Draft){
        $state.updating=$true
        try{
            $defaults=New-BcScanScopeDraft
            if($Draft){foreach($key in $defaults.Clone().Keys){if($Draft.Contains($key)){$defaults[$key]=$Draft[$key]}}}
            foreach($key in $choiceFields){Set-BcScopeChoice $controls[$key] $defaults[$key]}
            foreach($key in $textFields){$controls[$key].Text=($defaults[$key] -join '; ')}
            foreach($key in $formatChecks.Keys){$formatChecks[$key].IsChecked=($key -in $defaults.FormatKeys)}
            foreach($category in $catalog.Keys){Update-BcScopeCategory $category}
            foreach($key in $componentChecks.Keys){$componentChecks[$key].IsChecked=($key -in $defaults.ComponentKeys)}
        }finally{$state.updating=$false}
        Update-BcScopeWindow
    }
    function Update-BcScopeWindow {
        if($state.updating){return}
        $draft=Get-BcScopeWindowDraft
        $formatsActive=$draft.FormatOperator -ne 'All'
        foreach($key in @('Formats','Search','ExtraExtensions')){$controls[$key].IsEnabled=$formatsActive}
        $definitionActive=$false
        try{
            $formatOnly=Resolve-BcScanScope @{FormatOperator=$draft.FormatOperator;FormatKeys=$draft.FormatKeys;ExtraExtensions=$draft.ExtraExtensions}
            $definitionActive=Test-BcScanDefinitionApplicable $formatOnly
        }catch{}
        if(-not $definitionActive -and $controls.Definitions.IsSelected){$controls.Tabs.SelectedIndex=0}
        $controls.ReviewVersion.IsEnabled=$definitionActive -and (Test-BcScanOperatorMatch $draft.ComponentOperator ($draft.ComponentKeys -contains 'Main'))
        $controls.Definitions.IsEnabled=$definitionActive
        $controls.Definitions.ToolTip=if($definitionActive){'Configuração de ZIPs Definitions.'}else{'O escopo geral não inclui Definitions ou a seleção é inválida.'}
        $controls.Components.IsEnabled=$definitionActive -and $draft.ComponentOperator -ne 'All'
        $applicable=@{}
        foreach($key in $componentCatalog.Keys){$applicable[$key]=$definitionActive -and (Test-BcScanOperatorMatch $draft.ComponentOperator ($draft.ComponentKeys -contains $key))}
        foreach($section in @(@('VersionSection','Main'),@('CommentSection','Comments'),@('HistorySection','History'))){
            $controls[$section[0]].IsEnabled=$applicable[$section[1]]
            $controls[$section[0]].ToolTip=if($applicable[$section[1]]){$null}else{'O componente necessário está fora do escopo.'}
        }
        $controls.CommentText.IsEnabled=$applicable.Comments -and $draft.CommentOperator -ne 'All'
        $controls.CommentSide.IsEnabled=$controls.CommentText.IsEnabled
        foreach($pair in @(@('UserOperator','UserText'),@('AttributeOperator','AttributeText'),@('HistoryTextOperator','HistoryText'))){$controls[$pair[1]].IsEnabled=$applicable.History -and $draft[$pair[0]] -ne 'All'}
        $controls.DateFrom.IsEnabled=$applicable.History -and $draft.PeriodOperator -ne 'All'
        $controls.DateTo.IsEnabled=$controls.DateFrom.IsEnabled
        $state.effective=$null
        try{
            $state.effective=Resolve-BcScanScope $draft
            $controls.Summary.Text=Get-BcScanScopeSummary $state.effective
            $controls.Validation.Text='';$controls.Apply.IsEnabled=$true
        }catch{
            $controls.Summary.Text='Ajuste a configuração para obter o escopo efetivo.'
            $controls.Validation.Text=$_.Exception.Message;$controls.Apply.IsEnabled=$false
        }
    }
    $controls.Search.Add_TextChanged({
        $query=$controls.Search.Text.Trim()
        foreach($category in $catalog.Keys){
            $parentMatch=$category.IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0
            $any=$false
            foreach($key in $catalog[$category]){
                $match=$parentMatch -or ([string]$formatChecks[$key].Content).IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0
                $formatNodes[$key].Visibility=if($match){'Visible'}else{'Collapsed'}
                if($match){$any=$true}
            }
            $categoryNodes[$category].Visibility=if($any){'Visible'}else{'Collapsed'}
            if($any -and $query){$categoryNodes[$category].IsExpanded=$true}
        }
    })
    foreach($key in $choiceFields){$controls[$key].Add_SelectionChanged({if(-not $state.updating){Update-BcScopeWindow}})}
    foreach($key in $textFields){$controls[$key].Add_TextChanged({if(-not $state.updating){Update-BcScopeWindow}})}
    $controls.Reset.Add_Click({$controls.Search.Text='';Set-BcScopeWindowDraft (New-BcScanScopeDraft);$controls.Tabs.SelectedIndex=0})
    $controls.Apply.Add_Click({
        try{
            $draft=Get-BcScopeWindowDraft
            $effective=Resolve-BcScanScope $draft
            $state.result=[pscustomobject]@{Draft=$draft;Effective=$effective}
            if(-not $EngineeringInteractionTest){$window.DialogResult=$true}
        }catch{$state.result=$null;$controls.Validation.Text=$_.Exception.Message}
    })
    $controls.Cancel.Add_Click({$state.result=$null;if(-not $EngineeringInteractionTest){$window.Close()}})
    Set-BcScopeWindowDraft $PreviousDraft
    if($EngineeringInteractionTest){
        try{& $EngineeringInteractionTest $window $controls $state $categoryChecks $formatChecks $componentChecks|Out-Null}
        finally{$window.Close()}
        return $state.result
    }
    if($window.ShowDialog() -eq $true){return $state.result}
}
