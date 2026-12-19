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
$canonical=Resolve-BcScanScope @{FormatOperator='oNlY';FormatKeys=@('ZIP-DEFINITION');ComponentOperator='oNlY';ComponentKeys=@('main','history','comments');VersionMode='nocounterpart';CommentOperator='oNlY';CommentText='x';CommentSide='a';UserOperator='only';UserText='ana';AttributeOperator='except';AttributeText='x';HistoryTextOperator='only';HistoryText='x';PeriodOperator='only';DateFrom='18/12/2026';DateTo='18/12/2026';HistorySide='b';HistoryRecords='different'}
Assert-BcScope ($canonical.FormatOperator -ceq 'Only' -and $canonical.ComponentOperator -ceq 'Only' -and $canonical.VersionMode -ceq 'NoCounterpart') 'Canonical format, component and version enumerations.'
Assert-BcScope ($canonical.CommentOperator -ceq 'Only' -and $canonical.CommentSide -ceq 'A' -and $canonical.UserOperator -ceq 'Only' -and $canonical.AttributeOperator -ceq 'Except' -and $canonical.HistoryTextOperator -ceq 'Only' -and $canonical.PeriodOperator -ceq 'Only' -and $canonical.HistorySide -ceq 'B' -and $canonical.HistoryRecords -ceq 'Different') 'Canonical investigation operators and sides.'
$inactive=Resolve-BcScanScope @{FormatOperator='only';FormatKeys=@('css');UserOperator='only';UserText='ana'}
Assert-BcScope ($inactive.FormatOperator -ceq 'Only' -and $inactive.UserOperator -ceq 'All') 'Early applicability return is canonical.'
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


# Structural policy consumes the same validated index shape, not a second ZIP reader.
$package=@{index=@{'Definition_123.xml'=@{};'Editor/History.log'=@{}};paths=@{Editor=@{kind='Directory'};'Definition_123.xml'=@{kind='File'}}}
Assert-BcScope ((Get-BcScanDefinitionZipClass $package) -eq 'Definition') 'Implicit Editor directory.'
$package.index=@{'Definition_123.xml'=@{};'Editor/'=@{}}
Assert-BcScope ((Get-BcScanDefinitionZipClass $package) -eq 'Definition') 'Explicit Editor directory.'
$package.index=@{'Definition_123.xml'=@{};'Definition_456.xml'=@{};'Editor/'=@{}}
$package.paths=@{Editor=@{kind='Directory'};'Definition_123.xml'=@{kind='File'};'Definition_456.xml'=@{kind='File'}}
Assert-BcScope ((Get-BcScanDefinitionZipClass $package) -eq 'Indeterminate') 'Multiple root Definitions are not a unique structural classification.'
$zipScope=Resolve-BcScanScope @{FormatOperator='Only';FormatKeys=@('zip-definition')}
$generic=@{index=@{'readme.txt'=@{}};paths=@{'readme.txt'=@{kind='File'}}}
$selection=Get-BcScanZipPairSelection $zipScope 'ambiguous.zip' $package $generic ''
Assert-BcScope ($selection.classA -eq 'Indeterminate' -and $selection.decision -eq 'Indeterminate') 'Ambiguous Definition evidence preserves the pair as indeterminate.'
$package.paths=@{Editor=@{kind='File'};'Definition_123.xml'=@{kind='File'}}
$package.index=@{'Definition_123.xml'=@{};'Editor/'=@{}}
Assert-BcScope ((Get-BcScanDefinitionZipClass $package) -eq 'Generic') 'Editor file is not directory.'
$package.paths=@{Editor=@{kind='Directory'}};$package.index=@{'nested/Definition_123.xml'=@{};'Editor/'=@{}}
Assert-BcScope ((Get-BcScanDefinitionZipClass $package) -eq 'Generic') 'Nested XML is not root XML.'
Assert-BcScope ((Get-BcScanDefinitionZipClass $null) -eq 'Indeterminate') 'Unavailable structural evidence.'
$definition=@{index=@{'Definition_123.xml'=@{};'Editor/History.log'=@{}};paths=@{Editor=@{kind='Directory'};'Definition_123.xml'=@{kind='File'}}}
$generic=@{index=@{'readme.txt'=@{}};paths=@{'readme.txt'=@{kind='File'}}}
$zipScope=Resolve-BcScanScope @{FormatOperator='Only';FormatKeys=@('zip-definition')}
$selection=Get-BcScanZipPairSelection $zipScope 'mixed.zip' $definition $generic ''
Assert-BcScope ($selection.classA -eq 'Definition' -and $selection.classB -eq 'Generic' -and $selection.decision -eq 'Included') 'Mixed pair preserved.'
$selection=Get-BcScanZipPairSelection $zipScope 'single.zip' $generic $null 'A'
Assert-BcScope ($selection.classB -eq 'Absent' -and $selection.decision -eq 'Excluded') 'Absent side is not generic.'
$selection=Get-BcScanZipPairSelection $zipScope 'unknown.zip' $null $generic ''
Assert-BcScope ($selection.decision -eq 'Indeterminate') 'Unverified side is not excluded.'

