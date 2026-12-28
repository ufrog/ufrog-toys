# Device multi-select window for HongGuo ad skipper (PowerShell 5.1 + WinForms)
# Pure ASCII + CRLF. All Chinese labels come from hg_ui.json (UTF-8).
# Interaction: explicit "Search devices" -> filter / multi-select cards -> save.
param([switch]$SelfShot, [switch]$Demo, [int]$ShotHoldMs = 400)
$ErrorActionPreference = 'Stop'

if (-not ('HgSelWin' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class HgSelWin {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern uint GetDpiForSystem();
  [DllImport("user32.dll")] public static extern bool ReleaseCapture();
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
  public static void Drag(IntPtr hWnd) {
    ReleaseCapture();
    SendMessage(hWnd, 0x00A1, new IntPtr(2), IntPtr.Zero);
  }
}
'@
}
[void][HgSelWin]::SetProcessDPIAware()
$scale = 1.0
try { $scale = [Math]::Max(1.0, [HgSelWin]::GetDpiForSystem() / 96.0) } catch {}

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
function RoundPath([int]$w, [int]$h, [int]$r) {
  if ($w -le 0 -or $h -le 0 -or $r -le 0) { return $null }
  if ($r * 2 -gt $w) { $r = [int][Math]::Floor($w / 2) }
  if ($r * 2 -gt $h) { $r = [int][Math]::Floor($h / 2) }
  if ($r -le 0) { return $null }
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = $r * 2
  $p.AddArc(0, 0, $d, $d, 180, 90)
  $p.AddArc($w - $d, 0, $d, $d, 270, 90)
  $p.AddArc($w - $d, $h - $d, $d, $d, 0, 90)
  $p.AddArc(0, $h - $d, $d, $d, 90, 90)
  $p.CloseFigure()
  return $p
}
function Set-Round($c, [int]$r) {
  if ($c.Width -le 0 -or $c.Height -le 0) { return }
  $p = RoundPath $c.Width $c.Height $r
  if ($null -eq $p) { return }
  $old = $c.Region
  $c.Region = New-Object System.Drawing.Region($p)
  $p.Dispose()
  if ($null -ne $old) { $old.Dispose() }
}
function Bind-Round($c, [int]$r) {
  Set-Round $c $r
  $handler = { param($s, $e) Set-Round $s $r }.GetNewClosure()
  $c.Add_Resize($handler)
}
function New-Tbl([int]$cols, [int]$rows) {
  $t = New-Object System.Windows.Forms.TableLayoutPanel
  $t.ColumnCount = $cols; $t.RowCount = $rows
  $t.ColumnStyles.Clear(); $t.RowStyles.Clear()
  $t.GrowStyle = [System.Windows.Forms.TableLayoutPanelGrowStyle]::FixedSize
  $t.AutoSize = $false
  $t.CellBorderStyle = [System.Windows.Forms.TableLayoutPanelCellBorderStyle]::None
  return $t
}
function Add-Col($t, [string]$kind, [int]$val) {
  $sty = $null
  if ($kind -eq 'Percent') {
    $sty = New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent), $val
  } else {
    $sty = New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute), $val
  }
  [void]$t.ColumnStyles.Add($sty)
}
function Add-Row($t, [string]$kind, [int]$val) {
  $sty = $null
  if ($kind -eq 'Percent') {
    $sty = New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent), $val
  } else {
    $sty = New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute), $val
  }
  [void]$t.RowStyles.Add($sty)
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

$fTitle = New-Object System.Drawing.Font('Microsoft YaHei UI', 12, [System.Drawing.FontStyle]::Bold)
$fSub = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
$fName = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)
$fSer = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.5)
$fBtn = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold)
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

# ---- Window shell: borderless, logical 480x560 scaled as a whole ----
$form = New-Object System.Windows.Forms.Form
$form.Text = $UI.title
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$form.Size = Sz (Px 480) (Px 560)
$form.MinimumSize = Sz (Px 440) (Px 480)
$form.BackColor = $bg
$form.Font = $fBody
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None

