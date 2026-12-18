# Experimental CLI adapter, not a standalone production launcher.
# Trusted runtime must already be loaded; never compile, download, or create
# compiler temporaries after the source paths are supplied.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$A,
    [Parameter(Mandatory)][string]$B,
    [string]$WorkspaceDirectory,
    [ValidateRange(1,8589934592)][long]$MaxEvidenceBytes,
    [ValidateRange(1,1000000)][int]$MaxEntries=100000,
    [ValidateRange(1,268435456)][int]$MaxCaptureBytes=67108864,
    [ValidateRange(1,1000000)][int]$MaxLines=250000,
    [ValidateRange(1,32000000)][long]$MaxCells=8000000,[ValidateRange(1,8)][int]$MaxWorkers=1,[ValidateSet('Coordinator','Workers')][string]$SerializationMode='Coordinator',[ValidateSet('InProcess','IsolatedZip','RetryZip')][string]$IsolationMode='InProcess',[hashtable]$PackageLimits=@{},
    [ValidateSet('Equal','ExceptEqual','Different','OnlyA','OnlyB','Directory','TypeConflict','Inconclusive')][string]$Category,
    [ValidateSet('BinaryImage','SvgXml','BinaryDocument','Zip','DeclaredText','ExtensionlessCandidate','UnclassifiedBinary','Directory','Unclassified')][string]$ContentKind,
    [string]$Query,
    [ValidateSet('PackagingOnly','InternalContentDifferent','NotEstablished')][string]$PackageCondition,
    [ValidateSet('ReviewRelevant','ReviewDisregarded','ReviewHigh','ReviewIdeal','ReviewPoint','ReviewRecommendedVersion','ReviewRecommendedEol','ReviewRecommendedVersionEol','ReviewUndetermined','NoReviewTrigger')][string]$ReviewPriority,
    [ValidateSet('','Match','NoMatch','Indeterminate','NotApplicable')][string]$ScanInvestigation,
    [string]$Directory,
    [switch]$FolderOnly,[switch]$NameOnly,[switch]$CaseSensitive,
    [ValidateSet('Contains','Exact','Starts','Ends')][string]$SearchMode='Contains',
    [Collections.IDictionary]$ScanScope,
    [ValidateRange(0,1000000)][int]$Offset=0,
    [ValidateRange(1,500)][int]$Limit=100,
    [ValidateRange(1,1000000)][int]$DetailId,
    [System.Threading.CancellationToken]$CancellationToken=[System.Threading.CancellationToken]::None,
    [switch]$NoProgress
)
$ErrorActionPreference='Stop'
# A failed/partial result is not a successful comparison; emit a typed envelope
# rather than exit the caller's host. Consumers MUST check code, not pipeline size.
if(-not ('CentralBC.Comparator.IndexedEvidenceStore' -as [type]) -or
   -not ('CentralBC.Comparator.TemporaryWorkspace' -as [type])){
    return [pscustomobject]@{contractVersion=1;code=1;status='RuntimeUnavailable';publishable=$false;diagnostic='Trusted comparator runtime must be preloaded before selecting source repositories.';rows=@()}
}
$controller=$null
try{
    . (Join-Path $PSScriptRoot 'resource-preflight.ps1')
    if($NoProgress){$ProgressPreference='SilentlyContinue'}
    $plan=Get-BcComparatorResourcePreflight
    if($plan.status -cne 'NoDependencies'){
        return [pscustomobject]@{contractVersion=1;code=1;status='ResourceUnavailable';publishable=$false;diagnostic='External dependency activation not implemented in this adapter.';resources=$plan.resources;rows=@()}
    }
    . (Join-Path $PSScriptRoot 'current-comparison.ps1')
    $controller=New-BcCurrentComparisonController
    $params=@{Controller=$controller;A=$A;B=$B;MaxEntries=$MaxEntries;MaxCaptureBytes=$MaxCaptureBytes;MaxLines=$MaxLines;MaxCells=$MaxCells;MaxWorkers=$MaxWorkers;SerializationMode=$SerializationMode;IsolationMode=$IsolationMode;PackageLimits=$PackageLimits;CancellationToken=$CancellationToken;ShowProgress=(-not $NoProgress)}
    foreach($key in @('WorkspaceDirectory','MaxEvidenceBytes')){
        if($PSBoundParameters.ContainsKey($key)){$params[$key]=$PSBoundParameters[$key]}
    }
    if($PSBoundParameters.ContainsKey('ScanScope')){$params.ScanScope=$ScanScope}
    $attempt=Invoke-BcCurrentComparison @params
    if(-not $attempt.replaced){
        $code=if($attempt.attempt.status -ceq 'Cancelled'){3}else{2}
        return [pscustomobject]@{contractVersion=1;code=$code;status=$attempt.attempt.status;id=$attempt.attempt.id;publishable=$false;diagnostic=$attempt.attempt.diagnostic;failureKind=$attempt.attempt.failureKind;failurePath=$attempt.attempt.failurePath;failurePhase=$attempt.attempt.failurePhase;parameters=$attempt.attempt.parameters;payloadBytes=$attempt.attempt.payloadBytes;maxEvidenceBytes=$attempt.attempt.maxEvidenceBytes;storageMode=$attempt.attempt.storageMode;incompleteCount=$attempt.attempt.incompleteCount;incompleteDiagnostics=$attempt.attempt.incompleteDiagnostics;diagnosticsTruncated=$attempt.attempt.diagnosticsTruncated;final=$attempt.attempt.final;rows=@()}
    }
    $session=$controller.current
    $pageParams=@{Session=$session;Offset=$Offset;Limit=$Limit}
    foreach($key in @('Category','ContentKind','Query','PackageCondition','ReviewPriority','ScanInvestigation','Directory','SearchMode')){
        if($PSBoundParameters.ContainsKey($key)){$pageParams[$key]=$PSBoundParameters[$key]}
    }
    if($FolderOnly){$pageParams.FolderOnly=$true}
    if($NameOnly){$pageParams.NameOnly=$true}
    if($CaseSensitive){$pageParams.CaseSensitive=$true}
    $rows=@(Get-BcComparisonSessionPage @pageParams)
    $detail=$null
    if($PSBoundParameters.ContainsKey('DetailId')){
        $detail=Get-BcComparisonSessionDetail -Session $session -Id $DetailId | ConvertFrom-Json
    }
    [pscustomobject]@{
        contractVersion=1;code=0;status=$session.status;id=$session.id;publishable=$false
        rootA=$session.initial.rootA;rootB=$session.initial.rootB
        counts=$session.counts;observedCount=$session.observedCount;storageMode=$session.storageMode
        payloadBytes=$session.payloadBytes;offset=$Offset;limit=$Limit;rows=$rows;detail=$detail
        initial=$session.initial;final=$session.final;diagnostic='Experimental; no certified publication. Each invocation performs a new comparison.'
    }
}catch{
    [pscustomobject]@{contractVersion=1;code=1;status='Failed';publishable=$false;diagnostic=$_.Exception.Message;rows=@()}
}finally{
    if($null -ne $controller){Close-BcCurrentComparisonController $controller}
}
