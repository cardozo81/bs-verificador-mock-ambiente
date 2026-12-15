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
    $wrong='0'*64
    & $hostExe -NoProfile -File $PSCommandPath -Probe -ManifestPath $built.manifestPath -ExpectedSha256 $wrong -ExpectRejected
    Assert-True ($LASTEXITCODE -eq 0) 'Untrusted manifest rejected'
    Write-Host 'PASS pinned runtime assembly candidate, manifest and tamper rejection'
}finally{Remove-Item -LiteralPath $root -Recurse -Force}
