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

# Verify equivalent literal Unicode round-trip and fail-closed behavior in both operational backings.
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('bc-evidence-integrity-'+[guid]::NewGuid().ToString('N'))
foreach($mode in @('RAM','SegmentFile')){
    foreach($fault in @('Truncate','Extend','Closed','BeforeSeal','BeforeAppend','InvalidId','None')){
        $backing=$null;$candidate=$null
        try{
            $backing=if($mode -ceq 'RAM'){[IO.MemoryStream]::new()}else{[IO.File]::Open($fixture,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
            $candidate=[CentralBC.Comparator.IndexedEvidenceStore]::new($backing,4096,3)
            $literal='{"text":"'+[char]0x00E9+'e'+[char]0x0301+[char]::ConvertFromUtf32(0x1F600)+'"}'
            $candidate.Append('a.skye',$null,'Different',$false,$literal)
            if($fault -cin @('BeforeSeal','BeforeAppend')){
                $backing.SetLength($backing.Length+1)
                $rejected=$false
                try{
                    if($fault -ceq 'BeforeSeal'){$candidate.Seal(1)}
                    else{$candidate.Append('b.skye',$null,'Equal',$false,'{}')}
                }catch{$rejected=$true}
                Assert-True ($rejected -and -not $candidate.IsSealed) "$mode $fault must reject changed length"
                $rejected=$false
                try{$candidate.Seal(1)}catch{$rejected=$true}
                Assert-True $rejected "$mode $fault must remain faulted"
                continue
            }
            $candidate.Seal(1)
            Assert-True ($candidate.Read(1) -ceq $literal) "$mode literal Unicode round trip"
            if($fault -ceq 'None'){continue}
            if($fault -ceq 'InvalidId'){
                $rejected=$false
                try{[void]$candidate.Read(2)}catch{$rejected=$true}
                Assert-True ($rejected -and $candidate.IsSealed -and $candidate.Read(1) -ceq $literal) "$mode invalid query must not fault valid evidence"
                continue
            }
            switch -CaseSensitive ($fault){
                'Truncate' {$backing.SetLength($backing.Length-1)}
                'Extend' {$backing.SetLength($backing.Length+1)}
                'Closed' {$backing.Dispose()}
            }
            $rejected=$false
            try{[void]$candidate.Read(1)}catch{$rejected=$true}
            Assert-True ($rejected -and -not $candidate.IsSealed) "$mode $fault must invalidate evidence"
            $rejected=$false
            try{[void]$candidate.Counts()}catch{$rejected=$true}
            Assert-True $rejected "$mode $fault must reject subsequent index queries"
        }finally{
            if($null -ne $candidate){$candidate.Dispose()}elseif($null -ne $backing){$backing.Dispose()}
            if($mode -ceq 'SegmentFile' -and [IO.File]::Exists($fixture)){[IO.File]::Delete($fixture)}
        }
    }
}
Write-Host 'PASS RAM/SegmentFile Unicode and backing stream fault isolation'
