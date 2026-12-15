$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
Add-Type -Path (Join-Path $runtime 'IndexedEvidenceStore.cs')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
$memory=[IO.MemoryStream]::new()
$store=[CentralBC.Comparator.IndexedEvidenceStore]::new($memory,1024,3)
try{
    $store.Append('a.txt',$null,'Different',$false,'{"text":"original"}')
    $store.Seal(1)
    Assert-True ($store.Read(1) -ceq '{"text":"original"}') 'Exact stored payload'
    # Synthetic adversarial mutation of the private backing stream, same size.
    $memory.Position=9;$memory.WriteByte(88)
    $rejected=$false
    try{[void]$store.Read(1)}catch{$rejected=$true}
    Assert-True ($rejected -and -not $store.IsSealed) 'Corruption faults the store'
    $rejected=$false
    try{[void]$store.Read(1)}catch{$rejected=$true}
    Assert-True $rejected 'Faulted store cannot serve further evidence'
}finally{$store.Dispose()}
Write-Host 'PASS per-record evidence integrity and fail-closed read'
