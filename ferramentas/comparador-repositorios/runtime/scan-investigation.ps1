# Investigation predicates over existing evidence. No source reads or new parsers.
. (Join-Path $PSScriptRoot 'scan-scope.ps1')
function Get-BcScanCriterionDecision {
    param([string]$Operator,[AllowNull()][object]$Value,[string]$Text,[bool]$EvidenceComplete=$true)
    if($Operator -eq 'All'){return 'Match'}
    if($null -eq $Value){return 'Indeterminate'}
    $found=([string]$Value).IndexOf($Text,[StringComparison]::OrdinalIgnoreCase) -ge 0
    if(-not $found -and -not $EvidenceComplete){return 'Indeterminate'}
    if(Test-BcScanOperatorMatch $Operator $found){'Match'}else{'NoMatch'}
}
function Get-BcScanHistoryDate {
    # The existing observation exposes Timestamp literally. The synthetic
    # homologation fixture uses ISO 8601 UTC. Preserve the recorded calendar
    # date, not the local machine date or last-write timestamp. Unknown formats
    # stay indeterminate until supported by evidence.
    param([AllowNull()][string]$Literal)
    if($Literal -notmatch '^\d{4}-\d{2}-\d{2}(?:T\d{2}:\d{2}:\d{2}(?:\.\d{1,7})?(?:Z|[+-]\d{2}:\d{2})?)?$'){return}
    $date=[DateTime]::MinValue
    if(-not [DateTime]::TryParseExact($Literal.Substring(0,10),'yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)){return}
    if($Literal.Length -gt 10){
        $instant=[DateTimeOffset]::MinValue
        if(-not [DateTimeOffset]::TryParse($Literal,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$instant)){return}
    }
    $date.Date
}
function Get-BcScanHistoryPeriodDecision {
    param($Scope,[AllowNull()][string]$Timestamp)
    if($Scope.PeriodOperator -eq 'All'){return 'Match'}
    $date=Get-BcScanHistoryDate $Timestamp
    if($null -eq $date){return 'Indeterminate'}
    $from=ConvertTo-BcScanDate $Scope.DateFrom 'inicial'
    $to=ConvertTo-BcScanDate $Scope.DateTo 'final'
    if(Test-BcScanOperatorMatch $Scope.PeriodOperator ($date -ge $from -and $date -le $to)){'Match'}else{'NoMatch'}
}
function Get-BcScanHistoryFreeTextDecision {
    param($Scope,$Record)
    if($Scope.HistoryTextOperator -eq 'All'){return 'Match'}
    if($null -eq $Record){return 'Indeterminate'}
    $text=$Scope.HistoryText
    $found=$false
    # Search each literal independently; concatenation could fabricate a match
    # across unrelated fields. Do not serialize or expand the source XML.
    foreach($name in @('property','user','timestampLiteral','newValue','nodeName','nodeType','parentName')){
        $v=$Record.$name
        if($null -ne $v -and ([string]$v).IndexOf($text,[StringComparison]::OrdinalIgnoreCase) -ge 0){$found=$true;break}
    }
    if(-not $found){
        foreach($name in @('attributes','nodeAttributes','parentAttributes')){
            foreach($attribute in $Record.$name){
                foreach($value in @($attribute.name,$attribute.value)){
                    if($null -ne $value -and ([string]$value).IndexOf($text,[StringComparison]::OrdinalIgnoreCase) -ge 0){$found=$true;break}
                }
                if($found){break}
            }
            if($found){break}
        }
    }
    if(-not $found -and $Record.status -cne 'RecognizedFields'){return 'Indeterminate'}
    if(Test-BcScanOperatorMatch $Scope.HistoryTextOperator $found){'Match'}else{'NoMatch'}
}
function Get-BcScanHistoryRecordDecision {
    param($Scope,$Record)
    if($null -eq $Record){return 'Indeterminate'}
    # All active conditions apply to this single record, not unrelated records.
    $decisions=@(
        Get-BcScanCriterionDecision $Scope.UserOperator $Record.user $Scope.UserText
        Get-BcScanCriterionDecision $Scope.AttributeOperator $Record.property $Scope.AttributeText
        Get-BcScanHistoryFreeTextDecision $Scope $Record
        Get-BcScanHistoryPeriodDecision $Scope $Record.timestampLiteral
    )
    if('NoMatch' -in $decisions){return 'NoMatch'}
    if('Indeterminate' -in $decisions){return 'Indeterminate'}
    'Match'
}
function Get-BcScanVersionChangeDecision {
    # This establishes version change only. A structural difference alone
    # cannot establish byte-level exclusivity (whitespace/BOM/EOL may differ).
    param($DefinitionA,$DefinitionB)
    if($null -eq $DefinitionA -or $null -eq $DefinitionB -or
       $DefinitionA.status -cne 'Recognized' -or $DefinitionB.status -cne 'Recognized' -or
       -not [string]::Equals($DefinitionA.entry,$DefinitionB.entry,[StringComparison]::Ordinal)){return 'Indeterminate'}
    $a=$DefinitionA.metadata.skyeEditorVersion;$b=$DefinitionB.metadata.skyeEditorVersion
    if([string]::IsNullOrWhiteSpace($a) -or [string]::IsNullOrWhiteSpace($b)){return 'Indeterminate'}
    if([string]::Equals($a,$b,[StringComparison]::Ordinal)){'Unchanged'}else{'Changed'}
}
function Get-BcScanVersionFilterDecision {
    param([string]$Mode,[ValidateSet('Changed','Unchanged','Indeterminate')][string]$Change,
          [ValidateSet('Proven','Disproven','Indeterminate')][string]$Exclusive='Indeterminate')
    if($Mode -eq 'All'){return 'Match'}
    if($Change -eq 'Indeterminate'){return 'Indeterminate'}
    switch($Mode){
        'Changed'{if($Change -eq 'Changed'){'Match'}else{'NoMatch'}}
        'ExceptChanged'{if($Change -eq 'Changed'){'NoMatch'}else{'Match'}}
        'OnlyVersion'{
            if($Change -eq 'Unchanged' -or $Exclusive -eq 'Disproven'){'NoMatch'}
            elseif($Exclusive -eq 'Proven'){'Match'}else{'Indeterminate'}
        }
        'ExceptOnlyVersion'{
            if($Change -eq 'Unchanged' -or $Exclusive -eq 'Disproven'){'Match'}
            elseif($Exclusive -eq 'Proven'){'NoMatch'}else{'Indeterminate'}
        }
        default{throw 'Critério de versão inválido.'}
    }
}
