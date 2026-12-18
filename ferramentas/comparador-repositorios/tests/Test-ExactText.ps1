$ErrorActionPreference='Stop'
Add-Type -Path (Join-Path $PSScriptRoot '../runtime/ExactText.cs')
function Assert-True($condition,[string]$message){if(-not $condition){throw $message}}
function Assert-Diff([string]$a,[string]$b,[int]$expected=-1,[long]$budget=4000000){
    $result=[CentralBC.Comparator.ExactText]::Compare($a,$b,100000,$budget)
    Assert-True ($result.Status -ceq 'Complete') ('Diff incomplete: '+$result.Diagnostic)
    $left=New-Object Text.StringBuilder
    $right=New-Object Text.StringBuilder
    $ia=0; $ib=0; $changes=0
    foreach($r in $result.Rows){
        if($r.Kind -cne 'Add'){
            $ia++
            Assert-True ($r.LineA -eq $ia) 'A line number'
            [void]$left.Append($r.Text)
        }else{Assert-True ($null -eq $r.LineA) 'Add has A line'}
        if($r.Kind -cne 'Remove'){
            $ib++
            Assert-True ($r.LineB -eq $ib) 'B line number'
            [void]$right.Append($r.Text)
        }else{Assert-True ($null -eq $r.LineB) 'Remove has B line'}
        if($r.Kind -cne 'Equal'){$changes++}
    }
    Assert-True ([string]::Equals($left.ToString(),$a,[StringComparison]::Ordinal)) 'A reconstruction'
    Assert-True ([string]::Equals($right.ToString(),$b,[StringComparison]::Ordinal)) 'B reconstruction'
    if($expected -ge 0){Assert-True ($changes -eq $expected) "Expected $expected edits, got $changes"}
}
foreach($literal in @('',"a","a`r","a`n","a`r`n","`n`n","a`rb`nc`r`nd")){
    $token=[Threading.CancellationToken]::None
    Assert-True ([CentralBC.Comparator.ExactText]::CountLines($literal,100,$token) -eq [CentralBC.Comparator.ExactText]::Lines($literal,100,$token).Length) 'Literal count matches split'
}
$blocked=$false
try{[void][CentralBC.Comparator.ExactText]::CountLines("a`nb",1,[Threading.CancellationToken]::None)}catch{$blocked=$_.Exception.Message -like '*Line limit exceeded*'}
Assert-True $blocked 'Count enforces same line limit'
$neutral=[CentralBC.Comparator.ExactText]::ProjectLiteral("a`r`nb",'B',10)
Assert-True ($neutral.Length -eq 2 -and $neutral[0].Kind -ceq 'LiteralB' -and $null -eq $neutral[0].LineA -and $neutral[0].LineB -eq 1 -and $neutral[0].Text -ceq "a`r`n" -and $neutral[0].ChangedSpans.Length -eq 0) 'Neutral literal lines never claim alignment'
Assert-Diff '' '' 0
Assert-Diff '' "a`n" 1
Assert-Diff "a`n" '' 1
Assert-Diff "a`r`nb`t `nc" "a`nb`t `nc" 2
Assert-Diff "a`n" 'a' 2
Assert-Diff "a`r" "a`n" 2
Assert-Diff "a`n`n" "a`n" 1
Assert-Diff "a`n" "A`n" 2
Assert-Diff "same`n" "same`n" 0
Assert-Diff "a`nb`na`nb`n" "b`na`nb`na`n" 2
$large="same`n"*20000
Assert-Diff $large ("insert`n"+$large) 1
Assert-Diff $large ($large.Substring(0,60000)+$large.Substring(60005)) 1
# Independent insertion/deletion edit-distance oracle for small cases.
function Get-EditCost([string]$a,[string]$b){
    $x=[CentralBC.Comparator.ExactText]::Lines($a,1000)
    $y=[CentralBC.Comparator.ExactText]::Lines($b,1000)
    $prev=New-Object int[] ($y.Length+1)
    for($j=0;$j -le $y.Length;$j++){$prev[$j]=$j}
    for($i=1;$i -le $x.Length;$i++){
        $next=New-Object int[] ($y.Length+1)
        $next[0]=$i
        for($j=1;$j -le $y.Length;$j++){
            if([string]::Equals($x[$i-1],$y[$j-1],[StringComparison]::Ordinal)){$next[$j]=$prev[$j-1]}
            else{$next[$j]=1+[Math]::Min($prev[$j],$next[$j-1])}
        }
        $prev=$next
    }
    return $prev[$y.Length]
}
# Dense matrix above the ordinal-ID threshold: case and line terminators remain distinct.
$matrixA='left-start'+[char]10+(-join @(for($i=0;$i -lt 280;$i++){('line-'+($i%23))+[char]13+[char]10}))+'left-end'+[char]10
$matrixB='right-start'+[char]10+(-join @(for($i=0;$i -lt 280;$i++){if($i%7 -eq 0){('LINE-'+($i%23))+[char]10}else{('line-'+($i%23))+[char]13+[char]10}}))+'right-end'+[char]10
Assert-Diff $matrixA $matrixB (Get-EditCost $matrixA $matrixB) 1000000
# Widely separated changes force Myers instead of the small LCS matrix.
$a=-join @(for($i=0;$i -lt 6000;$i++){"line $i"+[char]10})
$b=$a.Replace("line 10"+[char]10,"new 10"+[char]10).Replace("line 5900"+[char]10,"new 5900"+[char]10)
Assert-Diff $a $b 4 4000000
# Non-trivial repeated middle: force the alternate algorithm with a small budget.
$a="a"+[char]10+("same"+[char]10)*200+"z"+[char]10
$b="b"+[char]10+("same"+[char]10)*200+"y"+[char]10
Assert-Diff $a $b 4 2000
$rng=New-Object Random 414
$alphabet=@("a","b","A"," ","")
for($case=0;$case -lt 500;$case++){
    $a=-join @(for($i=0;$i -lt 12;$i++){if($rng.Next(3) -ne 0){$alphabet[$rng.Next($alphabet.Count)]+[char]10}})
    $b=-join @(for($i=0;$i -lt 12;$i++){if($rng.Next(3) -ne 0){$alphabet[$rng.Next($alphabet.Count)]+[char]10}})
    Assert-Diff $a $b (Get-EditCost $a $b)
}
$disjointA=-join @(for($i=0;$i -lt 4000;$i++){"left-$i"+[char]10})
$disjointB=-join @(for($i=0;$i -lt 4000;$i++){"right-$i"+[char]10})
Assert-Diff $disjointA $disjointB 8000 10000
# Sparse exact matching: distant, heavily divergent regions with known common unique anchors.
$sa=-join @(for($i=0;$i -lt 3000;$i++){if($i%100 -eq 50){"anchor-$i"+[char]10}else{"left-$i"+[char]10}})
$sb=-join @(for($i=0;$i -lt 3000;$i++){if($i%100 -eq 50){"anchor-$i"+[char]10}else{"right-$i"+[char]10}})
Assert-Diff $sa $sb 5940 20000
# Dense repeated common lines separated by many unique edits. The multiset
# upper bound proves the exact optimum without a quadratic match trace.
$orderedA=-join @(for($i=0;$i -lt 3000;$i++){"left-$i`nsame`n"})
$orderedB=-join @(for($i=0;$i -lt 3000;$i++){"right-$i`nsame`n"})
Assert-Diff $orderedA $orderedB 6000 60000
# Dense repeated surplus lines on the longer side: optimality is proved
# by matching every line of the shorter side, in both directions.
$short="a`nb`n"*2000
$long=("b`na`na`n"*2000)+"b`na`n"
Assert-Diff $short $long 2002 25000
Assert-Diff $long $short 2002 25000
# Dense blocks with surplus on both sides: the reverse tie preference reaches
# the proven multiset bound where the original preference can fail.
$blockA=('a'+[char]10)*3000+('b'+[char]10)*1000+('a'+[char]10)*1000
$blockB=('b'+[char]10)*1000+('a'+[char]10)*3000+('b'+[char]10)*1000
Assert-Diff $blockA $blockB 2000 60000
$limited=[CentralBC.Comparator.ExactText]::Compare("a`nb`nc","x`ny`nz",100,2)
Assert-True ($limited.Status -ceq 'Inconclusive' -and $limited.Rows.Count -eq 0) 'Explicit matrix limit'
$limited=[CentralBC.Comparator.ExactText]::Compare("a`nb","a`nb",1,100)
Assert-True ($limited.Status -ceq 'Inconclusive' -and $limited.Rows.Count -eq 0) 'Explicit line limit'
$original="a$([char]0xE9)`r`n `t"
foreach($encoding in @((New-Object Text.UTF8Encoding($true,$true)),(New-Object Text.UnicodeEncoding($false,$true,$true)),(New-Object Text.UnicodeEncoding($true,$true,$true)),(New-Object Text.UTF32Encoding($false,$true,$true)),(New-Object Text.UTF32Encoding($true,$true,$true)))){
    [byte[]]$bytes=$encoding.GetPreamble()+$encoding.GetBytes($original)
    $decoded=[CentralBC.Comparator.ExactText]::Decode($bytes,1000)
    Assert-True ($decoded.HasBom -and [string]::Equals($decoded.Text,$original,[StringComparison]::Ordinal)) 'BOM and exact decoded text'
}
# A supplementary scalar deliberately straddles the native encoding chunk.
$boundary=('x'*16383)+[char]::ConvertFromUtf32(0x1F600)+('y'*17000)+[char]13+[char]10
foreach($encoding in @((New-Object Text.UTF8Encoding($true,$true)),(New-Object Text.UnicodeEncoding($false,$true,$true)),(New-Object Text.UnicodeEncoding($true,$true,$true)),(New-Object Text.UTF32Encoding($false,$true,$true)),(New-Object Text.UTF32Encoding($true,$true,$true)))){
    [byte[]]$bytes=$encoding.GetPreamble()+$encoding.GetBytes($boundary)
    $decoded=[CentralBC.Comparator.ExactText]::Decode($bytes,$bytes.Length)
    Assert-True ($decoded.HasBom -and [string]::Equals($decoded.Text,$boundary,[StringComparison]::Ordinal)) 'Bounded encoding proof across scalar boundary'
}
$decoded=[CentralBC.Comparator.ExactText]::Decode([Text.Encoding]::UTF8.GetBytes($original),1000)
Assert-True (-not $decoded.HasBom -and $decoded.Text -ceq $original) 'UTF-8 without BOM'
foreach($bytes in @(@(0xC0,0xAF),@(0xFF,0xFE,0x61),@(0,65))){
    $blocked=$false
    try{[void][CentralBC.Comparator.ExactText]::Decode([byte[]]$bytes,1000)}catch{$blocked=$true}
    Assert-True $blocked 'Invalid/ambiguous input must fail'
}
Write-Host 'PASS exact textual diff and encoding candidates'

