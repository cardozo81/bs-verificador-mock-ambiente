# Shared modal progress UI. It does not own a comparison or open sources.
function Show-BcWorkerProgress {
    param([Parameter(Mandatory)]$Worker,[string]$Title='Comparação em execução',
          [string]$InitialMessage='Preparando inventário...',$Owner)
    $window=[Windows.Window]::new();$window.Title=$Title;$window.Width=760;$window.Height=410;$window.MinWidth=560;$window.MinHeight=310
    $window.WindowStartupLocation='CenterScreen';if($null -ne $Owner){$window.Owner=$Owner;$window.WindowStartupLocation='CenterOwner'};$window.ResizeMode='CanResizeWithGrip'
    $panel=[Windows.Controls.StackPanel]::new();$panel.Margin=[Windows.Thickness]::new(18)
    $label=[Windows.Controls.TextBlock]::new();$label.Text=$InitialMessage;$label.TextWrapping='Wrap'
    $bar=[Windows.Controls.ProgressBar]::new();$bar.Height=18;$bar.Margin=[Windows.Thickness]::new(0,12,0,12);$bar.IsIndeterminate=$true
    $elapsedLabel=[Windows.Controls.TextBlock]::new();$elapsedLabel.TextWrapping=$true
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $cancel=[Windows.Controls.Button]::new();$cancel.Content='Cancelar';$cancel.Width=110
    [void]$panel.Children.Add($label);[void]$panel.Children.Add($elapsedLabel);[void]$panel.Children.Add($bar);[void]$panel.Children.Add($cancel);$scroll=[Windows.Controls.ScrollViewer]::new();$scroll.VerticalScrollBarVisibility='Auto';$scroll.Content=$panel;$window.Content=$scroll
    $timer=[Windows.Threading.DispatcherTimer]::new();$timer.Interval=[TimeSpan]::FromMilliseconds(200)
    $state=[pscustomobject]@{done=$false;cancelled=$false;result=$null;error=$null;progressIndex=0;stage=$null;capacity=$null;inventory=$null;pairs=$null}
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
                $count=$records.Count
                if($state.progressIndex -gt $count){$state.progressIndex=0}
                for($i=$state.progressIndex;$i -lt $count;$i++){
                    $record=$records[$i]
                    if($Worker.operation -ceq 'Compare' -and $record.ActivityId -eq 5){$state.capacity=$record}
                    elseif($Worker.operation -ceq 'Compare' -and $record.ActivityId -eq 6){$state.inventory=$record}
                    elseif($Worker.operation -ceq 'Compare' -and $record.ActivityId -eq 7){$state.pairs=$record}
                    else{$state.stage=$record}
                    $state.progressIndex=$i+1
                }
                $memory=[CentralBC.Comparator.WorkerCapacity]::AvailablePhysicalBytes()
                $process=[Diagnostics.Process]::GetCurrentProcess()
                try{$workingSet=$process.WorkingSet64}finally{$process.Dispose()}
                $memoryText=if($memory -ge 0){'{0:N1} MiB' -f ($memory/1MB)}else{'indisponível'}
                $elapsedLabel.Text=('Tempo decorrido: '+$clock.Elapsed.ToString('hh\:mm\:ss')+
                    "`n"+('Memória do processo: {0:N1} MiB | física livre: {1}' -f ($workingSet/1MB),$memoryText)+
                    $(if($state.inventory){"`n"+$state.inventory.StatusDescription})+
                    $(if($state.pairs){"`n"+$state.pairs.StatusDescription})+
                    $(if($state.capacity){"`n"+$state.capacity.StatusDescription}))
                if($state.stage){
                    $record=$state.stage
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
