# Shared lexical JSON validation; no evaluation, conversion or source mutation.
function Get-BcJsonFormat {
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return 'Texto' }
    $trim=$Text.Trim([char[]]@([char]32,[char]9,[char]10,[char]13))
    if (-not $trim) { return 'Texto' }
    # JSON grammar validation without conversion, duplicate-key loss or numeric coercion.
    if ($trim -match '^[{\["0-9-]|^(true|false|null)(\s|$)|^//|^/\*') {
        $tokenPattern='\G[ \t\r\n]*(?://[^\r\n]*|/\*[\s\S]*?\*/|%\{(?:[^{}"''\\]|"(?:\\.|[^"\\])*"|''(?:\\.|[^''\\])*'')*\}|"(?:[^"\\\x00-\x1f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"|(?:-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)|true|false|null|[{}\[\],:])'
        $regex=New-Object Text.RegularExpressions.Regex($tokenPattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant,[TimeSpan]::FromSeconds(2))
        $trailingWhitespace=[regex]::new('\G[ \t\r\n]*\z',[Text.RegularExpressions.RegexOptions]::CultureInvariant)
        $stack=New-Object 'System.Collections.Generic.Stack[string]'
        $state='Value'
        $uncertain=$false
        $pos=0
        try {
            while ($pos -lt $trim.Length) {
                if ($trailingWhitespace.IsMatch($trim,$pos)) { break }
                $match=$regex.Match($trim,$pos)
                if (-not $match.Success -or $match.Index -ne $pos) {
                    if ($state -eq 'Value' -and $stack.Count -gt 0 -and $stack.Peek() -eq 'Object' -and $trim.Substring($pos) -cmatch '\A[ \t\r\n]*%\{') { return 'JSONIndeterminado' }
                    return 'JSONInvalido'
                }
                $token=$match.Value.Trim()
                $pos+=$match.Length
                if ($token.StartsWith('//') -or $token.StartsWith('/*')) { continue }
                if ($token.StartsWith('%{')) {
                    if ($state -ne 'Value' -or $stack.Count -eq 0 -or $stack.Peek() -ne 'Object') { return 'JSONInvalido' }
                    # Only the documented variable form and the existing configuration-property syntax are recognized.
                    if ($token -cnotmatch '\A%\{[A-Za-z_][A-Za-z0-9_]*\}\z' -and $token -cnotmatch "\A%\{SkyeConfigurationProperty\['[^'\r\n]+'\]\}\z") { $uncertain=$true }
                }
                if ($state -in @('Value','ArrayFirst')) {
                    if ($state -eq 'ArrayFirst' -and $token -eq ']') {
                        $null=$stack.Pop()
                    } elseif ($token -eq '{') {
                        $stack.Push('Object'); $state='ObjectFirst'; continue
                    } elseif ($token -eq '[') {
                        $stack.Push('Array'); $state='ArrayFirst'; continue
                    } elseif ($token -in @('}',']',',',':')) { return 'JSONInvalido' }
                } elseif ($state -in @('ObjectFirst','Key')) {
                    if ($state -eq 'ObjectFirst' -and $token -eq '}') { $null=$stack.Pop() }
                    elseif ($token.StartsWith('"')) { $state='Colon'; continue }
                    else { return 'JSONInvalido' }
                } elseif ($state -eq 'Colon') {
                    if ($token -ne ':') { return 'JSONInvalido' }
                    $state='Value'; continue
                } elseif ($state -eq 'AfterObjectValue') {
                    if ($token -eq ',') { $state='Key'; continue }
                    if ($token -ne '}') { return 'JSONInvalido' }
                    $null=$stack.Pop()
                } elseif ($state -eq 'AfterArrayValue') {
                    if ($token -eq ',') { $state='Value'; continue }
                    if ($token -ne ']') { return 'JSONInvalido' }
                    $null=$stack.Pop()
                } else { return 'JSONInvalido' }
                $state=if ($stack.Count -eq 0) { 'Done' } elseif ($stack.Peek() -eq 'Object') { 'AfterObjectValue' } else { 'AfterArrayValue' }
            }
            if ($state -eq 'Done') { if ($uncertain) { return 'JSONIndeterminado' }; return 'JSON' }
            return 'JSONInvalido'
        } catch { return 'JSONIndeterminado' }
    }
    'Texto'
}


