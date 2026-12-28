# Device multi-select window for HongGuo ad skipper (PowerShell 5.1 + WinForms)
# Pure ASCII + CRLF. All Chinese labels come from hg_ui.json (UTF-8).
# Interaction: explicit "Search devices" -> filter / multi-select cards -> save.
param([switch]$SelfShot, [switch]$Demo, [int]$ShotHoldMs = 500)
$ErrorActionPreference = 'Stop'

if (-not ('HgSelDpi' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class HgSelDpi {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern uint GetDpiForSystem();
}
'@
}
[void][HgSelDpi]::SetProcessDPIAware()
$scale = 1.0
try { $scale = [Math]::Max(1.0, [HgSelDpi]::GetDpiForSystem() / 96.0) } catch {}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

$BASE = $PSScriptRoot
$UI = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $BASE 'hg_ui.json') | ConvertFrom-Json
$DEVFILE = Join-Path $BASE 'devices.txt'
$SELFILE = Join-Path $BASE 'selected.txt'
$EMU = '127.0.0.1:5555'

function Px([int]$v) { return [int][Math]::Round($v * $scale) }
function Pt([int]$x, [int]$y) { return (New-Object System.Drawing.Point($x, $y)) }
function Sz([int]$w, [int]$h) { return (New-Object System.Drawing.Size($w, $h)) }
function Pad([int]$l, [int]$t, [int]$r, [int]$b) { return (New-Object System.Windows.Forms.Padding($l, $t, $r, $b)) }
function Col([int]$r, [int]$g, [int]$b) { return [System.Drawing.Color]::FromArgb($r, $g, $b) }
function Set-Round($c, [int]$r) {
  $d = [Math]::Min($c.Width, $c.Height)
  if ($r * 2 -gt $d) { $r = [int][Math]::Floor($d / 2) }
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  $p.AddArc(0, 0, $r * 2, $r * 2, 180, 90)
  $p.AddArc($c.Width - $r * 2, 0, $r * 2, $r * 2, 270, 90)
  $p.AddArc($c.Width - $r * 2, $c.Height - $r * 2, $r * 2, $r * 2, 0, 90)
  $p.AddArc(0, $c.Height - $r * 2, $r * 2, $r * 2, 90, 90)
  $p.CloseFigure()
  $c.Region = New-Object System.Drawing.Region($p)
}

$blue = Col 26 115 232
$white = Col 255 255 255
$bg = Col 247 248 252
$line = Col 229 231 235
$selLine = Col 182 212 250
$selBg = Col 245 249 255
$text = Col 32 33 36
$body = Col 60 64 67
$sub = Col 95 99 104
$off = Col 154 160 166
$ok = Col 30 142 62
$disBg = Col 241 243 244
$tagBg = Col 238 242 249
$borderBtn = Col 218 220 224

$fTitle = New-Object System.Drawing.Font('Microsoft YaHei UI', 13, [System.Drawing.FontStyle]::Bold)
$fSub = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$fName = New-Object System.Drawing.Font('Microsoft YaHei UI', 10.5, [System.Drawing.FontStyle]::Bold)
$fSer = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$fBtn = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
$fBody = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$fHint = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)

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

function Get-Targets {
  $t = @()
  if (Get-Process -Name 'Androws' -ErrorAction SilentlyContinue) { $t += $EMU }
  if (Test-Path -LiteralPath $DEVFILE) {
    foreach ($ln in (Get-Content -LiteralPath $DEVFILE -ErrorAction SilentlyContinue)) {
      $x = ($ln -replace '#.*$', '').Trim()
      if ($x -match '^[0-9A-Za-z_.\-]+:\d+$') { $t += $x }
    }
  }
  $mdns = (& $ADB mdns services 2>$null) -join "`n"
  if ($mdns) {
    foreach ($m in [regex]::Matches($mdns, '_adb-(?:tls-)?connect\._tcp\s+(\S+:\d+)')) { $t += $m.Groups[1].Value }
  }
  return @($t | Select-Object -Unique)
}

