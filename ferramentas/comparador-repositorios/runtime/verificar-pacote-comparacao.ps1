# Offline independent verifier: no A/B, compiler, extraction, or writes.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Path,
      [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedSha256,
      [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{32}$')][string]$SessionId,
      [ValidateRange(1,8589934592)][long]$MaxUncompressedBytes=1073741824,
      [ValidateRange(1,1000000)][int]$MaxEntries=100000)
$ErrorActionPreference='Stop'
$file=$null;$sha=$null
try{
    . (Join-Path $PSScriptRoot '../../../compartilhado/recursos-tecnicos/gerenciador.ps1')
    . (Join-Path $PSScriptRoot 'bundle-export.ps1')
    . (Join-Path $PSScriptRoot 'comparator-config.ps1')
    $exportLimits=(Get-BcComparatorLimits).ExportLimits
    if(-not $PSBoundParameters.ContainsKey('MaxUncompressedBytes')){$MaxUncompressedBytes=$exportLimits.MaxUncompressedBytes}
    if(-not $PSBoundParameters.ContainsKey('MaxEntries')){$MaxEntries=$exportLimits.MaxEntries}
    Add-Type -AssemblyName System.IO.Compression
    $before=Get-BcResourcePathObservation $Path
    if($before.status -cne 'Observed' -or $before.item.PSIsContainer){throw 'Unsafe or unavailable bundle path.'}
    $file=[IO.File]::Open($before.item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $size=$file.Length
    if($size -le 0 -or $size -gt 9663676416){throw 'Bundle size outside verification policy.'}
    $sha=[Security.Cryptography.SHA256]::Create()
    $actual=[BitConverter]::ToString($sha.ComputeHash($file)).Replace('-','').ToLowerInvariant()
    if(-not [string]::Equals($actual,$ExpectedSha256,[StringComparison]::OrdinalIgnoreCase)){throw 'External bundle SHA-256 mismatch.'}
    $verified=Test-BcComparisonBundleStream $file $SessionId.ToLowerInvariant() -MaxUncompressedBytes $MaxUncompressedBytes -MaxEntries $MaxEntries
    $again=[BitConverter]::ToString($sha.ComputeHash($file)).Replace('-','').ToLowerInvariant()
    $after=Get-BcResourcePathObservation $Path
    if($again -cne $actual -or $file.Length -ne $size -or $after.status -cne 'Observed' -or
       $after.item.PSIsContainer -or $after.item.Length -ne $size -or
       $before.item.CreationTimeUtc -ne $after.item.CreationTimeUtc -or $before.item.LastWriteTimeUtc -ne $after.item.LastWriteTimeUtc){throw 'Bundle changed during verification.'}
    [pscustomobject]@{code=0;status=$verified.status;sessionId=$verified.sessionId;entries=$verified.entries;records=$verified.records;size=$size;sha256=$actual;publishable=$false}|ConvertTo-Json -Compress
    exit 0
}catch{
    [pscustomobject]@{code=1;status='Rejected';diagnostic=$_.Exception.Message;publishable=$false}|ConvertTo-Json -Compress
    exit 1
}finally{if($sha){$sha.Dispose()};if($file){$file.Dispose()}}
