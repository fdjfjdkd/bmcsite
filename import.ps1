# Переносит полные статьи и картинки Black Mesa: Classic с ModDB в папку content.
# Если ModDB не пускает программу: сохраните статьи в браузере (Ctrl+S, "полностью")
# в папку moddb-pages рядом с этим файлом и запустите import.bat ещё раз.
param([string]$Site = 'https://www.moddb.com')
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Root = $PSScriptRoot; $Out = Join-Path $Root 'content'; $Img = Join-Path $Out 'img'; $Pages = Join-Path $Root 'moddb-pages'
[void][IO.Directory]::CreateDirectory($Img)
$Utf8 = New-Object Text.UTF8Encoding($false)
$Slugs = 'black-mesa-classic-2026-spring-update','black-mesa-classic-spring-update','black-mesa-classic-office-complex-demo','black-mesa-classic-we-got-hostiles-demo-is-out','bmc-announcement-and-demo','black-mesa-classic-2021-q1-update','black-mesa-classic-is-officially-back'
$Done = @{}; $script:Bad = 0
try { Add-Type -AssemblyName System.Drawing; $CanShrink = $true } catch { $CanShrink = $false }

function Get-Bytes([string]$Url) {
  $w = New-Object Net.WebClient
  $w.Headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'
  $w.Headers['Referer'] = 'https://www.moddb.com/mods/bm-classic'
  try { return ,$w.DownloadData($Url) } finally { $w.Dispose() }
}

# уменьшает до 1600 точек по ширине и пишет JPEG
function Save-Jpeg([byte[]]$Data, [string]$File) {
  $ms = New-Object IO.MemoryStream(,$Data); $src = [Drawing.Image]::FromStream($ms)
  $k = [Math]::Min(1.0, 1600 / $src.Width); $w = [int][Math]::Max(1, $src.Width * $k); $h = [int][Math]::Max(1, $src.Height * $k)
  $bmp = New-Object Drawing.Bitmap($w, $h); $g = [Drawing.Graphics]::FromImage($bmp)
  $g.Clear([Drawing.Color]::Black); $g.InterpolationMode = 'HighQualityBicubic'; $g.DrawImage($src, 0, 0, $w, $h)
  $enc = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
  $p = New-Object Drawing.Imaging.EncoderParameters(1); $p.Param[0] = New-Object Drawing.Imaging.EncoderParameter([Drawing.Imaging.Encoder]::Quality, [long]86)
  $bmp.Save($File, $enc, $p); $g.Dispose(); $bmp.Dispose(); $src.Dispose(); $ms.Dispose()
}

# gif и всё, что не вышло уменьшить, сохраняется как есть
function Save-Image([byte[]]$Data, [string]$Name) {
  if ($CanShrink -and [IO.Path]::GetExtension($Name).ToLower() -ne '.gif') {
    $jpg = [IO.Path]::ChangeExtension($Name, '.jpg')
    try { Save-Jpeg $Data (Join-Path $Img $jpg); return $jpg } catch { }
  }
  [IO.File]::WriteAllBytes((Join-Path $Img $Name), $Data); return $Name
}

# адрес картинки -> путь на сайте; при неудаче остаётся исходный адрес
function Import-Image([string]$Src, [string]$PageDir) {
  $Src = [Net.WebUtility]::HtmlDecode($Src); if ($Src.StartsWith('//')) { $Src = 'https:' + $Src }
  if ($Done.ContainsKey($Src)) { return $Done[$Src] }
  $res = $Src
  try {
    if ($Src -match '^https?://') { $data = Get-Bytes $Src } elseif ($PageDir) { $data = [IO.File]::ReadAllBytes((Join-Path $PageDir ([Uri]::UnescapeDataString($Src)))) } else { throw 'relative' }
    $leaf = ([Uri]::UnescapeDataString(($Src -split '[?#]')[0]) -split '[/\\]')[-1] -replace '[^\w.-]', '_'
    $res = 'content/img/' + (Save-Image $data ('{0:d3}_{1}' -f $Done.Count, $leaf)); Write-Host '.' -NoNewline
  } catch { $script:Bad++; Write-Host 'x' -NoNewline }
  $Done[$Src] = $res; return $res
}

function Get-Attr([string]$Tag, [string]$Name) {
  $m = [regex]::Match($Tag, "(?is)\s$Name\s*=\s*(?:""([^""]*)""|'([^']*)')"); if ($m.Success) { return $m.Groups[1].Value + $m.Groups[2].Value }; return ''
}

# тело статьи: от <div id="articlecontent"> до парного </div>
function Get-Body([string]$Html) {
  $m = [regex]::Match($Html, '(?is)<div[^>]*id="articlecontent"[^>]*>'); if (-not $m.Success) { return $null }
  $start = $m.Index + $m.Length; $depth = 1
  foreach ($d in [regex]::Matches($Html.Substring($start), '(?i)<(/?)div\b')) {
    if ($d.Groups[1].Value) { $depth-- } else { $depth++ }
    if ($depth -eq 0) { return $Html.Substring($start, $d.Index) }
  }
  return $null
}

