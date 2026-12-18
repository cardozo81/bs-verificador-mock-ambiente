# Restricted, native WPF vector preview. No XAML loading, external references,
# arbitrary styles or script execution. Unsupported SVG is refused, not approximated.
function Convert-BcSvgNumber([string]$Value){
    if($Value -cnotmatch '^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$'){throw 'Número SVG não suportado.'}
    $n=[double]::Parse($Value,[Globalization.CultureInfo]::InvariantCulture)
    if([double]::IsNaN($n) -or [double]::IsInfinity($n) -or [Math]::Abs($n) -gt 10000000){throw 'Número SVG fora do limite.'}
    return $n
}
function Get-BcSvgNumbers([string]$Value){
    $pattern='[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?'
    if([regex]::Replace($Value,$pattern,'') -cnotmatch '^[,\s]*$'){throw 'Lista numérica SVG não suportada.'}
    foreach($m in [regex]::Matches($Value,$pattern)){Convert-BcSvgNumber $m.Value}
}
function Get-BcSvgAttribute($Node,[string]$Name,[string]$Default){
    if($Node.HasAttribute($Name)){return $Node.GetAttribute($Name)}
    return $Default
}
function Get-BcSvgLength($Node,[string]$Name,[double]$Default=0){
    $value=Get-BcSvgAttribute $Node $Name ($Default.ToString([Globalization.CultureInfo]::InvariantCulture))
    if($value.EndsWith('px',[StringComparison]::Ordinal)){$value=$value.Substring(0,$value.Length-2)}
    Convert-BcSvgNumber $value
}
function Get-BcSvgTransform([string]$Value){
    $matrix=[Windows.Media.Matrix]::Identity
    $pattern='(matrix|translate|scale|rotate|skewX|skewY)\s*\(([^()]*)\)'
    if([regex]::Replace($Value,$pattern,'') -cnotmatch '^[,\s]*$'){throw 'Transformação SVG não suportada.'}
    foreach($match in [regex]::Matches($Value,$pattern)){
        $n=@(Get-BcSvgNumbers $match.Groups[2].Value);$part=[Windows.Media.Matrix]::Identity
        switch -CaseSensitive ($match.Groups[1].Value){
            'matrix' {if($n.Count -ne 6){throw 'matrix SVG inválida.'};$part=[Windows.Media.Matrix]::new($n[0],$n[1],$n[2],$n[3],$n[4],$n[5])}
            'translate' {if($n.Count -notin @(1,2)){throw 'translate SVG inválido.'};$part.Translate($n[0],$(if($n.Count -eq 2){$n[1]}else{0}))}
            'scale' {if($n.Count -notin @(1,2)){throw 'scale SVG inválido.'};$part.Scale($n[0],$(if($n.Count -eq 2){$n[1]}else{$n[0]}))}
            'rotate' {if($n.Count -eq 1){$part.Rotate($n[0])}elseif($n.Count -eq 3){$part.RotateAt($n[0],$n[1],$n[2])}else{throw 'rotate SVG inválido.'}}
            'skewX' {if($n.Count -ne 1){throw 'skewX SVG inválido.'};$part.Skew($n[0],0)}
            'skewY' {if($n.Count -ne 1){throw 'skewY SVG inválido.'};$part.Skew(0,$n[0])}
        }
        $matrix.Prepend($part)
    }
    foreach($n in @($matrix.M11,$matrix.M12,$matrix.M21,$matrix.M22,$matrix.OffsetX,$matrix.OffsetY)){
        if([double]::IsNaN($n) -or [double]::IsInfinity($n) -or [Math]::Abs($n) -gt 100000000){throw 'Transformação SVG fora do limite.'}
    }
    return [Windows.Media.MatrixTransform]::new($matrix)
}
function Get-BcSvgOpacity([string]$Value){
    $n=Convert-BcSvgNumber $Value
    if($n -lt 0 -or $n -gt 1){throw 'Opacidade SVG fora do limite.'}
    return $n
}
function Get-BcSvgBrush([string]$Value,[double]$Opacity){
    if($Value -ceq 'none'){return $null}
    if($Value -cmatch '^#[0-9a-fA-F]{3}$'){$Value='#'+$Value[1]+$Value[1]+$Value[2]+$Value[2]+$Value[3]+$Value[3]}
    if($Value -cnotmatch '^#[0-9a-fA-F]{6}$' -and $Value -cnotmatch '^[a-zA-Z]+$'){throw 'Cor SVG não suportada.'}
    $color=[Windows.Media.ColorConverter]::ConvertFromString($Value)
    $brush=[Windows.Media.SolidColorBrush]::new($color)
    $brush.Opacity=$Opacity
    return $brush
}
function Get-BcSvgGeometry($Node,[string]$FillRule){
    $rule=if($FillRule -ceq 'evenodd'){[Windows.Media.FillRule]::EvenOdd}elseif($FillRule -ceq 'nonzero'){[Windows.Media.FillRule]::Nonzero}else{throw 'Regra de preenchimento SVG não suportada.'}
    switch -CaseSensitive ($Node.LocalName){
        'path' {
            $d=$Node.GetAttribute('d')
            if($d.Length -gt 262144 -or $d -cnotmatch '^[MmLlHhVvCcSsQqTtAaZzEe0-9+.,\s-]+$'){throw 'Path SVG não suportado.'}
            $prefix=if($rule -eq [Windows.Media.FillRule]::Nonzero){'F1 '}else{'F0 '}
            return [Windows.Media.Geometry]::Parse($prefix+$d)
        }
        'rect' {
            $x=Get-BcSvgLength $Node 'x';$y=Get-BcSvgLength $Node 'y';$w=Get-BcSvgLength $Node 'width';$h=Get-BcSvgLength $Node 'height'
            $rx=Get-BcSvgLength $Node 'rx';$ry=Get-BcSvgLength $Node 'ry' $rx
            if(-not $Node.HasAttribute('rx')){$rx=$ry}
            if($w -lt 0 -or $h -lt 0 -or $rx -lt 0 -or $ry -lt 0){throw 'Retângulo SVG inválido.'}
            return [Windows.Media.RectangleGeometry]::new([Windows.Rect]::new($x,$y,$w,$h),[Math]::Min($rx,$w/2),[Math]::Min($ry,$h/2))
        }
        {$_ -cin @('circle','ellipse')} {
            $cx=Get-BcSvgLength $Node 'cx';$cy=Get-BcSvgLength $Node 'cy'
            if($_ -ceq 'circle'){$rx=Get-BcSvgLength $Node 'r';$ry=$rx}else{$rx=Get-BcSvgLength $Node 'rx';$ry=Get-BcSvgLength $Node 'ry'}
            if($rx -lt 0 -or $ry -lt 0){throw 'Elipse SVG inválida.'}
            return [Windows.Media.EllipseGeometry]::new([Windows.Point]::new($cx,$cy),$rx,$ry)
        }
        'line' {
            return [Windows.Media.LineGeometry]::new([Windows.Point]::new((Get-BcSvgLength $Node 'x1'),(Get-BcSvgLength $Node 'y1')),[Windows.Point]::new((Get-BcSvgLength $Node 'x2'),(Get-BcSvgLength $Node 'y2')))
        }
        {$_ -cin @('polygon','polyline')} {
            $n=@(Get-BcSvgNumbers $Node.GetAttribute('points'))
            if($n.Count -lt 4 -or $n.Count%2 -ne 0 -or $n.Count -gt 20000){throw 'Pontos SVG inválidos.'}
            $geometry=[Windows.Media.PathGeometry]::new();$geometry.FillRule=$rule
            $figure=[Windows.Media.PathFigure]::new();$figure.StartPoint=[Windows.Point]::new($n[0],$n[1]);$figure.IsClosed=$_ -ceq 'polygon'
            for($i=2;$i -lt $n.Count;$i+=2){$figure.Segments.Add([Windows.Media.LineSegment]::new([Windows.Point]::new($n[$i],$n[$i+1]),$true))}
            $geometry.Figures.Add($figure);return $geometry
        }
        default {throw ('Geometria SVG não suportada: '+$Node.LocalName)}
    }
}
function Assert-BcSvgElement($Node){
    if($Node.NamespaceURI -cne 'http://www.w3.org/2000/svg'){throw 'Namespace SVG não suportado.'}
    $common=@('id','transform','fill','fill-rule','fill-opacity','stroke','stroke-width','stroke-opacity','stroke-linecap','stroke-linejoin','stroke-miterlimit','opacity','clip-path','clip-rule')
    $specific=switch -CaseSensitive ($Node.LocalName){
        'svg' {@('width','height','viewBox','preserveAspectRatio','version')}
        'g' {@()}
        'defs' {@()}
        'clipPath' {@('clipPathUnits')}
        'path' {@('d')}
        'rect' {@('x','y','width','height','rx','ry')}
        'circle' {@('cx','cy','r')}
        'ellipse' {@('cx','cy','rx','ry')}
        'line' {@('x1','y1','x2','y2')}
        'polygon' {@('points')}
        'polyline' {@('points')}
        default {throw ('Elemento SVG não suportado: '+$Node.LocalName)}
    }
    foreach($attr in $Node.Attributes){
        if($attr.NamespaceURI -ceq 'http://www.w3.org/2000/xmlns/'){continue}
        if($attr.NamespaceURI -or ($attr.LocalName -cnotin ($common+@($specific)) -and $attr.LocalName -cnotmatch '^data-[a-zA-Z0-9_-]+$')){throw ('Atributo SVG não suportado: '+$attr.Name)}
    }
}
function Get-BcSvgClip($Node){
    if($Node.LocalName -cne 'clipPath' -or (Get-BcSvgAttribute $Node 'clipPathUnits' 'userSpaceOnUse') -cne 'userSpaceOnUse'){throw 'Recorte SVG não suportado.'}
    # Only direct shapes in clip paths; no recursive references or cycles.
    $geometry=[Windows.Media.GeometryGroup]::new();$geometry.FillRule=[Windows.Media.FillRule]::Nonzero
    foreach($child in $Node.ChildNodes){
        if($child.NodeType -ne [Xml.XmlNodeType]::Element){continue}
        if($child.HasAttribute('clip-path')){throw 'Recorte SVG encadeado não suportado.'}
        $g=Get-BcSvgGeometry $child (Get-BcSvgAttribute $child 'clip-rule' (Get-BcSvgAttribute $Node 'clip-rule' 'nonzero'))
        $g.Transform=Get-BcSvgTransform $child.GetAttribute('transform')
        $geometry.Children.Add($g)
    }
    if(-not $geometry.Children.Count){throw 'Recorte SVG vazio.'}
    $geometry.Transform=Get-BcSvgTransform $Node.GetAttribute('transform')
    return $geometry
}
function New-BcSvgDrawing($Node,$ParentStyle,$Clips,[int]$Depth){
    if($Depth -gt 64){throw 'Profundidade SVG excedida.'}
    $style=$ParentStyle.Clone()
    foreach($key in @($style.Keys)){if($Node.HasAttribute($key)){$style[$key]=$Node.GetAttribute($key)}}
    $group=[Windows.Media.DrawingGroup]::new()
    $group.Opacity=Get-BcSvgOpacity (Get-BcSvgAttribute $Node 'opacity' '1')
    $group.Transform=Get-BcSvgTransform $Node.GetAttribute('transform')
    if($Node.HasAttribute('clip-path')){
        $match=[regex]::Match($Node.GetAttribute('clip-path'),'^url\(#([A-Za-z_][A-Za-z0-9_.:-]*)\)$')
        if(-not $match.Success -or -not $Clips.ContainsKey($match.Groups[1].Value)){throw 'Referência de recorte SVG não suportada.'}
        $group.ClipGeometry=Get-BcSvgClip $Clips[$match.Groups[1].Value]
    }
    if($Node.LocalName -cin @('svg','g')){
        foreach($child in $Node.ChildNodes){
            if($child.NodeType -ne [Xml.XmlNodeType]::Element){continue}
            if($child.LocalName -ceq 'defs'){continue}
            if($child.LocalName -cin @('svg','clipPath')){throw 'SVG aninhado ou recorte fora de defs não suportado.'}
            $group.Children.Add((New-BcSvgDrawing $child $style $Clips ($Depth+1)))
        }
    }else{
        foreach($child in $Node.ChildNodes){if($child.NodeType -eq [Xml.XmlNodeType]::Element){throw 'Elemento gráfico SVG com conteúdo aninhado não suportado.'}}
        $geometry=Get-BcSvgGeometry $Node $style['fill-rule']
        $fill=Get-BcSvgBrush $style.fill (Get-BcSvgOpacity $style['fill-opacity'])
        $stroke=Get-BcSvgBrush $style.stroke (Get-BcSvgOpacity $style['stroke-opacity'])
        $pen=$null;$width=Convert-BcSvgNumber $style['stroke-width']
        if($width -lt 0){throw 'Espessura SVG inválida.'}
        if($stroke -and $width -gt 0){
            $pen=[Windows.Media.Pen]::new($stroke,$width)
            $pen.MiterLimit=Convert-BcSvgNumber $style['stroke-miterlimit']
            $cap=switch -CaseSensitive ($style['stroke-linecap']){'butt'{'Flat'} 'round'{'Round'} 'square'{'Square'} default{throw 'stroke-linecap SVG não suportado.'}}
            $join=switch -CaseSensitive ($style['stroke-linejoin']){'miter'{'Miter'} 'round'{'Round'} 'bevel'{'Bevel'} default{throw 'stroke-linejoin SVG não suportado.'}}
            $pen.StartLineCap=$cap;$pen.EndLineCap=$cap;$pen.LineJoin=$join
        }
        $group.Children.Add([Windows.Media.GeometryDrawing]::new($fill,$pen,$geometry))
    }
    return $group
}
function Convert-BcSafeSvgPreview([byte[]]$Bytes){
    if($null -eq $Bytes -or $Bytes.Length -gt [CentralBC.Comparator.RasterPreview]::MaxSvgProbeBytes){throw 'SVG excede o limite de prévia de 1 MiB.'}
    $settings=[Xml.XmlReaderSettings]::new();$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver=$null;$settings.MaxCharactersInDocument=1048576;$settings.MaxCharactersFromEntities=1024
    $stream=[IO.MemoryStream]::new($Bytes,$false);$reader=$null
    try{
        $reader=[Xml.XmlReader]::Create($stream,$settings)
        $doc=[Xml.XmlDocument]::new();$doc.XmlResolver=$null;$doc.Load($reader)
    }finally{if($reader){$reader.Dispose()};$stream.Dispose()}
    $root=$doc.DocumentElement
    if($null -eq $root -or $root.LocalName -cne 'svg'){throw 'Raiz SVG não reconhecida.'}
    $nodes=$doc.SelectNodes('//*')
    if($nodes.Count -gt 10000){throw 'Quantidade de elementos SVG excedida.'}
    $clips=[Collections.Generic.Dictionary[string,Xml.XmlElement]]::new([StringComparer]::Ordinal)
    $ids=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($node in $nodes){
        Assert-BcSvgElement $node
        if($node.HasAttribute('id') -and -not $ids.Add($node.GetAttribute('id'))){throw 'ID SVG duplicado.'}
        if($node.LocalName -ceq 'clipPath'){
            if($node.ParentNode.LocalName -cne 'defs' -or -not $node.HasAttribute('id')){throw 'Recorte SVG sem definição local.'}
            $clips.Add($node.GetAttribute('id'),$node)
        }
        if($node.LocalName -ceq 'defs'){
            foreach($child in $node.ChildNodes){if($child.NodeType -eq [Xml.XmlNodeType]::Element -and $child.LocalName -cne 'clipPath'){throw ('Definição SVG não suportada: '+$child.LocalName)}}
        }
        foreach($child in $node.ChildNodes){
            if($child.NodeType -in @([Xml.XmlNodeType]::Text,[Xml.XmlNodeType]::CDATA) -and -not [string]::IsNullOrWhiteSpace($child.Value)){throw 'Texto SVG não suportado pela prévia vetorial.'}
        }
    }
    if($doc.SelectNodes('//processing-instruction()').Count){throw 'Instrução de processamento SVG não suportada.'}
    $view=@(Get-BcSvgNumbers $root.GetAttribute('viewBox'))
    if($view.Count -notin @(0,4)){throw 'viewBox SVG inválida.'}
    $width=Get-BcSvgLength $root 'width' $(if($view.Count){$view[2]}else{300})
    $height=Get-BcSvgLength $root 'height' $(if($view.Count){$view[3]}else{150})
    if($width -le 0 -or $height -le 0 -or $width -gt 4096 -or $height -gt 4096 -or $width*$height -gt 16777216){throw 'Dimensões SVG fora do limite de prévia.'}
    if(-not $view.Count){$view=@(0,0,$width,$height)}
    if($view[2] -le 0 -or $view[3] -le 0){throw 'viewBox SVG inválida.'}
    $sx=$width/$view[2];$sy=$height/$view[3]
    $aspect=Get-BcSvgAttribute $root 'preserveAspectRatio' 'xMidYMid meet'
    if($aspect -ceq 'none'){$dx=0;$dy=0}
    elseif($aspect -cin @('xMidYMid','xMidYMid meet')){$sx=[Math]::Min($sx,$sy);$sy=$sx;$dx=($width-$view[2]*$sx)/2;$dy=($height-$view[3]*$sy)/2}
    else{throw 'preserveAspectRatio SVG não suportado.'}
    $style=@{fill='black';'fill-rule'='nonzero';'fill-opacity'='1';stroke='none';'stroke-width'='1';'stroke-opacity'='1';'stroke-linecap'='butt';'stroke-linejoin'='miter';'stroke-miterlimit'='4'}
    $drawing=New-BcSvgDrawing $root $style $clips 0
    $drawing.Transform=[Windows.Media.TransformGroup]::new()
    $drawing.Transform.Children.Add((Get-BcSvgTransform $root.GetAttribute('transform')))
    $drawing.Transform.Children.Add([Windows.Media.MatrixTransform]::new($sx,0,0,$sy,($dx-$view[0]*$sx),($dy-$view[1]*$sy)))
    $viewport=[Windows.Media.RectangleGeometry]::new([Windows.Rect]::new(0,0,$width,$height))
    $outer=[Windows.Media.DrawingGroup]::new();$outer.ClipGeometry=$viewport
    # Transparent viewport pins intrinsic bounds even when artwork is smaller.
    $outer.Children.Add([Windows.Media.GeometryDrawing]::new([Windows.Media.Brushes]::Transparent,$null,$viewport))
    $outer.Children.Add($drawing)
    $frame=[Windows.Media.DrawingImage]::new($outer);$frame.Freeze()
    [pscustomobject]@{frame=$frame;width=$width;height=$height}
}
