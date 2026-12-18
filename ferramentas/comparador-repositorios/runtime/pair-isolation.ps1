# Optional isolated paired ZIP processing. Only a preloaded verified runtime
# may launch a child; no compilation after source selection.
function Get-BcIsolationRuntime {
    $id=[CentralBC.Comparator.ExactText].Assembly.ManifestModule.ModuleVersionId.ToString()
    $provenance=[AppDomain]::CurrentDomain.GetData('BC.Comparator.PinnedRuntime.'+$id)
    $manifest=[AppDomain]::CurrentDomain.GetData('BC.Comparator.PinnedManifestPath.'+$id)
    if($provenance -isnot [string[]] -or $provenance.Length -ne 2 -or [string]::IsNullOrWhiteSpace($manifest)){
        throw 'IsolatedZip requires a verified runtime manifest loaded before source selection.'
    }
    [pscustomobject]@{manifest=$manifest;sha256=$provenance[0];assemblySha256=$provenance[1]}
}
function Test-BcIsolatedZipItem($Item){
    return ($Item.Condition -ceq 'PairedFile' -and [CentralBC.Comparator.ContentPolicy]::IsZipCandidate($Item.A[0].RelativePath))
}
function Invoke-BcIsolatedPairChild($Request){
    $ErrorActionPreference='Stop'
    $runtime=Get-BcIsolationRuntime
    if($runtime.assemblySha256 -cne $Request.assemblySha256){throw 'Child runtime identity mismatch.'}
    $context=[CentralBC.Comparator.PairProcessIsolation]::OpenPair($Request.rootA,$Request.identityA,$Request.rootB,$Request.identityB,$Request.relative,$Request.fingerprintA,$Request.fingerprintB)
    $limits=@{}
    foreach($property in $Request.limits.PSObject.Properties){$limits[$property.Name]=[int]$property.Value}
    $limits=Resolve-BcPackageLimits $limits
    $scanScope=$null
    if($Request.scanScope){$scanScope=@{};foreach($property in $Request.scanScope.PSObject.Properties){$scanScope[$property.Name]=$property.Value}}
    $token=[Threading.CancellationToken]::None
    $spoolContext=[pscustomobject]@{A=$context.A.Root;B=$context.B.Root;Directory=$Request.workspace;IdentityA=$context.A.RootIdentity;IdentityB=$context.B.RootIdentity}
    $result=$null;$spool=$null;$backing=$null
    try{
        $result=Get-BcPlanItemObservationCore $context.A $context.B $context.Item ([int]$Request.maxCaptureBytes) ([int]$Request.maxLines) ([long]$Request.maxCells) $token $null $limits $true $null $spoolContext $scanScope
        if($null -eq $result -or $null -eq $result.pair.index){throw 'Invalid isolated pair result.'}
        $pair=$result.pair
        $spool=$pair.spool
        if($null -eq $spool){
            # Preserve the ordinary reference JSON exactly for cheap pairs.
            $backing=[CentralBC.Comparator.TemporaryWorkspace]::Open($spoolContext.A,$spoolContext.B,$spoolContext.Directory,$spoolContext.IdentityA,$spoolContext.IdentityB)
            $spool=[CentralBC.Comparator.EvidenceJsonSpool]::new($backing,$token);$backing=$null
            $spool.Write([string]$pair.json);$spool.Complete()
        }
        $observed=@(foreach($row in $result.observed){[pscustomobject]@{side=$row.side;sha256=$row.sha256}})
        $envelope=[pscustomobject]@{version=1;nonce=$Request.nonce;assemblySha256=$runtime.assemblySha256;index=$pair.index;condition=$pair.condition;
            packageCondition=$pair.packageCondition;scanSelection=$result.scanSelection;scanInvestigationDecision=$result.scanInvestigationDecision;issue=$pair.issue;supplementary=$pair.supplementary;observed=$observed;
            inconclusive=$result.inconclusive;pairedObserved=$result.pairedObserved;stageTimings=[pscustomobject]$result.stageTimings;
            serializationMs=$pair.serializationMs;projectionMs=$pair.projectionMs;serializationMemoryBefore=$pair.serializationMemoryBefore;serializationMemoryAfter=$pair.serializationMemoryAfter}
        $wire=ConvertTo-Json -InputObject $envelope -Depth 32 -Compress -WarningAction Stop
        $output=[Console]::OpenStandardOutput()
        $spool.WriteTransport($output,$wire,$token)
        $output.Flush()
    }finally{
        if($spool){$spool.Dispose()};if($backing){$backing.Dispose()}
    }
}
function Invoke-BcIsolatedPairObservation($A,$B,$Item,[int]$MaxCaptureBytes,[int]$MaxLines,[long]$MaxCells,[Threading.CancellationToken]$Token,$StageTimings,$PackageLimits,$SpoolContext,[Collections.IDictionary]$ScanScope){
    $Token.ThrowIfCancellationRequested()
    if($null -eq $SpoolContext -or -not (Test-BcIsolatedZipItem $Item)){throw 'Isolated ZIP requires a paired item and a temporary workspace.'}
    $runtime=Get-BcIsolationRuntime
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $relative=$Item.A[0].RelativePath
    $request=[ordered]@{nonce=[guid]::NewGuid().ToString('N');rootA=$A.Root;identityA=$A.RootIdentity;rootB=$B.Root;identityB=$B.RootIdentity;
        relative=$relative;fingerprintA=[CentralBC.Comparator.PairProcessIsolation]::Fingerprint($Item.A[0]);fingerprintB=[CentralBC.Comparator.PairProcessIsolation]::Fingerprint($Item.B[0]);
        workspace=$SpoolContext.Directory;manifest=$runtime.manifest;manifestSha256=$runtime.sha256;assemblySha256=$runtime.assemblySha256;
        limits=$PackageLimits;scanScope=$ScanScope;maxCaptureBytes=$MaxCaptureBytes;maxLines=$MaxLines;maxCells=$MaxCells}
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $payload=[Convert]::ToBase64String($utf8.GetBytes((ConvertTo-Json -InputObject $request -Depth 8 -Compress)))
    $runtimePath=[Convert]::ToBase64String($utf8.GetBytes($PSScriptRoot))
    $command=@'
$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue'
try{
    $request=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__REQUEST__'))|ConvertFrom-Json
    $runtime=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__RUNTIME__'))
    & (Join-Path $runtime 'initialize-comparator.ps1') -RuntimeManifest $request.manifest -ExpectedManifestSha256 $request.manifestSha256|Out-Null
    . (Join-Path $runtime 'pair-observation.ps1')
    Invoke-BcIsolatedPairChild $request
    exit 0
}catch{
    $cause=$_.Exception
    while($cause){if($cause -is [OutOfMemoryException]){exit 91};$cause=$cause.InnerException}
    exit 92
}
'@
    $command=$command.Replace('__REQUEST__',$payload).Replace('__RUNTIME__',$runtimePath)
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    $exe=Join-Path $PSHOME $(if($PSVersionTable.PSEdition -ceq 'Core'){'pwsh.exe'}else{'powershell.exe'})
    $backing=$null;$received=$null;$keep=$false
    try{
        $backing=[CentralBC.Comparator.TemporaryWorkspace]::Open($A.Root,$B.Root,$SpoolContext.Directory,$A.RootIdentity,$B.RootIdentity)
        $received=[CentralBC.Comparator.PairProcessIsolation]::Run($exe,$encoded,$backing,1800,$Token)
        $backing=$null
        $data=ConvertFrom-Json -InputObject $received.Envelope -ErrorAction Stop
        $index=$data.index
        if($data.version -ne 1 -or $data.nonce -cne $request.nonce -or $data.assemblySha256 -cne $runtime.assemblySha256 -or
           $data.condition -cne 'PairedFile' -or $index.path -cne $relative -or $index.contentKind -cne 'Zip' -or
           $index.category -cnotin @('Equal','Different','Inconclusive') -or
           [bool]$index.incomplete -ne ([int]$data.inconclusive -eq 1) -or ($null -ne $data.scanSelection -and $data.scanSelection -cnotin @('Included','Excluded','ExcludedByInvestigation','IncludedForConflict','Indeterminate')) -or ($null -ne $data.scanInvestigationDecision -and $data.scanInvestigationDecision -cnotin @('Match','NoMatch','Indeterminate')) -or $data.inconclusive -notin @(0,1) -or $data.pairedObserved -notin @(0,1)){
            throw 'Isolated evidence envelope identity mismatch.'
        }
        $observed=@()
        if($data.pairedObserved -eq 1){
            if($index.category -ceq 'Inconclusive' -or @($data.observed).Count -ne 2 -or $index.sizeA -ne $Item.A[0].Size -or $index.sizeB -ne $Item.B[0].Size){throw 'Invalid isolated revalidation scope.'}
            foreach($side in @('A','B')){
                $rows=@($data.observed|Where-Object {$_.side -ceq $side})
                if($rows.Count -ne 1 -or $rows[0].sha256 -cnotmatch '^[a-f0-9]{64}$'){throw 'Invalid isolated source digest.'}
                $observed+=@([pscustomobject]@{path=$relative;side=$side;sha256=$rows[0].sha256;metadata=$Item.$side[0]})
            }
        }elseif(@($data.observed|Where-Object {$_}).Count -ne 0 -or $index.category -cne 'Inconclusive'){throw 'Missing isolated revalidation scope.'}
        foreach($key in @($StageTimings.Keys)){
            if($null -ne $data.stageTimings.PSObject.Properties[$key]){
                $value=[double]$data.stageTimings.$key
                if([double]::IsNaN($value) -or [double]::IsInfinity($value) -or $value -lt 0){throw 'Invalid isolated timing.'}
                $StageTimings[$key]+=$value
            }
        }
        $StageTimings['isolatedPairs']++;$StageTimings['isolatedChildMs']+=$clock.Elapsed.TotalMilliseconds
        $pair=[pscustomobject]@{event='Pair';provisional=$true;index=$index;json=$null;spool=$received.Spool;condition=$data.condition;packageCondition=$data.packageCondition;
            issue=$data.issue;supplementary=$data.supplementary;serializationMs=$data.serializationMs;projectionMs=$data.projectionMs;
            serializationMemoryBefore=$data.serializationMemoryBefore;serializationMemoryAfter=$data.serializationMemoryAfter;nativeFragments=0;nativeChars=0;nativeOutcome='IsolatedSpool'}
        $keep=$true
        [pscustomobject]@{pair=$pair;scanSelection=$data.scanSelection;scanInvestigationDecision=$data.scanInvestigationDecision;observed=$observed;inconclusive=[int]$data.inconclusive;pairedObserved=[int]$data.pairedObserved;exclusiveObserved=0;conflictObserved=0;stageTimings=$StageTimings;elapsedItemMs=$clock.Elapsed.TotalMilliseconds}
    }finally{
        if(-not $keep -and $received){$received.Dispose()}
        if($backing){$backing.Dispose()}
    }
}