# One-line block: literal spans, including supplementary Unicode and terminators.
$emoji=[char]::ConvertFromUtf32(0x1F600)
$other=[char]::ConvertFromUtf32(0x1F601)
$x='p'+$emoji+'s'+[char]13+[char]10
$y='p'+$other+'s'+[char]10
$d=[CentralBC.Comparator.ExactText]::Compare($x,$y,100,1000)
Assert-True ($d.InlineStatus -ceq 'Complete' -and $d.Rows.Count -eq 2) 'Inline complete'
$l=$d.Rows[0];$r=$d.Rows[1]
Assert-True ($l.ChangedSpans.Count -eq 2 -and $l.ChangedSpans[0].Start -eq 1 -and $l.ChangedSpans[0].Length -eq 2 -and $l.ChangedSpans[1].Start -eq 4 -and $l.ChangedSpans[1].Length -eq 1) 'A spans preserve scalar boundaries and CR'
Assert-True ($r.ChangedSpans.Count -eq 1 -and $r.ChangedSpans[0].Start -eq 1 -and $r.ChangedSpans[0].Length -eq 2 -and $l.AlignedLine -eq 1 -and $r.AlignedLine -eq 1) 'B spans and line alignment'
$d=[CentralBC.Comparator.ExactText]::Compare("a`nb","x`ny",100,1000)
Assert-True ($d.Status -ceq 'Complete' -and $d.InlineStatus -ceq 'UnalignedBlocks') 'No speculative multi-line alignment'
$d=[CentralBC.Comparator.ExactText]::Compare(('a'*5000),('b'*5000),100,1000)
Assert-True ($d.Status -ceq 'Complete' -and $d.InlineStatus -ceq 'Inconclusive') 'Inline limit independent from literal line script'


