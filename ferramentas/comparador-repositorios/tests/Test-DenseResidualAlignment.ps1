# Explicit dense exact-alignment benchmark, no original content.
[CmdletBinding()]
param([ValidateSet(100000,175000,410000)][int]$Lines=100000)
$ErrorActionPreference='Stop'
$runtime=Join-Path $PSScriptRoot '../runtime'
Add-Type -Path (Join-Path $runtime 'ExactText.cs')
$token=[Threading.CancellationToken]::None
$half=[int]($Lines/2)
# The shared symbols repeat non-contiguously within each block. The block
# alphabets are disjoint, so a common subsequence cannot use both blocks.
$a=("<a/>"+[char]10+"<b/>"+[char]10)*([int]($half/2))
$b=("<c/>"+[char]10+"<d/>"+[char]10)*([int]($half/2))
$left="<Root>"+[char]10+$a+$b+"</Root>"
$right="<Root>"+[char]10+$b+$a+"</Root>"
$clock=[Diagnostics.Stopwatch]::StartNew()
$result=[CentralBC.Comparator.ExactText]::Compare($left,$right,1000000,32000000,$token)
$clock.Stop()
if($result.Status -cne 'Complete'){throw ('Dense profile incomplete: '+$result.Diagnostic)}
$cost=0;$countA=0;$countB=0
foreach($row in $result.Rows){
    if($row.Kind -cne 'Equal'){$cost++}
    if($row.Kind -cne 'Add'){$countA++}
    if($row.Kind -cne 'Remove'){$countB++}
}
if($cost -ne $Lines -or $countA -ne ($Lines+2) -or $countB -ne ($Lines+2)){throw 'Dense exact optimum or reconstruction cardinality mismatch'}
[pscustomobject]@{status='Passed';lines=$Lines;editCost=$cost;elapsedMs=$clock.Elapsed.TotalMilliseconds}
