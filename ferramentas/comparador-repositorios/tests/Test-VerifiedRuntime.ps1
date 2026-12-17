[CmdletBinding()]
param([string]$ManifestPath,[string]$ExpectedSha256,[switch]$Probe,[switch]$ExpectRejected)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
if($Probe){
    if($ExpectRejected){
        $rejected=$false
        try{& (Join-Path $runtime 'initialize-comparator.ps1') -RuntimeManifest $ManifestPath -ExpectedManifestSha256 $ExpectedSha256|Out-Null}
        catch{$rejected=$_.Exception.Message -like '*SHA-256 mismatch*'}
        Assert-True ($rejected -and -not ('CentralBC.Comparator.IndexedEvidenceStore' -as [type])) 'Tampered resource rejected before assembly load'
        exit 0
    }
    $prepared=& (Join-Path $runtime 'initialize-comparator.ps1') -RuntimeManifest $ManifestPath -ExpectedManifestSha256 $ExpectedSha256
    Assert-True ($prepared.status -ceq 'PreparedVerifiedCandidate' -and $prepared.manifestSha256 -ceq $ExpectedSha256 -and -not $prepared.publishable) 'Verified candidate load'
    $provenance=[AppDomain]::CurrentDomain.GetData('BC.Comparator.PinnedRuntime.'+$prepared.moduleVersionId)
    Assert-True ($provenance[0] -ceq $ExpectedSha256 -and $provenance[1] -ceq $prepared.assemblySha256) 'Pinned provenance matches loaded assembly'
    exit 0
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('bc-runtime-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
try{
    $built=& (Join-Path $PSScriptRoot 'Build-ComparatorRuntime.ps1') -Directory $root
    $hostExe=(Get-Process -Id $PID).Path
    & $hostExe -NoProfile -File $PSCommandPath -Probe -ManifestPath $built.manifestPath -ExpectedSha256 $built.manifestSha256
    Assert-True ($LASTEXITCODE -eq 0) 'Fresh host verified load and functional probe'
    # Tamper assembly with manifest unchanged. Its hash must be rejected before load.
    $dll=Join-Path $root 'comparator.dll'
    $original=[IO.File]::ReadAllBytes($dll)
    $tampered=[byte[]]$original.Clone();$tampered[0]=$tampered[0] -bxor 1
    [IO.File]::WriteAllBytes($dll,$tampered)
    & $hostExe -NoProfile -File $PSCommandPath -Probe -ManifestPath $built.manifestPath -ExpectedSha256 $built.manifestSha256 -ExpectRejected
    Assert-True ($LASTEXITCODE -eq 0) 'Tampered binary must not load'
    [IO.File]::WriteAllBytes($dll,$original)
    $a=Join-Path $root 'A';$b=Join-Path $root 'B';$workspace=Join-Path $root 'Workspace'
    foreach($dir in @($a,$b,$workspace)){[void][IO.Directory]::CreateDirectory($dir)}
    [IO.File]::WriteAllText((Join-Path $a 'sample.skye'),'A')
    [IO.File]::WriteAllText((Join-Path $b 'sample.skye'),'B')
    $launcher=Join-Path $runtime 'iniciar-comparador-cli.ps1'
    $raw=& $hostExe -NoProfile -NonInteractive -File $launcher -A $a -B $b -RuntimeManifest $built.manifestPath -ExpectedManifestSha256 $built.manifestSha256 -WorkspaceDirectory $workspace -NoProgress
    $code=$LASTEXITCODE;$parsed=($raw -join [Environment]::NewLine)|ConvertFrom-Json
    Assert-True ($code -eq 0 -and $parsed.code -eq 0 -and $parsed.counts.Different -eq 1) "Standalone direct CLI JSON and exit 0: code=$code; status=$($parsed.status); diagnostic=$($parsed.diagnostic)"
    Assert-True (@(Get-ChildItem -LiteralPath $workspace -Force).Count -eq 0) 'Standalone CLI disposes workspace'
    # Real ZIP pair with a pinned runtime: compare complete canonical evidence
    # against the normal producer, then exercise the worker placement too.
    foreach($side in @('A','B')){
        $dir=if($side -ceq 'A'){$a}else{$b}
        $stream=[IO.File]::Open((Join-Path $dir 'isolated.zip'),[IO.FileMode]::CreateNew)
        $zip=$null
        try{
            Add-Type -AssemblyName System.IO.Compression
            $zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
            $entry=$zip.CreateEntry('Definition_Synthetic.xml');$entry.LastWriteTime=[DateTimeOffset]::new(2024,1,1,0,0,0,[TimeSpan]::Zero)
            $member=$entry.Open()
            try{$bytes=[Text.Encoding]::UTF8.GetBytes(('<Product name="'+$side+'" modelType="api">'+('<x/>'*500)+'</Product>'));$member.Write($bytes,0,$bytes.Length)}finally{$member.Dispose()}
        }finally{if($zip){$zip.Dispose()}else{$stream.Dispose()}}
    }
    $baseArgs=@('-NoProfile','-NonInteractive','-File',$launcher,'-A',$a,'-B',$b,'-RuntimeManifest',$built.manifestPath,'-ExpectedManifestSha256',$built.manifestSha256,'-WorkspaceDirectory',$workspace,'-DetailId','1','-NoProgress')
    $normal=(& $hostExe @baseArgs -IsolationMode InProcess -SerializationMode Coordinator)-join [Environment]::NewLine
    Assert-True ($LASTEXITCODE -eq 0) 'Reference ZIP session succeeded'
    $normal=$normal|ConvertFrom-Json
    foreach($mode in @('Coordinator','Workers')){
        $raw=(& $hostExe @baseArgs -IsolationMode IsolatedZip -SerializationMode $mode)-join [Environment]::NewLine
        $code=$LASTEXITCODE;$isolated=$raw|ConvertFrom-Json
        Assert-True ($code -eq 0 -and $isolated.final.timings.workerStageTotalsMs.isolatedPairs -eq 1 -and $isolated.final.revalidatedFiles -eq 4 -and
            (ConvertTo-Json -InputObject $isolated.detail -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $normal.detail -Depth 100 -Compress)) ('Isolated ZIP exact evidence: '+$mode+'; '+$isolated.diagnostic)
        Assert-True (@(Get-ChildItem -LiteralPath $workspace -Force).Count -eq 0) 'Isolated ZIP releases child and parent workspace'
    }
    [IO.File]::Delete((Join-Path $a 'isolated.zip'));[IO.File]::Delete((Join-Path $b 'isolated.zip'))
    [IO.File]::WriteAllBytes((Join-Path $b 'sample.skye'),[byte[]]@(255))
    $raw=& $hostExe -NoProfile -NonInteractive -File $launcher -A $a -B $b -RuntimeManifest $built.manifestPath -ExpectedManifestSha256 $built.manifestSha256 -NoProgress
    $code=$LASTEXITCODE;$parsed=($raw -join [Environment]::NewLine)|ConvertFrom-Json
    Assert-True ($code -eq 2 -and $parsed.status -ceq 'Partial' -and $parsed.rows.Count -eq 0) 'Standalone CLI exit 2 and no partial publication'
    # Trusted manifest with deliberately wrong script digest must reject before load.
    $manifest=Get-Content -LiteralPath $built.manifestPath -Raw|ConvertFrom-Json
    Assert-True ($manifest.schemaVersion -eq 2 -and @($manifest.scripts).Count -gt 3) 'Pinned script inventory'
    $manifest.scripts[0].sha256='0'*64
    $wrongManifest=Join-Path $root 'wrong-scripts.json'
    [IO.File]::WriteAllText($wrongManifest,(ConvertTo-Json $manifest -Depth 8 -Compress),[Text.UTF8Encoding]::new($false))
    $wrongHash=(Get-FileHash -LiteralPath $wrongManifest).Hash.ToLowerInvariant()
    & $hostExe -NoProfile -File $PSCommandPath -Probe -ManifestPath $wrongManifest -ExpectedSha256 $wrongHash -ExpectRejected
    Assert-True ($LASTEXITCODE -eq 0) 'Wrong script digest rejected before assembly load'
    $wrong='0'*64
    & $hostExe -NoProfile -File $PSCommandPath -Probe -ManifestPath $built.manifestPath -ExpectedSha256 $wrong -ExpectRejected
    Assert-True ($LASTEXITCODE -eq 0) 'Untrusted manifest rejected'
    Write-Host 'PASS pinned runtime assembly candidate, manifest and tamper rejection'
}finally{Remove-Item -LiteralPath $root -Recurse -Force}
