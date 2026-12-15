# Read-only projections of the official evidence store. No source access.
function Assert-BcSealedPresentationSession {
    param($Session)
    if($null -eq $Session -or $Session.status -cne 'ObservedStable' -or
       $null -eq $Session.store -or -not $Session.store.IsSealed){throw 'Sealed stable session required.'}
}
function Get-BcPresentationPage {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session,[string]$Category,[string]$ContentKind,[string]$Query,
          [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    Assert-BcSealedPresentationSession $Session
    $total=$Session.store.MatchCount($Category,$Query,$ContentKind,$false)
    [pscustomobject]@{sessionId=$Session.id;total=$total;offset=$Offset;limit=$Limit;
        rows=@($Session.store.Page($Category,$Query,$ContentKind,$false,$Offset,$Limit))}
}
function Get-BcDiffPresentationPage {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
          [ValidateRange(0,2000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    $last=[Math]::Min($Rows.Count,$Offset+$Limit)
    $page=@(for($i=$Offset;$i -lt $last;$i++){
        $row=$Rows[$i]
        $value=[string]$row.Text
        $ending='None';$length=$value.Length
        if($value.EndsWith(([string][char]13+[char]10))){$ending='CRLF';$length-=2}
        elseif($value.EndsWith([string][char]10)){$ending='LF';$length--}
        elseif($value.EndsWith([string][char]13)){$ending='CR';$length--}
        $body=$value.Substring(0,$length)
        [pscustomobject]@{index=$i;kind=$row.Kind;lineA=$row.LineA;lineB=$row.LineB;
            text=$body;ending=$ending;original=$value;
            textA=$(if($row.Kind -cne 'Add'){$body});textB=$(if($row.Kind -cne 'Remove'){$body});
            endingA=$(if($row.Kind -cne 'Add'){$ending});endingB=$(if($row.Kind -cne 'Remove'){$ending});
            spans=@($row.ChangedSpans|Where-Object {$null -ne $_});alignedLine=$row.AlignedLine;inlineStatus=$row.InlineStatus}
    })
    [pscustomobject]@{total=$Rows.Count;offset=$Offset;limit=$Limit;rows=$page}
}
function Get-BcPresentationDetail {
    param([Parameter(Mandatory)]$Session,[Parameter(Mandatory)][ValidateRange(1,1000000)][int]$Id)
    Assert-BcSealedPresentationSession $Session
    $json=$Session.store.Read($Id)
    $detail=ConvertFrom-Json -InputObject $json -ErrorAction Stop
    $sections=New-Object 'System.Collections.Generic.List[object]'
    if($null -ne $detail.file -and $null -ne $detail.file.Diff){
        $sections.Add([pscustomobject]@{id=0;label='Arquivo';status=$detail.file.Diff.Status;rows=@($detail.file.Diff.Rows)})
    }
    $entryNumber=0
    foreach($entry in @($detail.package.entries|Where-Object {$null -ne $_})){
        $entryNumber++
        if($null -ne $entry.diff){
            $sections.Add([pscustomobject]@{id=$entryNumber;label=$entry.path;status=$entry.diff.status;rows=@($entry.diff.rows)})
        }
    }
    [pscustomobject]@{id=$Id;sessionId=$Session.id;detail=$detail;json=$json;diffSections=$sections.ToArray()}
}


function Get-BcDirectoryPresentationPage {
    param([Parameter(Mandatory)]$Session,[string]$Directory='',
        [ValidateRange(0,1000000)][int]$Offset=0,[ValidateRange(1,500)][int]$Limit=100)
    Assert-BcSealedPresentationSession $Session
    $rows=@($Session.store.DirectoryPage($Directory,$Offset,$Limit))
    [pscustomobject]@{sessionId=$Session.id;directory=$Directory;offset=$Offset;limit=$Limit;rows=$rows;total=$Session.store.DirectoryChildCount($Directory);
        counts=$Session.store.DirectoryCounts($Directory)}
}
function Get-BcNextDifference {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows,
        [ValidateRange(-1,2000000)][int]$Index=-1,[switch]$Previous)
    if($Previous){
        for($i=[Math]::Min($Index-1,$Rows.Count-1);$i -ge 0;$i--){if($Rows[$i].Kind -cne 'Equal'){return $i}}
    }else{
        for($i=$Index+1;$i -lt $Rows.Count;$i++){if($Rows[$i].Kind -cne 'Equal'){return $i}}
    }
    return -1
}
