# HG/hg_devices.ps1 - device discovery and selection persistence
# Dot-sourced by Hub\hub_tray.ps1 (and usable standalone). Pure ASCII + CRLF.
# All display strings are supplied by the caller via $Labels (hub_ui.json).
# No UI code here; only adb queries, target discovery and selected.txt I/O.

# adb prints localized messages as UTF-8; PowerShell 5.1 decodes native output
# with the ANSI code page instead. Switch to UTF-8 so error text stays readable.
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch {}

function HG-Find-Adb {
  $androws = Join-Path $env:ProgramFiles 'Tencent\Androws\Application'
  if (Test-Path -LiteralPath $androws) {
    $dirs = Get-ChildItem -LiteralPath $androws -Directory -ErrorAction SilentlyContinue |
      Sort-Object LastWriteTime -Descending
    foreach ($d in $dirs) {
      $exe = Join-Path $d.FullName 'adb.exe'
      if (Test-Path -LiteralPath $exe) { return $exe }
    }
  }
  $c = Get-Command adb.exe -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  return 'adb'
}

# hub_tray.ps1 sets $ErrorActionPreference='Stop'. In PowerShell 5.1 an adb
# stderr notice such as "* daemon not running; starting now at tcp:5037"
# becomes a terminating NativeCommandError and aborts the whole scan.
function HG-Run-Adb {
  param([string]$Adb, [Parameter(ValueFromRemainingArguments = $true)][string[]]$AdbArgs)
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'SilentlyContinue'
  try { return @(& $Adb @AdbArgs 2>$null) }
  finally { $ErrorActionPreference = $old }
}

function HG-Parse-Online([string]$text) {
  $r = New-Object System.Collections.ArrayList
  foreach ($ln in ($text -split "`r?`n")) {
    if ($ln -match '^\s*(\S+)\s+device\b') { [void]$r.Add($Matches[1]) }
  }
  return @($r)
}

# Androws' adb proxy tries 127.0.0.1:5555 first. Hyper-V/WSL may reserve that
# TCP port (bind fails with WSAEACCES), so Androws falls back to another local
# port and logs "adb proxy server listening on port: N". Read the tail of the
# latest Androws.log so discovery follows whatever port actually bound.
function HG-Androws-Adb-Port {
  $root = Join-Path $env:ProgramFiles 'Tencent\Androws\Application'
  if (-not (Test-Path -LiteralPath $root)) { return 0 }
  $dirs = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending)
  foreach ($d in $dirs) {
    $log = Join-Path $d.FullName 'logs\Androws.log'
    if (-not (Test-Path -LiteralPath $log)) { continue }
    try {
      $fs = [System.IO.File]::Open($log, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
      try {
        $len = $fs.Length
        $take = [int][Math]::Max(1, [Math]::Min($len, 131072))
        [void]$fs.Seek($len - $take, [System.IO.SeekOrigin]::Begin)
        $buf = New-Object byte[] $take
        [void]$fs.Read($buf, 0, $take)
        $txt = [System.Text.Encoding]::UTF8.GetString($buf)
        $ms = [regex]::Matches($txt, 'adb proxy server listening on port:\s*(\d+)')
        if ($ms.Count -gt 0) { return [int]$ms[$ms.Count - 1].Groups[1].Value }
      } finally { $fs.Dispose() }
    } catch {}
  }
  return 0
}

function HG-Androws-Endpoint {
  $p = HG-Androws-Adb-Port
  if ($p -gt 0) { return '127.0.0.1:' + $p }
  return '127.0.0.1:5555'
}

function HG-Get-Targets([string]$Adb, [string]$Base, [string]$Emu = '') {
  $t = New-Object System.Collections.ArrayList
  if (-not $Emu) { $Emu = HG-Androws-Endpoint }
  if (Get-Process -Name 'Androws' -ErrorAction SilentlyContinue) { [void]$t.Add($Emu) }
  $devfile = Join-Path $Base 'devices.txt'
  if (Test-Path -LiteralPath $devfile) {
    foreach ($ln in (Get-Content -LiteralPath $devfile -ErrorAction SilentlyContinue)) {
      $x = ($ln -replace '#.*$', '').Trim()
      if ($x -match '^[0-9A-Za-z_.\-]+:\d+$') { [void]$t.Add($x) }
    }
  }
  $mdns = (HG-Run-Adb $Adb mdns services) -join "`n"
  if ($mdns) {
    foreach ($m in [regex]::Matches($mdns, '_adb-(?:tls-)?connect\._tcp\s+(\S+:\d+)')) {
      [void]$t.Add($m.Groups[1].Value)
    }
  }
  return @($t | Select-Object -Unique)
}

function HG-Read-Saved([string]$SelFile) {
  $r = New-Object System.Collections.ArrayList
  if (Test-Path -LiteralPath $SelFile) {
    foreach ($ln in (Get-Content -LiteralPath $SelFile -ErrorAction SilentlyContinue)) {
      $t = ($ln -replace '#.*$', '').Trim()
      if ($t) { [void]$r.Add($t) }
    }
  }
  return @($r | Select-Object -Unique)
}