foreach($alias in @('Editor/Comment','Editor/Comment.txt','Editor/Comment.xml','Editor/Comment.log','Editor/Comments.xml')){
    Assert-BcScope ((Get-BcScanComponentKey $alias) -eq 'Comments') ('Legacy alias: '+$alias)
}
Assert-BcScope ((Get-BcScanComponentKey 'nested/Editor/Comments.xml') -eq 'Other') 'Do not classify nested comments as root Editor.'
$scope=Resolve-BcScanScope @{FormatOperator='Only';ExtraExtensions=@('zip-definition')}
$policy=New-BcScanFormatPolicy $scope
Assert-BcScope ((Get-BcScanFileDecision $policy 'a.zip-definition') -eq 'Included') 'Custom extension is literal.'
Assert-BcScope ((Get-BcScanFileDecision $policy 'a.zip') -eq 'Excluded') 'Literal extension cannot select structural ZIP type.'
. (Join-Path $PSScriptRoot '../runtime/scan-investigation.ps1')
$scope=Resolve-BcScanScope @{UserOperator='Only';UserText='JOÃO';AttributeOperator='Only';AttributeText='Synthetic';HistoryTextOperator='Only';HistoryText='cliente';PeriodOperator='Only';DateFrom='01/12/2026';DateTo='18/12/2026'}
$row=[pscustomobject]@{status='RecognizedFields';user='João';property='DefaultValue';newValue='Cliente novo';timestampLiteral='2026-12-18T23:59:59-03:00';nodeName='Control';nodeType='Attribute';parentName='Synthetic'}
Assert-BcScope ((Get-BcScanHistoryRecordDecision $scope $row) -eq 'Match') 'Case-insensitive same-record match, inclusive end date.'
$row.timestampLiteral='2026-12-01T00:00:00Z'
Assert-BcScope ((Get-BcScanHistoryRecordDecision $scope $row) -eq 'Match') 'Inclusive start date.'
$row.timestampLiteral='18/12/2026'
Assert-BcScope ((Get-BcScanHistoryRecordDecision $scope $row) -eq 'Match') 'Recorded dd/MM/yyyy literal remains inclusive.'
$dates=Resolve-BcScanScope @{PeriodOperator='Only';DateFrom=' 2026-12-18 ';DateTo='18/12/2026'}
Assert-BcScope ($dates.DateFrom -ceq '18/12/2026' -and $dates.DateTo -ceq '18/12/2026') 'ISO and BR input normalize to existing persisted contract.'
foreach($literal in @('2026-12-18','2026-12-18 23:59:59.999','2026-12-18T00:01:02.1234567+14:00','2026-12-18T23:59:59-0300','18/12/2026 14:30:00','18/12/2026 9:30','18/12/2026T00:00:00,12Z')){
    Assert-BcScope ((Get-BcScanHistoryPeriodDecision $dates $literal) -ceq 'Match') ('Supported literal date: '+$literal)
}
foreach($literal in @('2026-12-17T23:59:59-03:00','2026-12-19T00:00:00+14:00')){
    Assert-BcScope ((Get-BcScanHistoryPeriodDecision $dates $literal) -ceq 'NoMatch') ('Calendar day, not UTC: '+$literal)
}
foreach($literal in @('2026-02-30T10:00:00','2026-12-18 24:00:00','2026-12-18 10:60:00','2026-12-18T10:00:60Z','2026-12-18T10:00:00+14:01','2026-12-18T10:00:00+03:60','12/18/2026 10:00:00','2026-12-18garbage','', $null)){
    Assert-BcScope ((Get-BcScanHistoryPeriodDecision $dates $literal) -ceq 'Indeterminate') ('Invalid literal does not prove absence: '+$literal)
    $dates.PeriodOperator='Except'
    Assert-BcScope ((Get-BcScanHistoryPeriodDecision $dates $literal) -ceq 'Indeterminate') ('Invalid literal does not prove exclusion: '+$literal)
    $dates.PeriodOperator='Only'
}
$dates.PeriodOperator='Except'
Assert-BcScope ((Get-BcScanHistoryPeriodDecision $dates '2026-12-19 00:00:00') -ceq 'Match' -and (Get-BcScanHistoryPeriodDecision $dates '18/12/2026 23:59:59') -ceq 'NoMatch') 'Except inverts valid date interval only.'
$row.timestampLiteral='2026-11-30T23:59:59Z'
Assert-BcScope ((Get-BcScanHistoryRecordDecision $scope $row) -eq 'NoMatch') 'Out of interval.'
$row.timestampLiteral='unknown'
Assert-BcScope ((Get-BcScanHistoryRecordDecision $scope $row) -eq 'Indeterminate') 'Unknown timestamp.'
$row.parentName='OtherAttribute'
Assert-BcScope ((Get-BcScanHistoryRecordDecision $scope $row) -eq 'NoMatch') 'A proven mismatch dominates uncertain fields.'
Assert-BcScope ((Get-BcScanCriterionDecision 'Except' $null 'João') -eq 'Indeterminate') 'Missing evidence cannot establish exclusion.'
Assert-BcScope ((Get-BcScanCriterionDecision 'Except' 'Maria' 'João') -eq 'Match') 'Literal exclusion.'
$userScope=Resolve-BcScanScope @{UserOperator='Only';UserText='jrcardozo'}
foreach($literal in @('jrcardozo','JRCARDOZO','jrcardozo2','ajrcardozo')){
    $userRecord=[pscustomobject]@{status='RecognizedFields';user=$literal;property='jrcardozo';newValue='jrcardozo'}
    $expected=if($literal -in @('jrcardozo','JRCARDOZO')){'Match'}else{'NoMatch'}
    Assert-BcScope ((Get-BcScanHistoryRecordDecision $userScope $userRecord) -eq $expected) ('Exact history user: '+$literal)
    $userScope.UserOperator='Except'
    Assert-BcScope ((Get-BcScanHistoryRecordDecision $userScope $userRecord) -ne $expected) ('Exact history exclusion: '+$literal)
    $userScope.UserOperator='Only'
}
Assert-BcScope ((Get-BcScanHistoryRecordDecision $userScope ([pscustomobject]@{status='Partial';user=$null;property='jrcardozo'})) -eq 'Indeterminate') 'Unrelated fields cannot establish user identity.'
# Exhaustive truth table for combined history criteria, including exclusions.
foreach($u in @('All','Only','Except')){
    foreach($aop in @('All','Only','Except')){
        foreach($t in @('All','Only','Except')){
            foreach($d in @('All','Only','Except')){
                $matrix=Resolve-BcScanScope @{UserOperator=$u;UserText='ana';AttributeOperator=$aop;AttributeText='valor';HistoryTextOperator=$t;HistoryText='cliente';PeriodOperator=$d;DateFrom='01/12/2026';DateTo='18/12/2026'}
                foreach($mask in 0..15){
                    $truth=@([bool]($mask -band 1),[bool]($mask -band 2),[bool]($mask -band 4),[bool]($mask -band 8))
                    $record=[pscustomobject]@{status='RecognizedFields';user=$(if($truth[0]){'ANA'}else{'bia'});property='unrelated';parentName=$(if($truth[1]){'valor'}else{'outro'});newValue=$(if($truth[2]){'Cliente'}else{'produto'});timestampLiteral=$(if($truth[3]){'2026-12-18'}else{'2026-11-30'})}
                    $expected='Match';$ops=@($u,$aop,$t,$d)
                    for($i=0;$i -lt 4;$i++){if(($ops[$i] -eq 'Only' -and -not $truth[$i]) -or ($ops[$i] -eq 'Except' -and $truth[$i])){$expected='NoMatch'}}
                    Assert-BcScope ((Get-BcScanHistoryRecordDecision $matrix $record) -ceq $expected) ('History matrix '+($ops -join '/')+' mask '+$mask)
                }
            }
        }
    }
}
$literalRecord=[pscustomobject]@{status='RecognizedFields';user='ana';property='valor';newValue='prefix CLIENTE suffix';nodeAttributes=@([pscustomobject]@{name='label';value='cliente'})}
$fields=@(Get-BcScanHistoryTextFields $literalRecord 'cliente')
Assert-BcScope ($fields.Count -eq 2 -and $fields[0].field -ceq 'newValue' -and $fields[0].offset -eq 7 -and $fields[1].field -ceq 'nodeAttributes.label.value') 'Actual field and literal offset.'
Assert-BcScope (-not (Get-BcScanHistoryTextFields $literalRecord 'anavalor' -ExistsOnly)) 'No fabricated cross-field match.'
$partialScope=Resolve-BcScanScope @{HistoryTextOperator='Except';HistoryText='missing'}
$literalRecord.status='PartialKnownFields'
Assert-BcScope ((Get-BcScanHistoryFreeTextDecision $partialScope $literalRecord) -ceq 'Indeterminate') 'Partial history cannot prove free-text exclusion.'
$a=[pscustomobject]@{status='Recognized';entry='Definition_123.xml';document=$null;metadata=@{skyeEditorVersion='1'}}
$b=[pscustomobject]@{status='Recognized';entry='Definition_123.xml';document=$null;metadata=@{skyeEditorVersion='2'}}
Assert-BcScope ((Get-BcScanVersionChangeDecision $a $b) -eq 'Changed') 'Version from structural metadata.'
$absent=[pscustomobject]@{status='Absent';metadata=$null;entry=$null}
foreach($pair in @(@($a,$absent),@($absent,$b))){
    $change=Get-BcScanVersionChangeDecision $pair[0] $pair[1]
    Assert-BcScope ($change -ceq 'NoCounterpart') 'Verified unilateral version.'
    Assert-BcScope ((Get-BcScanVersionFilterDecision 'NoCounterpart' $change) -ceq 'Match') 'Unilateral version filter.'
    Assert-BcScope ((Get-BcScanVersionFilterDecision 'OnlyVersion' $change) -ceq 'NoMatch') 'Presence is not exclusive version change.'
    Assert-BcScope ((Get-BcScanVersionFilterDecision 'ExceptOnlyVersion' $change) -ceq 'Match') 'Keep unilateral divergence.'
}
try{
    $da=[xml]'<?xml version="1.0"?><Product name="Synthetic" skyeEditorVersion="1"><Item/></Product>'
    $db=[xml]'<?xml version="1.0"?><Product name="Synthetic" skyeEditorVersion="2"><Item/></Product>'
    $a.document=$da;$b.document=$db
    $literalA=Get-BcScanRootVersionLiteral $a '<?xml version="1.0"?><Product name="Synthetic" skyeEditorVersion="1"><Item/></Product>' ([Threading.CancellationToken]::None)
    $literalB=Get-BcScanRootVersionLiteral $b '<?xml version="1.0"?><Product name="Synthetic" skyeEditorVersion="2"><Item/></Product>' ([Threading.CancellationToken]::None)
    Assert-BcScope ($literalA.value -ceq '1' -and $literalB.value -ceq '2') 'Only the structural root attribute supplies version literals.'
    $markup='<!-- comment > <Product skyeEditorVersion="comment"/> --><ns:Product xmlns:ns="urn:synthetic" name="Synthetic" ns:skyeEditorVersion="qualified" skyeEditorVersion="root" note="literal skyeEditorVersion=''fake''"><ns:Child><Product skyeEditorVersion="nested"/></ns:Child></ns:Product>'
    $a.document=[xml]$markup;$a.metadata.skyeEditorVersion='root'
    $literal=Get-BcScanRootVersionLiteral $a $markup ([Threading.CancellationToken]::None)
    $rootValueStart=$markup.IndexOf('skyeEditorVersion="root"')+'skyeEditorVersion="'.Length
    Assert-BcScope ($literal.value -ceq 'root' -and $literal.Index -eq $rootValueStart) 'Comments, prefixed roots, namespaced lookalike attributes, attribute text and nested elements cannot replace the root attribute.'
    $entityMarkup='<Product name="Synthetic" skyeEditorVersion="1&#x2E;0"/>'
    $a.document=[xml]$entityMarkup;$a.metadata.skyeEditorVersion='1.0'
    $literal=Get-BcScanRootVersionLiteral $a $entityMarkup ([Threading.CancellationToken]::None)
    Assert-BcScope ($literal.value -ceq '1.0' -and $entityMarkup.Substring($literal.Index,$literal.Length) -ceq '1&#x2E;0') 'Structural value is XML-decoded while the physical replacement span remains literal.'
    $a.document=$null
    Assert-BcScope ($null -eq (Get-BcScanRootVersionLiteral $a '<Product skyeEditorVersion="1"/>' ([Threading.CancellationToken]::None))) 'Streaming or unavailable structure cannot prove a literal root replacement.'
    $cts=[Threading.CancellationTokenSource]::new()
    try{$cts.Cancel();$cancelled=$false;try{Get-BcScanRootVersionLiteral $b '<Product skyeEditorVersion="2"/>' $cts.Token|Out-Null}catch{$cancelled=$true};Assert-BcScope $cancelled 'Version literal scan propagates cancellation.'}finally{$cts.Dispose()}
}catch{throw}
Assert-BcScope ((Get-BcScanVersionFilterDecision 'Changed' 'Changed') -eq 'Match') 'Changed filter.'
Assert-BcScope ((Get-BcScanVersionFilterDecision 'OnlyVersion' 'Changed') -eq 'Indeterminate') 'Do not infer exclusivity.'
Assert-BcScope ((Get-BcScanVersionFilterDecision 'ExceptOnlyVersion' 'Changed' 'Disproven') -eq 'Match') 'Keep known additional changes.'
$commentScope=Resolve-BcScanScope @{CommentOperator='Only';CommentText='CLIENTE';CommentSide='Both'}
$comment=Get-BcScanCommentSummary $commentScope @([pscustomobject]@{side='A';state='Observed';found=$true},[pscustomobject]@{side='B';state='Inconclusive';found=$false})
Assert-BcScope ($comment.decision -eq 'Match') 'Positive literal evidence survives uncertainty on the other side.'
$commentScope.CommentOperator='Except'
$comment=Get-BcScanCommentSummary $commentScope @([pscustomobject]@{side='A';state='Empty';found=$false},[pscustomobject]@{side='B';state='Inconclusive';found=$false})
Assert-BcScope ($comment.decision -eq 'Indeterminate') 'Except cannot establish absence on an unobserved side.'
$historyScope=Resolve-BcScanScope @{UserOperator='Only';UserText='ana';AttributeOperator='Only';AttributeText='valor'}
$entry=[pscustomobject]@{condition='Different';historyA=[pscustomobject]@{status='ObservedKnownFields';records=@([pscustomobject]@{index=1;status='RecognizedFields';user='ana';property='valor';parentName='outro'},[pscustomobject]@{index=2;status='RecognizedFields';user='bia';property='unrelated';parentName='valor'})};historyB=[pscustomobject]@{status='Absent';records=@()}}
$history=Get-BcScanHistorySummary $historyScope $entry ([Threading.CancellationToken]::None)
Assert-BcScope ($history.decision -eq 'NoMatch') 'Criteria must match the same record, not two different records.'
$entry.historyA.records[1].user='ANA'
$history=Get-BcScanHistorySummary $historyScope $entry ([Threading.CancellationToken]::None)
Assert-BcScope ($history.decision -eq 'Match' -and $history.sides[0].matchedIndexes[0] -eq 2) 'Matched record indexes are retained.'
Assert-BcScope ($history.sides[0].firstMatch.user -ceq 'ANA' -and $history.sides[0].firstMatch.parentName -ceq 'valor') 'Summary captures actual matching user and field, not search input.'
# Partial records may support positive matches but not successful exclusions.
$partialRecord=[pscustomobject]@{index=1;status='UnrecognizedShape';user='ana';parentName=$null;timestampLiteral='2026-12-18'}
$partialScope=Resolve-BcScanScope @{UserOperator='Except';UserText='bia'}
Assert-BcScope ((Get-BcScanHistoryRecordDecision $partialScope $partialRecord) -ceq 'Indeterminate') 'Partial record cannot prove successful exclusion.'
$partialScope.UserOperator='Only';$partialScope.UserText='ana'
Assert-BcScope ((Get-BcScanHistoryRecordDecision $partialScope $partialRecord) -ceq 'Match') 'Known positive user survives partial record.'
$partialEntry=[pscustomobject]@{condition='OnlyA';historyA=[pscustomobject]@{status='PartialKnownFields';records=@($partialRecord)};historyB=$null}
$partialSummary=Get-BcScanHistorySummary $partialScope $partialEntry ([Threading.CancellationToken]::None)
Assert-BcScope ($partialSummary.decision -ceq 'Match' -and $partialSummary.coverageIncomplete) 'Positive match and incomplete investigation are orthogonal.'
# Small unilateral fixtures: no opposite history is not a failed read.
foreach($present in @('A','B')){
    $missing=if($present -eq 'A'){'B'}else{'A'}
    $unilateral=[pscustomobject]@{condition=('Only'+$present);historyA=$null;historyB=$null}
    $unilateral.('history'+$present)=[pscustomobject]@{status='ObservedKnownFields';records=@([pscustomobject]@{index=1;status='RecognizedFields';user='ana';property='valor';newValue='cliente';timestampLiteral='2026-12-18'})}
    foreach($mode in @('All','Different')){
        $single=Resolve-BcScanScope @{UserOperator='Only';UserText='ana';HistoryRecords=$mode;HistorySide='Both'}
        $result=Get-BcScanHistorySummary $single $unilateral ([Threading.CancellationToken]::None)
        Assert-BcScope ($result.decision -ceq 'Match') ('Unilateral positive '+$present+' '+$mode)
        $single.UserText='bia'
        Assert-BcScope ((Get-BcScanHistorySummary $single $unilateral ([Threading.CancellationToken]::None)).decision -ceq 'NoMatch') ('Unilateral negative '+$present+' '+$mode)
        $single.UserOperator='Except'
        Assert-BcScope ((Get-BcScanHistorySummary $single $unilateral ([Threading.CancellationToken]::None)).decision -ceq 'Match') ('Unilateral exclusion '+$present+' '+$mode)
        $single.HistorySide=$missing
        Assert-BcScope ((Get-BcScanHistorySummary $single $unilateral ([Threading.CancellationToken]::None)).decision -ceq 'NoMatch') ('Absent side '+$missing)
    }
}
$historyScope.HistoryRecords='Different';$entry.condition='Equal'
$history=Get-BcScanHistorySummary $historyScope $entry ([Threading.CancellationToken]::None)
Assert-BcScope ($history.decision -eq 'NoMatch') 'Byte-identical history has no divergent records.'

