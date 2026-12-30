# Background ad-skipper for HongGuo (Androws + Android phones/tablets via ADB)
param([switch]$Once)
# ASCII + CRLF only. Runtime files live next to this script.
# Works with several ADB devices at once: the Androws emulator window, USB
# phones/tablets, and wireless-debugging devices (Android 11+ devices paired
# once with "adb pair" are auto-discovered via adb mdns; other endpoints can be
# listed one per line in devices.txt next to this script).
# Never touches Windows focus or the mouse. Display id and cur=WxH are
# discovered dynamically per device each cycle.
# Portrait: UI tree hints "swipe up to continue watching short series", plus a
# short wait state while the app shows its "Ns ... swipe up" countdown.
# Landscape: ads show a portrait video with symmetric solid black side bars
# (edge-bars) or a full-bleed video with an orange CTA button (edge-cta).
$BASE = $PSScriptRoot
$ANDROWS_PROC = 'Androws'
$DEVFILE = Join-Path $BASE 'devices.txt'
$SELFILE = Join-Path $BASE 'selected.txt'
$LOG = Join-Path $BASE 'hg_skip.log'
$REMOTE = '/sdcard/hg_w.xml'
$REMOTE_PNG = '/sdcard/hg_s.png'
$COOL_MS = 2000
$POLL_MS = 300
$MAX_PER_MIN = 6
# com.kylin.read = Androws build, com.phoenix.read = phone/tablet app.
$PKG_RE = 'package=(com\.kylin\.read|com\.phoenix\.read)'
# Keywords via codepoints so this file stays pure ASCII (PS 5.1 GBK issue).
$KW_SLIDE = -join ([char[]](0x4E0A,0x6ED1,0x7EE7,0x7EED,0x89C2,0x770B,0x77ED,0x5267))
$KW_SLIDE2 = -join ([char[]](0x4E0A,0x6ED1,0x7EE7,0x7EED,0x770B,0x77ED,0x5267))
$KW_WAIT = -join ([char[]](0x53EF,0x7EE7,0x7EED,0x4E0A,0x6ED1,0x89C2,0x770B))
$KW_AD = -join ([char[]](0x5E7F,0x544A))
$PAT_ADTAG = 'content-desc="' + $KW_AD + '"[^>]*bounds="\[[1-9]'
$ErrorActionPreference = 'SilentlyContinue'
# adb on Windows prints localized messages (e.g. the Chinese WinSock error
# text) as UTF-8, while PowerShell 5.1 decodes native command output with the
# ANSI code page (GBK on zh-CN), which turns those messages into mojibake.
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch {}
. (Join-Path $BASE 'hg_devices.ps1')
$EMU = HG-Androws-Endpoint
$script:devs = @{}
$script:badSeen = @{}
$script:connSeen = @{}
$script:lastScan = [DateTime]::MinValue
# Selected devices (HG/selected.txt, one serial per line). Empty/missing file
# means "all online devices"; a non-empty file restricts skipping to those
# serials. Reloaded every discovery cycle so the selector UI takes effect live.
$script:selRaw = $null
$script:allowed = $null
# kept serial -> duplicate endpoints merged into it (e.g. emulator-5554 <- 127.0.0.1:5555)
$script:aliasOf = @{}

function Find-Adb {
  $androws = Join-Path $env:ProgramFiles 'Tencent\Androws\Application'
  if (Test-Path -LiteralPath $androws) {
    $dirs = Get-ChildItem -LiteralPath $androws -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending
    foreach ($d in $dirs) {
      $exe = Join-Path $d.FullName 'adb.exe'
      if (Test-Path -LiteralPath $exe) { return $exe }
    }
  }
  $c = Get-Command adb.exe -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  return 'adb'
}

function Note($m) {
  $s = (Get-Date -Format 'HH:mm:ss') + ' ' + $m
  $s | Add-Content $LOG -Encoding utf8
  Write-Host $s
}

function Is-EmulatorSerial($s) {
  return ($s -eq $EMU -or $s -match '^emulator-')
}

function Reconnect($s) {
  if ($s -match ':') { & $ADB connect $s 2>$null | Out-Null }
}