# Long near-identical single-line text: only the differing middle consumes the matrix.
$prefix='p'*12000;$suffix='q'*12000
$a=$prefix+$emoji+$suffix+[char]13+[char]10
$b=$prefix+$other+$suffix+[char]13+[char]10
$d=[CentralBC.Comparator.ExactText]::Compare($a,$b,100,100000)
Assert-True ($d.Status -ceq 'Complete' -and $d.InlineStatus -ceq 'Complete') 'Long near-identical line can be precisely highlighted'
foreach($row in $d.Rows){
    Assert-True ($row.ChangedSpans.Count -eq 1 -and $row.ChangedSpans[0].Start -eq $prefix.Length -and $row.ChangedSpans[0].Length -eq 2) 'Long scalar span'
}
# Independent edit-distance reference for sparse repeated middle. Matrix
# exceeds the supplied budget, while the bounded Myers trace fits.
for($case=0;$case -lt 20;$case++){
    $source=@(for($i=0;$i -lt 80;$i++){$alphabet[$rng.Next($alphabet.Count)]+[char]10})
    $target=@($source.Clone())
    $source[0]='left-first'+[char]10;$target[0]='right-first'+[char]10
    $source[79]='left-last'+[char]10;$target[79]='right-last'+[char]10
    $target[20+$case]='middle'+[char]10
    $x=-join $source;$y=-join $target
    Assert-Diff $x $y (Get-EditCost $x $y) 1500
}
# EOL variants and Unicode literals are not normalized.
foreach($case in 0..29){
    $x=(-join @(for($i=0;$i -lt 8;$i++){ $alphabet[$rng.Next($alphabet.Count)]+@([string][char]13,[string][char]10,([string][char]13+[char]10))[$rng.Next(3)] }))
    $y=$x.Replace([string][char]13,[string][char]10)+$emoji
    Assert-Diff $x $y (Get-EditCost $x $y)
}

# EOL-only blocks retain the minimum literal edit cost and both original strings.
$ea="a`r`nb`r`n`r`nc";$eb="a`nb`n`nc`n"
Assert-Diff $ea $eb 8
$eol=[CentralBC.Comparator.ExactText]::Compare($ea,$eb,100,1000)
Assert-True ($eol.Rows.Count -eq 8 -and @($eol.Rows|Where-Object {$_.EolOnly}).Count -eq 8 -and $eol.InlineStatus -ceq 'Complete') 'Only EOL: CRLF/LF and missing final newline'
for($i=0;$i -lt $eol.Rows.Count;$i+=2){Assert-True ($eol.Rows[$i].Kind -ceq 'Remove' -and $eol.Rows[$i+1].Kind -ceq 'Add' -and $eol.Rows[$i].AlignedLine -eq $eol.Rows[$i+1].LineB) 'EOL adjacent reciprocal pair'}
Assert-True ([CentralBC.Comparator.ExactText]::OnlyEolConventionDiffers("one`r`ntwo`rthree`n","one`ntwo`r`nthree`r",[Threading.CancellationToken]::None)) 'Mixed CR, LF and CRLF are convention-only with matching final terminator presence'
Assert-True (-not [CentralBC.Comparator.ExactText]::OnlyEolConventionDiffers("one`n","one",[Threading.CancellationToken]::None)) 'Final terminator presence remains substantive'
Assert-True (-not [CentralBC.Comparator.ExactText]::OnlyEolConventionDiffers("one`r`ntwo`r`n","one`r`ntwo`r`n",[Threading.CancellationToken]::None)) 'Physically identical CRLF text is not EOL-only divergence'
Assert-True (-not [CentralBC.Comparator.ExactText]::OnlyEolConventionDiffers("one`ntwo","one`ntwo",[Threading.CancellationToken]::None)) 'Physically identical LF text is not EOL-only divergence'
$mixedA="one`r`ntwo`rthree";$mixedB="one`ntwo`r`nthree"
Assert-True ([CentralBC.Comparator.ExactText]::EqualWithNormalizedLineEndings($mixedA,0,$mixedA.Length,$mixedB,0,$mixedB.Length,[Threading.CancellationToken]::None)) 'Sliced XML comparison normalizes CR, LF and CRLF'

