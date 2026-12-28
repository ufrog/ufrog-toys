# Device multi-select dialog for HongGuo ad skipper (PowerShell 5.1 + WinForms)
# Pure ASCII + CRLF. All Chinese labels come from hg_ui.json (UTF-8).
param([switch]$SelfShot)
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

function Get-Devices {
  $text = (& $ADB devices 2>$null) -join "`n"
  $online = @(Parse-Online $text)
  foreach ($t in @(Get-Targets)) {
    if ($online -notcontains $t) { & $ADB connect $t 2>$null | Out-Null }
  }
  Start-Sleep -Milliseconds 400
  return @(Parse-Online ((& $ADB devices 2>$null) -join "`n"))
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

$ADB = Find-Adb
$online = @(Get-Devices)
$saved = @(Read-Saved)

$form = New-Object System.Windows.Forms.Form
$form.Text = $UI.title
$form.StartPosition = 'CenterScreen'
$form.Size = Sz 460 420
$form.MinimumSize = Sz 400 340
$form.BackColor = Col 247 248 252
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None

$hint = New-Object System.Windows.Forms.Label
$hint.Text = $UI.hint
$hint.Dock = 'Top'
$hint.Height = Px 64
$hint.Padding = Pad 16 12 16 4
$hint.ForeColor = Col 95 99 104

$note = New-Object System.Windows.Forms.Label
$note.Text = $UI.savedNote
$note.Dock = 'Top'
$note.Height = Px 22
$note.Padding = Pad 16 0 16 6
$note.ForeColor = Col 138 143 150

$list = New-Object System.Windows.Forms.CheckedListBox
$list.Dock = 'Fill'
$list.CheckOnClick = $true
$list.IntegralHeight = $false
$list.BorderStyle = 'FixedSingle'
$list.BackColor = Col 255 255 255
$list.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
$wrap = New-Object System.Windows.Forms.Panel
$wrap.Dock = 'Fill'
$wrap.Padding = Pad 16 0 16 0
$wrap.Controls.Add($list)

function New-Btn([string]$cap, [int]$w, [bool]$primary) {
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $cap; $b.Size = Sz $w (Px 32)
  $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
  $b.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
  if ($primary) {
    $b.BackColor = Col 26 115 232; $b.ForeColor = Col 255 255 255
  } else {
    $b.BackColor = Col 255 255 255; $b.ForeColor = Col 60 64 67
    $b.FlatAppearance.BorderColor = Col 218 220 224; $b.FlatAppearance.BorderSize = 1
  }
  return $b
}

$foot = New-Object System.Windows.Forms.Panel
$foot.Dock = 'Bottom'
$foot.Height = Px 56
$btnClear = New-Btn $UI.clearAll (Px 76) $false
$btnAll = New-Btn $UI.selectAll (Px 76) $false
$btnCancel = New-Btn $UI.cancel (Px 76) $false
$btnSave = New-Btn $UI.save (Px 76) $true
$foot.Controls.AddRange(@($btnClear, $btnAll, $btnCancel, $btnSave))
# Dock order is reverse of Controls order: Fill first, then Bottom, then Top labels.
$form.Controls.AddRange(@($wrap, $foot, $note, $hint))

function Layout-Buttons {
  $r = $foot.ClientSize.Width - (Px 16)
  $btnSave.Location = Pt ($r - $btnSave.Width) (Px 10)
  $btnCancel.Location = Pt ($btnSave.Left - (Px 8) - $btnCancel.Width) (Px 10)
  $btnAll.Location = Pt (Px 16) (Px 10)
  $btnClear.Location = Pt ($btnAll.Right + (Px 8)) (Px 10)
}
$foot.Add_Resize({ Layout-Buttons })
Layout-Buttons

$script:serials = @()
$defaultAll = ($saved.Count -eq 0)
foreach ($s in $online) {
  $label = $s
  if ($s -eq $EMU -or $s -match '^emulator-') {
    $label = $UI.emulator + ' (' + $s + ')'
  } else {
    $m = ((& $ADB -s $s shell getprop ro.product.model 2>$null) -join '').Trim()
    if ($m) { $label = ($m -replace '\s+', '_') + ' (' + $s + ')' }
  }
  [void]$list.Items.Add($label)
  $script:serials += $s
  $list.SetItemChecked($list.Items.Count - 1, ($defaultAll -or ($saved -contains $s)))
}
# Keep previously selected but currently offline devices so a reconnect keeps
# their checkbox instead of silently dropping them from the selection.
foreach ($s in $saved) {
  if ($online -notcontains $s) {
    [void]$list.Items.Add($s + ' [' + $UI.offline + ']')
    $script:serials += $s
    $list.SetItemChecked($list.Items.Count - 1, $true)
  }
}
if ($list.Items.Count -eq 0) {
  [void]$list.Items.Add($UI.noDevices)
  $script:serials += ''
  $list.SetItemChecked(0, $false)
  $btnSave.Enabled = $false
}

$btnAll.Add_Click({
  for ($i = 0; $i -lt $list.Items.Count; $i++) { $list.SetItemChecked($i, $true) }
})
$btnClear.Add_Click({
  for ($i = 0; $i -lt $list.Items.Count; $i++) { $list.SetItemChecked($i, $false) }
})
$btnCancel.Add_Click({ $form.Close() })
$btnSave.Add_Click({
  $checked = @()
  for ($i = 0; $i -lt $list.Items.Count; $i++) {
    if ($list.GetItemChecked($i) -and $script:serials[$i]) { $checked += $script:serials[$i] }
  }
  # Every listed device checked -> restore "all devices" (empty selection file).
  if ($list.Items.Count -gt 0 -and $checked.Count -eq $list.Items.Count -and $script:serials -notcontains '') { $checked = @() }
  try {
    [System.IO.File]::WriteAllText($SELFILE, (($checked -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
  } catch {
    [System.Windows.Forms.MessageBox]::Show($_.Exception.Message)
    return
  }
  $form.Close()
})

if ($SelfShot) {
  $form.Show(); $form.Update()
  Start-Sleep -Milliseconds 300
  $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
  $bmp.Save((Join-Path $env:TEMP 'hg_select_self.png'), [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  $form.Close()
  exit
}
[void][System.Windows.Forms.Application]::Run($form)