function New-DevState($serial) {
  $safe = ($serial -replace '[^A-Za-z0-9._-]', '_')
  $model = ((& $ADB -s $serial shell getprop ro.product.model 2>$null) -join '').Trim()
  $label = $serial
  if ($model) { $label = ($model -replace '\s+', '_') }
  [pscustomobject]@{
    serial = $serial
    label = $label
    disp = -1
    w = 0
    h = 0
    last = [DateTime]::MinValue
    stamps = (New-Object System.Collections.ArrayList)
    lastHb = [DateTime]::MinValue
    round = 0
    edge = -1.0
    cta = -1.0
    kind = 'edge'
    lastDiag = ''
    swipeErr = ''
    lastFailNote = [DateTime]::MinValue
    lastSkipNote = [DateTime]::MinValue
    uiState = '-'
    uiWhy = ''
    dispLen = 0
    localXml = (Join-Path $BASE ('hg_live_' + $safe + '.xml'))
    localPng = (Join-Path $env:TEMP ('hg_screen_' + $safe + '.png'))
    capErr = (Join-Path $env:TEMP ('hg_cap_err_' + $safe + '.txt'))
  }
}

# Physical devices must be awake and unlocked: otherwise a swipe could wake or
# unlock the device instead of skipping an ad. The emulator has no keyguard.
function Test-Usable($st) {
  if (Is-EmulatorSerial $st.serial) { return $true }
  $p = (& $ADB -s $st.serial shell dumpsys power 2>$null) -join "`n"
  if ($p -match 'mWakefulness=(\w+)' -and $Matches[1] -ne 'Awake') { $st.uiState = 'asleep'; return $false }
  $k = (& $ADB -s $st.serial shell dumpsys window policy 2>$null) -join "`n"
  $ki = $k.IndexOf('KeyguardServiceDelegate')
  if ($ki -ge 0) {
    $kseg = $k.Substring($ki, [Math]::Min(600, $k.Length - $ki))
    $mm = [regex]::Match($kseg, 'showing=(true|false)')
    if ($mm.Success -and $mm.Groups[1].Value -eq 'true') { $st.uiState = 'locked'; return $false }
  }
  return $true
}

function Find-Disp($st) {
  for ($try = 0; $try -lt 3; $try++) {
    $w = (& $ADB -s $st.serial shell dumpsys window windows 2>$null) -join "`n"
    $st.dispLen = $w.Length
    if ($w.Length -lt 100) {
      # adb/dumpsys occasionally returns rc=5 with empty output (service busy
      # while the display is being reconfigured); reconnect and retry briefly.
      Reconnect $st.serial
      Start-Sleep -Milliseconds 200
      continue
    }
    foreach ($b in [regex]::Split($w, '(?=\r?\n\s*Window #)')) {
      $hasPkg = $b -match $PKG_RE
      if ($hasPkg -and $b -match 'mDisplayId=(\d+)') { return [int]$Matches[1] }
    }
    # Fallback: window header may be split across lines or reordered.
    $m = [regex]::Match($w, $PKG_RE)
    if ($m.Success) {
      $p = $m.Index
      $start = [Math]::Max(0, $p - 2000)
      $pre = $w.Substring($start, $p - $start)
      if ($pre -match 'mDisplayId=(\d+)') { return [int]$Matches[1] }
    }
    return -1
  }
  return -1
}

function Read-UiHit($st) {
  $st.uiState = 'dump?'
  $s = $st.serial
  & $ADB -s $s shell rm -f $REMOTE 2>$null | Out-Null
  $out = ''
  if ($st.disp -ne 0) {
    $out = (& $ADB -s $s shell uiautomator dump --display $st.disp $REMOTE 2>$null) -join "`n"
  } else {
    # display 0: plain dump works on every Android version (no --display flag).
    $out = (& $ADB -s $s shell uiautomator dump $REMOTE 2>$null) -join "`n"
  }
  if ($LASTEXITCODE -ne 0) { $st.uiState = 'dump:' + $LASTEXITCODE; return $false }
  & $ADB -s $s pull $REMOTE $st.localXml 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $st.localXml)) { $st.uiState = 'pull:' + $LASTEXITCODE; return $false }
  $raw = Get-Content $st.localXml -Raw -Encoding UTF8
  if ($raw.Contains($KW_SLIDE) -or $raw.Contains($KW_SLIDE2)) { $st.uiState = 'ok'; $st.uiWhy = 'slide'; return $true }
  # Countdown phase ("5s ... swipe up to continue"): swiping now can be taken
  # as a tap / ignored, so wait until the hint changes.
  if ($raw.Contains($KW_WAIT)) { $st.uiState = 'wait'; return $false }
  if ($raw -match $PAT_ADTAG) { $st.uiState = 'ok'; $st.uiWhy = 'adtag'; return $true }
  # Physical devices: the ad surface carries the AD content-desc label even
  # when it sits at the screen origin (which PAT_ADTAG deliberately skips).
  if (-not (Is-EmulatorSerial $s) -and $raw.Contains('content-desc="' + $KW_AD + '"')) {
    $st.uiState = 'ok'; $st.uiWhy = 'addesc'; return $true
  }
  $st.uiState = 'miss'
  return $false
}