function Parse-Online($text) {
  $r = @()
  foreach ($ln in ($text -split "`r?`n")) {
    if ($ln -match '^\s*(\S+)\s+device\b') { $r += $Matches[1] }
  }
  return @($r)
}

function Read-Saved {
  $r = @()
  if (Test-Path -LiteralPath $SELFILE) {
    foreach ($ln in (Get-Content -LiteralPath $SELFILE -ErrorAction SilentlyContinue)) {
      $t = ($ln -replace '#.*$', '').Trim()
      if ($t) { $r += $t }
    }
  }
  return @($r | Select-Object -Unique)
}

function New-ItemObj($serial, $label, $kind, $online, $checked) {
  return [pscustomobject]@{
    serial = $serial
    label = $label
    kind = $kind
    online = $online
    checked = $checked
    status = ''
  }
}

$ADB = Find-Adb
$saved = @(Read-Saved)
$script:items = New-Object System.Collections.ArrayList
foreach ($s in $saved) { [void]$script:items.Add((New-ItemObj $s $s 'unknown' $false $true)) }

# ---- Window shell (explicit layout, avoids Dock ordering surprises) ----
$form = New-Object System.Windows.Forms.Form
$form.Text = $UI.title
$form.StartPosition = 'CenterScreen'
$form.Size = Sz 480 560
$form.MinimumSize = Sz 440 480
$form.BackColor = $bg
$form.Font = $fBody
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None

$header = New-Object System.Windows.Forms.Panel
$header.BackColor = $white
$titleLbl = New-Object System.Windows.Forms.Label
$titleLbl.Text = $UI.title; $titleLbl.Font = $fTitle; $titleLbl.ForeColor = $text
$titleLbl.Location = (Pt (Px 16) (Px 12)); $titleLbl.AutoSize = $true
$subLbl = New-Object System.Windows.Forms.Label
$subLbl.Text = $UI.subtitle; $subLbl.Font = $fSub; $subLbl.ForeColor = $sub
$subLbl.Location = (Pt (Px 16) (Px 40)); $subLbl.AutoSize = $true
$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text = 'X'; $btnClose.Size = Sz (Px 28) (Px 28)
$btnClose.FlatStyle = 'Flat'; $btnClose.FlatAppearance.BorderSize = 0
$btnClose.BackColor = $disBg; $btnClose.ForeColor = $sub
$btnClose.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold)
$btnClose.Cursor = [System.Windows.Forms.Cursors]::Hand
Set-Round $btnClose (Px 7)
$btnClose.Add_Click({ param($s, $e) $form.Close() })
$header.Controls.AddRange(@($titleLbl, $subLbl, $btnClose))

$div1 = New-Object System.Windows.Forms.Panel
$div1.BackColor = $line

$searchZone = New-Object System.Windows.Forms.Panel
$searchZone.BackColor = $white
$txtSearch = New-Object System.Windows.Forms.TextBox
$txtSearch.AutoSize = $false
$txtSearch.BorderStyle = 'FixedSingle'; $txtSearch.BackColor = $bg
$txtSearch.ForeColor = $off; $txtSearch.Font = $fBody
$txtSearch.Text = $UI.hintSearch
$txtSearch.Add_Enter({ param($s, $e) if ($s.Text -eq $UI.hintSearch) { $s.Text = ''; $s.ForeColor = $text } })
$txtSearch.Add_Leave({ param($s, $e) if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Text = $UI.hintSearch; $s.ForeColor = $off } })
$btnScan = New-Object System.Windows.Forms.Button
$btnScan.Text = $UI.scan; $btnScan.FlatStyle = 'Flat'; $btnScan.FlatAppearance.BorderSize = 0
$btnScan.BackColor = $blue; $btnScan.ForeColor = $white; $btnScan.Font = $fBtn
$btnScan.Cursor = [System.Windows.Forms.Cursors]::Hand
Set-Round $btnScan (Px 8)
$searchZone.Controls.AddRange(@($txtSearch, $btnScan))