$b.metadata.skyeEditorVersion=$null
Assert-BcScope ((Get-BcScanVersionChangeDecision $a $b) -eq 'Indeterminate') 'Absent version is indeterminate.'
$skyeScope=Resolve-BcScanScope @{FormatOperator='Only';FormatKeys=@('skye');VersionMode='Changed'}
Assert-BcScope ($skyeScope.VersionMode -eq 'Changed') 'SKYE selection retains Definition criteria.'
$exceptZip=Resolve-BcScanScope @{FormatOperator='Except';FormatKeys=@('zip-definition');VersionMode='Changed'}
Assert-BcScope ($exceptZip.VersionMode -eq 'Changed') 'SKYE still eligible when Definition ZIP is excluded.'
$exceptBoth=Resolve-BcScanScope @{FormatOperator='Except';FormatKeys=@('zip-definition','skye');VersionMode='Changed'}
Assert-BcScope ($exceptBoth.VersionMode -eq 'All') 'Excluding both Definition formats disables criteria.'
'Scan scope and investigation policy fixtures passed.'

$reviewDefault=Resolve-BcScanScope @{}
Assert-BcScope ($reviewDefault.ReviewVersion -ceq 'Consider' -and $reviewDefault.ReviewEol -ceq 'Consider') 'Review policies are opt-in.'
$reviewEol=Resolve-BcScanScope @{FormatOperator='Only';FormatKeys=@('txt');ReviewVersion='Disregard';ReviewEol='Disregard'}
Assert-BcScope ($reviewEol.ReviewVersion -ceq 'Consider' -and $reviewEol.ReviewEol -ceq 'Disregard') 'EOL policy applies independently of Definitions.'
Assert-BcScope (-not (Test-BcScanScopeComplete (Resolve-BcScanScope @{ReviewEol='Disregard'}))) 'Review choice survives complete-scope optimization.'
$reviewScope=Resolve-BcScanScope @{ReviewVersion='Disregard';ReviewEol='Disregard'}
$pkg=[pscustomobject]@{status='ObservedInternalBytes';memberCoverage='VerifiedAllMembers';scanDetailCoverage='AllMembers';pathConflicts=@();definitionA=@{entry='Definition_1.xml'};definitionB=@{entry='Definition_1.xml'};definitionReview=@{priority='ReviewHigh';triggers=@(@{path='Definition_1.xml';rank=3},@{path='Editor/History.log';rank=2})};scanReviewVersion=@{change='Changed';exclusive='Proven'};entries=@([pscustomobject]@{path='Definition_1.xml';condition='Different'},[pscustomobject]@{path='Editor/History.log';condition='Different';scanEolOnly=$true})}
Assert-BcScope ((Get-BcScanCosmeticPackageReview $pkg $reviewScope).priority -ceq 'ReviewRecommendedVersionEol') 'Version plus independently proven member EOL.'
$pkg.entries[1].scanEolOnly=$false
Assert-BcScope ((Get-BcScanCosmeticPackageReview $pkg $reviewScope).priority -ceq 'ReviewIdeal') 'Substantive history retains its ranked priority.'
$pkg.definitionReview.triggers=@(@{path='Definition_1.xml';rank=3})
Assert-BcScope ((Get-BcScanCosmeticPackageReview $pkg $reviewScope).priority -ceq 'ReviewHigh') 'Unranked substantive member prevents uncertain reduction.'
$pkg.definitionReview.triggers=@(@{path='Definition_1.xml';rank=3},@{path='Editor/History.log';rank=2})
$pkg.entries[1].scanEolOnly=$true;$pkg.status='Partial'
Assert-BcScope ($null -eq (Get-BcScanCosmeticPackageReview $pkg $reviewScope)) 'Incomplete evidence prevents downgrade.'