# Mixed edits with repeated bodies, insertions, removals and all terminators.
foreach($case in @(
    @{a="same`r`nrepeat`r`nrepeat`r`nold`r`nend";b="same`nrepeat`ninsert`nrepeat`nnew`nend`n"},
    @{a="same`rrepeat`rremove`ranchor`nlast";b="same`nrepeat`nanchor`nlast`r"},
    @{a="a`r`na`r`nanchor`nold`n";b="a`na`nanchor`nnew`n"}
)){
    Assert-Diff $case.a $case.b (Get-EditCost $case.a $case.b)
    $d=[CentralBC.Comparator.ExactText]::Compare($case.a,$case.b,100,1000)
    for($i=0;$i -lt $d.Rows.Count;$i++){
        $row=$d.Rows[$i]
        if(-not $row.EolOnly -or $row.Kind -cne 'Remove'){continue}
        $other=$d.Rows[$i+1]
        $bodyA=$row.Text.TrimEnd([char[]]@([char]13,[char]10))
        $bodyB=$other.Text.TrimEnd([char[]]@([char]13,[char]10))
        Assert-True ($other.Kind -ceq 'Add' -and $other.EolOnly -and $row.AlignedLine -eq $other.LineB -and $other.AlignedLine -eq $row.LineA -and $bodyA -ceq $bodyB -and $row.Text -cne $other.Text) 'EOL pair must be reciprocal, adjacent and ordinally equal in body'
        foreach($span in $row.ChangedSpans){Assert-True ($span.Start -ge $bodyA.Length) 'EOL A never highlights body'}
        foreach($span in $other.ChangedSpans){Assert-True ($span.Start -ge $bodyB.Length) 'EOL B never highlights body'}
    }
}

# Dense unmatched runs surrounding one repeated common literal: the exact
# upper bound is min(countA,countB), even when trace limits reject Myers/LCS.
$da=('left-A'+[char]10)*600+('common'+[char]10)*600+('left-Z'+[char]10)*600
$db=('right-A'+[char]10)*600+('common'+[char]10)*400+('right-Z'+[char]10)*600
Assert-Diff $da $db 2600 20000

# Multiple shared values and a surplus run before the next match. A
# multiset upper bound proves the exact 2400 edits despite a dense trace.
$da=('left'+[char]10)*500+('X'+[char]10)*600+('Y'+[char]10)*400+('tailA'+[char]10)*500
$db=('right'+[char]10)*500+('X'+[char]10)*400+('Y'+[char]10)*600+('tailB'+[char]10)*500
Assert-Diff $da $db 2400 25000

# Dense reversed runs have a known optimum strictly below the multiset bound.
# The full matrix/trace cannot fit this budget; bit-parallel exact fallback can.
$bitA=('A'+[char]10)*3000+('B'+[char]10)*3000
$bitB=('B'+[char]10)*3000+('A'+[char]10)*3000
Assert-Diff $bitA $bitB 6000 3000000
# Cross-word boundaries and mixed repeated symbols: compare to independent oracle.
for($case=0;$case -lt 12;$case++){
    $x=-join @(for($i=0;$i -lt 180;$i++){$alphabet[$rng.Next($alphabet.Count)]+[char]10})
    $y=-join @(for($i=0;$i -lt 193;$i++){$alphabet[$rng.Next($alphabet.Count)]+[char]10})
    Assert-Diff $x $y (Get-EditCost $x $y) 30000
}

# Reversed repeated runs with sparse unmatched literals at both ends and
# a common middle. LCS optimality is verified by an independent oracle.
for($case=0;$case -lt 8;$case++){
    $x=(-join @(for($i=0;$i -lt 120;$i++){'onlyA'+$i+[char]10}))+('A'+[char]10)*160+('C'+[char]10)*100+('B'+[char]10)*160
    $y=('B'+[char]10)*160+('C'+[char]10)*100+('A'+[char]10)*160+(-join @(for($i=0;$i -lt 100+$case;$i++){'onlyB'+$i+[char]10}))
    Assert-Diff $x $y (Get-EditCost $x $y) 70000
}