$statusLbl = New-Object System.Windows.Forms.Label
$statusLbl.Font = $fBody; $statusLbl.ForeColor = $sub; $statusLbl.AutoSize = $true
function New-LinkBtn([string]$cap, [int]$w) {
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $cap; $b.Size = Sz $w (Px 20)
  $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
  $b.BackColor = $bg; $b.ForeColor = $blue
  $b.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold)
  $b.Cursor = [System.Windows.Forms.Cursors]::Hand
  return $b
}
$lnkAll = New-LinkBtn $UI.selectAll (Px 36)
$lnkClear = New-LinkBtn $UI.clearAll (Px 36)
$lnkAll.Add_Click({ param($s, $e) foreach ($it in $script:items) { $it.checked = $true }; Rebuild-List })
$lnkClear.Add_Click({ param($s, $e) foreach ($it in $script:items) { $it.checked = $false }; Rebuild-List })

$listPanel = New-Object System.Windows.Forms.Panel
$listPanel.BackColor = [System.Drawing.Color]::Transparent
$listPanel.AutoScroll = $true

$hintIcon = New-Object System.Windows.Forms.Panel
$hintIcon.Size = Sz (Px 12) (Px 12)
$hintIcon.Add_Paint({
  param($s, $e)
  $g = $e.Graphics
  $p = New-Object System.Drawing.Pen($off, 1.2)
  $g.DrawEllipse($p, 1, 1, 10, 10)
  $g.DrawLine($p, 6, 5.4, 6, 8.4)
  $p.Dispose()
})
$hintLbl = New-Object System.Windows.Forms.Label
$hintLbl.Text = $UI.hint; $hintLbl.Font = $fHint; $hintLbl.ForeColor = $sub; $hintLbl.AutoSize = $true

$div2 = New-Object System.Windows.Forms.Panel
$div2.BackColor = $line

$bar = New-Object System.Windows.Forms.Panel
$bar.BackColor = $white
$selCount = New-Object System.Windows.Forms.Label
$selCount.Font = $fBtn; $selCount.ForeColor = $text; $selCount.AutoSize = $true
$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = $UI.cancel; $btnCancel.Size = Sz (Px 72) (Px 32)
$btnCancel.FlatStyle = 'Flat'; $btnCancel.FlatAppearance.BorderColor = $borderBtn; $btnCancel.FlatAppearance.BorderSize = 1
$btnCancel.BackColor = $white; $btnCancel.ForeColor = $body; $btnCancel.Font = $fBtn
$btnCancel.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnCancel.Add_Click({ param($s, $e) $form.Close() })
$btnSave = New-Object System.Windows.Forms.Button
$btnSave.Size = Sz (Px 128) (Px 32)
$btnSave.FlatStyle = 'Flat'; $btnSave.FlatAppearance.BorderSize = 0
$btnSave.BackColor = $blue; $btnSave.ForeColor = $white; $btnSave.Font = $fBtn
$btnSave.Cursor = [System.Windows.Forms.Cursors]::Hand
Set-Round $btnSave (Px 8)
$bar.Controls.AddRange(@($selCount, $btnCancel, $btnSave))

$form.Controls.AddRange(@($header, $div1, $searchZone, $statusLbl, $lnkAll, $lnkClear, $listPanel, $hintIcon, $hintLbl, $div2, $bar))

