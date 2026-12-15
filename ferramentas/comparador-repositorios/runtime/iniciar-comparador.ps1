# Experimental standalone graphical launcher. Trusted local preparation precedes
# selection of A/B; no external dependencies, downloads, or automatic exports.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
if([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT -or
   [Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'Use Windows PowerShell 5.1 ou PowerShell 7 em STA.'}
$project=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
. (Join-Path $project 'compartilhado/recursos-tecnicos/gerenciador.ps1')
$arch=switch -CaseSensitive ($env:PROCESSOR_ARCHITECTURE){'AMD64'{'x64'} 'ARM64'{'arm64'} 'x86'{'x86'} default{throw 'Arquitetura não suportada.'}}
$plan=Get-BcResourcePlan -ProjectDirectory $project -ToolId comparador-repositorios -Architecture $arch
if($plan.status -cne 'NoDependencies'){throw 'Dependência externa não homologada; inicialização interrompida.'}
& (Join-Path $PSScriptRoot 'initialize-comparator.ps1')|Out-Null
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Windows.Forms
. (Join-Path $PSScriptRoot 'current-comparison.ps1')
. (Join-Path $PSScriptRoot 'comparison-worker.ps1')
. (Join-Path $PSScriptRoot 'viewer.ps1')
function Select-BcFolder([string]$Description){
    $dialog=[Windows.Forms.FolderBrowserDialog]::new()
    try{
        $dialog.Description=$Description;$dialog.ShowNewFolderButton=$false
        if($dialog.ShowDialog() -eq [Windows.Forms.DialogResult]::OK){return $dialog.SelectedPath}
    }finally{$dialog.Dispose()}
}
function Show-BcWorkerProgress($Worker){
    $window=[Windows.Window]::new();$window.Title='Comparação em execução';$window.Width=560;$window.Height=200
    $window.WindowStartupLocation='CenterScreen';$window.ResizeMode='NoResize'
    $panel=[Windows.Controls.StackPanel]::new();$panel.Margin=[Windows.Thickness]::new(18)
    $label=[Windows.Controls.TextBlock]::new();$label.Text='Preparando inventário...';$label.TextWrapping='Wrap'
    $bar=[Windows.Controls.ProgressBar]::new();$bar.Height=18;$bar.Margin=[Windows.Thickness]::new(0,12,0,12);$bar.IsIndeterminate=$true
    $cancel=[Windows.Controls.Button]::new();$cancel.Content='Cancelar';$cancel.Width=110
    [void]$panel.Children.Add($label);[void]$panel.Children.Add($bar);[void]$panel.Children.Add($cancel);$window.Content=$panel
    $timer=[Windows.Threading.DispatcherTimer]::new();$timer.Interval=[TimeSpan]::FromMilliseconds(200)
    $state=[pscustomobject]@{done=$false;cancelled=$false;result=$null;error=$null}
    $cancel.Add_Click({
        $state.cancelled=$true;Stop-BcComparisonWorker $Worker
        $cancel.IsEnabled=$false;$label.Text='Cancelamento solicitado. Encerrando operação em andamento.'
    })
    $window.Add_Closing({
        param($sender,$eventArgs)
        if(-not $state.done){
            $eventArgs.Cancel=$true;$state.cancelled=$true;Stop-BcComparisonWorker $Worker
            $cancel.IsEnabled=$false;$label.Text='Cancelamento solicitado. Encerrando operação em andamento.'
        }
    })
    $timer.Add_Tick({
        if($Worker.async.IsCompleted){
            $timer.Stop()
            try{$state.result=Complete-BcComparisonWorker $Worker}catch{$state.error=$_.Exception.Message}
            $state.done=$true;$window.Close();return
        }
        if(-not $state.cancelled){
            $records=$Worker.powerShell.Streams.Progress
            try{
                if($records.Count -gt 0){
                    $record=$records[$records.Count-1]
                    $label.Text=$record.Activity+' — '+$record.StatusDescription
                    $bar.IsIndeterminate=$record.PercentComplete -lt 0
                    if(-not $bar.IsIndeterminate){$bar.Value=$record.PercentComplete}
                }
            }catch{# Transient progress collection race; next tick refreshes.
            }
        }
    })
    $timer.Start()
    try{[void]$window.ShowDialog()}
    finally{
        $timer.Stop()
        if(-not $Worker.completed){
            Stop-BcComparisonWorker $Worker
            [void]$Worker.async.AsyncWaitHandle.WaitOne()
            try{[void](Complete-BcComparisonWorker $Worker)}catch{}
        }
    }
    if($state.error){throw $state.error}
    $state.result
}
$controller=New-BcCurrentComparisonController
try{
    do{
        $a=Select-BcFolder 'Selecione o repositório A (antes). Somente leitura.'
        if(-not $a){break}
        $b=Select-BcFolder 'Selecione o repositório B (depois). Somente leitura.'
        if(-not $b){break}
        $choice=[Windows.MessageBox]::Show('Usar arquivo temporário em diretório separado? Sim: selecionar workspace. Não: RAM com limite de 64 MiB.','Armazenamento experimental','YesNoCancel','Question')
        if($choice -eq [Windows.MessageBoxResult]::Cancel){break}
        $params=@{Controller=$controller;A=$a;B=$b}
        if($choice -eq [Windows.MessageBoxResult]::Yes){
            $dest=Select-BcFolder 'Selecione um diretório existente fora de A e B para o workspace.'
            if(-not $dest){break};$params.WorkspaceDirectory=$dest
        }
        $attempt=Show-BcWorkerProgress (Start-BcComparisonWorker @params)
        if($attempt.replaced){
            Show-BcComparisonViewer $controller.current
        }else{
            [void][Windows.MessageBox]::Show(('Tentativa: '+$attempt.attempt.status+[Environment]::NewLine+$attempt.attempt.diagnostic),'Comparação não concluída')
            if($controller.current -and [Windows.MessageBox]::Show('Consultar resultado anterior? Ele não representa a nova tentativa.','Resultado anterior','YesNo','Question') -eq [Windows.MessageBoxResult]::Yes){
                Show-BcComparisonViewer $controller.current
            }
        }
    }while([Windows.MessageBox]::Show('Executar nova comparação?','Central BC','YesNo','Question') -eq [Windows.MessageBoxResult]::Yes)
}finally{Close-BcCurrentComparisonController $controller}