# Exact failure profile and line counts distinguish work from input cardinality.
$limited=[CentralBC.Comparator.ExactText]::Compare("a`nb`nc","x`ny`nz",100,2)
Assert-True ($limited.Diagnostic -like '*LinesA=3; LinesB=3;*' -and $limited.Diagnostic -like '*MatrixCells=16;*' -and $limited.Diagnostic -like '*MatchingPairs=0;*' -and $limited.Diagnostic -like '*LastFallback=PreparationBudget*') 'Numeric work exhaustion profile'
$limited=[CentralBC.Comparator.ExactText]::Compare("a`nb","a`nb`nc",1,100)
Assert-True ($limited.Status -ceq 'Inconclusive' -and $limited.Diagnostic -like '*Observed=3; Limit=1; LinesA=2; LinesB=3; BlockingSide=A/B*') 'Exact per-side line overflow'
$limited=[CentralBC.Comparator.ExactText]::Compare("a","a`nb",1,100)
Assert-True ($limited.Diagnostic -like '*BlockingSide=B*') 'Line overflow identifies B only'
# Many independent dense reversed runs, each using a different alphabet.
# Global dense masks and match traces cannot fit; disjoint match blocks can.
$pa=New-Object Text.StringBuilder;$pb=New-Object Text.StringBuilder
for($i=0;$i -lt 40;$i++){
    $x="x-$i"+[char]10;$y="y-$i"+[char]10
    [void]$pa.Append(($x*100)+($y*100));[void]$pb.Append(($y*100)+($x*100))
}
Assert-Diff $pa.ToString() $pb.ToString() 8000 1500000
# Compare with independent dynamic programming in small crossing cases.
for($case=0;$case -lt 12;$case++){
    $x=-join @(for($i=0;$i -lt 210;$i++){($alphabet[$rng.Next($alphabet.Count)]+'-'+[int][Math]::Floor($i/70))+[char]10})
    $y=-join @(for($i=0;$i -lt 213;$i++){($alphabet[$rng.Next($alphabet.Count)]+'-'+[int][Math]::Floor($i/71))+[char]10})
    Assert-Diff $x $y (Get-EditCost $x $y) 30000
}

# Sparse bit masks must preserve the recurrence across 64-bit word boundaries
# and many distinct values. The independent oracle verifies exact edit cost.
for($case=0;$case -lt 6;$case++){
    $x=-join @(for($i=0;$i -lt 320;$i++){('v'+$rng.Next(90))+[char]10})
    $y=-join @(for($i=0;$i -lt 333;$i++){('v'+$rng.Next(90))+[char]10})
    Assert-Diff $x $y (Get-EditCost $x $y) 80000
}
$limited=[CentralBC.Comparator.ExactText]::Compare("a`nb`nc","x`ny`nz",100,2)
Assert-True ($limited.Diagnostic -like '*BitFallback=PreparationBudget; BitWorkRemaining=2; BitRequiredWork=6;*' -and $limited.Diagnostic -like '*LastFallback=PreparationBudget; WorkRemaining=2; RequiredWork=36;*') 'Both fallback stops identify exact exhausted operation and requested work'

# Score-only sparse reconstruction for many unique reordered tokens. Known
# optimal length is one complete increasing block, not a heuristic anchor.
$sa=-join @(0..1999|ForEach-Object {"u$_`n"})
$sb=-join @((1000..1999 + 0..999)|ForEach-Object {"u$_`n"})
Assert-Diff $sa $sb 2000 250000
# Uneven multiplicity and ordering, independently checked against the oracle.
for($case=0;$case -lt 5;$case++){
    $x=-join @(for($i=0;$i -lt 250;$i++){('q'+$rng.Next(150))+[char]10})
    $y=-join @(for($i=0;$i -lt 260;$i++){('q'+$rng.Next(150))+[char]10})
    Assert-Diff $x $y (Get-EditCost $x $y) 75000
}

# Compact coordinates across a simulated chunk boundary and folded context.
$builder=[CentralBC.Comparator.DiffLayoutBuilder]::new(270,$true,$true,3)
for($i=0;$i -lt 255;$i++){$builder.Add('Equal',$i+1,$i+1,0,$false)}
$builder.Add('Remove',256,0,256,$true);$builder.Add('Add',0,256,256,$true)
for($i=257;$i -lt 270;$i++){$builder.Add('Equal',$i,$i,0,$false)}
$layout=$builder.Finish()
Assert-True ($layout.OriginalTotal -eq 270 -and $layout.Get($layout.Find(255)).kind -ceq 'Aligned' -and $layout.Find(255) -eq $layout.Find(256)) 'Compact layout reciprocal alignment across chunks'
Assert-True ($layout.Get($layout.Find(0)).kind -ceq 'Context' -and $layout.Get($layout.Find(269)).kind -ceq 'Context' -and $layout.NextChanged(-1,$false,[Threading.CancellationToken]::None) -eq 255) 'Compact context and change navigation'

# Large repetition exercises exact-size arrays and pair-local literal pooling.
$pooledA=('same'+[char]13+[char]10)*50000
$pooledB=('same'+[char]13+[char]10)*49999+'other'+[char]10
Assert-Diff $pooledA $pooledB 2 4000000

