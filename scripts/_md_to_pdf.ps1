$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$mdPath = Join-Path $env:TEMP 'presentation-src.md'
$htmlPath = Join-Path $env:TEMP 'presentation-src.html'
$pdfPath = Join-Path $root 'docs\PRESENTATION.pdf'
$imageDir = Join-Path $root 'image'

cmd /c "git show HEAD:docs/PRESENTATION.md > `"$mdPath`""
if (-not (Test-Path -LiteralPath $mdPath)) { throw "markdown export failed" }

$utf8 = New-Object System.Text.UTF8Encoding $false
$lines = [System.IO.File]::ReadAllLines($mdPath, $utf8)

function Escape-Html([string]$s) {
    if ($null -eq $s) { return '' }
    return ($s -replace '&', '&amp;' -replace '<', '&lt;' -replace '>', '&gt;')
}

function Format-Inline([string]$text) {
    $pattern = '(!\[[^\]]*\]\([^)]+\))'
    $chunks = [regex]::Split($text, $pattern)
    $sb = New-Object System.Text.StringBuilder
    foreach ($chunk in $chunks) {
        if ($chunk -match '^!\[([^\]]*)\]\(([^)]+)\)$') {
            $alt = $Matches[1]
            $src = Resolve-ImageSrc $Matches[2]
            $altEsc = Escape-Html $alt
            [void]$sb.Append("<img src=`"$src`" alt=`"$altEsc`">")
        } else {
            $t = Escape-Html $chunk
            $t = [regex]::Replace($t, '`([^`]+)`', { param($m) '<code>' + $m.Groups[1].Value + '</code>' })
            $t = [regex]::Replace($t, '\*\*([^*]+)\*\*', { param($m) '<strong>' + $m.Groups[1].Value + '</strong>' })
            [void]$sb.Append($t)
        }
    }
    return $sb.ToString()
}

