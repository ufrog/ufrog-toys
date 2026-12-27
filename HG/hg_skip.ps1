# Background ad-skipper for com.kylin.read on Androws (ASCII + CRLF only)
# Uses adb -> Android InputManager. Never touches Windows focus or the mouse.
# Self-contained: all runtime files are written next to this script ($PSScriptRoot).
# Display id and cur=WxH are discovered dynamically each cycle.
# Portrait: UI tree hint "swipe up to continue watching short series".
# Landscape: ads show a portrait video with symmetric solid black side bars;
# uiautomator often fails with "could not get idle state" in landscape, so the
# pixel check runs first and is NOT dependent on the UI dump.
$ADB = 'C:\Program Files\Tencent\Androws\Application\5.10.8300.6982\adb.exe'
$DEV = '127.0.0.1:5555'
$DISP = -1
$REMOTE = '/sdcard/hg_w.xml'
$REMOTE_PNG = '/sdcard/hg_s.png'
$BASE = $PSScriptRoot
$LOCAL = Join-Path $BASE 'hg_live.xml'
$LOCAL_PNG = Join-Path $env:TEMP 'hg_screen.png'
$LOG = Join-Path $BASE 'hg_skip.log'
$COOL_MS = 6000
$POLL_MS = 800
$IDLE_MS = 5000
$MAX_PER_MIN = 3
# Keywords via codepoints so this file stays pure ASCII (PS 5.1 GBK issue).
$KW_SLIDE = -join ([char[]](0x4E0A,0x6ED1,0x7EE7,0x7EED,0x89C2,0x770B,0x77ED,0x5267))
$KW_AD = -join ([char[]](0x5E7F,0x544A))
$PAT_ADTAG = 'content-desc="' + $KW_AD + '"[^>]*bounds="\[[1-9]'
$ErrorActionPreference = 'SilentlyContinue'
$last = [DateTime]::MinValue
$stamps = New-Object System.Collections.ArrayList
$script:edgeRatio = -1.0
$script:ctaRatio = -1.0
$script:adKind = 'edge'
$script:lastDiag = ''
$script:lastHb = Get-Date
function Note($m) { $s = (Get-Date -Format 'HH:mm:ss') + ' ' + $m; $s | Add-Content $LOG -Encoding utf8; Write-Host $s }
$script:dispLen = 0
$script:uiState = '-'
function Find-Disp {
  for ($try = 0; $try -lt 3; $try++) {
    $w = (& $ADB -s $DEV shell dumpsys window windows 2>$null) -join "`n"
    $script:dispLen = $w.Length
    if ($w.Length -lt 100) {
      # adb/dumpsys occasionally returns rc=5 with empty output (service busy
      # while the display is being reconfigured); reconnect and retry briefly.
      & $ADB connect $DEV 2>$null | Out-Null
      Start-Sleep -Milliseconds 200
      continue
    }
    foreach ($b in [regex]::Split($w, '(?=\r?\n\s*Window #)')) {
      $hasPkg = $b -match 'package=com\.kylin\.read'
      if ($hasPkg -and $b -match 'mDisplayId=(\d+)') { return [int]$Matches[1] }
    }
    # Fallback: window header may be split across lines or reordered.
    if ($w -match 'package=com\.kylin\.read') {
      $p = $w.IndexOf('package=com.kylin.read')
      $start = [Math]::Max(0, $p - 2000)
      $pre = $w.Substring($start, $p - $start)
      if ($pre -match 'mDisplayId=(\d+)') { return [int]$Matches[1] }
    }
    return -1
  }
  return -1
}
function Read-UiHit {
  $script:uiState = 'dump?'
  & $ADB -s $DEV shell rm -f $REMOTE 2>$null | Out-Null
  & $ADB -s $DEV shell uiautomator dump --display $DISP $REMOTE 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0) { $script:uiState = 'dump:' + $LASTEXITCODE; return $false }
  & $ADB -s $DEV pull $REMOTE $LOCAL 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $LOCAL)) { $script:uiState = 'pull:' + $LASTEXITCODE; return $false }
  $raw = Get-Content $LOCAL -Raw -Encoding UTF8
  if ($raw.Contains($KW_SLIDE) -or ($raw -match $PAT_ADTAG)) { $script:uiState = 'ok'; return $true }
  $script:uiState = 'miss'
  return $false
}
function Is-LandscapeAd {
  $script:edgeRatio = -1.0
  $script:ctaRatio = -1.0
  $script:adKind = 'edge'
  if (Test-Path -LiteralPath $LOCAL_PNG) { Remove-Item -LiteralPath $LOCAL_PNG -Force -ErrorAction SilentlyContinue }
  & $ADB -s $DEV shell rm -f $REMOTE_PNG 2>$null | Out-Null
  $ef = Join-Path $env:TEMP 'hg_cap_err.txt'
  & $ADB -s $DEV shell screencap -d $DISP -p $REMOTE_PNG 2>$ef | Out-Null
  if ($LASTEXITCODE -ne 0) {
    $raw = $null; if (Test-Path -LiteralPath $ef) { $raw = Get-Content -LiteralPath $ef -Raw }
    $m = ''; if ($null -ne $raw) { $m = ([string]$raw).Trim() }
    $script:lastDiag = 'cap rc=' + $LASTEXITCODE + ' [' + $m + '] d=' + $DISP
    $script:edgeRatio = -2
    return $false
  }
  & $ADB -s $DEV pull $REMOTE_PNG $LOCAL_PNG 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $LOCAL_PNG)) { $script:lastDiag = 'pull rc=' + $LASTEXITCODE; $script:edgeRatio = -3; return $false }
  $script:lastDiag = 'ok'
  try {
    Add-Type -AssemblyName System.Drawing
    $bmp = [System.Drawing.Bitmap]::FromFile($LOCAL_PNG)
    $bw = $bmp.Width; $bh = $bmp.Height
    $edge = [int]($bw * 0.05)
    $stepX = [Math]::Max(2, [int]($bw * 0.01))
    $y0 = [int]($bh * 0.12); $y1 = [int]($bh * 0.88)
    $stepY = [Math]::Max(4, [int]($bh * 0.02))
    $lHit = 0; $rHit = 0; $cHit = 0; $cTot = 0; $tot = 0
    for ($y = $y0; $y -le $y1; $y += $stepY) {
      for ($x = 2; $x -le $edge; $x += $stepX) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -lt 30 -and $c.G -lt 30 -and $c.B -lt 30) { $lHit++ }
        $tot++
      }
      for ($x = $bw - $edge - 2; $x -lt $bw - 2; $x += $stepX) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -lt 30 -and $c.G -lt 30 -and $c.B -lt 30) { $rHit++ }
      }
      for ($x = [int]($bw * 0.45); $x -le [int]($bw * 0.55); $x += $stepX) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -gt 60 -or $c.G -gt 60 -or $c.B -gt 60) { $cHit++ }
        $cTot++
      }
    }
    # Second ad template: full-bleed landscape video with the app-drawn CTA
    # button in the bottom-right corner (bright orange rounded rect).
    # Orange CTA is 0.20+ on ads and 0.000 on sampled normal episodes.
    $oC = 0; $oT = 0
    for ($y = [int]($bh * 0.84); $y -le [int]($bh * 0.95); $y += 3) {
      for ($x = [int]($bw * 0.78); $x -le [int]($bw * 0.97); $x += 4) {
        $c = $bmp.GetPixel($x, $y)
        if ($c.R -ge 215 -and $c.G -ge 80 -and $c.G -le 165 -and $c.B -ge 30 -and $c.B -le 115 -and ($c.R - $c.G) -ge 70 -and ($c.R - $c.B) -ge 110) { $oC++ }
        $oT++
      }
    }
    $bmp.Dispose()
    if ($tot -le 0 -or $cTot -le 0 -or $oT -le 0) { return $false }
    $lr = $lHit / $tot; $rr = $rHit / $tot
    $script:edgeRatio = [Math]::Min($lr, $rr)
    $script:ctaRatio = $oC / $oT
    $bars = ($lr -gt 0.85 -and $rr -gt 0.85 -and ($cHit / $cTot) -gt 0.20)
    $cta = ($script:ctaRatio -gt 0.06)
    if ($cta) { $script:adKind = 'edge-cta' } elseif ($bars) { $script:adKind = 'edge-bars' }
    return ($bars -or $cta)
  } catch { $script:edgeRatio = -4; return $false }
}
& $ADB connect $DEV | Out-Null
Note ('started dynamic display poll=' + $POLL_MS + 'ms cooldown=' + $COOL_MS + 'ms max=' + $MAX_PER_MIN + '/min')
$round = 0
$W = 810; $H = 1442
while ($true) {
  $round++
  try {
    if ($DISP -lt 0) {
      $DISP = Find-Disp
      if ($DISP -lt 0) {
        if (((Get-Date) - $script:lastHb).TotalSeconds -ge 60) {
          $script:lastHb = Get-Date
          Note ('idle no com.kylin.read window adbLen=' + $script:dispLen)
        }
        Start-Sleep -Milliseconds 1500
        continue
      }
    } elseif (($round % 10) -eq 0) {
      # Refresh display id while the app is open; keep the old one only if adb
      # itself failed (empty dump). A valid dump without the app means it closed.
      $d2 = Find-Disp
      if ($d2 -ge 0) { $DISP = $d2 }
      elseif ($script:dispLen -ge 100) { $DISP = -1 }
    }
    $seg = (& $ADB -s $DEV shell dumpsys window displays 2>$null) -join "`n"
    if ($seg.Length -lt 100) {
      # adb/output hiccup: keep last known display + geometry and just try the
      # next detection step instead of dropping to idle.
      & $ADB connect $DEV 2>$null | Out-Null
    } else {
      $i = $seg.IndexOf('mDisplayId=' + $DISP)
      $s2 = $seg
      if ($i -ge 0) { $s2 = $seg.Substring($i) }
      if ($s2 -match ('mDisplayId=' + $DISP + '\s')) {
        if ($s2 -match 'cur=(\d+)x(\d+)') { $W = [int]$Matches[1]; $H = [int]$Matches[2] }
      } else {
        # Displays responded but our display is gone (app window closed).
        $DISP = -1
        Start-Sleep -Milliseconds 800
        continue
      }
    }

    $hit = $false; $why = ''; $uiOk = $false
    if ($W -gt $H) {
      # Landscape: pixel check is fast and reliable; UI dump often stalls here.
      if ($round % 2 -eq 0) {
        if (Is-LandscapeAd) { $hit = $true; $why = $script:adKind }
      }
      if (-not $hit -and ($round % 8 -eq 0)) { $uiOk = Read-UiHit; if ($uiOk) { $hit = $true; $why = 'ui' } }
    } else {
      $uiOk = Read-UiHit
      if ($uiOk) { $hit = $true; $why = 'ui' }
    }
    if ($hit) {
      $now = Get-Date
      for ($j = $stamps.Count - 1; $j -ge 0; $j--) { if (($now - $stamps[$j]).TotalSeconds -gt 60) { $stamps.RemoveAt($j) } }
      $since = ($now - $last).TotalMilliseconds
      if ($since -ge $COOL_MS -and $stamps.Count -lt $MAX_PER_MIN) {
        $x = [int]($W / 2); $y1 = [int]($H * 0.80); $y2 = [int]($H * 0.25)
        $a = @('-s',$DEV,'shell','input','-d',[string]$DISP,'swipe',[string]$x,[string]$y1,[string]$x,[string]$y2,'250')
        & $ADB @a
        [void]$stamps.Add($now); $last = $now
        Note ('SWIPE ' + $why + ' d=' + $DISP + ' ' + $W + 'x' + $H + ' at ' + $x + ',' + $y1 + '->' + $x + ',' + $y2 + ' count=' + $stamps.Count + '/min')
      } else { Note ('skip (cooldown/limit) since=' + [int]$since + 'ms count=' + $stamps.Count) }
    }
    if (((Get-Date) - $script:lastHb).TotalSeconds -ge 60) {
      $script:lastHb = Get-Date
      Note ('HB d=' + $DISP + ' ' + $W + 'x' + $H + ' ui=' + $(if ($uiOk) { 'ok' } else { 'skip:' + $script:uiState }) + ' edge=' + [Math]::Round($script:edgeRatio, 2) + ' cta=' + [Math]::Round($script:ctaRatio, 2) + ' ' + $script:lastDiag)
    }
  } catch {
    Note ('ERR @' + $_.InvocationInfo.ScriptLineNumber + ' [' + ([string]$_.InvocationInfo.Line).Trim() + '] ' + $_.Exception.Message)
  }
  Start-Sleep -Milliseconds $POLL_MS
}
