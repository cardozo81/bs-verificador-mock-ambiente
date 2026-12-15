# Experimental standalone graphical launcher. Trusted local preparation precedes
# selection of A/B; no external dependencies, downloads, or automatic exports.
[CmdletBinding()]
param([string]$RuntimeManifest,[string]$ExpectedManifestSha256,
    [ValidateRange(1,8589934592)][long]$MaxEvidenceBytes,
    [ValidateRange(1,1000000)][int]$MaxEntries=100000,
    [ValidateRange(1,134217728)][int]$MaxCaptureBytes=33554432,
    [ValidateRange(1,1000000)][int]$MaxLines=100000,
    [ValidateRange(1,16000000)][long]$MaxCells=4000000)
$ErrorActionPreference='Stop'
if([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT -or
   [Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA){throw 'Use Windows PowerShell 5.1 ou PowerShell 7 em STA.'}
$project=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
. (Join-Path $project 'compartilhado/recursos-tecnicos/gerenciador.ps1')
$arch=switch -CaseSensitive ($env:PROCESSOR_ARCHITECTURE){'AMD64'{'x64'} 'ARM64'{'arm64'} 'x86'{'x86'} default{throw 'Arquitetura não suportada.'}}
$plan=Get-BcResourcePlan -ProjectDirectory $project -ToolId comparador-repositorios -Architecture $arch
if($plan.status -cne 'NoDependencies'){throw 'Dependência externa não homologada; inicialização interrompida.'}
$prepare=@{}
foreach($key in @('RuntimeManifest','ExpectedManifestSha256')){if($PSBoundParameters.ContainsKey($key)){$prepare[$key]=$PSBoundParameters[$key]}}
& (Join-Path $PSScriptRoot 'initialize-comparator.ps1') @prepare|Out-Null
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
. (Join-Path $PSScriptRoot 'worker-progress.ps1')
$controller=New-BcCurrentComparisonController
try{
    do{
        $a=Select-BcFolder 'Selecione o repositório A (antes). Somente leitura.'
        if(-not $a){break}
        $b=Select-BcFolder 'Selecione o repositório B (depois). Somente leitura.'
        if(-not $b){break}
        $choice=[Windows.MessageBox]::Show('Usar arquivo temporário em diretório separado? Sim: selecionar workspace (padrão 1 GiB). Não: RAM (padrão 64 MiB). Limites explícitos do comando prevalecem.','Armazenamento experimental','YesNoCancel','Question')
        if($choice -eq [Windows.MessageBoxResult]::Cancel){break}
        $params=@{Controller=$controller;A=$a;B=$b;MaxEntries=$MaxEntries;MaxCaptureBytes=$MaxCaptureBytes;MaxLines=$MaxLines;MaxCells=$MaxCells;RetainDiagnosticPartial=$true}
        if($PSBoundParameters.ContainsKey('MaxEvidenceBytes')){$params.MaxEvidenceBytes=$MaxEvidenceBytes}
        if($choice -eq [Windows.MessageBoxResult]::Yes){
            $dest=Select-BcFolder 'Selecione um diretório existente fora de A e B para o workspace.'
            if(-not $dest){break};$params.WorkspaceDirectory=$dest
        }
        $attempt=Show-BcWorkerProgress (Start-BcComparisonWorker @params)
        if($attempt.replaced){
            Show-BcComparisonViewer $controller.current
        }else{
            if($attempt.diagnosticReady){
                try{Show-BcComparisonViewer $controller.diagnosticSession}
                finally{Close-BcDiagnosticComparison $controller}
            }
            $failure=$attempt.attempt
            $diagnostic=[Text.StringBuilder]::new()
            [void]$diagnostic.AppendLine('Tentativa: '+$failure.status)
            [void]$diagnostic.AppendLine([string]$failure.diagnostic)
            [void]$diagnostic.AppendLine('Pares com análise incompleta: '+$failure.incompleteCount)
            foreach($item in @($failure.incompleteDiagnostics|Select-Object -First 10)){
                [void]$diagnostic.AppendLine($item.path+' | '+$item.condition+' | '+$item.diagnostic)
            }
            if($failure.incompleteCount -gt 10){[void]$diagnostic.AppendLine('Exibidos somente os 10 primeiros diagnósticos; resultado não publicado.')}
            [void][Windows.MessageBox]::Show($diagnostic.ToString(),'Comparação não concluída')
            if($controller.current -and [Windows.MessageBox]::Show('Consultar resultado anterior? Ele não representa a nova tentativa.','Resultado anterior','YesNo','Question') -eq [Windows.MessageBoxResult]::Yes){
                Show-BcComparisonViewer $controller.current
            }
        }
    }while([Windows.MessageBox]::Show('Executar nova comparação?','Central BC','YesNo','Question') -eq [Windows.MessageBoxResult]::Yes)
}finally{Close-BcCurrentComparisonController $controller}