function Layout-All {
  $w = $form.ClientSize.Width
  $h = $form.ClientSize.Height
  $header.Location = (Pt 0 0); $header.Size = Sz $w (Px 68)
  $btnClose.Location = (Pt ($w - (Px 44)) (Px 20))
  $div1.Location = (Pt 0 (Px 68)); $div1.Size = Sz $w 1
  $searchZone.Location = (Pt 0 (Px 69)); $searchZone.Size = Sz $w (Px 66)
  $scanW = Px 100
  $txtSearch.Location = (Pt (Px 16) (Px 16))
  $txtSearch.Size = Sz ($w - (Px 132) - $scanW) (Px 34)
  $btnScan.Size = Sz $scanW (Px 34)
  $btnScan.Location = (Pt ($w - (Px 16) - $scanW) (Px 16))
  $statusLbl.Location = (Pt (Px 16) (Px 143))
  $lnkAll.Location = (Pt ($w - (Px 86)) (Px 143))
  $lnkClear.Location = (Pt ($w - (Px 48)) (Px 143))
  $listY = Px 171
  $div2Y = $h - (Px 48)
  $listPanel.Location = (Pt (Px 16) $listY)
  $listPanel.Size = Sz ($w - (Px 32)) ($div2Y - (Px 10) - $listY)
  $hintIcon.Location = (Pt (Px 16) ($div2Y - (Px 21)))
  $hintLbl.Location = (Pt (Px 34) ($div2Y - (Px 23)))
  $div2.Location = (Pt 0 $div2Y); $div2.Size = Sz $w 1
  $barH = $h - $div2Y - 1
  $bar.Location = (Pt 0 ($div2Y + 1)); $bar.Size = Sz $w $barH
  $btnY = [int][Math]::Floor(($barH - $btnSave.Height) / 2)
  $selCount.Location = (Pt (Px 16) ([int][Math]::Floor(($barH - $selCount.Height) / 2)))
  $btnSave.Location = (Pt ($w - (Px 16) - $btnSave.Width) $btnY)
  $btnCancel.Location = (Pt ($btnSave.Left - (Px 8) - $btnCancel.Width) $btnY)
  Rebuild-List
}
$form.Add_Resize({ param($s, $e) try { Layout-All } catch {} })

function Update-Counters {
  $onlineN = @($script:items | Where-Object { $_.online }).Count
  $checkedN = @($script:items | Where-Object { $_.checked }).Count
  $totalN = $script:items.Count
  $statusLbl.Text = $UI.found -f $onlineN, $checkedN
  $selCount.Text = $UI.selected -f $checkedN, $totalN
  $btnSave.Text = $UI.save -f $checkedN
}

function Refresh-Row($card) {
  $t = $card.Tag
  $it = $t.item
  $card.BackColor = $(if ($it.checked) { $selBg } else { $white })
  $card.Invalidate(); $t.cb.Invalidate(); $t.ic.Invalidate()
}

function Find-Card($ctrl) {
  $p = $ctrl.Parent
  while ($null -ne $p) {
    if ($p.Tag -is [hashtable] -and $p.Tag.ContainsKey('item')) { return $p }
    $p = $p.Parent
  }
  return $null
}

function Toggle-Item($it, $card) {
  if ($null -eq $it -or $null -eq $card) { return }
  $it.checked = -not [bool]$it.checked
  Refresh-Row $card
  Update-Counters
}