$root = New-Tbl 1 8
$root.Dock = 'Fill'
Add-Col $root 'Percent' 100
Add-Row $root 'Absolute' (Px 68)
Add-Row $root 'Absolute' 1
Add-Row $root 'Absolute' (Px 66)
Add-Row $root 'Absolute' (Px 42)
Add-Row $root 'Percent' 100
Add-Row $root 'Absolute' (Px 40)
Add-Row $root 'Absolute' 1
Add-Row $root 'Absolute' (Px 64)
$form.Controls.Add($root)

# Row 0: header (fixed height, absolute child positions)
$header = New-Object System.Windows.Forms.Panel
$header.Dock = 'Fill'
$header.BackColor = $white
$titleLbl = New-Object System.Windows.Forms.Label
$titleLbl.Text = $UI.title; $titleLbl.Font = $fTitle; $titleLbl.ForeColor = $text
$titleLbl.AutoSize = $true; $titleLbl.Location = (Pt (Px 16) (Px 12))
$subLbl = New-Object System.Windows.Forms.Label
$subLbl.Text = $UI.subtitle; $subLbl.Font = $fSub; $subLbl.ForeColor = $sub
$subLbl.AutoSize = $true; $subLbl.Location = (Pt (Px 16) (Px 40))
$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Size = Sz (Px 28) (Px 28)
$btnClose.FlatStyle = 'Flat'; $btnClose.FlatAppearance.BorderSize = 0
$btnClose.BackColor = $disBg; $btnClose.ForeColor = $sub
$btnClose.Font = $fBtn
$btnClose.Text = 'X'; $btnClose.Cursor = [System.Windows.Forms.Cursors]::Hand
Bind-Round $btnClose (Px 7)
$btnClose.Add_Click({ param($s, $e) $form.Close() })
$header.Controls.AddRange(@($titleLbl, $subLbl, $btnClose))
$header.Add_Resize({
  param($s, $e) $btnClose.Location = (Pt ($s.ClientSize.Width - (Px 16) - $btnClose.Width) (Px 20))
})
foreach ($h in @($header, $titleLbl, $subLbl)) {
  $h.Add_MouseDown({ param($s, $e) if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { [void][HgSelWin]::Drag($form.Handle) } })
}
$root.Controls.Add($header, 0, 0)

# Row 1: divider
$div1 = New-Object System.Windows.Forms.Panel
$div1.BackColor = $line
$div1.Dock = 'Fill'
$root.Controls.Add($div1, 0, 1)

# Row 2: search zone
$searchTbl = New-Tbl 2 1
$searchTbl.Dock = 'Fill'
$searchTbl.BackColor = $white
$searchTbl.Padding = Pad (Px 16) (Px 16) (Px 16) (Px 16)
Add-Col $searchTbl 'Percent' 100
Add-Col $searchTbl 'Absolute' (Px 100)
Add-Row $searchTbl 'Absolute' (Px 34)
$txtSearch = New-Object System.Windows.Forms.TextBox
$txtSearch.Dock = 'Fill'
$txtSearch.BorderStyle = 'FixedSingle'; $txtSearch.BackColor = $bg
$txtSearch.ForeColor = $off; $txtSearch.Font = $fBody
$txtSearch.Text = $UI.hintSearch
$txtSearch.Add_Enter({ param($s, $e) if ($s.Text -eq $UI.hintSearch) { $s.Text = ''; $s.ForeColor = $text } })
$txtSearch.Add_Leave({ param($s, $e) if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Text = $UI.hintSearch; $s.ForeColor = $off } })
$btnScan = New-Object System.Windows.Forms.Button
$btnScan.Dock = 'Fill'
$btnScan.Text = $UI.scan; $btnScan.FlatStyle = 'Flat'; $btnScan.FlatAppearance.BorderSize = 0
$btnScan.BackColor = $blue; $btnScan.ForeColor = $white; $btnScan.Font = $fBtn
$btnScan.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnScan.Size = Sz (Px 100) (Px 34)
Bind-Round $btnScan (Px 8)
$searchTbl.Controls.Add($txtSearch, 0, 0)
$searchTbl.Controls.Add($btnScan, 1, 0)
$root.Controls.Add($searchTbl, 0, 2)