# The candidate proves alignment beyond the current production cardinality
# without constructing the million-row object graph. It is not inline evidence.
$compactA=("same`n"*1000001)+"old`r`n"+("tail`n"*10)
$compactB=("same`n"*1000001)+"new`r`n"+("tail`n"*10)
$plan=[CentralBC.Comparator.ExactText]::PlanCompactAlignment($compactA,$compactB,1000000,32000000,32MB,[Threading.CancellationToken]::None)
Assert-True ($plan.Status -ceq 'Aligned' -and $plan.LinesA -eq 1000012 -and $plan.LinesB -eq 1000012 -and $plan.RowCount -eq 1000013 -and $plan.ChangedRows -eq 2 -and $plan.RunCount -eq 4) 'Compact million-line alignment proof'
$page=$plan.ReadPage(1000000,4,[Threading.CancellationToken]::None)
Assert-True ($page[0].Kind -ceq 'Equal' -and $page[1].Kind -ceq 'Remove' -and $page[1].Text -ceq "old`r`n" -and $page[2].Kind -ceq 'Add' -and $page[2].Text -ceq "new`r`n" -and $page[3].LineA -eq 1000003 -and $page[3].LineB -eq 1000003) 'Compact page preserves exact original coordinates and EOL'
$plan=$null;$compactA=$null;$compactB=$null
$limited=[CentralBC.Comparator.ExactText]::PlanCompactAlignment("a`nb","c`nd",1,100,4,[Threading.CancellationToken]::None)
Assert-True ($limited.Status -ceq 'Inconclusive' -and $limited.Diagnostic -like '*index byte budget*') 'Compact index budget fail-closed'
foreach($case in @(@{a='';b="one`n"},@{a="x`ra`r`nb`n";b="x`rb`na`r`n"},@{a="same`nold`ntail";b="same`nnew`ntail"})){
    $candidate=[CentralBC.Comparator.ExactText]::PlanCompactAlignment($case.a,$case.b,100,10000,1MB,[Threading.CancellationToken]::None)
    Assert-True ($candidate.Status -ceq 'Aligned' -and $candidate.ChangedRows -eq (Get-EditCost $case.a $case.b)) 'Compact alignment optimal literal edit cost'
    $rows=$candidate.ReadPage(0,100,[Threading.CancellationToken]::None)
    Assert-True ((-join @($rows|Where-Object Kind -cne 'Add'|ForEach-Object Text)) -ceq $case.a -and (-join @($rows|Where-Object Kind -cne 'Remove'|ForEach-Object Text)) -ceq $case.b) 'Compact alignment full reconstruction'
}

# Canonical evidence parity at page boundaries and across EOL edit blocks.
$compactToken=[Threading.CancellationToken]::None
$prefix="same`n"*16383+"boundary`n"
$suffix="tail`n"*3
foreach($case in @(
    @{a="old`r`n";b="new`r`n"},
    @{a="one`r`ntwo`r`n";b="one`ntwo`n"},
    @{a="one`n";b=""},
    @{a="";b="added`n"},
    @{a=("old"+[char]::ConvertFromUtf32(0x1f600)+"`n");b=("new"+[char]::ConvertFromUtf32(0x1f601)+"`n")},
    @{a="a`nb`n";b="c`nd`n"}
)){
    $left=$prefix+$case.a+$suffix;$right=$prefix+$case.b+$suffix
    $canonical=[CentralBC.Comparator.ExactText]::Compare($left,$right,30000,32000000,$compactToken)
    $ready=[CentralBC.Comparator.ExactText]::PlanCompactEvidence($left,$right,30000,32000000,40000,$compactToken)
    Assert-True ($ready.EvidenceReady -and $canonical.Status -ceq 'Complete' -and $ready.Count -eq $canonical.Rows.Length -and $ready.InlineStatus -ceq $canonical.InlineStatus -and $ready.InlineDiagnostic -ceq $canonical.InlineDiagnostic) 'Compact production status and cardinality parity'
    foreach($at in @(0,16382,($ready.Count-1))){
        $count=[Math]::Min(8,$ready.Count-$at)
        $actual=$ready.ReadPage($at,$count,$compactToken)
        $expected=[CentralBC.Comparator.DiffRow[]]$canonical.Rows[$at..($at+$count-1)]
        Assert-True ((ConvertTo-Json -InputObject $actual -Depth 10 -Compress) -ceq (ConvertTo-Json -InputObject $expected -Depth 10 -Compress)) 'Compact canonical rows preserve all fields and order'
    }
}
$denied=[CentralBC.Comparator.ExactText]::PlanCompactEvidence($left,$right,30000,32000000,16384,$compactToken)
Assert-True (-not $denied.EvidenceReady) 'Compact evidence cannot bypass logical row budget'

# Dense reordered runs: weighted optimum is known independently from the
# maximum noncrossing selection of run weights (B then C beats A alone).
$runA=("a`n"*5000)+("b`n"*4000)+("c`n"*3000)
$runB=("b`n"*4000)+("c`n"*3000)+("a`n"*5000)
Assert-Diff $runA $runB 10000 150000
$runA=("a`n"*5000)+("b`n"*4000)+("c`n"*3000)
$runB=("c`n"*3000)+("b`n"*4000)+("a`n"*5000)
Assert-Diff $runA $runB 14000 150000
# Unequal lengths and absent values: preserve literal reconstruction.
$runA=("a`n"*5000)+("b`n"*4000)+("c`n"*3000)
$runB=("b`n"*3500)+("x`n"*1000)+("c`n"*2500)+("a`n"*6000)
Assert-Diff $runA $runB 13000 150000

