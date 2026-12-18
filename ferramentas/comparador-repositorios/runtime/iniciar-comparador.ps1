# Experimental standalone graphical launcher. Trusted local preparation precedes
# selection of A/B; no external dependencies, downloads, or automatic exports.
[CmdletBinding()]
param([string]$RuntimeManifest,[string]$ExpectedManifestSha256,
    [ValidateRange(1,8589934592)][long]$MaxEvidenceBytes,
    [ValidateRange(1,1000000)][int]$MaxEntries=100000,
    [ValidateRange(1,268435456)][int]$MaxCaptureBytes=67108864,
    [ValidateRange(1,1000000)][int]$MaxLines=250000,
    [ValidateRange(1,32000000)][long]$MaxCells=8000000,[ValidateRange(1,8)][int]$MaxWorkers=1,[ValidateSet('Coordinator','Workers')][string]$SerializationMode='Coordinator',[ValidateSet('InProcess','IsolatedZip','RetryZip')][string]$IsolationMode='InProcess')
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'comparator-config.ps1')
$limits=Get-BcComparatorLimits -Overrides $PSBoundParameters
$exportLimits=$limits.ExportLimits;$limits.Remove('ExportLimits')
if([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT -or
   [Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'Use Windows PowerShell 5.1 ou PowerShell 7 em STA.'}
$prepare=@{}
foreach($key in @('RuntimeManifest','ExpectedManifestSha256')){if($PSBoundParameters.ContainsKey($key)){$prepare[$key]=$PSBoundParameters[$key]}}
& (Join-Path $PSScriptRoot 'initialize-comparator.ps1') @prepare|Out-Null
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Windows.Forms
. (Join-Path $PSScriptRoot 'current-comparison.ps1')
. (Join-Path $PSScriptRoot 'comparison-worker.ps1')
. (Join-Path $PSScriptRoot 'viewer.ps1')
. (Join-Path $PSScriptRoot 'worker-progress.ps1')
$controller=New-BcCurrentComparisonController
$lastSelection=Read-BcComparatorPreferences
$lockLimit=$PSBoundParameters.ContainsKey('MaxEvidenceBytes')
try{
    do{
        $selection=Show-BcDirectorySelection -Mode Compare -Limits $limits -PreviousSelection $lastSelection -LockEvidenceLimit:$lockLimit
        if($null -eq $selection){break}
        $lastSelection=$selection
        $params=@{Controller=$controller;RetainDiagnosticPartial=$true}
        foreach($key in $limits.Keys){$params[$key]=$limits[$key]}
        foreach($key in $selection.Keys){$params[$key]=$selection[$key]}
        $phase='Iniciar ou concluir varredura'
        try{
        $worker=Start-BcComparisonWorker @params
        try{Save-BcComparatorPreferences $selection}catch{
            [void][Windows.MessageBox]::Show(('A comparação foi iniciada, mas não foi possível salvar as preferências locais: '+$_.Exception.Message),'Central BC','OK','Warning')
        }
        $attempt=Show-BcWorkerProgress $worker
        if($attempt.replaced){
            $phase='Exibir resultado da varredura concluída'
            Show-BcComparisonViewer $controller.current -ExportLimits $exportLimits
        }else{
            $phase='Exibir diagnóstico da tentativa'
            if($attempt.diagnosticReady){
                try{Show-BcComparisonViewer $controller.diagnosticSession -ExportLimits $exportLimits}
                finally{Close-BcDiagnosticComparison $controller}
            }
            $failure=$attempt.attempt
            $diagnostic=[Text.StringBuilder]::new()
            [void]$diagnostic.AppendLine('Tentativa: '+$failure.status)
            [void]$diagnostic.AppendLine([string]$failure.diagnostic)
            if($failure.failureKind){[void]$diagnostic.AppendLine('Categoria técnica: '+$failure.failureKind)}
            if($failure.failurePhase){[void]$diagnostic.AppendLine('Fase: '+$failure.failurePhase)}
            if($failure.failurePath){[void]$diagnostic.AppendLine('Arquivo: '+$failure.failurePath)}
            if($failure.failureMemoryBefore){[void]$diagnostic.AppendLine('Memória do processo antes da serialização (amostra em bytes): '+(ConvertTo-Json $failure.failureMemoryBefore -Compress -Depth 3))}
            if($failure.failureMemoryAfter){[void]$diagnostic.AppendLine('Memória do processo após falha (amostra em bytes): '+(ConvertTo-Json $failure.failureMemoryAfter -Compress -Depth 3))}
            if($failure.scanScope){[void]$diagnostic.AppendLine('Escopo executado: '+$failure.scanScope.summary)}
            if($failure.parameters){[void]$diagnostic.AppendLine('Limites efetivos: '+(ConvertTo-Json $failure.parameters -Compress -Depth 5))}
            if($null -ne $failure.plannedCount){[void]$diagnostic.AppendLine(('Itens armazenados: {0}/{1}' -f $failure.observedCount,$failure.plannedCount))}
            if($null -ne $failure.maxEvidenceBytes){
                $used=if($null -ne $failure.payloadBytes){'{0:N1}' -f ($failure.payloadBytes/1MB)}else{'indisponível'}
                [void]$diagnostic.AppendLine(('Evidências: {0}/{1:N1} MiB ({2})' -f $used,($failure.maxEvidenceBytes/1MB),$failure.storageMode))
            }
            [void]$diagnostic.AppendLine('Pares com análise incompleta: '+$failure.incompleteCount)
            foreach($item in @($failure.incompleteDiagnostics|Where-Object {$null -ne $_})){
                [void]$diagnostic.AppendLine($item.path+' | '+$item.condition+' | '+$item.diagnostic)
            }
            if($failure.diagnosticsTruncated){[void]$diagnostic.AppendLine('Diagnóstico limitado aos primeiros 100 registros retidos; resultado não publicado.')}
            Show-BcFailureDiagnostic -Text $diagnostic.ToString()
            if($controller.current -and [Windows.MessageBox]::Show('Consultar resultado anterior? Ele não representa a nova tentativa.','Resultado anterior','YesNo','Question') -eq [Windows.MessageBoxResult]::Yes){
                Show-BcComparisonViewer $controller.current -ExportLimits $exportLimits
            }
        }
        }catch{
            Show-BcFailureDiagnostic -Text (Format-BcOperationFailure -Phase $phase -ErrorRecord $_)
        }
    }while([Windows.MessageBox]::Show('Executar nova comparação?','Central BC','YesNo','Question') -eq [Windows.MessageBoxResult]::Yes)
}finally{Close-BcCurrentComparisonController $controller}
