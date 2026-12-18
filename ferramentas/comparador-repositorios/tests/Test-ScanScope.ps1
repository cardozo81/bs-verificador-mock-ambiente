# Deterministic policy fixtures; no source or ZIP reads.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../runtime/scan-scope.ps1')
function Assert-BcScope($Condition,[string]$Message){if(-not $Condition){throw $Message}}
function Assert-BcScopeThrows([scriptblock]$Action,[string]$Message){
    $failed=$false
    try{& $Action|Out-Null}catch{$failed=$true}
    Assert-BcScope $failed $Message
}
$scope=Resolve-BcScanScope $null
Assert-BcScope (Test-BcScanScopeComplete $scope) 'Default must be complete.'
Assert-BcScope ((Get-BcScanScopeSummary $scope) -eq 'Comparação completa') 'Default summary.'
$catalog=Get-BcScanFormatCatalog
$keys=@(foreach($category in $catalog.Keys){$catalog[$category]})
Assert-BcScope ($keys.Count -eq @($keys|Select-Object -Unique).Count) 'Duplicate category keys.'
foreach($key in @('css','js','webp','avif','woff','woff2','skye','zip-definition','zip-generic','xls','xlsx','json','xml','@other','@none')){
    Assert-BcScope ($key -in $keys) ('Missing format: '+$key)
}
$normalized=@(ConvertTo-BcScanExtensions @('CSS; .css; *.CSS; .tar.gz; .env'))
Assert-BcScope (($normalized -join ',') -eq 'css,tar.gz,env') 'Extension normalization.'
Assert-BcScopeThrows {ConvertTo-BcScanExtensions @('folder/*.css')} 'Paths/wildcards must be refused.'
Assert-BcScopeThrows {Resolve-BcScanScope @{FormatOperator='Only'}} 'Empty only criteria.'
Assert-BcScopeThrows {Resolve-BcScanScope @{FormatOperator='Except';FormatKeys=$keys}} 'Empty universe.'
$scope=Resolve-BcScanScope @{FormatOperator='Only';FormatKeys=@('css','webp','@none');ExtraExtensions=@('tar.gz','env');VersionMode='Changed';CommentOperator='Only'}
Assert-BcScope (-not (Test-BcScanDefinitionApplicable $scope)) 'Definitions must be disabled.'
Assert-BcScope ($scope.VersionMode -eq 'All' -and $scope.CommentOperator -eq 'All') 'Inactive values must not affect effective scope.'
$policy=New-BcScanFormatPolicy $scope
foreach($name in @('FOLDER\STYLE.CSS','image.WebP','noextension','.env','archive.tar.gz')){
    Assert-BcScope ((Get-BcScanFileDecision $policy $name) -eq 'Included') ('Expected inclusion: '+$name)
}
foreach($name in @('app.js','ordinary.gz','file.zip','file.custom')){
    Assert-BcScope ((Get-BcScanFileDecision $policy $name) -eq 'Excluded') ('Expected exclusion: '+$name)
}
$policy=New-BcScanFormatPolicy (Resolve-BcScanScope @{FormatOperator='Only';FormatKeys=@('@other')})
Assert-BcScope ((Get-BcScanFileDecision $policy 'a.custom') -eq 'Included') 'Other format.'
Assert-BcScope ((Get-BcScanFileDecision $policy 'a.zip') -eq 'Excluded') 'ZIP is classified, not other.'
Assert-BcScope ((Get-BcScanFileDecision $policy '.env') -eq 'Excluded') '.env is known.'
foreach($op in @('Only','Except')){
    $scope=Resolve-BcScanScope @{FormatOperator=$op;FormatKeys=@('zip-definition')}
    $policy=New-BcScanFormatPolicy $scope
    Assert-BcScope ((Get-BcScanFileDecision $policy 'a.zip') -eq 'NeedsClassification') 'ZIP structural evidence required.'
    Assert-BcScope ((Get-BcScanFileDecision $policy 'a.zip' Indeterminate) -eq 'Indeterminate') 'Corruption is not generic.'
    $expected=if($op -eq 'Only'){'Included'}else{'Excluded'}
    Assert-BcScope ((Get-BcScanFileDecision $policy 'a.zip' Definition) -eq $expected) 'Definition selection.'
    Assert-BcScope ((Get-BcScanFileDecision $policy 'a.zip' Generic) -ne $expected) 'Generic selection.'
}
$scope=Resolve-BcScanScope @{FormatOperator='Only';ExtraExtensions=@('zip')}
$policy=New-BcScanFormatPolicy $scope
Assert-BcScope (Test-BcScanDefinitionApplicable $scope) 'All ZIPs enable Definitions.'
Assert-BcScope ((Get-BcScanFileDecision $policy 'a.zip') -eq 'Included') 'Both ZIP types require no classification.'
$scope=Resolve-BcScanScope @{FormatOperator='Only';ExtraExtensions=@('backup.zip')}
$policy=New-BcScanFormatPolicy $scope
Assert-BcScope (Test-BcScanDefinitionApplicable $scope) 'Compound ZIP can include Definitions.'
Assert-BcScope ((Get-BcScanFileDecision $policy 'a.backup.zip') -eq 'Included') 'Compound ZIP includes both types.'
Assert-BcScope ((Get-BcScanFileDecision $policy 'a.zip') -eq 'Excluded') 'Compound ZIP must not include every ZIP.'
Assert-BcScope ((Get-BcScanPairDecision @('Excluded','Included')) -eq 'Included') 'Preserve mixed pair.'
Assert-BcScope ((Get-BcScanPairDecision @('Included','Indeterminate')) -eq 'Indeterminate') 'Preserve classification uncertainty.'
$scope=Resolve-BcScanScope @{ComponentOperator='Only';ComponentKeys=@('History');VersionMode='Changed';CommentOperator='Only';UserOperator='Only';UserText=' João ';PeriodOperator='Only';DateFrom='01/12/2026';DateTo='18/12/2026'}
Assert-BcScope ($scope.VersionMode -eq 'All' -and $scope.CommentOperator -eq 'All') 'Disabled component criteria are ignored.'
Assert-BcScope ($scope.UserText -eq 'João') 'Normalize text criteria.'
Assert-BcScope (-not (Test-BcScanScopeComplete $scope)) 'Restricted components are not complete.'
Assert-BcScope ((Get-BcScanScopeSummary $scope) -match 'Cobertura limitada') 'Partial coverage summary.'
Assert-BcScopeThrows {Resolve-BcScanScope @{ComponentOperator='Only'}} 'Empty components.'
Assert-BcScopeThrows {Resolve-BcScanScope @{ComponentOperator='Except';ComponentKeys=@('Main','Comments','History','Other')}} 'No components.'
Assert-BcScopeThrows {Resolve-BcScanScope @{PeriodOperator='Only';DateFrom='18/12/2026';DateTo='01/12/2026'}} 'Invalid period.'
Assert-BcScopeThrows {Resolve-BcScanScope @{PeriodOperator='Only';DateFrom='31/02/2026';DateTo='01/03/2026'}} 'Impossible date.'
Assert-BcScopeThrows {Resolve-BcScanScope @{UserOperator='Only';UserText=' '}} 'Blank active criterion.'
$scope=Resolve-BcScanScope @{FormatOperator='All';FormatKeys=@('invalid');ExtraExtensions=@('**');ComponentOperator='All';ComponentKeys=@('invalid');UserOperator='All';UserText='ignored'}
Assert-BcScope (Test-BcScanScopeComplete $scope) 'Inactive values must be discarded.'
'Scan scope policy fixtures passed.'