# Production route beyond the legacy line ceiling, with a separate reserve
# for proven equal context and unchanged normal divergence quota.
$left=("same`n"*1000001)+"old`r`n"+("tail`n"*10)
$right=("same`n"*1000001)+"new`r`n"+("tail`n"*10)
$ready=[CentralBC.Comparator.ExactText]::PlanCompactEvidence($left,$right,1000000,32000000,1000000,1000000,$compactToken)
Assert-True ($ready.EvidenceReady -and $ready.Count -eq 1000013 -and $ready.ContextOverflowRows -eq 13 -and $ready.InlineStatus -ceq 'Complete') 'Production proof beyond one million logical lines'
$page=$ready.ReadPage(1000000,4,$compactToken)
Assert-True ($page[1].Kind -ceq 'Remove' -and $page[1].AlignedLine -eq 1000002 -and $page[2].Kind -ceq 'Add' -and $page[2].AlignedLine -eq 1000002) 'Production coordinates and inline evidence above legacy ceiling'
$rejected=[CentralBC.Comparator.ExactText]::PlanCompactEvidence($left,$right,1000000,32000000,1000000,12,$compactToken)
Assert-True (-not $rejected.EvidenceReady) 'Insufficient overflow reserve fails closed'
$rejected=[CentralBC.Comparator.ExactText]::PlanCompactEvidence($left,$right,1000000,32000000,1,1000000,$compactToken)
Assert-True (-not $rejected.EvidenceReady) 'Context reserve cannot replace normal divergence quota'
$ready=$null;$left=$null;$right=$null

# Dense interleaved literals in two reversed, disjoint alphabet blocks.
# Every match belongs to one block or the other, never both. Optimal edit
# cost is twice the shorter block size, independently of the selected engine.
$blockOne=("a`nb`n"*12000);$blockTwo=("c`nd`n"*12000)
$left=$blockOne+$blockTwo;$right=$blockTwo+$blockOne
Assert-Diff $left $right 48000 32000000
$left=$null;$right=$null;$blockOne=$null;$blockTwo=$null

# Exercise checkpoint scorer directly: ordinary small cases may use another
# exact engine first. Compare against the independent DP oracle and verify
# both original sequences, including cross-word boundaries and literal EOL.
$checkpoint=[CentralBC.Comparator.ExactText].GetMethod('CheckpointLcs',[Reflection.BindingFlags]'NonPublic,Static')
foreach($case in 0..19){
    [string[]]$a=@(for($i=0;$i -lt (65+$case*3);$i++){'v'+$rng.Next(9)+[char]10})
    [string[]]$b=@(for($i=0;$i -lt (129-$case*2);$i++){'v'+$rng.Next(9)+[char]10})
    $rows=[System.Collections.Generic.List[CentralBC.Comparator.DiffRow]]::new()
    [object[]]$argsForCheckpoint=@($a,$b,0,$a.Length,$b.Length,1000000L,$rows.PSObject.BaseObject,[Threading.CancellationToken]::None,$null)
    Assert-True ([bool]$checkpoint.Invoke($null,$argsForCheckpoint)) 'Checkpoint exact engine admitted'
    Assert-True ((-join @($rows|Where-Object {$_.Kind -cne 'Add'}|ForEach-Object {$_.Text})) -ceq (-join $a)) 'Checkpoint reconstructs A'
    Assert-True ((-join @($rows|Where-Object {$_.Kind -cne 'Remove'}|ForEach-Object {$_.Text})) -ceq (-join $b)) 'Checkpoint reconstructs B'
    Assert-True (@($rows|Where-Object {$_.Kind -cne 'Equal'}).Count -eq (Get-EditCost (-join $a) (-join $b))) 'Checkpoint optimal cost against oracle'
}

# Interior common rows must be reconstructed without spending the material
# reserve; compare full pages with a reference literal edit script.
$left="old`r`n"+("repeat`n"*17000)+"end-a"
$right="new`n"+("repeat`n"*17000)+"end-b"
$plan=[CentralBC.Comparator.ExactText]::PlanCompactPackageEvidence($left,$right,32000000,4,17000,$compactToken)
Assert-True ($plan.EvidenceReady -and $plan.Count -eq 17004 -and $plan.ChangedRows -eq 4 -and $plan.ContextOverflowRows -eq 17000) 'Interior equal context first'
$aa=[Text.StringBuilder]::new();$bb=[Text.StringBuilder]::new()
for($i=0;$i -lt $plan.Count;$i+=256){
    foreach($row in $plan.ReadPage($i,256,$compactToken)){
        if($row.Kind -cne 'Add'){[void]$aa.Append($row.Text)}
        if($row.Kind -cne 'Remove'){[void]$bb.Append($row.Text)}
    }
}
Assert-True ($aa.ToString() -ceq $left -and $bb.ToString() -ceq $right) 'Chunk reconstruction of both literals'
$denied=[CentralBC.Comparator.ExactText]::PlanCompactPackageEvidence($left,$right,32000000,3,17000,$compactToken)
Assert-True (-not $denied.EvidenceReady -and $denied.Diagnostic -like '*MaxPackageRows*') 'No material rows may use equal context reserve'