function Invoke-Swipe($st, $x, $y1, $y2) {
  $s = $st.serial
  $out = @()
  $old = $ErrorActionPreference
  # adb writes the SecurityException to stderr; it is only captured as text
  # when stderr records are not suppressed by SilentlyContinue.
  $ErrorActionPreference = 'Continue'
  try {
    if ($st.disp -ne 0) {
      $out = @(& $ADB -s $s shell input -d $st.disp swipe $x $y1 $x $y2 250 2>&1)
    } else {
      $out = @(& $ADB -s $s shell input swipe $x $y1 $x $y2 250 2>&1)
    }
    $rc = $LASTEXITCODE
  } finally { $ErrorActionPreference = $old }
  if ($rc -eq 0) { $st.swipeErr = ''; return $true }
  $txt = ''
  foreach ($o in $out) { $txt += ' ' + [string]$o }
  # Xiaomi/HyperOS (and some other OEMs) reject input injection unless the
  # extra developer toggle "USB debugging (Security settings)" is enabled.
  if ($txt -match 'INJECT_EVENTS') { $st.swipeErr = 'inject-denied' }
  elseif ($txt -match 'Exception|Error') { $st.swipeErr = 'exception' }
  else { $st.swipeErr = 'rc=' + $rc }
  return $false
}

function Is-LandscapeAd {
  param($st)
  $st.edge = -1.0
  $st.cta = -1.0
  $st.kind = 'edge'
  $s = $st.serial
  if (Test-Path -LiteralPath $st.localPng) { Remove-Item -LiteralPath $st.localPng -Force -ErrorAction SilentlyContinue }
  & $ADB -s $s shell rm -f $REMOTE_PNG 2>$null | Out-Null
  if ($st.disp -ne 0) {
    & $ADB -s $s shell screencap -d $st.disp -p $REMOTE_PNG 2>$st.capErr | Out-Null
  } else {
    & $ADB -s $s shell screencap -p $REMOTE_PNG 2>$st.capErr | Out-Null
  }
  if ($LASTEXITCODE -ne 0) {
    $raw = $null; if (Test-Path -LiteralPath $st.capErr) { $raw = Get-Content -LiteralPath $st.capErr -Raw }
    $m = ''; if ($null -ne $raw) { $m = ([string]$raw).Trim() }
    $st.lastDiag = 'cap rc=' + $LASTEXITCODE + ' [' + $m + '] d=' + $st.disp
    $st.edge = -2
    return $false
  }
  & $ADB -s $s pull $REMOTE_PNG $st.localPng 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $st.localPng)) { $st.lastDiag = 'pull rc=' + $LASTEXITCODE; $st.edge = -3; return $false }
  $st.lastDiag = 'ok'
  try {
    Add-Type -AssemblyName System.Drawing
    $bmp = [System.Drawing.Bitmap]::FromFile($st.localPng)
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
    $st.edge = [Math]::Min($lr, $rr)
    $st.cta = $oC / $oT
    $bars = ($lr -gt 0.85 -and $rr -gt 0.85 -and ($cHit / $cTot) -gt 0.20)
    $cta = ($st.cta -gt 0.06)
    if ($cta) { $st.kind = 'edge-cta' } elseif ($bars) { $st.kind = 'edge-bars' }
    return ($bars -or $cta)
  } catch { $st.edge = -4; return $false }
}