function Rebuild-List {
  if ($null -eq $listPanel) { return }
  foreach ($c in @($listPanel.Controls)) { try { $c.Dispose() } catch {} }
  $listPanel.Controls.Clear()
  $q = $txtSearch.Text.Trim()
  if ($q -eq $UI.hintSearch) { $q = '' }
  $shown = @($script:items | Where-Object {
    ($q -eq '') -or ($_.label -like ('*' + $q + '*')) -or ($_.serial -like ('*' + $q + '*'))
  })
  if ($shown.Count -eq 0) {
    $msg = New-Object System.Windows.Forms.Label
    $msg.Text = $(if ($script:items.Count -eq 0) { $UI.empty } else { $UI.noMatch })
    $msg.Font = $fHint; $msg.ForeColor = $off
    $msg.Location = (Pt (Px 12) (Px 24))
    $msg.Size = Sz ($listPanel.ClientSize.Width - (Px 24)) (Px 40)
    $listPanel.Controls.Add($msg)
    Update-Counters
    return
  }
  $cardW = $listPanel.ClientSize.Width - (Px 20)
  $y = 0
  foreach ($it in $shown) {
    $card = New-Object System.Windows.Forms.Panel
    $card.Location = (Pt 0 $y); $card.Size = Sz $cardW (Px 74)
    $card.BackColor = $(if ($it.checked) { $selBg } else { $white })
    Set-Round $card (Px 10)
    $card.Add_Paint({
      param($s, $e)
      $c = $(if ($s.Tag.item.checked) { $selLine } else { $line })
      $p = New-Object System.Drawing.Pen($c, 1)
      $e.Graphics.DrawRectangle($p, 0, 0, $s.Width - 1, $s.Height - 1)
      $p.Dispose()
    })
    $cb = New-Object System.Windows.Forms.Panel
    $cb.Location = (Pt (Px 12) (Px 28)); $cb.Size = Sz (Px 18) (Px 18); $cb.Tag = $it
    $cb.Add_Paint({
      param($s, $e)
      $g = $e.Graphics
      $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $on = [bool]$s.Tag.checked
      $br = New-Object System.Drawing.SolidBrush($(if ($on) { $blue } else { $white }))
      $g.FillRectangle($br, 0, 0, $s.Width - 1, $s.Height - 1)
      $br.Dispose()
      $pb = New-Object System.Drawing.Pen($(if ($on) { $blue } else { $borderBtn }), 1)
      $g.DrawRectangle($pb, 0, 0, $s.Width - 1, $s.Height - 1)
      $pb.Dispose()
      if ($on) {
        $wp = New-Object System.Drawing.Pen($white, 2)
        $pts = [System.Drawing.Point[]]@((New-Object System.Drawing.Point(4, 9)), (New-Object System.Drawing.Point(7, 12)), (New-Object System.Drawing.Point(13, 6)))
        $g.DrawLines($wp, $pts)
        $wp.Dispose()
      }
    })
    $ic = New-Object System.Windows.Forms.Panel
    $ic.Location = (Pt (Px 38) (Px 21)); $ic.Size = Sz (Px 32) (Px 32); $ic.Tag = $it
    Set-Round $ic (Px 8)
    $ic.Add_Paint({
      param($s, $e)
      $g = $e.Graphics
      $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $item = $s.Tag
      $br = New-Object System.Drawing.SolidBrush($(if ($item.online) { $tagBg } else { $disBg }))
      $g.FillRectangle($br, 0, 0, 32, 32)
      $br.Dispose()
      $pen = New-Object System.Drawing.Pen($(if ($item.online) { $blue } else { $off }), 1.5)
      if ($item.kind -eq 'pc') {
        $g.DrawRectangle($pen, 7, 8, 18, 13)
        $g.DrawLine($pen, 16, 21, 16, 24)
        $g.DrawLine($pen, 12, 24, 20, 24)
      } elseif ($item.kind -eq 'phone') {
        $g.DrawRectangle($pen, 10, 6, 12, 20)
        $g.DrawLine($pen, 14, 22, 18, 22)
      } else {
        $g.DrawRectangle($pen, 8, 7, 16, 18)
        $g.DrawLine($pen, 14, 22, 18, 22)
      }
      $pen.Dispose()
    })
    $info = New-Object System.Windows.Forms.Panel
    $info.Location = (Pt (Px 80) (Px 16))
    $info.Size = Sz ($cardW - (Px 92)) (Px 42)
    $info.Tag = $it
    $nm = New-Object System.Windows.Forms.Label
    $nm.Text = $it.label; $nm.Font = $fName
    $nm.ForeColor = $(if ($it.online) { $text } else { $sub })
    $nm.Location = (Pt 0 0); $nm.Size = Sz $info.Width (Px 22)
    $nm.Tag = $it
    $sr = New-Object System.Windows.Forms.Label
    $sr.Text = $it.status; $sr.Font = $fSer
    $sr.ForeColor = $(if ($it.online) { $ok } else { $off })
    $sr.Location = (Pt 0 (Px 24)); $sr.Size = Sz $info.Width (Px 18)
    $sr.Tag = $it
    $info.Controls.AddRange(@($nm, $sr))
    $card.Tag = @{ item = $it; cb = $cb; ic = $ic }
    $card.Add_Click({ param($s, $e) Toggle-Item $s.Tag.item $s })
    foreach ($ch in @($cb, $ic, $info, $nm, $sr)) {
      $ch.Add_Click({ param($s, $e) Toggle-Item $s.Tag (Find-Card $s) })
    }
    $card.Controls.AddRange(@($cb, $ic, $info))
    $listPanel.Controls.Add($card)
    $y += Px 84
  }
  Update-Counters
}
$txtSearch.Add_TextChanged({ param($s, $e) Rebuild-List })