# Nonmatching units are removed only for scoring, never from evidence.
# Exercise shifts that cross both checkpoint and 64-bit word boundaries.
$reduced=[CentralBC.Comparator.ExactText].GetMethod('ReducedCheckpointLcs',[Reflection.BindingFlags]'NonPublic,Static')
foreach($case in 0..9){
    [string[]]$a=@(for($i=0;$i -lt 145;$i++){if($i%7 -eq 0){"only-a-$i`n"}else{"v$($rng.Next(8))`n"}})
    [string[]]$b=@(for($i=0;$i -lt 170;$i++){if($i%5 -eq 0){"only-b-$i`n"}else{"v$($rng.Next(8))`n"}})
    $rows=[System.Collections.Generic.List[CentralBC.Comparator.DiffRow]]::new()
    [object[]]$call=@($a,$b,0,$a.Length,$b.Length,1000000L,$rows.PSObject.BaseObject,[Threading.CancellationToken]::None,$null)
    Assert-True ([bool]$reduced.Invoke($null,$call)) 'Reduced checkpoint admitted'
    Assert-True ((-join @($rows|Where-Object {$_.Kind -cne 'Add'}|ForEach-Object {$_.Text})) -ceq (-join $a)) 'Reduced checkpoint preserves A'
    Assert-True ((-join @($rows|Where-Object {$_.Kind -cne 'Remove'}|ForEach-Object {$_.Text})) -ceq (-join $b)) 'Reduced checkpoint preserves B'
    Assert-True (@($rows|Where-Object {$_.Kind -cne 'Equal'}).Count -eq (Get-EditCost (-join $a) (-join $b))) 'Reduced checkpoint exact optimum'
}

# A failed bounded checkpoint must leave the caller's existing rows untouched.
# Include a non-zero original offset and empty intersection to validate
# the shared coordinate emitter, rather than creating separate test logic.
[string[]]$a=@("prefix`n","a-only`n","a-only-2`n","suffix`n")
[string[]]$b=@("prefix`n","b-only`n","b-only-2`n","suffix`n")
$rows=[System.Collections.Generic.List[CentralBC.Comparator.DiffRow]]::new()
[object[]]$call=@($a,$b,1,2,2,1L,$rows.PSObject.BaseObject,[Threading.CancellationToken]::None,$null)
Assert-True (-not [bool]$checkpoint.Invoke($null,$call) -and $rows.Count -eq 0) 'Denied checkpoint emits no rows'
[object[]]$call=@($a,$b,1,2,2,1L,$rows.PSObject.BaseObject,[Threading.CancellationToken]::None,$null)
Assert-True ([bool]$reduced.Invoke($null,$call) -and $rows.Count -eq 4) 'Disjoint reduction restores both sides'
Assert-True ($rows[0].LineA -eq 2 -and $rows[1].LineA -eq 3 -and $rows[2].LineB -eq 2 -and $rows[3].LineB -eq 3) 'Original offset preserved by shared emitter'

# Replay must not charge unreachable columns. 128 rows x 2 words
# require 256 forward words, but the full two-pass upper bound is 512.
# A diagonal reconstruction traverses a smaller replay region.
[string[]]$a=@(for($i=0;$i -lt 128;$i++){"value-$i`n"})
[string[]]$b=$a.Clone()
$rows=[System.Collections.Generic.List[CentralBC.Comparator.DiffRow]]::new()
[object[]]$call=@($a,$b,0,128,128,480L,$rows.PSObject.BaseObject,[Threading.CancellationToken]::None,$null)
Assert-True ([bool]$checkpoint.Invoke($null,$call) -and $rows.Count -eq 128 -and @($rows|Where-Object {$_.Kind -cne 'Equal'}).Count -eq 0) 'Replay charges reachable words rather than full worst case'
$rows.Clear()
[object[]]$call=@($a,$b,0,128,128,256L,$rows.PSObject.BaseObject,[Threading.CancellationToken]::None,$null)
Assert-True (-not [bool]$checkpoint.Invoke($null,$call) -and $rows.Count -eq 0 -and $call[8] -like '*CheckpointWorkConsumed=256*') 'Replay refuses insufficient budget without partial emission'

# A long equal interior must remain exact with material changes at both
# ends, including EOL annotation and absolute coordinates after compression.
$largeContext=510000
$left="old`n"+("shared`n"*$largeContext)+"tail`r`n"
$right="new`n"+("shared`n"*$largeContext)+"tail`n"
$large=[CentralBC.Comparator.ExactText]::PlanCompactPackageEvidence($left,$right,32000000,4,$largeContext,[Threading.CancellationToken]::None)
Assert-True ($large.EvidenceReady -and $large.Count -eq ($largeContext+4) -and $large.ChangedRows -eq 4 -and $large.ContextOverflowRows -eq $largeContext) 'Large ordered interior with bounded material rows'
$first=$large.ReadPage(0,3,[Threading.CancellationToken]::None)
$last=$large.ReadPage($large.Count-3,3,[Threading.CancellationToken]::None)
Assert-True ($first[0].Text -ceq "old`n" -and $first[1].Text -ceq "new`n" -and $first[2].Kind -ceq 'Equal' -and $last[0].Kind -ceq 'Equal') 'Large run literal endpoints'
Assert-True ($last[1].EolOnly -and $last[2].EolOnly -and $last[1].LineA -eq ($largeContext+2) -and $last[2].LineB -eq ($largeContext+2) -and $last[1].AlignedLine -eq $last[2].LineB) 'Large run preserves EOL and absolute alignment'
$denied=[CentralBC.Comparator.ExactText]::PlanCompactPackageEvidence($left,$right,32000000,3,$largeContext,[Threading.CancellationToken]::None)
Assert-True (-not $denied.EvidenceReady -and $denied.Diagnostic -like '*MaxPackageRows*') 'Large run does not spend equality reserve on material edits'
$large=$null;$denied=$null;$left=$null;$right=$null
