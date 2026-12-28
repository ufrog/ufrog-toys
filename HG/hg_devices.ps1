# HG/hg_devices.ps1 - device discovery and selection persistence
# Dot-sourced by Hub\hub_tray.ps1 (and usable standalone). Pure ASCII + CRLF.
# All display strings are supplied by the caller via $Labels (hub_ui.json).
# No UI code here; only adb queries, target discovery and selected.txt I/O.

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

function HG-Parse-Online([string]$text) {
  $r = New-Object System.Collections.ArrayList
  foreach ($ln in ($text -split "`r?`n")) {
    if ($ln -match '^\s*(\S+)\s+device\b') { [void]$r.Add($Matches[1]) }
  }
  return @($r)
}

function HG-Get-Targets([string]$Adb, [string]$Base, [string]$Emu) {
  $t = New-Object System.Collections.ArrayList
  if (Get-Process -Name 'Androws' -ErrorAction SilentlyContinue) { [void]$t.Add($Emu) }
  $devfile = Join-Path $Base 'devices.txt'
  if (Test-Path -LiteralPath $devfile) {
    foreach ($ln in (Get-Content -LiteralPath $devfile -ErrorAction SilentlyContinue)) {
      $x = ($ln -replace '#.*$', '').Trim()
      if ($x -match '^[0-9A-Za-z_.\-]+:\d+$') { [void]$t.Add($x) }
    }
  }
  $mdns = (& $Adb mdns services 2>$null) -join "`n"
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

function HG-Scan-Devices {
  param([string]$Adb, [string]$Base, [string[]]$Saved, $Labels, [string]$Emu = '127.0.0.1:5555')
  $items = New-Object System.Collections.ArrayList
  foreach ($s in @($Saved)) {
    [void]$items.Add([pscustomobject]@{
      serial = $s; label = $s; kind = 'unknown'; online = $false
      checked = $true; status = ($s + $Labels.sep + $Labels.offline)
    })
  }
  $text0 = (& $Adb devices 2>$null) -join "`n"
  $online = @(HG-Parse-Online $text0)
  foreach ($t in @(HG-Get-Targets $Adb $Base $Emu)) {
    if ($online -notcontains $t) { & $Adb connect $t 2>$null | Out-Null }
  }
  Start-Sleep -Milliseconds 300
  $online = @(HG-Parse-Online ((& $Adb devices 2>$null) -join "`n"))
  $defaultAll = (@($Saved).Count -eq 0)
  foreach ($s in $online) {
    $existing = $null
    foreach ($it in $items) { if ($it.serial -eq $s) { $existing = $it; break } }
    if ($s -eq $Emu -or $s -match '^emulator-') {
      $label = [string]$Labels.emulator; $kind = 'pc'
      $st = $s + $Labels.sep + $Labels.online
    } else {
      $model = ((& $Adb -s $s shell getprop ro.product.model 2>$null) -join '').Trim()
      $label = $(if ($model) { ($model -replace '\s+', '_') } else { $s })
      $kind = $(if ($s -match ':\d+$') { 'tablet' } else { 'phone' })
      $st = $s + $Labels.sep + $(if ($s -match ':\d+$') { $Labels.wireless } else { $Labels.usb })
    }
    if ($null -eq $existing) {
      [void]$items.Add([pscustomobject]@{
        serial = $s; label = $label; kind = $kind; online = $true
        checked = $defaultAll; status = $st
      })
    } else {
      $existing.label = $label; $existing.kind = $kind
      $existing.online = $true; $existing.status = $st
    }
  }
  foreach ($it in $items) {
    if ($online -notcontains $it.serial) {
      $it.online = $false
      $it.status = $it.serial + $Labels.sep + $Labels.offline
    }
  }
  return @($items | Sort-Object { -[int][bool]$_.online }, { $_.label })
}
