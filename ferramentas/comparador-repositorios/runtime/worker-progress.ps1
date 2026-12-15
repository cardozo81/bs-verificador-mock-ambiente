# Shared modal progress UI. It does not own a comparison or open sources.
function Show-BcWorkerProgress {
    param([Parameter(Mandatory)]$Worker,[string]$Title='Comparação em execução',
          [string]$InitialMessage='Preparando inventário...',$Owner)
    $window=[Windows.Window]::new();$window.Title=$Title;$window.Width=560;$window.Height=200
    $window.WindowStartupLocation='CenterScreen';if($null -ne $Owner){$window.Owner=$Owner;$window.WindowStartupLocation='CenterOwner'};$window.ResizeMode='NoResize'
    $panel=[Windows.Controls.StackPanel]::new();$panel.Margin=[Windows.Thickness]::new(18)
    $label=[Windows.Controls.TextBlock]::new();$label.Text=$InitialMessage;$label.TextWrapping='Wrap'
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