function Invoke-Device($st) {
  $st.round++
  if (($st.round % 8) -eq 1) {
    if (-not (Test-Usable $st)) {
      if (((Get-Date) - $st.lastHb).TotalSeconds -ge 60) {
        $st.lastHb = Get-Date
        Note ('[' + $st.label + '] HB standby ui=' + $st.uiState)
      }
      return
    }
  }
  if ($st.disp -lt 0) {
    $st.disp = Find-Disp $st
    if ($st.disp -lt 0) {
      if (((Get-Date) - $st.lastHb).TotalSeconds -ge 60) {
        $st.lastHb = Get-Date
        Note ('[' + $st.label + '] idle no HongGuo window adbLen=' + $st.dispLen)
      }
      Start-Sleep -Milliseconds 1200
      return
    }
  } elseif (($st.round % 10) -eq 0) {
    # Refresh display id while the app is open; keep the old one only if adb
    # itself failed (empty dump). A valid dump without the app means it closed.
    $d2 = Find-Disp $st
    if ($d2 -ge 0) { $st.disp = $d2 }
    elseif ($st.dispLen -ge 100) { $st.disp = -1 }
  }
  $seg = (& $ADB -s $st.serial shell dumpsys window displays 2>$null) -join "`n"
  if ($seg.Length -lt 100) {
    # adb/output hiccup: keep last known display + geometry and just try the
    # next detection step instead of dropping to idle.
    Reconnect $st.serial
  } else {
    $i = $seg.IndexOf('mDisplayId=' + $st.disp)
    $s2 = $seg
    if ($i -ge 0) { $s2 = $seg.Substring($i) }
    if ($s2 -match ('mDisplayId=' + $st.disp + '\s')) {
      if ($s2 -match 'cur=(\d+)x(\d+)') { $st.w = [int]$Matches[1]; $st.h = [int]$Matches[2] }
    } else {
      # Displays responded but our display is gone (app window closed).
      $st.disp = -1
      Start-Sleep -Milliseconds 800
      return
    }
  }
  if ($st.w -le 0 -or $st.h -le 0) { return }

  $hit = $false; $why = ''; $uiOk = $false
  if ($st.w -gt $st.h) {
    if (Is-EmulatorSerial $st.serial) {
      # Androws emulator window (landscape): pixel check every cycle so an ad
      # is never left playing for an extra empty round; UI dump only as fallback.
      if (Is-LandscapeAd $st) { $hit = $true; $why = $st.kind }
      if (-not $hit -and ($st.round % 8 -eq 0)) { $uiOk = Read-UiHit $st; if ($uiOk) { $hit = $true; $why = 'ui:' + $st.uiWhy } }
    } else {
      # Real phone/tablet: the pixel heuristics misfire on ordinary landscape
      # playback (portrait video letterboxed with black side bars, in-app coin
      # buttons looking like a CTA), so trust the UI tree only.
      $uiOk = Read-UiHit $st
      if ($uiOk) { $hit = $true; $why = 'ui:' + $st.uiWhy }
    }
  } else {
    $uiOk = Read-UiHit $st
    if ($uiOk) { $hit = $true; $why = 'ui:' + $st.uiWhy }
  }
  if ($hit) {
    $now = Get-Date
    for ($j = $st.stamps.Count - 1; $j -ge 0; $j--) { if (($now - $st.stamps[$j]).TotalSeconds -gt 60) { $st.stamps.RemoveAt($j) } }
    $since = ($now - $st.last).TotalMilliseconds
    if ($since -ge $COOL_MS -and $st.stamps.Count -lt $MAX_PER_MIN) {
      $x = [int]($st.w / 2); $y1 = [int]($st.h * 0.80); $y2 = [int]($st.h * 0.25)
      if (Invoke-Swipe $st $x $y1 $y2) {
        [void]$st.stamps.Add($now); $st.last = $now
        Note ('[' + $st.label + '] SWIPE ' + $why + ' d=' + $st.disp + ' ' + $st.w + 'x' + $st.h + ' at ' + $x + ',' + $y1 + '->' + $x + ',' + $y2 + ' count=' + $st.stamps.Count + '/min')
      } else {
        $nowF = Get-Date
        if ($st.swipeErr -ne 'inject-denied' -or ($nowF - $st.lastFailNote).TotalSeconds -ge 60) {
          $st.lastFailNote = $nowF
          $hint = ''
          if ($st.swipeErr -eq 'inject-denied') {
            $hint = ' reason=INJECT_EVENTS (blocked by phone: enable Developer options > USB debugging (Security settings))'
          } elseif ($st.swipeErr) {
            $hint = ' reason=' + $st.swipeErr
          }
          Note ('[' + $st.label + '] SWIPE FAILED d=' + $st.disp + ' ' + $st.w + 'x' + $st.h + $hint)
        }
      }
    } elseif (((Get-Date) - $st.lastSkipNote).TotalSeconds -ge 20) {
      $st.lastSkipNote = Get-Date
      Note ('[' + $st.label + '] skip (cooldown/limit) since=' + [int]$since + 'ms count=' + $st.stamps.Count)
    }
  }
  if (((Get-Date) - $st.lastHb).TotalSeconds -ge 60) {
    $st.lastHb = Get-Date
    Note ('[' + $st.label + '] HB d=' + $st.disp + ' ' + $st.w + 'x' + $st.h + ' ui=' + $(if ($uiOk) { 'ok' } else { 'skip:' + $st.uiState }) + ' edge=' + [Math]::Round($st.edge, 2) + ' cta=' + [Math]::Round($st.cta, 2) + ' ' + $st.lastDiag)
  }
}