function Resolve-ImageSrc([string]$url) {
    if ($url.StartsWith('data:')) { return $url }
    $rel = $url -replace '^\.\./image/', '' -replace '^\./', ''
    $file = Join-Path $imageDir ($rel -replace '/', '\')
    if (-not (Test-Path -LiteralPath $file)) { throw "missing image: $file" }
    $bytes = [System.IO.File]::ReadAllBytes($file)
    $b64 = [Convert]::ToBase64String($bytes)
    return "data:image/png;base64,$b64"
}

function Split-Row([string]$line) {
    $t = $line.Trim()
    if ($t.StartsWith('|')) { $t = $t.Substring(1) }
    if ($t.EndsWith('|')) { $t = $t.Substring(0, $t.Length - 1) }
    return @($t.Split('|') | ForEach-Object { $_.Trim() })
}

function Test-Separator([string[]]$cells) {
    if ($cells.Count -eq 0) { return $false }
    foreach ($c in $cells) {
        if ($c -notmatch '^:?-+:?$') { return $false }
    }
    return $true
}

$html = New-Object System.Text.StringBuilder
[void]$html.AppendLine(@'
<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="utf-8">
<title>발표 구성</title>
<style>
  @page { size: A4; margin: 14mm 14mm 16mm; }
  * { box-sizing: border-box; }
  body {
    font-family: "Malgun Gothic", "맑은 고딕", sans-serif;
    font-size: 11.5pt;
    line-height: 1.55;
    color: #1a1a1a;
    margin: 0;
  }
  h1 { font-size: 22pt; margin: 0 0 0.6em; }
  h2 {
    font-size: 15.5pt;
    margin: 1.3em 0 0.45em;
    padding-bottom: 0.15em;
    border-bottom: 1.5px solid #222;
    page-break-after: avoid;
  }
  p { margin: 0.35em 0; }
  ul { margin: 0.3em 0 0.6em; padding-left: 1.3em; }
  li { margin: 0.15em 0; }
  table {
    width: 100%;
    border-collapse: collapse;
    margin: 0.5em 0 0.8em;
    font-size: 10pt;
    page-break-inside: avoid;
  }
  th, td {
    border: 1px solid #bbb;
    padding: 5px 7px;
    vertical-align: top;
    text-align: left;
  }
  th { background: #f3f3f3; }
  code {
    font-family: Consolas, "Malgun Gothic", monospace;
    font-size: 0.92em;
    background: #f4f4f4;
    padding: 0 0.2em;
  }
  pre {
    background: #f6f6f6;
    border: 1px solid #e2e2e2;
    padding: 10px 12px;
    font-family: Consolas, "Malgun Gothic", monospace;
    font-size: 10.5pt;
    line-height: 1.45;
    white-space: pre-wrap;
    page-break-inside: avoid;
  }
  figure { margin: 0.7em 0 0.9em; page-break-inside: avoid; }
  img { max-width: 100%; height: auto; display: block; margin: 0 auto; }
  figcaption { text-align: center; color: #444; font-size: 9.5pt; margin-top: 0.3em; }
</style>
</head>
<body>
'@)

$inCode = $false
$codeBuf = New-Object System.Collections.Generic.List[string]
$listBuf = New-Object System.Collections.Generic.List[string]
$i = 0

function Flush-List {
    if ($listBuf.Count -eq 0) { return }
    [void]$html.AppendLine('<ul>')
    foreach ($item in $listBuf) { [void]$html.AppendLine("<li>$item</li>") }
    [void]$html.AppendLine('</ul>')
    $listBuf.Clear()
}

while ($i -lt $lines.Count) {
    $line = $lines[$i]

    if ($inCode) {
        if ($line.Trim() -eq '```') {
            $inCode = $false
            $code = Escape-Html (($codeBuf -join "`n"))
            [void]$html.AppendLine("<pre>$code</pre>")
            $codeBuf.Clear()
        } else {
            $codeBuf.Add($line)
        }
        $i++
        continue
    }

    if ($line.Trim() -eq '```') {
        Flush-List
        $inCode = $true
        $i++
        continue
    }

    if ($line -match '^\s*\|') {
        Flush-List
        $rows = New-Object System.Collections.Generic.List[object]
        while ($i -lt $lines.Count -and $lines[$i] -match '^\s*\|') {
            $rows.Add((Split-Row $lines[$i]))
            $i++
        }
        $header = $null
        $start = 0
        if ($rows.Count -ge 2 -and (Test-Separator $rows[1])) {
            $header = $rows[0]
            $start = 2
        }
        [void]$html.AppendLine('<table>')
        if ($header) {
            [void]$html.AppendLine('<thead><tr>')
            foreach ($cell in $header) { [void]$html.AppendLine('<th>' + (Format-Inline $cell) + '</th>') }
            [void]$html.AppendLine('</tr></thead>')
        }
        [void]$html.AppendLine('<tbody>')
        for ($r = $start; $r -lt $rows.Count; $r++) {
            [void]$html.AppendLine('<tr>')
            foreach ($cell in $rows[$r]) { [void]$html.AppendLine('<td>' + (Format-Inline $cell) + '</td>') }
            [void]$html.AppendLine('</tr>')
        }
        [void]$html.AppendLine('</tbody></table>')
        continue
    }

    if ($line -match '^(#{1,6})\s+(.*)$') {
        Flush-List
        $level = $Matches[1].Length
        [void]$html.AppendLine("<h$level>" + (Format-Inline $Matches[2]) + "</h$level>")
        $i++
        continue
    }

    if ($line -match '^\s*-\s+!\[([^\]]*)\]\((.+)\)\s*$' -or $line -match '^\s*!\[([^\]]*)\]\((.+)\)\s*$') {
        Flush-List
        $alt = $Matches[1]
        $src = Resolve-ImageSrc $Matches[2]
        $altEsc = Escape-Html $alt
        [void]$html.AppendLine('<figure>')
        [void]$html.AppendLine("<img src=`"$src`" alt=`"$altEsc`">")
        if ($alt) { [void]$html.AppendLine("<figcaption>$altEsc</figcaption>") }
        [void]$html.AppendLine('</figure>')
        $i++
        continue
    }

    if ($line -match '^\s*-\s+(.*)$') {
        $listBuf.Add((Format-Inline $Matches[1]))
        $i++
        continue
    }

    if ($line.Trim() -eq '') {
        Flush-List
        $i++
        continue
    }

    Flush-List
    [void]$html.AppendLine('<p>' + (Format-Inline $line) + '</p>')
    $i++
}

Flush-List
[void]$html.AppendLine('</body></html>')
[System.IO.File]::WriteAllText($htmlPath, $html.ToString(), $utf8)

$chrome = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
$profile = Join-Path $env:TEMP 'chrome-pdf-profile'
if (Test-Path $pdfPath) { Remove-Item -LiteralPath $pdfPath -Force }
$uri = ([System.Uri]$htmlPath).AbsoluteUri
& $chrome --headless=new --disable-gpu --no-first-run --no-default-browser-check --user-data-dir="$profile" --no-pdf-header-footer --print-to-pdf="$pdfPath" $uri
if (-not (Test-Path -LiteralPath $pdfPath)) { throw 'PDF was not created' }
$item = Get-Item -LiteralPath $pdfPath
Write-Output ("PDF " + $item.FullName)
Write-Output ("bytes " + $item.Length)
Write-Output ("html " + (Get-Item -LiteralPath $htmlPath).Length)