function Refresh-Devices {
  $text0 = (& $ADB devices 2>$null) -join "`n"
  $online = @(Parse-Online $text0)
  foreach ($t in @(Get-Targets)) {
    if ($online -notcontains $t) { & $ADB connect $t 2>$null | Out-Null }
  }
  Start-Sleep -Milliseconds 400
  $online = @(Parse-Online ((& $ADB devices 2>$null) -join "`n"))
  $defaultAll = ($saved.Count -eq 0)
  foreach ($s in $online) {
    $existing = $null
    foreach ($it in $script:items) { if ($it.serial -eq $s) { $existing = $it; break } }
    if ($s -eq $EMU -or $s -match '^emulator-') {
      $label = $UI.emulator; $kind = 'pc'; $st = $s + $UI.sep + $UI.online
    } else {
      $model = ((& $ADB -s $s shell getprop ro.product.model 2>$null) -join '').Trim()
      $label = $(if ($model) { ($model -replace '\s+', '_') } else { $s })
      $kind = $(if ($s -match ':\d+$') { 'tablet' } else { 'phone' })
      $st = $s + $UI.sep + $(if ($s -match ':\d+$') { $UI.wireless } else { $UI.usb })
    }
    if ($null -eq $existing) {
      [void]$script:items.Add((New-ItemObj $s $label $kind $true $defaultAll))
    } else {
      $existing.label = $label; $existing.kind = $kind
      $existing.online = $true; $existing.status = $st
    }
  }
  foreach ($it in $script:items) {
    if ($online -notcontains $it.serial) {
      $it.online = $false
      $it.status = $it.serial + $UI.sep + $UI.offline
    }
  }
}
$btnScan.Add_Click({
  param($s, $e)
  $s.Text = $UI.scanning; $s.Enabled = $false; $form.Refresh()
  try { Refresh-Devices } catch {}
  $s.Text = $UI.scan; $s.Enabled = $true
  Rebuild-List
})

$btnSave.Add_Click({
  param($s, $e)
  $checked = @($script:items | Where-Object { $_.checked } | ForEach-Object { $_.serial })
  if ($script:items.Count -gt 0 -and $checked.Count -eq $script:items.Count) { $checked = @() }
  try {
    [System.IO.File]::WriteAllText($SELFILE, (($checked -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
  } catch {
    [System.Windows.Forms.MessageBox]::Show($_.Exception.Message)
    return
  }
  $form.Close()
})

if ($Demo) {
  $a = New-ItemObj '127.0.0.1:5555' $UI.emulator 'pc' $true $true
  $a.status = '127.0.0.1:5555' + $UI.sep + $UI.online
  $b = New-ItemObj '192.168.31.55:37011' 'Redmi_K70' 'tablet' $true $true
  $b.status = '192.168.31.55:37011' + $UI.sep + $UI.wireless
  $c = New-ItemObj 'USB123456' 'iPad_Air' 'phone' $false $false
  $c.status = 'USB123456' + $UI.sep + $UI.offline
  [void]$script:items.Add($a); [void]$script:items.Add($b); [void]$script:items.Add($c)
}
Layout-All
if ($SelfShot) {
  $form.Show(); $form.Update()
  Start-Sleep -Milliseconds $ShotHoldMs
  $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
  $bmp.Save((Join-Path $env:TEMP 'hg_select_self.png'), [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  $form.Close()
  exit
}
[void][System.Windows.Forms.Application]::Run($form)