function Parse-Devices($text) {
  $online = @(); $bad = @{}
  foreach ($ln in ($text -split "`r?`n")) {
    if ($ln -match '^\s*(\S+)\s+(device|unauthorized|offline|authorizing|recovery|sideload)\b') {
      $sr = $Matches[1]; $stt = $Matches[2]
      if ($stt -eq 'device') { $online += $sr } else { $bad[$sr] = $stt }
    }
  }
  return @{ online = $online; bad = $bad }
}

function Collapse-Online([string[]]$List) {
  # A single instance (e.g. Androws emulator-5554 + 127.0.0.1:5555) shows up
  # under two adb endpoints. Keep the native serial and merge duplicates that
  # report the same ro.serialno so one device is never polled/swiped twice.
  $raw = @($List | Sort-Object { [bool]($_ -match ':\d+$') })
  $seen = @{}; $keep = @(); $alias = @{}
  foreach ($s in $raw) {
    $id = ((& $ADB -s $s shell getprop ro.serialno 2>$null) -join '').Trim()
    if (-not $id) { $id = $s }
    if ($seen.ContainsKey($id)) {
      $k = $seen[$id]
      if (-not $alias.ContainsKey($k)) { $alias[$k] = @() }
      $alias[$k] += $s
      continue
    }
    $seen[$id] = $s
    $keep += $s
  }
  return @{ online = $keep; alias = $alias }
}

function Load-Selection {
  $raw = ''
  if (Test-Path -LiteralPath $SELFILE) {
    $raw = ((Get-Content -LiteralPath $SELFILE -ErrorAction SilentlyContinue) -join "`n")
  }
  if ($raw -eq $script:selRaw) { return }
  $script:selRaw = $raw
  $set = @()
  foreach ($ln in ($raw -split "`r?`n")) {
    $t = ($ln -replace '#.*$', '').Trim()
    if ($t) { $set += $t }
  }
  $set = @($set | Select-Object -Unique)
  if ($set.Count -eq 0) {
    $script:allowed = $null
    Note ('device filter: ALL')
  } else {
    $script:allowed = $set
    Note ('device filter: ' + ($set -join ', '))
  }
}

function Test-Allowed($serial) {
  if ($null -eq $script:allowed) { return $true }
  if ($script:allowed -contains $serial) { return $true }
  if ($script:aliasOf -and $script:aliasOf.ContainsKey($serial)) {
    foreach ($a in @($script:aliasOf[$serial])) {
      if ($script:allowed -contains $a) { return $true }
    }
  }
  return $false
}