function HG-Write-Saved([string]$SelFile, $Serials) {
  $list = @($Serials | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
  $txt = $(if ($list.Count -gt 0) { ($list -join "`r`n") + "`r`n" } else { '' })
  [System.IO.File]::WriteAllText($SelFile, $txt, (New-Object System.Text.UTF8Encoding($false)))
}

function HG-Device-Id {
  param([string]$Adb, [string]$Serial)
  $id = ((HG-Run-Adb $Adb -s $Serial shell getprop ro.serialno) -join '').Trim()
  if (-not $id) { return $Serial }
  return $id
}

function HG-Collapse-Online {
  param([string]$Adb, [string[]]$Online)
  # Native serials (emulator-5554, USB ids) come first, TCP endpoints
  # (127.0.0.1:5555) after; drop later endpoints that share ro.serialno.
  $raw = @($Online | Sort-Object { [bool]($_ -match ':\d+$') })
  $seen = @{}; $keep = New-Object System.Collections.ArrayList; $dropped = @{}
  foreach ($s in $raw) {
    $id = HG-Device-Id $Adb $s
    if ($seen.ContainsKey($id)) { $dropped[$s] = $seen[$id]; continue }
    $seen[$id] = $s
    [void]$keep.Add($s)
  }
  return @{ online = @($keep); dropped = $dropped }
}

function HG-Pair-Device {
  param([string]$Adb, [string]$Addr, [string]$Code)
  $a = ([string]$Addr).Trim(); $c = ([string]$Code).Trim()
  if ($a -eq '' -or $c -eq '') { return @{ ok = $false; reason = 'empty'; message = '' } }
  if ($a -notmatch '^[0-9A-Za-z_.\-]+:\d+$') { return @{ ok = $false; reason = 'addr'; message = '' } }
  if ($c -notmatch '^\d{6}$') { return @{ ok = $false; reason = 'code'; message = '' } }
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'SilentlyContinue'
  try { $raw = (& $Adb pair $a $c 2>&1) -join ' ' } finally { $ErrorActionPreference = $old }
  $out = ($raw -replace '\s+', ' ').Trim()
  if ($out -match 'Successfully paired') { return @{ ok = $true; reason = 'ok'; message = $out } }
  if ($out.Length -gt 160) { $out = $out.Substring(0, 160) }
  return @{ ok = $false; reason = 'adb'; message = $out }
}

function HG-Scan-Devices {
  param([string]$Adb, [string]$Base, [string[]]$Saved, $Labels, [string]$Emu = '')
  if (-not $Emu) { $Emu = HG-Androws-Endpoint }
  # Androws' local adb port can change when 5555 is reserved. Migrate stale
  # loopback endpoints in selected.txt so both the Hub UI and hg_skip follow
  # the current instance instead of keeping a dead 127.0.0.1:5555 selection.
  $migrated = @()
  foreach ($sv in @($Saved)) {
    if ($sv -match '^127\.0\.0\.1:\d+$' -and $sv -ne $Emu) { $migrated += $Emu }
    else { $migrated += $sv }
  }
  $migrated = @($migrated | Select-Object -Unique)
  if (($migrated -join ',') -ne (@($Saved | Select-Object -Unique) -join ',')) {
    try { HG-Write-Saved (Join-Path $Base 'selected.txt') $migrated } catch {}
    $Saved = $migrated
  }
  $items = New-Object System.Collections.ArrayList
  foreach ($s in @($Saved)) {
    [void]$items.Add([pscustomobject]@{
      serial = $s; label = $s; kind = 'unknown'; online = $false
      checked = $true; status = ($s + $Labels.sep + $Labels.offline)
    })
  }
  $text0 = (HG-Run-Adb $Adb devices) -join "`n"
  $online = @(HG-Parse-Online $text0)
  if ($online.Count -eq 0 -and (Get-Process -Name 'Androws' -ErrorAction SilentlyContinue)) {
    # adb server can briefly return empty output while another client is busy.
    Start-Sleep -Milliseconds 200
    $text0 = (HG-Run-Adb $Adb devices) -join "`n"
    $online = @(HG-Parse-Online $text0)
  }
  $connected = $false
  foreach ($t in @(HG-Get-Targets $Adb $Base $Emu)) {
    if ($online -notcontains $t) { HG-Run-Adb $Adb connect $t | Out-Null; $connected = $true }
  }
  if ($connected) {
    Start-Sleep -Milliseconds 300
    $online = @(HG-Parse-Online ((HG-Run-Adb $Adb devices) -join "`n"))
  }
  $col = HG-Collapse-Online $Adb $online
  $online = @($col.online); $dropped = $col.dropped
  $defaultAll = (@($Saved).Count -eq 0)
  $savedSet = @{}
  foreach ($sv in @($Saved)) {
    if ($dropped.ContainsKey($sv)) { $savedSet[$dropped[$sv]] = $true }
    else { $savedSet[$sv] = $true }
  }
  foreach ($s in $online) {
    $existing = $null
    foreach ($it in $items) { if ($it.serial -eq $s) { $existing = $it; break } }
    if ($s -eq $Emu -or $s -match '^emulator-') {
      $label = [string]$Labels.emulator; $kind = 'pc'
      $st = $s + $Labels.sep + $Labels.online
    } else {
      $model = ((HG-Run-Adb $Adb -s $s shell getprop ro.product.model) -join '').Trim()
      $label = $(if ($model) { ($model -replace '\s+', '_') } else { $s })
      $kind = $(if ($s -match ':\d+$') { 'tablet' } else { 'phone' })
      $st = $s + $Labels.sep + $(if ($s -match ':\d+$') { $Labels.wireless } else { $Labels.usb })
    }
    $checkedNow = [bool]($defaultAll -or $savedSet[$s])
    if ($null -eq $existing) {
      [void]$items.Add([pscustomobject]@{
        serial = $s; label = $label; kind = $kind; online = $true
        checked = $checkedNow; status = $st
      })
    } else {
      $existing.label = $label; $existing.kind = $kind
      $existing.online = $true; $existing.status = $st
      if ($checkedNow) { $existing.checked = $true }
    }
  }
  $final = New-Object System.Collections.ArrayList
  foreach ($it in $items) {
    if ($online -notcontains $it.serial) {
      if ($dropped.ContainsKey($it.serial)) { continue }
      $it.online = $false
      $it.status = $it.serial + $Labels.sep + $Labels.offline
    }
    [void]$final.Add($it)
  }
  return @($final | Sort-Object { -[int][bool]$_.online }, { $_.label })
}

# Android 11+ wireless debugging picks a random high TCP port for the connect
# listener (different from the pairing port). adb normally learns it via mDNS
# _adb-tls-connect._tcp, but some adb builds report "mdns daemon unavailable"
# and some networks block multicast, so after a successful pair we probe the
# device's ephemeral TCP range directly to locate the listener.
function HG-Find-Connect-Port {
  param([string]$Ip, [int]$Start = 30000, [int]$Stop = 61000, [int]$Batch = 1500, [int]$WaitMs = 120)
  $found = New-Object System.Collections.ArrayList
  for ($p = $Start; $p -le $Stop; $p += $Batch) {
    $end = [Math]::Min($p + $Batch - 1, $Stop)
    $socks = New-Object System.Collections.ArrayList
    for ($q = $p; $q -le $end; $q++) {
      $s = New-Object System.Net.Sockets.Socket([System.Net.Sockets.AddressFamily]::InterNetwork, [System.Net.Sockets.SocketType]::Stream, [System.Net.Sockets.ProtocolType]::Tcp)
      $s.Blocking = $false
      try { [void]$s.BeginConnect($Ip, $q, $null, $null) } catch {}
      [void]$socks.Add($s)
    }
    Start-Sleep -Milliseconds $WaitMs
    $w = [System.Collections.ArrayList]$socks.Clone()
    $e = [System.Collections.ArrayList]$socks.Clone()
    try { [void][System.Net.Sockets.Socket]::Select($null, $w, $e, 150000) } catch {}
    foreach ($s in $w) {
      try { if ($s.Connected) { [void]$found.Add([int]$s.RemoteEndPoint.Port) } } catch {}
    }
    foreach ($s in $socks) { try { $s.Close() } catch {} }
  }
  return @($found | Sort-Object -Unique)
}

function HG-Connect-Endpoint {
  param([string]$Adb, [string]$Endpoint)
  $out = (HG-Run-Adb $Adb connect $Endpoint) -join ' '
  if ($out -notmatch 'connected to|already connected') { return $false }
  Start-Sleep -Milliseconds 300
  $online = @(HG-Parse-Online ((HG-Run-Adb $Adb devices) -join "`n"))
  return ($online -contains $Endpoint)
}

function HG-Save-Endpoint {
  param([string]$Base, [string]$Endpoint)
  $file = Join-Path $Base 'devices.txt'
  $hostPart = ($Endpoint -replace ':\d+$', '')
  $lines = New-Object System.Collections.ArrayList
  if (Test-Path -LiteralPath $file) {
    foreach ($ln in @(Get-Content -LiteralPath $file -ErrorAction SilentlyContinue)) {
      $x = ([string]$ln).Trim()
      if ($x -and $x -notmatch '^#' -and $x -match '^([0-9A-Za-z_.\-]+):\d+$' -and $Matches[1] -eq $hostPart) { continue }
      [void]$lines.Add([string]$ln)
    }
  }
  if ($lines.Count -gt 0 -and ([string]$lines[$lines.Count - 1]).Trim() -ne '') { [void]$lines.Add('') }
  [void]$lines.Add($Endpoint)
  [System.IO.File]::WriteAllLines($file, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
}