function Convert-Body([string]$Body, [string]$PageDir) {
  $Body = [regex]::Replace($Body, '(?is)<!--.*?-->|<(script|style|noscript)\b.*?</\1>', '')
  $Body = [regex]::Replace($Body, '(?is)(<iframe\b[^>]*>).*?</iframe>', '$1')
  $keep = 'p','br','hr','h1','h2','h3','h4','ul','ol','li','strong','b','em','i','u','div','table','tbody','tr','td','blockquote'
  $sb = New-Object Text.StringBuilder; $pos = 0
  foreach ($t in [regex]::Matches($Body, '(?s)<(/?)([a-zA-Z][a-zA-Z0-9]*)[^>]*>')) {
    [void]$sb.Append($Body.Substring($pos, $t.Index - $pos)); $pos = $t.Index + $t.Length
    $n = $t.Groups[2].Value.ToLower(); $close = $t.Groups[1].Value; $new = ''
    if ($keep -contains $n) { $new = "<$close$n>" }
    elseif ($n -eq 'a') {
      if ($close) { $new = '</a>' } else {
        $h = Get-Attr $t.Value 'href'; if ($h.StartsWith('/')) { $h = 'https://www.moddb.com' + $h }
        if ($h -match '^https?://') { $new = '<a target="_blank" rel="noopener" href="' + $h + '">' } else { $new = '<a>' } }
    }
    elseif ($n -eq 'img') {
      $s = Get-Attr $t.Value 'src'; if (-not $s -or $s.StartsWith('data:')) { $s = Get-Attr $t.Value 'data-src' }
      if ($s) { $w = Get-Attr $t.Value 'width'; $wa = ''; if ($w -match '^\d+$') { $wa = " width=""$w""" }
        $new = '<img loading="lazy" alt=""' + $wa + ' src="' + [Net.WebUtility]::HtmlEncode((Import-Image $s $PageDir)) + '">' }
    }
    elseif ($n -eq 'iframe') {
      $s = Get-Attr $t.Value 'src'
      if ($s -match 'youtube(?:-nocookie)?\.com/embed/([\w-]{11})') { $id = $Matches[1]; $pic = Import-Image "https://i.ytimg.com/vi/$id/hqdefault.jpg" $PageDir
        $new = "<a class=""vid"" target=""_blank"" rel=""noopener"" href=""https://www.youtube.com/watch?v=$id""><img alt="""" src=""$pic""></a> " }
      elseif ($s -match '^(?:https?:)?//') { $new = '<a target="_blank" rel="noopener" href="' + ($s -replace '^//', 'https://') + '">Play video on ModDB</a> ' }
    }
    [void]$sb.Append($new)
  }
  [void]$sb.Append($Body.Substring($pos)); return $sb.ToString()
}

function Write-Js([string]$File, [string]$Var, $Map) {
  $rows = foreach ($k in $Map.Keys) { '  ' + (ConvertTo-Json ([string]$k)) + ': ' + (ConvertTo-Json ([string]$Map[$k])) }
  [IO.File]::WriteAllText((Join-Path $Out $File), "window.$Var = {`n" + ($rows -join ",`n") + "`n};`n", $Utf8)
}

$saved = @(); if (Test-Path $Pages) { $saved = @(Get-ChildItem $Pages -File | Where-Object { $_.Extension -match '^\.html?$' }) }
$blog = [ordered]@{}; $missed = @()
foreach ($s in $Slugs) {
  Write-Host "`n$s " -NoNewline; $html = $null; $dir = ''
  foreach ($f in $saved) { $x = [IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8)
    if ($x -match ('(?i)(?:rel="canonical"|property="og:url")[^>]*/news/' + [regex]::Escape($s) + '["/?#]') -or $x -match ('saved from url=\(\d+\)\S*/news/' + [regex]::Escape($s) + '(?![\w-])')) { $html = $x; $dir = $f.DirectoryName; break } }
  if (-not $html) { try { $html = $Utf8.GetString((Get-Bytes "$Site/mods/bm-classic/news/$s")) } catch { } }
  $body = $null; if ($html) { $body = Get-Body $html }
  if ($body) { $blog[$s] = Convert-Body $body $dir } else { $missed += $s; Write-Host 'НЕ ПОЛУЧЕНА' -NoNewline }
}
Write-Js 'blog.js' 'BMC_BLOG' $blog

Write-Host "`nскриншоты " -NoNewline
$shots = [ordered]@{}; $index = [IO.File]::ReadAllText((Join-Path $Root 'index.html'), [Text.Encoding]::UTF8)
foreach ($m in [regex]::Matches($index, '"src": "(https?://[^"]+/([^"/]+))"')) { $r = Import-Image $m.Groups[1].Value ''; if ($r -like 'content/*') { $shots[$m.Groups[2].Value] = $r } }
Write-Js 'shots.js' 'BMC_SHOTS' $shots

Write-Host "`n`nСтатей: $($blog.Count) из $($Slugs.Count). Скриншотов: $($shots.Count). Не скачалось картинок: $script:Bad."
if ($missed) { Write-Host "`nModDB не отдал статьи. Откройте их в браузере, сохраните (Ctrl+S, полностью) в папку moddb-pages и запустите снова:"; $missed | ForEach-Object { Write-Host "https://www.moddb.com/mods/bm-classic/news/$_" } }
else { Write-Host 'Готово. Откройте index.html.' }