function Update-Devices {
  Load-Selection
  $text = (& $ADB devices 2>$null) -join "`n"
  $r = Parse-Devices $text
  $online = @($r.online); $bad = $r.bad
  $col = Collapse-Online $online
  $online = @($col.online); $script:aliasOf = $col.alias

  # Candidate wireless endpoints: Androws emulator while it runs, manual list
  # in devices.txt, plus Android 11+ wireless debugging advertised via mdns.
  $targets = @()
  if (Get-Process -Name $ANDROWS_PROC -ErrorAction SilentlyContinue) { $targets += $EMU }
  if (Test-Path -LiteralPath $DEVFILE) {
    foreach ($ln in (Get-Content -LiteralPath $DEVFILE -ErrorAction SilentlyContinue)) {
      $t = ($ln -replace '#.*$', '').Trim()
      if ($t -match '^[0-9A-Za-z_.\-]+:\d+$') { $targets += $t }
    }
  }
  $mdns = (& $ADB mdns services 2>$null) -join "`n"
  if ($mdns) {
    foreach ($m in [regex]::Matches($mdns, '_adb-(?:tls-)?connect\._tcp\s+(\S+:\d+)')) { $targets += $m.Groups[1].Value }
  }
  $targets = @($targets | Select-Object -Unique)
  $tried = $false
  foreach ($t in $targets) {
    if ($online -notcontains $t -and -not $bad.ContainsKey($t)) {
      $co = (& $ADB connect $t 2>$null) -join ' '
      $tried = $true
      if ($co -notmatch 'connected to') {
        $now0 = Get-Date
        if (-not $script:connSeen.ContainsKey($t) -or ($now0 - $script:connSeen[$t]).TotalSeconds -ge 1800) {
          $script:connSeen[$t] = $now0
          $msg = ($co -replace '\s+', ' ').Trim()
          if ($msg.Length -gt 90) { $msg = $msg.Substring(0, 90) }
          Note ('connect failed: ' + $t + ' [' + $msg + ']')
        }
      }
    }
  }
  if ($tried) {
    Start-Sleep -Milliseconds 500
    $text = (& $ADB devices 2>$null) -join "`n"
    $r = Parse-Devices $text
    $online = @($r.online); $bad = $r.bad
    $col = Collapse-Online $online
    $online = @($col.online); $script:aliasOf = $col.alias
  }
  $now = Get-Date
  foreach ($k in @($bad.Keys)) {
    if (-not $script:badSeen.ContainsKey($k) -or ($now - $script:badSeen[$k]).TotalSeconds -ge 120) {
      $script:badSeen[$k] = $now
      $hint = ''
      if ($bad[$k] -eq 'unauthorized') { $hint = ' (accept the USB debugging prompt on the device)' }
      if ($bad[$k] -eq 'offline') { $hint = ' (replug the cable or reconnect)' }
      Note ('device ' + $bad[$k] + ': ' + $k + $hint)
    }
  }
  foreach ($s in @($online)) {
    if (-not (Test-Allowed $s)) { continue }
    if (-not $script:devs.ContainsKey($s)) {
      $st = New-DevState $s
      $script:devs[$s] = $st
      Note ('device online: ' + $st.label + ' (' + $s + ')')
    }
  }
  foreach ($s in @($script:devs.Keys)) {
    if ($online -notcontains $s) {
      Note ('device offline: ' + $script:devs[$s].label + ' (' + $s + ')')
      $script:devs.Remove($s)
    } elseif (-not (Test-Allowed $s)) {
      Note ('device excluded: ' + $script:devs[$s].label + ' (' + $s + ')')
      $script:devs.Remove($s)
    }
  }
}

$ADB = Find-Adb
if ($Once) {
  # Diagnostics: one discovery + one poll round, then exit.
  Update-Devices
  foreach ($s in @($script:devs.Keys)) { Invoke-Device $script:devs[$s] }
  if ($script:devs.Count -eq 0) { Write-Host 'no devices online' }
  else { foreach ($s in @($script:devs.Keys)) { Write-Host ('online: ' + $script:devs[$s].label + ' (' + $s + ')') } }
  exit
}
Note ('started multi-device adb=' + $ADB + ' poll=' + $POLL_MS + 'ms cooldown=' + $COOL_MS + 'ms max=' + $MAX_PER_MIN + '/min')
while ($true) {
  try {
    $now = Get-Date
    if (($now - $script:lastScan).TotalSeconds -ge 10) {
      $script:lastScan = $now
      Update-Devices
    }
    foreach ($s in @($script:devs.Keys)) {
      $st = $script:devs[$s]
      if ($null -ne $st) {
        try { Invoke-Device $st } catch {
          Note ('[' + $st.label + '] ERR @' + $_.InvocationInfo.ScriptLineNumber + ' [' + ([string]$_.InvocationInfo.Line).Trim() + '] ' + $_.Exception.Message)
        }
      }
    }
  } catch { Note ('ERR main ' + $_.Exception.Message) }
  Start-Sleep -Milliseconds $POLL_MS
}
