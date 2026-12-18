# Process entrypoint. Direct A/B requires a prebuilt pinned assembly: never compile
# after source paths are supplied. Interactive mode prepares before asking for A/B.
[CmdletBinding(DefaultParameterSetName='Interactive')]
param(
    [Parameter(Mandatory,ParameterSetName='Direct')][string]$A,
    [Parameter(Mandatory,ParameterSetName='Direct')][string]$B,
    [Parameter(Mandatory,ParameterSetName='Direct')][string]$RuntimeManifest,
    [Parameter(Mandatory,ParameterSetName='Direct')][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedManifestSha256,
    [string]$WorkspaceDirectory,[ValidateRange(1,8589934592)][long]$MaxEvidenceBytes,
    [ValidateRange(1,1000000)][int]$MaxEntries=100000,[ValidateRange(1,268435456)][int]$MaxCaptureBytes=67108864,
    [ValidateRange(1,1000000)][int]$MaxLines=250000,[ValidateRange(1,32000000)][long]$MaxCells=8000000,[ValidateRange(1,8)][int]$MaxWorkers=1,[ValidateSet('Coordinator','Workers')][string]$SerializationMode='Coordinator',[ValidateSet('InProcess','IsolatedZip','RetryZip')][string]$IsolationMode='InProcess',
    [ValidateSet('Equal','ExceptEqual','Different','OnlyA','OnlyB','Directory','TypeConflict','Inconclusive')][string]$Category,
    [ValidateSet('BinaryImage','SvgXml','BinaryDocument','Zip','DeclaredText','ExtensionlessCandidate','UnclassifiedBinary','Directory','Unclassified')][string]$ContentKind,
    [string]$Query,[ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100,
    [ValidateSet('PackagingOnly','InternalContentDifferent','NotEstablished')][string]$PackageCondition,
    [ValidateSet('ReviewHigh','ReviewIdeal','ReviewPoint','ReviewRecommendedVersion','ReviewRecommendedEol','ReviewRecommendedVersionEol','ReviewUndetermined','NoReviewTrigger')][string]$ReviewPriority,
    [ValidateSet('','Match','NoMatch','Indeterminate','NotApplicable')][string]$ScanInvestigation,
    [string]$Directory,[switch]$FolderOnly,[switch]$NameOnly,[switch]$CaseSensitive,
    [ValidateSet('Contains','Exact','Starts','Ends')][string]$SearchMode='Contains',
    [Collections.IDictionary]$ScanScope,
    [ValidateRange(1,1000000)][int]$DetailId,[switch]$NoProgress
)
$ErrorActionPreference='Stop'
try{
    . (Join-Path $PSScriptRoot 'comparator-config.ps1')
    $limits=Get-BcComparatorLimits -Overrides $PSBoundParameters
    $limits.Remove('ExportLimits') # CLI comparison does not export
    $prepare=@{}
    if($PSCmdlet.ParameterSetName -ceq 'Direct'){$prepare.RuntimeManifest=$RuntimeManifest;$prepare.ExpectedManifestSha256=$ExpectedManifestSha256}
    if($NoProgress){$ProgressPreference='SilentlyContinue'}
    & (Join-Path $PSScriptRoot 'initialize-comparator.ps1') @prepare|Out-Null
    if($PSCmdlet.ParameterSetName -ceq 'Interactive'){
        $A=Read-Host 'Repositorio A (caminho absoluto local)'
        $B=Read-Host 'Repositorio B (caminho absoluto local)'
        if(-not $PSBoundParameters.ContainsKey('WorkspaceDirectory')){
            $chosen=Read-Host 'Workspace separado existente (Enter para RAM)'
            if(-not [string]::IsNullOrWhiteSpace($chosen)){$WorkspaceDirectory=$chosen}
        }
    }
    if([string]::IsNullOrWhiteSpace($A) -or [string]::IsNullOrWhiteSpace($B)){throw 'A e B devem ser informados.'}
    $arguments=@{A=$A;B=$B;Offset=$Offset;Limit=$Limit;NoProgress=[bool]$NoProgress}
    foreach($key in $limits.Keys){$arguments[$key]=$limits[$key]}
    if($PSBoundParameters.ContainsKey('WorkspaceDirectory') -or -not [string]::IsNullOrWhiteSpace($WorkspaceDirectory)){$arguments.WorkspaceDirectory=$WorkspaceDirectory}
    foreach($key in @('Category','ContentKind','Query','DetailId','ScanScope','PackageCondition','ReviewPriority','ScanInvestigation','Directory','FolderOnly','NameOnly','CaseSensitive','SearchMode')){if($PSBoundParameters.ContainsKey($key)){$arguments[$key]=$PSBoundParameters[$key]}}
    $result=& (Join-Path $PSScriptRoot 'comparar-repositorios.ps1') @arguments
    $json=ConvertTo-Json -InputObject $result -Depth 100 -Compress -WarningAction Stop
    Write-Output $json
    exit ([int]$result.code)
}catch{
    [pscustomobject]@{contractVersion=1;code=1;status='Failed';publishable=$false;diagnostic=$_.Exception.Message;rows=@()}|ConvertTo-Json -Compress
    exit 1
}