# Row 3: status + quick ops (fixed height, absolute child positions)
$statusZone = New-Object System.Windows.Forms.Panel
$statusZone.Dock = 'Fill'
$statusZone.BackColor = $bg
$statusLbl = New-Object System.Windows.Forms.Label
$statusLbl.Font = $fBody; $statusLbl.ForeColor = $sub; $statusLbl.AutoSize = $true
$statusLbl.Location = (Pt (Px 16) (Px 14))
function New-LinkBtn([string]$cap) {
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $cap; $b.Size = Sz (Px 48) (Px 24)
  $b.Margin = Pad 0 0 0 0; $b.Padding = Pad 0 0 0 0
  $b.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
  $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
  $b.BackColor = $bg; $b.ForeColor = $blue
  $b.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold)
  $b.Cursor = [System.Windows.Forms.Cursors]::Hand
  return $b
}
$lnkAll = New-LinkBtn $UI.selectAll
$lnkClear = New-LinkBtn $UI.clearAll
$lnkAll.Add_Click({ param($s, $e) foreach ($it in $script:items) { $it.checked = $true }; Rebuild-List })
$lnkClear.Add_Click({ param($s, $e) foreach ($it in $script:items) { $it.checked = $false }; Rebuild-List })
$statusZone.Controls.AddRange(@($statusLbl, $lnkAll, $lnkClear))
$statusZone.Add_Resize({
  param($s, $e)
  $right = $s.ClientSize.Width - (Px 16)
  $lnkClear.Location = (Pt ($right - $lnkClear.Width) (Px 12))
  $lnkAll.Location = (Pt ($lnkClear.Left - (Px 12) - $lnkAll.Width) (Px 12))
})
$root.Controls.Add($statusZone, 0, 3)

# Row 4: scrollable device cards
$listHost = New-Object System.Windows.Forms.Panel
$listHost.Dock = 'Fill'
$listHost.BackColor = $bg
$listHost.Padding = Pad (Px 16) (Px 6) (Px 16) (Px 8)
$flow = New-Object System.Windows.Forms.FlowLayoutPanel
$flow.Dock = 'Fill'
$flow.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
$flow.WrapContents = $false
$flow.AutoScroll = $true
$flow.BackColor = $bg
$flow.HorizontalScroll.Maximum = 0
$listHost.Controls.Add($flow)
$root.Controls.Add($listHost, 0, 4)

# Row 5: bottom hint
$hintZone = New-Object System.Windows.Forms.Panel
$hintZone.Dock = 'Fill'
$hintZone.BackColor = $bg
$hintIcon = New-Object System.Windows.Forms.Panel
$hintIcon.Size = Sz (Px 12) (Px 12)
$hintIcon.Location = (Pt (Px 16) (Px 14))
$hintIcon.Add_Paint({
  param($s, $e)
  $g = $e.Graphics
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $p = New-Object System.Drawing.Pen($off, 1.2)
  $g.DrawEllipse($p, 1, 1, $s.Width - 3, $s.Height - 3)
  $g.DrawLine($p, $s.Width / 2, $s.Height * 0.45, $s.Width / 2, $s.Height * 0.7)
  $g.DrawLine($p, $s.Width / 2, $s.Height * 0.28, $s.Width / 2, $s.Height * 0.32)
  $p.Dispose()
})
$hintLbl = New-Object System.Windows.Forms.Label
$hintLbl.Text = $UI.hint; $hintLbl.Font = $fHint; $hintLbl.ForeColor = $sub
$hintLbl.AutoSize = $true; $hintLbl.Location = (Pt (Px 34) (Px 11))
$hintZone.Controls.AddRange(@($hintIcon, $hintLbl))
$root.Controls.Add($hintZone, 0, 5)

# Row 6: divider
$div2 = New-Object System.Windows.Forms.Panel
$div2.BackColor = $line
$div2.Dock = 'Fill'
$root.Controls.Add($div2, 0, 6)

# Row 7: bottom action bar
$bar = New-Object System.Windows.Forms.Panel
$bar.Dock = 'Fill'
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
Bind-Round $btnSave (Px 8)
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
$bar.Controls.AddRange(@($selCount, $btnCancel, $btnSave))
$root.Controls.Add($bar, 0, 7)

function Layout-Bar {
  $w = $bar.ClientSize.Width
  $h = $bar.ClientSize.Height
  $by = [int][Math]::Floor(($h - $btnSave.Height) / 2)
  $selCount.Location = (Pt (Px 16) ([int][Math]::Floor(($h - $selCount.Height) / 2)))
  $btnSave.Location = (Pt ($w - (Px 16) - $btnSave.Width) $by)
  $btnCancel.Location = (Pt ($btnSave.Left - (Px 8) - $btnCancel.Width) $by)
}
$bar.Add_Resize({ param($s, $e) Layout-Bar })

