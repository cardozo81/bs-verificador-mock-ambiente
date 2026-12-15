# Native WPF input shared by comparison setup and voluntary ZIP export.
# No path creation, source content reads, clipboard polling or persistent preferences.
function Resolve-BcSelectedFolder {
    param([AllowEmptyString()][string]$Text,[string]$Label)
    if([string]::IsNullOrWhiteSpace($Text)){throw ('Informe '+$Label+'.')}
    # Explorer "Copy as path" may surround the literal path with double quotes.
    if($Text.Length -ge 2 -and $Text[0] -eq [char]34 -and $Text[$Text.Length-1] -eq [char]34){
        $Text=$Text.Substring(1,$Text.Length-2)
    }
    try{$path=[CentralBC.Comparator.ReadOnlyFiles]::LocalPath($Text)}
    catch{throw ($Label+': informe um caminho absoluto de unidade local, sem curingas ou segmentos ambíguos.')}
    if(-not [IO.Directory]::Exists($path)){throw ($Label+': selecione um diretório existente e acessível.')}
    return $path
}
function Select-BcNativeFolder {
    param([string]$Title,[string]$Current,$Owner)
    $initial=$null
    if($Current){try{$initial=Resolve-BcSelectedFolder $Current 'pasta inicial'}catch{}}
    # WPF OpenFolderDialog is available on newer .NET; keep Windows PowerShell 5.1 fallback.
    $modern='Microsoft.Win32.OpenFolderDialog' -as [type]
    if($null -ne $modern){
        $dialog=[Activator]::CreateInstance($modern)
        $dialog.Title=$Title;$dialog.Multiselect=$false
        if($initial){$dialog.InitialDirectory=$initial}
        if($dialog.ShowDialog($Owner) -eq $true){return $dialog.FolderName}
        return
    }
    Add-Type -AssemblyName System.Windows.Forms
    $dialog=[Windows.Forms.FolderBrowserDialog]::new()
    try{
        $dialog.Description=$Title;$dialog.ShowNewFolderButton=$false
        if($initial){$dialog.SelectedPath=$initial}
        if($dialog.ShowDialog() -eq [Windows.Forms.DialogResult]::OK){return $dialog.SelectedPath}
    }finally{$dialog.Dispose()}
}
# MiB accepts decimal point or comma, but no grouping or rounding of bytes.
function ConvertTo-BcEvidenceLimitBytes {
    param([string]$Text,[bool]$Ram)
    if($Text -notmatch '^[0-9]+([.,][0-9]+)?
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Compare','Export')][string]$Mode,
        [string]$RootA,[string]$RootB,[hashtable]$Limits=@{},$Owner,
        [hashtable]$PreviousSelection,[switch]$LockEvidenceLimit,
        [scriptblock]$EngineeringInteractionTest)
    if([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'WPF requer uma sessão STA.'}
    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
    $xaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Central BC" Width="820" MinWidth="620" SizeToContent="Height" WindowStartupLocation="CenterScreen" ResizeMode="CanResizeWithGrip" Background="#ffffff" Foreground="#1f2328" FontFamily="Segoe UI" FontSize="13">
 <Window.Resources>
  <Style TargetType="TextBox"><Setter Property="Padding" Value="8,6"/><Setter Property="BorderBrush" Value="#8c959f"/><Setter Property="VerticalContentAlignment" Value="Center"/><Setter Property="HorizontalScrollBarVisibility" Value="Auto"/></Style>
  <Style TargetType="Button"><Setter Property="Padding" Value="12,6"/><Setter Property="MinWidth" Value="100"/><Setter Property="Margin" Value="8,0,0,0"/></Style>
  <Style TargetType="Label"><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Padding" Value="0,0,0,5"/></Style>
 </Window.Resources>
 <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled"><StackPanel Margin="24">
  <TextBlock Name="Heading" FontSize="22" FontWeight="SemiBold"/>
  <TextBlock Name="Intro" TextWrapping="Wrap" Foreground="#57606a" Margin="0,6,0,18"/>
  <StackPanel Name="Sources">
   <Label Target="{Binding ElementName=PathA}" Content="Repositório _A"/>
   <Grid Margin="0,0,0,12"><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <TextBox Name="PathA" AutomationProperties.Name="Caminho do repositório A" ToolTip="Digite ou cole o caminho absoluto"/>
    <Button Name="BrowseA" Grid.Column="1" Content="Procurar..." AutomationProperties.Name="Procurar repositório A" Tag="PathA"/>
   </Grid>
   <DockPanel Margin="0,0,0,4"><Button Name="Swap" DockPanel.Dock="Right" Content="Inverter A/B" MinWidth="110"/><Label Target="{Binding ElementName=PathB}" Content="Repositório _B"/></DockPanel>
   <Grid Margin="0,0,0,12"><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <TextBox Name="PathB" AutomationProperties.Name="Caminho do repositório B" ToolTip="Digite ou cole o caminho absoluto"/>
    <Button Name="BrowseB" Grid.Column="1" Content="Procurar..." AutomationProperties.Name="Procurar repositório B" Tag="PathB"/>
   </Grid>
   <TextBlock Text="Armazenamento das evidências" FontWeight="SemiBold" Margin="0,4,0,6"/>
   <WrapPanel Margin="0,0,0,12"><RadioButton Name="Disk" GroupName="Storage" Content="Arquivo temporário" IsChecked="True" Margin="0,0,24,0"/><RadioButton Name="Ram" GroupName="Storage" Content="RAM"/></WrapPanel>
   <TextBlock Name="StorageNote" TextWrapping="Wrap" Foreground="#57606a" Margin="0,0,0,8"/>
   <WrapPanel Margin="0,0,0,12"><Label Target="{Binding ElementName=Quota}" Content="Limite de evidências (MiB)" VerticalAlignment="Center" Margin="0,0,10,0"/><TextBox Name="Quota" Width="170" AutomationProperties.Name="Limite de evidências em MiB"/></WrapPanel>
  </StackPanel>
  <StackPanel Name="Destination">
   <Label Name="DestinationLabel" Target="{Binding ElementName=PathDestination}" Content="Pasta _temporária"/>
   <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <TextBox Name="PathDestination" AutomationProperties.Name="Caminho do diretório de destino" ToolTip="Digite ou cole o caminho absoluto"/>
    <Button Name="BrowseDestination" Grid.Column="1" Content="Procurar..." AutomationProperties.Name="Procurar diretório de destino" Tag="PathDestination"/>
   </Grid>
   <TextBlock Name="DestinationNote" Text="Escolha uma pasta local existente, fora de A e B." TextWrapping="Wrap" Foreground="#57606a" Margin="0,5,0,0"/><TextBlock Name="DiskSpace" TextWrapping="Wrap" Foreground="#57606a" Margin="0,4,0,0"/>
  </StackPanel>
  <TextBlock Name="Validation" AutomationProperties.Name="Validação dos caminhos" Foreground="#a40e26" TextWrapping="Wrap" Margin="0,14,0,8"/>
  <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
   <Button Name="Cancel" Content="Cancelar" IsCancel="True"/>
   <Button Name="Accept" Content="Comparar" IsDefault="True" Background="#1f883d" Foreground="White" BorderBrush="#1a7f37" FontWeight="SemiBold"/>
  </StackPanel>
 </StackPanel></ScrollViewer>
</Window>
'@
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($xaml))
    try{$window=[Windows.Markup.XamlReader]::Load($reader)}finally{$reader.Dispose()}
    if($null -ne $Owner){$window.Owner=$Owner;$window.WindowStartupLocation='CenterOwner'}
    $controls=@{}
    foreach($name in @('Heading','Intro','Sources','PathA','PathB','BrowseA','BrowseB','Disk','Ram','StorageNote','Swap','Quota','DiskSpace','Destination','DestinationLabel','PathDestination','BrowseDestination','DestinationNote','Validation','Accept','Cancel')){
        $controls[$name]=$window.FindName($name)
        if($null -eq $controls[$name]){throw ('Controle de seleção ausente: '+$name)}
    }
    $window.MaxHeight=[Windows.SystemParameters]::WorkArea.Height
    $state=[pscustomobject]@{selection=$null;storageMode='Disk';ramText='';diskText=''}
    if($Mode -ceq 'Compare'){
        $window.Title='Central BC - Nova comparação'
        $controls.Heading.Text='Nova comparação A/B'
        $controls.Intro.Text='Digite, cole ou arraste uma pasta do Explorer para cada campo, ou use Procurar. Os repositórios serão acessados somente para leitura.'
        $controls.PathA.Text=$RootA;$controls.PathB.Text=$RootB
        [Windows.Automation.AutomationProperties]::SetName($controls.PathDestination,'Caminho da pasta temporária')
        $ramLimit=if($Limits.ContainsKey('MaxEvidenceBytes')){$Limits.MaxEvidenceBytes}else{67108864}
        $diskLimit=if($Limits.ContainsKey('MaxEvidenceBytes')){$Limits.MaxEvidenceBytes}else{1073741824}
        $state.ramText=Format-BcEvidenceLimitMiB $ramLimit
        $state.diskText=Format-BcEvidenceLimitMiB $diskLimit
        if($PreviousSelection){
            $controls.PathA.Text=$PreviousSelection.A;$controls.PathB.Text=$PreviousSelection.B
            if($PreviousSelection.ContainsKey('WorkspaceDirectory')){
                $controls.PathDestination.Text=$PreviousSelection.WorkspaceDirectory
                if(-not $LockEvidenceLimit -and $PreviousSelection.ContainsKey('MaxEvidenceBytes')){$state.diskText=Format-BcEvidenceLimitMiB $PreviousSelection.MaxEvidenceBytes}
            }else{
                $controls.Ram.IsChecked=$true;$controls.Destination.IsEnabled=$false;$state.storageMode='RAM'
                if(-not $LockEvidenceLimit -and $PreviousSelection.ContainsKey('MaxEvidenceBytes')){$state.ramText=Format-BcEvidenceLimitMiB $PreviousSelection.MaxEvidenceBytes}
            }
        }
        $controls.Quota.Text=if($state.storageMode -ceq 'RAM'){$state.ramText}else{$state.diskText}
        $controls.Quota.IsReadOnly=[bool]$LockEvidenceLimit
        $controls.StorageNote.Text='RAM: até 256 MiB. Arquivo temporário: até 8192 MiB físicos. O temporário é descartado ao encerrar a sessão.'
        if($LockEvidenceLimit){$controls.StorageNote.Text+=' Limite fixado pelo argumento explícito de inicialização.'}
        $controls.Ram.Add_Checked({
            if($state.storageMode -ceq 'Disk'){$state.diskText=$controls.Quota.Text}
            $state.storageMode='RAM';$controls.Quota.Text=$state.ramText
            $controls.Destination.IsEnabled=$false;$controls.Validation.Text='';$controls.DiskSpace.Text=''
        })
        $controls.Disk.Add_Checked({
            if($state.storageMode -ceq 'RAM'){$state.ramText=$controls.Quota.Text}
            $state.storageMode='Disk';$controls.Quota.Text=$state.diskText
            $controls.Destination.IsEnabled=$true;$controls.Validation.Text=''
        })
        $controls.Swap.Add_Click({
            $first=$controls.PathA.Text;$controls.PathA.Text=$controls.PathB.Text;$controls.PathB.Text=$first;$controls.Validation.Text=''
        })
    }else{
        $window.Title='Central BC - Exportar ZIP'
        $controls.Heading.Text='Exportar resultado'
        $controls.Intro.Text='O ZIP pode conter dados internos. Confirme o destino autorizado; a exportação é voluntária e não sobrescreve arquivos.'
        $controls.Sources.Visibility='Collapsed'
        $controls.DestinationLabel.Content='Pasta do _resultado'
        $controls.Accept.Content='Exportar ZIP'
    }
    function Update-BcDiskSpace {
        $controls.DiskSpace.Text=''
        if($Mode -ceq 'Compare' -and $controls.Ram.IsChecked){return}
        try{
            $folder=Resolve-BcSelectedFolder $controls.PathDestination.Text 'Destino'
            $free=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($folder)).AvailableFreeSpace
            $message=('Espaço livre observado: {0:N1} MiB.' -f ($free/1MB))
            if($Mode -ceq 'Compare'){
                $quota=ConvertTo-BcEvidenceLimitBytes $controls.Quota.Text $false
                if($free -lt $quota){$message+=' Atenção: espaço livre inferior ao limite de evidências.'}
            }
            $controls.DiskSpace.Text=$message
        }catch{}
    }
    foreach($name in @('PathA','PathB','PathDestination')){
        $controls[$name].AllowDrop=$true
        $controls[$name].Add_PreviewDragOver({
            param($sender,$e)
            $e.Effects=[Windows.DragDropEffects]::None
            if($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)){$e.Effects=[Windows.DragDropEffects]::Copy}
            $e.Handled=$true
        })
        $controls[$name].Add_PreviewDrop({
            param($sender,$e)
            try{$sender.Text=Get-BcDroppedFolder $e.Data;$controls.Validation.Text=''}
            catch{$controls.Validation.Text=$_.Exception.Message}
            $e.Handled=$true
        })
    }
    $controls.PathDestination.Add_TextChanged({Update-BcDiskSpace})
    $controls.Quota.Add_TextChanged({Update-BcDiskSpace})
    $controls.Disk.Add_Checked({Update-BcDiskSpace})
    Update-BcDiskSpace
    foreach($name in @('BrowseA','BrowseB','BrowseDestination')){
        $controls[$name].Add_Click({
            param($sender,$eventArgs)
            try{
                $field=$controls[[string]$sender.Tag]
                $title=switch([string]$sender.Tag){'PathA'{'Selecione o repositório A'} 'PathB'{'Selecione o repositório B'} default{'Selecione o diretório de destino'}}
                $chosen=Select-BcNativeFolder -Title $title -Current $field.Text -Owner $window
                if($chosen){$field.Text=$chosen;$controls.Validation.Text=''}
            }catch{$controls.Validation.Text=$_.Exception.Message}
        })
    }
    $controls.Accept.Add_Click({
        $state.selection=$null
        $field=$null
        try{
            if($Mode -ceq 'Compare'){
                $field=$controls.PathA;$a=Resolve-BcSelectedFolder $field.Text 'Repositório A'
                $field=$controls.PathB;$b=Resolve-BcSelectedFolder $field.Text 'Repositório B'
                $field=$controls.Quota
                $quota=ConvertTo-BcEvidenceLimitBytes $controls.Quota.Text ([bool]$controls.Ram.IsChecked)
                if($controls.Ram.IsChecked){
                    $state.selection=@{A=$a;B=$b;MaxEvidenceBytes=$quota}
                }else{
                    $field=$controls.PathDestination;$dest=Resolve-BcSelectedFolder $field.Text 'Pasta temporária'
                    $check=[CentralBC.Comparator.DestinationPolicy]::Observe($a,$b,$dest)
                    if($check.Status -cne 'ObservedDisjoint'){throw ('Pasta temporária recusada: '+$check.Diagnostic)}
                    $state.selection=@{A=$a;B=$b;WorkspaceDirectory=$dest;MaxEvidenceBytes=$quota}
                }
            }else{
                $field=$controls.PathDestination;$dest=Resolve-BcSelectedFolder $field.Text 'Pasta do resultado'
                $check=[CentralBC.Comparator.DestinationPolicy]::Observe($RootA,$RootB,$dest)
                if($check.Status -cne 'ObservedDisjoint'){throw ('Pasta do resultado recusada: '+$check.Diagnostic)}
                $state.selection=@{Directory=$dest}
            }
            $controls.Validation.Text=''
            if($null -eq $EngineeringInteractionTest){$window.DialogResult=$true}
        }catch{
            $state.selection=$null;$controls.Validation.Text=$_.Exception.Message
            if($null -ne $field){[void]$field.Focus()}
        }
    })
    $controls.Cancel.Add_Click({
        $state.selection=$null
        if($null -eq $EngineeringInteractionTest){$window.Close()}
    })
    if($null -ne $EngineeringInteractionTest){
        try{& $EngineeringInteractionTest $window $controls $state|Out-Null}
        finally{$window.Close()}
        return $state.selection
    }
    $window.Add_ContentRendered({if($Mode -ceq 'Compare'){[void]$controls.PathA.Focus()}else{[void]$controls.PathDestination.Focus()}})
    if($window.ShowDialog() -eq $true){return $state.selection}
}
){throw 'Informe o limite em MiB, sem separador de milhares.'}
    [decimal]$mib=0
    if(-not [decimal]::TryParse($Text.Replace(',','.'),[Globalization.NumberStyles]::AllowDecimalPoint,[Globalization.CultureInfo]::InvariantCulture,[ref]$mib)){throw 'Limite inválido.'}
    $max=if($Ram){256}else{8192}
    if($mib -le 0 -or $mib -gt $max){throw ('Limite permitido: maior que zero e até '+$max+' MiB.')}
    $bytes=$mib*1048576
    if($bytes -lt 1 -or [decimal]::Truncate($bytes) -ne $bytes){throw 'O limite precisa corresponder a bytes inteiros.'}
    return [long]$bytes
}
function Format-BcEvidenceLimitMiB([long]$Bytes){
    ([decimal]$Bytes/1048576).ToString('0.####################',[Globalization.CultureInfo]::InvariantCulture)
}
function Get-BcDroppedFolder {
    param($Data)
    if(-not $Data.GetDataPresent([Windows.DataFormats]::FileDrop)){throw 'Solte um único diretório do Explorer.'}
    $paths=@($Data.GetData([Windows.DataFormats]::FileDrop))
    if($paths.Count -ne 1){throw 'Solte um único diretório do Explorer.'}
    Resolve-BcSelectedFolder ([string]$paths[0]) 'Diretório solto'
}
function Show-BcDirectorySelection {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Compare','Export')][string]$Mode,
        [string]$RootA,[string]$RootB,[hashtable]$Limits=@{},$Owner,
        [scriptblock]$EngineeringInteractionTest)
    if([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'WPF requer uma sessão STA.'}
    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
    $xaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Central BC" Width="820" MinWidth="620" SizeToContent="Height" WindowStartupLocation="CenterScreen" ResizeMode="CanResizeWithGrip" Background="#ffffff" Foreground="#1f2328" FontFamily="Segoe UI" FontSize="13">
 <Window.Resources>
  <Style TargetType="TextBox"><Setter Property="Padding" Value="8,6"/><Setter Property="BorderBrush" Value="#8c959f"/><Setter Property="VerticalContentAlignment" Value="Center"/><Setter Property="HorizontalScrollBarVisibility" Value="Auto"/></Style>
  <Style TargetType="Button"><Setter Property="Padding" Value="12,6"/><Setter Property="MinWidth" Value="100"/><Setter Property="Margin" Value="8,0,0,0"/></Style>
  <Style TargetType="Label"><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Padding" Value="0,0,0,5"/></Style>
 </Window.Resources>
 <StackPanel Margin="24">
  <TextBlock Name="Heading" FontSize="22" FontWeight="SemiBold"/>
  <TextBlock Name="Intro" TextWrapping="Wrap" Foreground="#57606a" Margin="0,6,0,18"/>
  <StackPanel Name="Sources">
   <Label Target="{Binding ElementName=PathA}" Content="Repositório _A"/>
   <Grid Margin="0,0,0,12"><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <TextBox Name="PathA" AutomationProperties.Name="Caminho do repositório A" ToolTip="Digite ou cole o caminho absoluto"/>
    <Button Name="BrowseA" Grid.Column="1" Content="Procurar..." AutomationProperties.Name="Procurar repositório A" Tag="PathA"/>
   </Grid>
   <Label Target="{Binding ElementName=PathB}" Content="Repositório _B"/>
   <Grid Margin="0,0,0,12"><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <TextBox Name="PathB" AutomationProperties.Name="Caminho do repositório B" ToolTip="Digite ou cole o caminho absoluto"/>
    <Button Name="BrowseB" Grid.Column="1" Content="Procurar..." AutomationProperties.Name="Procurar repositório B" Tag="PathB"/>
   </Grid>
   <TextBlock Text="Armazenamento das evidências" FontWeight="SemiBold" Margin="0,4,0,6"/>
   <WrapPanel Margin="0,0,0,12"><RadioButton Name="Disk" GroupName="Storage" Content="Arquivo temporário" IsChecked="True" Margin="0,0,24,0"/><RadioButton Name="Ram" GroupName="Storage" Content="RAM"/></WrapPanel>
   <TextBlock Name="StorageNote" TextWrapping="Wrap" Foreground="#57606a" Margin="0,0,0,12"/>
  </StackPanel>
  <StackPanel Name="Destination">
   <Label Name="DestinationLabel" Target="{Binding ElementName=PathDestination}" Content="Pasta _temporária"/>
   <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <TextBox Name="PathDestination" AutomationProperties.Name="Caminho do diretório de destino" ToolTip="Digite ou cole o caminho absoluto"/>
    <Button Name="BrowseDestination" Grid.Column="1" Content="Procurar..." AutomationProperties.Name="Procurar diretório de destino" Tag="PathDestination"/>
   </Grid>
   <TextBlock Name="DestinationNote" Text="Escolha uma pasta local existente, fora de A e B." TextWrapping="Wrap" Foreground="#57606a" Margin="0,5,0,0"/>
  </StackPanel>
  <TextBlock Name="Validation" AutomationProperties.Name="Validação dos caminhos" Foreground="#a40e26" TextWrapping="Wrap" Margin="0,14,0,8"/>
  <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
   <Button Name="Cancel" Content="Cancelar" IsCancel="True"/>
   <Button Name="Accept" Content="Comparar" IsDefault="True" Background="#1f883d" Foreground="White" BorderBrush="#1a7f37" FontWeight="SemiBold"/>
  </StackPanel>
 </StackPanel>
</Window>
'@
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($xaml))
    try{$window=[Windows.Markup.XamlReader]::Load($reader)}finally{$reader.Dispose()}
    if($null -ne $Owner){$window.Owner=$Owner;$window.WindowStartupLocation='CenterOwner'}
    $controls=@{}
    foreach($name in @('Heading','Intro','Sources','PathA','PathB','BrowseA','BrowseB','Disk','Ram','StorageNote','Destination','DestinationLabel','PathDestination','BrowseDestination','DestinationNote','Validation','Accept','Cancel')){
        $controls[$name]=$window.FindName($name)
        if($null -eq $controls[$name]){throw ('Controle de seleção ausente: '+$name)}
    }
    $state=[pscustomobject]@{selection=$null}
    if($Mode -ceq 'Compare'){
        $window.Title='Central BC - Nova comparação'
        $controls.Heading.Text='Nova comparação A/B'
        $controls.Intro.Text='Digite ou cole os caminhos diretamente, ou use Procurar. Os repositórios serão acessados somente para leitura.'
        $controls.PathA.Text=$RootA;$controls.PathB.Text=$RootB
        [Windows.Automation.AutomationProperties]::SetName($controls.PathDestination,'Caminho da pasta temporária')
        $ramLimit=if($Limits.ContainsKey('MaxEvidenceBytes')){$Limits.MaxEvidenceBytes}else{67108864}
        $diskLimit=if($Limits.ContainsKey('MaxEvidenceBytes')){$Limits.MaxEvidenceBytes}else{1073741824}
        $controls.StorageNote.Text=('RAM: {0:N1} MiB (máximo 256 MiB). Arquivo temporário: {1:N1} MiB de evidências físicas. O temporário é descartado ao encerrar a sessão.' -f ($ramLimit/1MB),($diskLimit/1MB))
        $controls.Ram.Add_Checked({$controls.Destination.IsEnabled=$false;$controls.Validation.Text=''})
        $controls.Disk.Add_Checked({$controls.Destination.IsEnabled=$true;$controls.Validation.Text=''})
    }else{
        $window.Title='Central BC - Exportar ZIP'
        $controls.Heading.Text='Exportar resultado'
        $controls.Intro.Text='O ZIP pode conter dados internos. Confirme o destino autorizado; a exportação é voluntária e não sobrescreve arquivos.'
        $controls.Sources.Visibility='Collapsed'
        $controls.DestinationLabel.Content='Pasta do _resultado'
        $controls.Accept.Content='Exportar ZIP'
    }
    foreach($name in @('BrowseA','BrowseB','BrowseDestination')){
        $controls[$name].Add_Click({
            param($sender,$eventArgs)
            try{
                $field=$controls[[string]$sender.Tag]
                $title=switch([string]$sender.Tag){'PathA'{'Selecione o repositório A'} 'PathB'{'Selecione o repositório B'} default{'Selecione o diretório de destino'}}
                $chosen=Select-BcNativeFolder -Title $title -Current $field.Text -Owner $window
                if($chosen){$field.Text=$chosen;$controls.Validation.Text=''}
            }catch{$controls.Validation.Text=$_.Exception.Message}
        })
    }
    $controls.Accept.Add_Click({
        $state.selection=$null
        $field=$null
        try{
            if($Mode -ceq 'Compare'){
                $field=$controls.PathA;$a=Resolve-BcSelectedFolder $field.Text 'Repositório A'
                $field=$controls.PathB;$b=Resolve-BcSelectedFolder $field.Text 'Repositório B'
                if($controls.Ram.IsChecked){
                    if($Limits.ContainsKey('MaxEvidenceBytes') -and $Limits.MaxEvidenceBytes -gt 268435456){$field=$controls.Ram;throw 'O limite configurado excede 256 MiB em RAM. Use arquivo temporário ou ajuste o limite.'}
                    $state.selection=@{A=$a;B=$b}
                }else{
                    $field=$controls.PathDestination;$dest=Resolve-BcSelectedFolder $field.Text 'Pasta temporária'
                    $check=[CentralBC.Comparator.DestinationPolicy]::Observe($a,$b,$dest)
                    if($check.Status -cne 'ObservedDisjoint'){throw ('Pasta temporária recusada: '+$check.Diagnostic)}
                    $state.selection=@{A=$a;B=$b;WorkspaceDirectory=$dest}
                }
            }else{
                $field=$controls.PathDestination;$dest=Resolve-BcSelectedFolder $field.Text 'Pasta do resultado'
                $check=[CentralBC.Comparator.DestinationPolicy]::Observe($RootA,$RootB,$dest)
                if($check.Status -cne 'ObservedDisjoint'){throw ('Pasta do resultado recusada: '+$check.Diagnostic)}
                $state.selection=@{Directory=$dest}
            }
            $controls.Validation.Text=''
            if($null -eq $EngineeringInteractionTest){$window.DialogResult=$true}
        }catch{
            $state.selection=$null;$controls.Validation.Text=$_.Exception.Message
            if($null -ne $field){[void]$field.Focus()}
        }
    })
    $controls.Cancel.Add_Click({
        $state.selection=$null
        if($null -eq $EngineeringInteractionTest){$window.Close()}
    })
    if($null -ne $EngineeringInteractionTest){
        try{& $EngineeringInteractionTest $window $controls $state|Out-Null}
        finally{$window.Close()}
        return $state.selection
    }
    $window.Add_ContentRendered({if($Mode -ceq 'Compare'){[void]$controls.PathA.Focus()}else{[void]$controls.PathDestination.Focus()}})
    if($window.ShowDialog() -eq $true){return $state.selection}
}