# Locate a candidate's balanced outer boundary without interpreting strings, comments or Skye as delimiters.
function Get-BcJsonCandidateEnd {
    param([string]$Text,[int]$Start)
    $stack=New-Object 'System.Collections.Generic.Stack[char]'
    $inString=$false; $escaped=$false; $lineComment=$false; $blockComment=$false
    $skye=[regex]::new('\G%\{(?:[^{}"''\\]|"(?:\\.|[^"\\])*"|''(?:\\.|[^''\\])*'')*\}',[Text.RegularExpressions.RegexOptions]::CultureInvariant,[TimeSpan]::FromSeconds(2))
    for($i=$Start;$i -lt $Text.Length;$i++){
        $c=$Text[$i]; $next=if($i+1 -lt $Text.Length){$Text[$i+1]}else{[char]0}
        if($lineComment){if($c -eq [char]10 -or $c -eq [char]13){$lineComment=$false};continue}
        if($blockComment){if($c -eq '*' -and $next -eq '/'){$blockComment=$false;$i++};continue}
        if($inString){
            if($escaped){$escaped=$false}
            elseif($c -eq '\'){$escaped=$true}
            elseif($c -eq '"'){$inString=$false}
            continue
        }
        if($c -eq '"'){$inString=$true;continue}
        if($c -eq '/' -and $next -eq '/'){$lineComment=$true;$i++;continue}
        if($c -eq '/' -and $next -eq '*'){$blockComment=$true;$i++;continue}
        if($c -eq '%' -and $next -eq '{'){
            try{$m=$skye.Match($Text,$i);if($m.Success -and $m.Index -eq $i){$i+=$m.Length-1;continue}}catch{return @{end=$Text.Length;uncertain=$true}}
            return @{end=$Text.Length;uncertain=$true}
        }
        if($c -eq '{'){$stack.Push([char]'}')}
        elseif($c -eq '['){$stack.Push([char]']')}
        elseif($c -eq '}' -or $c -eq ']'){
            if($stack.Count -eq 0 -or $stack.Pop() -ne $c){return @{end=$i+1;uncertain=$false}}
            if($stack.Count -eq 0){return @{end=$i+1;uncertain=$false}}
        }
    }
    @{end=$Text.Length;uncertain=$false}
}

# The caller must independently prove the comment association and presence state.
# Unknown source is NOT equivalent to a missing comment.
function Get-BcMockCommentCheck {
    param([AllowNull()][AllowEmptyString()][string]$Text,[ValidateSet('Unknown','Missing','Present')][string]$EvidenceState='Unknown',[bool]$Applicable=$true)
    $result=[ordered]@{classification='Indeterminado';evidenceState=$EvidenceState;original=$Text;blockCount=0;validCount=0;invalidCount=0;unknownCount=0;blocks=@();guidance='Estrutura de armazenamento do comentario nao comprovada.'}
    if(-not $Applicable){
        $result.classification='NaoAplicavel';$result.guidance='Validacao JSON nao aplicavel a este atributo.'
        # Applicability does not suppress a structurally verified original.
        if($EvidenceState -ne 'Present'){$result.original=$null}
        return $result
    }
    if($EvidenceState -eq 'Unknown'){$result.original=$null;return $result}
    if($EvidenceState -eq 'Missing' -or [string]::IsNullOrWhiteSpace($Text)){
        $result.classification='DesvioLeve';$result.guidance='Comentario ausente ou vazio.';return $result
    }
    # Fence boundaries separate independently marked blocks, not prose inside a fence.
    # In a json/jsonc fence, a line beginning with a container is explicit JSON intent.
    $regions=New-Object 'System.Collections.Generic.List[object]'
    $fencePattern=[regex]::new('(?m)^[ \t]*(?<fence>`{3,}|~{3,})(?<info>[^\r\n]*)\r?(?:\n|\z)',[Text.RegularExpressions.RegexOptions]::CultureInvariant)
    $regionStart=0; $openFence=''; $explicit=$false
    foreach($fence in $fencePattern.Matches($Text)){
        $delimiter=$fence.Groups['fence'].Value
        $info=$fence.Groups['info'].Value.Trim()
        if(-not $openFence){
            $regions.Add(@{start=$regionStart;end=$fence.Index;explicit=$false})
            $openFence=$delimiter; $explicit=$info -match '^(json|jsonc)(?:[ \t]|$)'
            $regionStart=$fence.Index+$fence.Length
        } elseif($delimiter[0] -eq $openFence[0] -and $delimiter.Length -ge $openFence.Length -and -not $info){
            $regions.Add(@{start=$regionStart;end=$fence.Index;explicit=$explicit})
            $openFence=''; $explicit=$false; $regionStart=$fence.Index+$fence.Length
        }
    }
    $regions.Add(@{start=$regionStart;end=$Text.Length;explicit=$explicit})
    # Require structural signs of intended JSON. Arbitrary braces in prose are not automatically errors.
    # Explicit object keys, empty structures, comments inside objects and recognizable array values are candidates.
    $candidate=[regex]::new('\G(?:\{[ \t\r\n]*(?:"|\}|//|/\*|[A-Za-z_][A-Za-z0-9_]*[ \t]*:[ \t]*(?:"|[0-9]|\{|\[|true\b|false\b|null\b))|\[[ \t\r\n]*(?:"|\]|\{|\[|-?[0-9]|true\b|false\b|null\b|//|/\*))',[Text.RegularExpressions.RegexOptions]::CultureInvariant,[TimeSpan]::FromSeconds(2))
    $blocks=New-Object 'System.Collections.Generic.List[object]'
    foreach($region in $regions){
        if($region.end -le $region.start){continue}
        $segment=$Text.Substring($region.start,$region.end-$region.start)
        for($i=0;$i -lt $segment.Length;$i++){
            if($segment[$i] -ne '{' -and $segment[$i] -ne '['){continue}
            try{$m=$candidate.Match($segment,$i)}catch{
                $result.unknownCount++
                $blocks.Add([ordered]@{index=$blocks.Count+1;offset=$region.start+$i;length=$segment.Length-$i;classification='Indeterminado';reason='Limite de reconhecimento do candidato.'})
                break
            }
            $markedIntent=$false
            if($region.explicit){
                $lineStart=if($i -gt 0){$segment.LastIndexOf([char]10,$i-1)+1}else{0}
                $markedIntent=$segment.Substring($lineStart,$i-$lineStart) -cmatch '\A[ \t]*\z'
            }
            if((-not $m.Success -or $m.Index -ne $i) -and -not $markedIntent){continue}
            $end=Get-BcJsonCandidateEnd -Text $segment -Start $i
            $raw=$segment.Substring($i,$end.end-$i)
            $format=Get-BcJsonFormat $raw
            if($format -eq 'JSON'){$result.validCount++;$status='Aderente';$reason='JSON valido.'}
            elseif($format -eq 'JSONInvalido' -and -not $end.uncertain){$result.invalidCount++;$status='Critico';$reason='Erro de sintaxe JSON.'}
            else{$result.unknownCount++;$status='Indeterminado';$reason='Limite estrutural ou expressao Skye nao comprovados.'}
            $blocks.Add([ordered]@{index=$blocks.Count+1;offset=$region.start+$i;length=$raw.Length;classification=$status;reason=$reason})
            $i=$end.end-1
        }
    }
    $result.blocks=$blocks.ToArray();$result.blockCount=$blocks.Count
    if($result.invalidCount -gt 0){$result.classification='Critico';$result.guidance='Ao menos um bloco JSON comprovadamente invalido.'}
    elseif($result.unknownCount -gt 0){$result.classification='Indeterminado';$result.guidance='Evidencia estrutural insuficiente.'}
    elseif($result.validCount -gt 0){$result.classification='Aderente';$result.guidance=''}
    else{$result.classification='DesvioLeve';$result.guidance='Comentario sem bloco JSON reconhecido.'}
    $result
}

# Association is structural; this adapter only applies the shared mock policy.
function Get-BcAttributeCommentCheck {
    param([Parameter(Mandatory)][Xml.XmlElement]$Attribute,[bool]$Applicable=$true,$CommentIndex)
    $evidence=Get-BcDefinitionAttributeComment -Attribute $Attribute -CommentIndex $CommentIndex
    $check=Get-BcMockCommentCheck -Text $evidence.original -EvidenceState $evidence.state -Applicable $Applicable
    if($evidence.state -ne 'Present'){$check.original=$null}
    $check['source']=$evidence.source
    $check['evidenceReason']=$evidence.reason
    return $check
}
function Get-BcMockSeverity {
    param([string[]]$Checks)
    foreach($level in @('Critico','Indeterminado','DesvioLeve','Aderente')){
        if($Checks -contains $level){return $level}
    }
    'NaoAplicavel'
}