function Update-Counters {
  $onlineN = @($script:items | Where-Object { $_.online }).Count
  $checkedN = @($script:items | Where-Object { $_.checked }).Count
  $totalN = $script:items.Count
  $statusLbl.Text = $UI.found -f $onlineN, $checkedN
  $selCount.Text = $UI.selected -f $checkedN, $totalN
  $btnSave.Text = $UI.save -f $checkedN
}

function Refresh-Row($card) {
  $it = $card.Tag.item
  $card.BackColor = $(if ($it.checked) { $selBg } else { $white })
  $card.Invalidate(); $card.Tag.cb.Invalidate(); $card.Tag.ic.Invalidate()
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

function Layout-Card($card) {
  $t = $card.Tag
  $cw = $card.Width
  $t.cb.Location = (Pt (Px 12) (Px 28))
  $t.ic.Location = (Pt (Px 38) (Px 21))
  $t.info.Location = (Pt (Px 80) (Px 14))
  $t.info.Size = Sz ($cw - (Px 92)) (Px 46)
  $t.nm.Size = Sz $t.info.Width (Px 22)
  $t.sr.Location = (Pt 0 (Px 24))
  $t.sr.Size = Sz $t.info.Width (Px 18)
}

function Rebuild-List {
  if ($null -eq $flow) { return }
  foreach ($c in @($flow.Controls)) { try { $c.Dispose() } catch {} }
  $flow.Controls.Clear()
  $q = $txtSearch.Text.Trim()
  if ($q -eq $UI.hintSearch) { $q = '' }
  $shown = @($script:items | Where-Object {
    ($q -eq '') -or ($_.label -like ('*' + $q + '*')) -or ($_.serial -like ('*' + $q + '*'))
  })
  if ($shown.Count -eq 0) {
    $msg = New-Object System.Windows.Forms.Label
    $msg.Text = $(if ($script:items.Count -eq 0) { $UI.empty } else { $UI.noMatch })
    $msg.Font = $fHint; $msg.ForeColor = $off
    $msg.AutoSize = $true
    $msg.Margin = Pad (Px 4) (Px 28) 0 0
    $flow.Controls.Add($msg)
    Update-Counters
    return
  }
  $cardW = $flow.ClientSize.Width - (Px 2)
  if ($cardW -lt (Px 200)) { $cardW = Px 200 }
  foreach ($it in $shown) {
    $card = New-Object System.Windows.Forms.Panel
    $card.Size = Sz $cardW (Px 74)
    $card.Margin = Pad 0 0 0 (Px 10)
    $card.BackColor = $(if ($it.checked) { $selBg } else { $white })
    Bind-Round $card (Px 10)
    $card.Add_Paint({
      param($s, $e)
      $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $p = RoundPath ($s.Width - 1) ($s.Height - 1) (Px 10)
      if ($null -eq $p) { return }
      $pen = New-Object System.Drawing.Pen($(if ($s.Tag.item.checked) { $selLine } else { $line }), 1)
      $e.Graphics.DrawPath($pen, $p)
      $pen.Dispose(); $p.Dispose()
    })
    $cb = New-Object System.Windows.Forms.Panel
    $cb.Size = Sz (Px 18) (Px 18); $cb.Tag = $it
    $cb.Add_Paint({
      param($s, $e)
      $g = $e.Graphics
      $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $on = [bool]$s.Tag.checked
      $p = RoundPath ($s.Width - 1) ($s.Height - 1) (Px 4)
      if ($null -eq $p) { return }
      $br = New-Object System.Drawing.SolidBrush($(if ($on) { $blue } else { $white }))
      $g.FillPath($br, $p)
      $br.Dispose()
      $pen = New-Object System.Drawing.Pen($(if ($on) { $blue } else { $borderBtn }), 1)
      $g.DrawPath($pen, $p)
      $pen.Dispose(); $p.Dispose()
      if ($on) {
        $wp = New-Object System.Drawing.Pen($white, 2)
        $pts = [System.Drawing.Point[]]@(
          (New-Object System.Drawing.Point((Px 4), (Px 9))),
          (New-Object System.Drawing.Point((Px 7), (Px 12))),
          (New-Object System.Drawing.Point((Px 13), (Px 6)))
        )
        $g.DrawLines($wp, $pts)
        $wp.Dispose()
      }
    })
    $ic = New-Object System.Windows.Forms.Panel
    $ic.Size = Sz (Px 32) (Px 32); $ic.Tag = $it
    Bind-Round $ic (Px 8)
    $ic.Add_Paint({
      param($s, $e)
      $g = $e.Graphics
      $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $item = $s.Tag
      $br = New-Object System.Drawing.SolidBrush($(if ($item.online) { $tagBg } else { $disBg }))
      $g.FillRectangle($br, 0, 0, $s.Width, $s.Height)
      $br.Dispose()
      $pen = New-Object System.Drawing.Pen($(if ($item.online) { $blue } else { $off }), 1.5)
      if ($item.kind -eq 'pc') {
        $g.DrawRectangle($pen, (Px 7), (Px 8), (Px 18), (Px 13))
        $g.DrawLine($pen, (Px 16), (Px 21), (Px 16), (Px 24))
        $g.DrawLine($pen, (Px 12), (Px 24), (Px 20), (Px 24))
      } elseif ($item.kind -eq 'phone') {
        $g.DrawRectangle($pen, (Px 10), (Px 6), (Px 12), (Px 20))
        $g.DrawLine($pen, (Px 14), (Px 22), (Px 18), (Px 22))
      } else {
        $g.DrawRectangle($pen, (Px 8), (Px 7), (Px 16), (Px 18))
        $g.DrawLine($pen, (Px 14), (Px 22), (Px 18), (Px 22))
      }
      $pen.Dispose()
    })
    $info = New-Object System.Windows.Forms.Panel
    $info.Tag = $it
    $nm = New-Object System.Windows.Forms.Label
    $nm.Text = $it.label; $nm.Font = $fName
    $nm.ForeColor = $(if ($it.online) { $text } else { $sub })
    $nm.Location = (Pt 0 0); $nm.Tag = $it
    $sr = New-Object System.Windows.Forms.Label
    $sr.Text = $it.status; $sr.Font = $fSer
    $sr.ForeColor = $(if ($it.online) { $ok } else { $off })
    $sr.Tag = $it
    $info.Controls.AddRange(@($nm, $sr))
    $card.Tag = @{ item = $it; cb = $cb; ic = $ic; info = $info; nm = $nm; sr = $sr }
    Layout-Card $card
    $card.Add_Click({ param($s, $e) Toggle-Item $s.Tag.item $s })
    foreach ($ch in @($cb, $ic, $info, $nm, $sr)) {
      $ch.Add_Click({ param($s, $e) Toggle-Item $s.Tag (Find-Card $s) })
    }
    $card.Controls.AddRange(@($cb, $ic, $info))
    $flow.Controls.Add($card)
  }
  Update-Counters
}
$flow.Add_Resize({
  param($s, $e)
  try {
    $cw = $s.ClientSize.Width - (Px 2)
    if ($cw -lt (Px 200)) { $cw = Px 200 }
    foreach ($card in @($s.Controls)) {
      if ($null -ne $card.Tag -and $card.Tag -is [hashtable] -and $card.Tag.ContainsKey('item')) {
        if ($card.Width -ne $cw) { $card.Width = $cw; Layout-Card $card }
      }
    }
  } catch {}
})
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

Layout-Bar
if ($Demo) {
  $a = New-ItemObj '127.0.0.1:5555' $UI.emulator 'pc' $true $true
  $a.status = '127.0.0.1:5555' + $UI.sep + $UI.online
  $b = New-ItemObj '192.168.31.55:37011' 'Redmi_K70' 'tablet' $true $true
  $b.status = '192.168.31.55:37011' + $UI.sep + $UI.wireless
  $c = New-ItemObj 'USB123456' 'iPad_Air' 'phone' $false $false
  $c.status = 'USB123456' + $UI.sep + $UI.offline
  [void]$script:items.Add($a); [void]$script:items.Add($b); [void]$script:items.Add($c)
}
Rebuild-List
$form.Add_Shown({ param($s, $e) Rebuild-List })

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
