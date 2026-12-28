# uFrog Toys - Windows Tray UI (PowerShell 5.1 + WinForms, pure ASCII + CRLF only)
# Layout follows the 480x560 logical spec: header 68, card padding 16.
# Process is DPI-aware; geometry scales with system DPI while font sizes stay in points.
# All containers use explicit sizes + Dock (no AutoSize on Dock-based containers).
param([switch]$TrayOnly, [switch]$SelfShot, [switch]$DemoDevices)
$ErrorActionPreference = 'Stop'

# Must run before WinForms creates any control, otherwise Windows bitmap-scales
# the whole form on high-DPI displays and clips CJK text.
if (-not ('HubDpi' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class HubDpi {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern uint GetDpiForSystem();
  [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);
}
'@
}
[void][HubDpi]::SetProcessDPIAware()
# Give the tray app its own taskbar identity, otherwise Windows shows the host
# powershell.exe icon on the taskbar button instead of our embedded form icon.
try { [void][HubDpi]::SetCurrentProcessExplicitAppUserModelID('Ufrog.Toys') } catch {}
$script:scale = 1.0
try { $script:scale = [Math]::Max(1.0, [HubDpi]::GetDpiForSystem() / 96.0) } catch {
  $lp = (Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name LogPixels -ErrorAction SilentlyContinue).LogPixels
  if ($lp) { $script:scale = [Math]::Max(1.0, [double]$lp / 96.0) }
}

$BASE = $PSScriptRoot
$ROOT = Split-Path -Parent $BASE
$ERRLOG = Join-Path $BASE 'hub_tray.log'
$UIFILE = Join-Path $BASE 'hub_ui.json'

function Log([string]$m) {
  $s = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $m + ' scale=' + $script:scale
  Add-Content -Path $ERRLOG -Value $s -Encoding utf8
}

$script:mutex = New-Object System.Threading.Mutex($false, 'Local\UFrogToysTray')
if (-not $SelfShot) {
  if (-not $script:mutex.WaitOne(0, $false)) { exit 0 }
}

try {
  Add-Type -AssemblyName System.Windows.Forms
  Add-Type -AssemblyName System.Drawing
  [System.Windows.Forms.Application]::EnableVisualStyles()
  [System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

  $UI = Get-Content -Raw -Encoding UTF8 -LiteralPath $UIFILE | ConvertFrom-Json
  $HGDIR = Join-Path $ROOT 'HG'
  $SELFILE = Join-Path $HGDIR 'selected.txt'
  try { . (Join-Path $HGDIR 'hg_devices.ps1') } catch { Log ('load hg_devices failed: ' + $_.Exception.Message) }

  function Px([int]$v) { return [int][Math]::Round($v * $script:scale) }
  function Col([string]$hex) {
    return [System.Drawing.Color]::FromArgb(
      [Convert]::ToInt32($hex.Substring(1, 2), 16),
      [Convert]::ToInt32($hex.Substring(3, 2), 16),
      [Convert]::ToInt32($hex.Substring(5, 2), 16))
  }
  $bg = Col '#F7F8FC'
  $cardBg = Col '#FFFFFF'
  $line = Col '#E5E7EB'
  $lineBtn = Col '#DADCE0'
  $text = Col '#202124'
  $sub = Col '#5F6368'
  $bodyText = Col '#3C4043'
  $ok = Col '#1E8E3E'
  $off = Col '#9AA0A6'
  $accent = Col '#1A73E8'
  $tagBg = Col '#EEF2F9'
  $disBg = Col '#F1F3F4'
  $logBg = Col '#14191F'
  $logFg = Col '#D7DEE8'

  # Font sizes are in points; WinForms scales them with DPI automatically.
  $f10b = New-Object System.Drawing.Font('Microsoft YaHei UI', 13, [System.Drawing.FontStyle]::Bold)
  $f9 = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)
  $f85 = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
  $f11b = New-Object System.Drawing.Font('Microsoft YaHei UI', 11.5, [System.Drawing.FontStyle]::Bold)
  $f95b = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
  $flog = New-Object System.Drawing.Font('Consolas', 9.5)

  function Pt([int]$x, [int]$y) { return (New-Object System.Drawing.Point($x, $y)) }
  function Sz([int]$w, [int]$h) { return (New-Object System.Drawing.Size($w, $h)) }
  function Pad([int]$l, [int]$t, [int]$r, [int]$b) {
    return (New-Object System.Windows.Forms.Padding($l, $t, $r, $b))
  }
  function Round-Path([int]$w, [int]$h, [int]$r) {
    $d = [Math]::Min($w, $h)
    if ($r * 2 -gt $d) { $r = [int][Math]::Floor($d / 2) }
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddArc(0, 0, $r * 2, $r * 2, 180, 90)
    $p.AddArc($w - $r * 2, 0, $r * 2, $r * 2, 270, 90)
    $p.AddArc($w - $r * 2, $h - $r * 2, $r * 2, $r * 2, 0, 90)
    $p.AddArc(0, $h - $r * 2, $r * 2, $r * 2, 90, 90)
    $p.CloseFigure()
    return $p
  }
  function Set-Round($c, [int]$r) {
    if ($c.Width -le 0 -or $c.Height -le 0) { return }
    $p = Round-Path $c.Width $c.Height $r
    $old = $c.Region
    $c.Region = New-Object System.Drawing.Region($p)
    if ($null -ne $old) { $old.Dispose() }
    $p.Dispose()
  }
  function Bind-Round($c, [int]$r) {
    Set-Round $c $r
    $cb = { param($s, $e) Set-Round $s $r }.GetNewClosure()
    $c.Add_Resize($cb)
  }

  # Single button system: same font, height, corner radius, border, padding and
  # cursor everywhere. Only role changes (primary / secondary / disabled).
  $btnRadius = Px 8
  $btnHover = Col '#E9F0FB'
  $btnPress = Col '#DCE7F8'
  $accentHover = Col '#1765C1'
  $accentPress = Col '#1254A3'
  $script:btnBorders = @{}
  function Style-UiButton($b, [string]$role) {
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 0
    $b.Font = $f95b
    $b.Padding = Pad 0 0 0 0
    $b.Margin = Pad 0 0 (Px 8) 0
    $b.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.UseVisualStyleBackColor = $false
    if ($role -eq 'primary') {
      $b.BackColor = $accent; $b.ForeColor = $cardBg
      $bc = $accent
      $b.FlatAppearance.MouseOverBackColor = $accentHover
      $b.FlatAppearance.MouseDownBackColor = $accentPress
    } elseif ($role -eq 'disabled') {
      $b.BackColor = $disBg; $b.ForeColor = $off
      $bc = $lineBtn
      $b.FlatAppearance.MouseOverBackColor = $disBg
      $b.FlatAppearance.MouseDownBackColor = $disBg
    } else {
      $b.BackColor = $cardBg; $b.ForeColor = $bodyText
      $bc = $lineBtn
      $b.FlatAppearance.MouseOverBackColor = $btnHover
      $b.FlatAppearance.MouseDownBackColor = $btnPress
    }
    $script:btnBorders[$b] = $bc
    $b.Invalidate()
  }
  function New-UiButton([string]$caption, [int]$w, [int]$h, [string]$role) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $caption
    $b.Size = Sz (Px $w) (Px $h)
    Style-UiButton $b $role
    Bind-Round $b $btnRadius
    $b.Add_Paint({
      param($s, $e)
      $bc = $script:btnBorders[$s]
      if ($null -eq $bc -or $s.Width -le 1 -or $s.Height -le 1) { return }
      $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $p = Round-Path ($s.Width - 1) ($s.Height - 1) $btnRadius
      $pen = New-Object System.Drawing.Pen($bc, 1)
      $e.Graphics.DrawPath($pen, $p)
      $pen.Dispose(); $p.Dispose()
    })
    return $b
  }

  function Expand-Str([string]$s, [string]$dir) {
    if ($null -eq $s) { return '' }
    return $s.Replace('${dir}', $dir).Replace('${root}', $ROOT)
  }
  function Expand-Arr($a, [string]$dir) {
    $r = @()
    if ($null -eq $a) { return $r }
    foreach ($x in @($a)) { $r += (Expand-Str ([string]$x) $dir) }
    return $r
  }
  function Quote-Arg([string]$a) {
    if ([string]::IsNullOrEmpty($a)) { return '""' }
    if ($a.StartsWith('"') -and $a.EndsWith('"')) { return $a }
    if ($a -match '\s') { return '"' + $a + '"' }
    return $a
  }
  function Arg-Str($arr) {
    $r = @()
    if ($null -eq $arr) { return '' }
    foreach ($x in @($arr)) { $r += (Quote-Arg ([string]$x)) }
    return ($r -join ' ')
  }

  function Discover {
    $list = @()
    foreach ($d in (Get-ChildItem -LiteralPath $ROOT -Directory -Force)) {
      if ($d.Name -eq (Split-Path -Leaf $BASE) -or $d.Name.StartsWith('.')) { continue }
      $file = Join-Path $d.FullName 'feature.json'
      if (-not (Test-Path -LiteralPath $file)) { continue }
      try {
        $c = Get-Content -Raw -Encoding UTF8 -LiteralPath $file | ConvertFrom-Json
        $st = $c.start; $sp = $c.stop
        $scmd = Expand-Str ([string]$st.cmd) $d.FullName
        $ecmd = Expand-Str ([string]$sp.cmd) $d.FullName
        if ([string]::IsNullOrWhiteSpace($scmd)) { $scmd = 'powershell.exe' }
        if ([string]::IsNullOrWhiteSpace($ecmd)) { $ecmd = 'powershell.exe' }
        $list += [pscustomobject]@{
          id = $(if ($c.id) { [string]$c.id } else { $d.Name })
          name = $(if ($c.name) { [string]$c.name } else { $d.Name })
          desc = $(if ($c.desc) { [string]$c.desc } else { '' })
          group = $(if ($c.group) { [string]$c.group } else { $UI.other })
          dir = $d.FullName
          startCmd = $scmd
          startArgs = (Expand-Arr $st.args $d.FullName)
          stopCmd = $ecmd
          stopArgs = (Expand-Arr $sp.args $d.FullName)
          match = $(if ($c.match) { [string]$c.match } else { '' })
          pidFile = $(if ($c.pidFile) { Expand-Str ([string]$c.pidFile) $d.FullName } else { '' })
          log = (Expand-Str ([string]$c.log) $d.FullName)
          elevated = [bool]$c.elevated
          running = $false
          pending = ''
          pendAt = $null
          pid = $null
          ui = $null
        }
      } catch { Log ('bad feature.json ' + $file + ': ' + $_.Exception.Message) }
    }
    return @($list | Sort-Object { $_.name })
  }

  function Update-Status {
    $procs = @()
    try { $procs = @(Get-CimInstance Win32_Process | Select-Object ProcessId, CommandLine) } catch { return }
    foreach ($f in $script:features) {
      $f.running = $false; $f.pid = $null
      if ($f.pidFile) {
        # Elevated workers hide their command line from a normal-integrity Hub,
        # so such features announce themselves via a pid file.
        try {
          if (Test-Path -LiteralPath $f.pidFile) {
            $raw = (Get-Content -LiteralPath $f.pidFile -Raw -ErrorAction SilentlyContinue)
            $n = 0
            if ($raw -and [int]::TryParse($raw.Trim(), [ref]$n) -and $n -gt 0) {
              try { $null = Get-Process -Id $n -ErrorAction Stop; $f.running = $true; $f.pid = $n } catch {}
            }
          }
        } catch {}
        if ($f.running) { continue }
      }
      if (-not $f.match) { continue }
      try {
        $re = New-Object System.Text.RegularExpressions.Regex($f.match)
        foreach ($p in $procs) {
          if ($p.CommandLine -and $re.IsMatch($p.CommandLine)) {
            $f.running = $true; $f.pid = [int]$p.ProcessId; break
          }
        }
      } catch {}
    }
  }

  function Get-Tail([string]$file, [int]$n) {
    if ([string]::IsNullOrWhiteSpace($file) -or -not (Test-Path -LiteralPath $file)) { return $UI.noLog }
    try {
      $lines = @(Get-Content -LiteralPath $file -Encoding UTF8 -Tail $n)
      if ($lines.Count -eq 0) { return $UI.noLog }
      return ($lines -join "`r`n")
    } catch { return $_.Exception.Message }
  }

  function Do-Start($f) {
    try {
      $a = Arg-Str $f.startArgs
      if ($a) { Start-Process -FilePath $f.startCmd -ArgumentList $a -WorkingDirectory $f.dir -WindowStyle Hidden }
      else { Start-Process -FilePath $f.startCmd -WorkingDirectory $f.dir -WindowStyle Hidden }
      Log ('start ' + $f.id)
      if ($f.elevated) { try { $ni.ShowBalloonTip(4000, $UI.title, $UI.uacHint, [System.Windows.Forms.ToolTipIcon]::Info) } catch {} }
    } catch {
      $f.pending = ''; $f.pendAt = $null
      Log ('start failed ' + $f.id + ': ' + $_.Exception.Message)
      [System.Windows.Forms.MessageBox]::Show($UI.errStart + ': ' + $_.Exception.Message)
    }
  }
  function Do-Stop($f) {
    try {
      # Fire-and-forget: the UI stays responsive and polls until the process is gone.
      $a = Arg-Str $f.stopArgs
      if ($a) { Start-Process -FilePath $f.stopCmd -ArgumentList $a -WorkingDirectory $f.dir -WindowStyle Hidden }
      else { Start-Process -FilePath $f.stopCmd -WorkingDirectory $f.dir -WindowStyle Hidden }
      Log ('stop ' + $f.id)
    } catch {
      $f.pending = ''; $f.pendAt = $null
      Log ('stop failed ' + $f.id + ': ' + $_.Exception.Message)
      [System.Windows.Forms.MessageBox]::Show($UI.errStop + ': ' + $_.Exception.Message)
    }
  }
  function Invoke-Toggle($f) {
    if ($f.pending) { return }
    Update-Status
    if ($f.running) {
      $f.pending = 'stop'; $f.pendAt = Get-Date
      Update-Cards
      Do-Stop $f
    } else {
      $f.pending = 'start'; $f.pendAt = Get-Date
      Update-Cards
      Do-Start $f
    }
    if ($script:fast) { try { $script:fast.Start() } catch {} }
  }

  function New-TrayIcon {
    $bmp = New-Object System.Drawing.Bitmap(32, 32)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)
    $blue = New-Object System.Drawing.SolidBrush($accent)
    $white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    $g.FillEllipse($blue, 2, 2, 28, 28)
    $g.FillRectangle($white, 9, 9, 14, 3)
    $g.FillRectangle($white, 9, 15, 14, 3)
    $g.FillRectangle($white, 9, 21, 9, 3)
    $g.Dispose(); $blue.Dispose(); $white.Dispose()
    $script:bmpRef = $bmp
    $script:iconRef = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
    return $script:iconRef
  }
  $iconPath = Join-Path $BASE 'hub.ico'
  function Get-AppIcon {
    if (Test-Path -LiteralPath $iconPath) {
      try { return (New-Object System.Drawing.Icon($iconPath)) } catch {}
    }
    return (New-TrayIcon)
  }

  # ---- Window shell ----
  $form = New-Object System.Windows.Forms.Form
  $form.Text = $UI.title
  $form.Icon = Get-AppIcon
  $form.ShowIcon = $true
  $form.Width = (Px 480); $form.Height = (Px 700)
  $form.MinimumSize = Sz (Px 440) (Px 560)
  $form.StartPosition = 'CenterScreen'
  $form.BackColor = $bg
  $form.Font = $f9
  $form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
  $form.ShowInTaskbar = $true

  $header = New-Object System.Windows.Forms.Panel
  $header.BackColor = $cardBg

  $logo = New-Object System.Windows.Forms.Panel
  $logo.Size = Sz (Px 32) (Px 32); $logo.Location = (Pt (Px 18) (Px 18))
  $logo.BackColor = $accent
  Set-Round $logo (Px 9)
  foreach ($spec in @(@(8, 9, 16), @(8, 15, 16), @(8, 21, 10))) {
    $bar = New-Object System.Windows.Forms.Panel
    $bar.Size = Sz (Px $spec[2]) (Px 3); $bar.Location = (Pt (Px $spec[0]) (Px $spec[1]))
    $bar.BackColor = $cardBg
    $logo.Controls.Add($bar)
  }

  $titleLbl = New-Object System.Windows.Forms.Label
  $titleLbl.Text = $UI.title; $titleLbl.Font = $f10b; $titleLbl.ForeColor = $text
  $titleLbl.Location = (Pt (Px 60) (Px 14)); $titleLbl.AutoSize = $true

  $subLbl = New-Object System.Windows.Forms.Label
  $subLbl.Text = $UI.subtitle; $subLbl.Font = $f85; $subLbl.ForeColor = $sub
  $subLbl.Location = (Pt (Px 60) (Px 40)); $subLbl.AutoSize = $true

  $btnRefresh = New-UiButton $UI.refresh 58 28 'secondary'

  $chkStartup = New-Object System.Windows.Forms.CheckBox
  $chkStartup.Text = $UI.startup; $chkStartup.AutoSize = $true
  $chkStartup.Font = $f95b; $chkStartup.ForeColor = $bodyText
  $header.Controls.AddRange(@($logo, $titleLbl, $subLbl, $btnRefresh, $chkStartup))
  $form.Controls.Add($header)

  $divider = New-Object System.Windows.Forms.Panel
  $divider.Height = 1; $divider.BackColor = $line
  $form.Controls.Add($divider)

  $body = New-Object System.Windows.Forms.Panel
  $body.BackColor = $bg

  $logLabel = New-Object System.Windows.Forms.Label
  $logLabel.ForeColor = $sub; $logLabel.Font = $f85
  $logBox = New-Object System.Windows.Forms.TextBox
  $logBox.Multiline = $true; $logBox.ReadOnly = $true
  $logBox.BackColor = $logBg; $logBox.ForeColor = $logFg; $logBox.Font = $flog
  $logBox.BorderStyle = 'None'; $logBox.ScrollBars = 'Both'
  $logBox.Padding = Pad (Px 12) (Px 12) (Px 12) (Px 12)

  $body.Controls.AddRange(@($logLabel, $logBox))
  $form.Controls.Add($body)

  # ---- Inline device manager on the first page ----
  $devSelBg = Col '#F5F9FF'
  $devSelLine = Col '#B6D4FA'
  $devOk = Col '#1E8E3E'
  $devOff = Col '#9AA0A6'
  $devTagBg = Col '#EEF2F9'

  $devPanel = New-Object System.Windows.Forms.Panel
  $devPanel.BorderStyle = 'FixedSingle'; $devPanel.BackColor = $cardBg

  $devTitleLbl = New-Object System.Windows.Forms.Label
  $devTitleLbl.Text = $UI.devTitle; $devTitleLbl.Font = $f95b
  $devTitleLbl.ForeColor = $text; $devTitleLbl.AutoSize = $true

  $txtDevSearch = New-Object System.Windows.Forms.TextBox
  $txtDevSearch.AutoSize = $false; $txtDevSearch.BorderStyle = 'FixedSingle'
  $txtDevSearch.BackColor = $bg; $txtDevSearch.ForeColor = $devOff; $txtDevSearch.Font = $f85
  $txtDevSearch.Text = $UI.devHintSearch
  $txtDevSearch.Add_Enter({ param($s, $e) if ($s.Text -eq $UI.devHintSearch) { $s.Text = ''; $s.ForeColor = $text } })
  $txtDevSearch.Add_Leave({
    param($s, $e)
    if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Text = $UI.devHintSearch; $s.ForeColor = $devOff }
  })

  $btnDevScan = New-UiButton $UI.devScan 100 28 'primary'

  $devActiveLbl = New-Object System.Windows.Forms.Label
  $devActiveLbl.Font = $f85; $devActiveLbl.ForeColor = $sub; $devActiveLbl.AutoSize = $true

  $devCountLbl = New-Object System.Windows.Forms.Label
  $devCountLbl.Font = $f85; $devCountLbl.ForeColor = $bodyText
  $devCountLbl.AutoSize = $false; $devCountLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight

  $lnkDevAll = New-UiButton $UI.devAll 52 28 'secondary'
  $lnkDevClear = New-UiButton $UI.devClear 52 28 'secondary'
  $lnkDevAll.Margin = Pad 0 0 (Px 8) 0
  $lnkDevClear.Margin = Pad 0 0 0 0

  $devFlow = New-Object System.Windows.Forms.FlowLayoutPanel
  $devFlow.FlowDirection = [System.Windows.Forms.FlowDirection]::LeftToRight
  $devFlow.WrapContents = $true; $devFlow.AutoScroll = $true
  $devFlow.Padding = Pad 0 0 0 0; $devFlow.BackColor = $cardBg

  $devPanel.Controls.AddRange(@($devTitleLbl, $txtDevSearch, $btnDevScan, $devActiveLbl, $devCountLbl, $lnkDevAll, $lnkDevClear, $devFlow))
  $body.Controls.Add($devPanel)

  $script:devItems = New-Object System.Collections.ArrayList
  $script:devAdb = ''

  function Update-DevCounters {
    $sel = @($script:devItems | Where-Object { $_.checked })
    $n = $script:devItems.Count
    $devCountLbl.Text = $UI.devCount -f $sel.Count, $n
    $active = $UI.devActiveNone
    if ($n -gt 0) {
      if ($sel.Count -eq $n) { $active = $UI.devActiveAll }
      elseif ($sel.Count -gt 0) { $active = (($sel | ForEach-Object { $_.label }) -join [string]$UI.sep) }
    }
    $devActiveLbl.Text = $UI.devActive -f $active
  }

  function Save-DevSelection {
    $sel = @($script:devItems | Where-Object { $_.checked } | ForEach-Object { $_.serial })
    if ($script:devItems.Count -gt 0 -and $sel.Count -eq $script:devItems.Count) { $sel = @() }
    try { HG-Write-Saved $SELFILE $sel } catch { Log ('save selection failed: ' + $_.Exception.Message) }
    Update-DevCounters
  }

  function Find-DevCard($ctrl) {
    $p = $ctrl.Parent
    while ($null -ne $p) {
      if ($p.Tag -is [hashtable] -and $p.Tag.ContainsKey('devItem')) { return $p }
      $p = $p.Parent
    }
    return $null
  }

  function Toggle-DevItem($it, $card) {
    if ($null -eq $it -or $null -eq $card) { return }
    $it.checked = -not [bool]$it.checked
    $card.BackColor = $(if ($it.checked) { $devSelBg } else { $cardBg })
    $card.Invalidate(); $card.Tag.cb.Invalidate(); $card.Tag.ic.Invalidate()
    Save-DevSelection
  }

  function New-DevCard($it, [int]$cardW) {
    $card = New-Object System.Windows.Forms.Panel
    $card.Size = Sz $cardW (Px 58)
    $card.Margin = Pad 0 0 (Px 10) (Px 10)
    $card.BackColor = $(if ($it.checked) { $devSelBg } else { $cardBg })
    $card.Add_Paint({
      param($s, $e)
      $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $pen = New-Object System.Drawing.Pen($(if ($s.Tag.devItem.checked) { $devSelLine } else { $line }), 1)
      $e.Graphics.DrawRectangle($pen, 0, 0, $s.Width - 1, $s.Height - 1)
      $pen.Dispose()
    })
    $cb = New-Object System.Windows.Forms.Panel
    $cb.Size = Sz (Px 18) (Px 18); $cb.Location = (Pt (Px 10) (Px 20)); $cb.Tag = $it
    $cb.Add_Paint({
      param($s, $e)
      $g = $e.Graphics; $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $on = [bool]$s.Tag.checked
      $br = New-Object System.Drawing.SolidBrush($(if ($on) { $accent } else { $cardBg }))
      $g.FillRectangle($br, 0, 0, $s.Width - 1, $s.Height - 1); $br.Dispose()
      $pen = New-Object System.Drawing.Pen($(if ($on) { $accent } else { $lineBtn }), 1)
      $g.DrawRectangle($pen, 0, 0, $s.Width - 1, $s.Height - 1); $pen.Dispose()
      if ($on) {
        $wp = New-Object System.Drawing.Pen($cardBg, 2)
        $pts = [System.Drawing.Point[]]@(
          (New-Object System.Drawing.Point((Px 4), (Px 9))),
          (New-Object System.Drawing.Point((Px 7), (Px 12))),
          (New-Object System.Drawing.Point((Px 13), (Px 6)))
        )
        $g.DrawLines($wp, $pts); $wp.Dispose()
      }
    })
    $ic = New-Object System.Windows.Forms.Panel
    $ic.Size = Sz (Px 28) (Px 28); $ic.Location = (Pt (Px 34) (Px 15)); $ic.Tag = $it
    $ic.Add_Paint({
      param($s, $e)
      $g = $e.Graphics; $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $item = $s.Tag
      $br = New-Object System.Drawing.SolidBrush($(if ($item.online) { $devTagBg } else { $disBg }))
      $g.FillRectangle($br, 0, 0, $s.Width, $s.Height); $br.Dispose()
      $pen = New-Object System.Drawing.Pen($(if ($item.online) { $accent } else { $devOff }), 1.4)
      if ($item.kind -eq 'pc') {
        $g.DrawRectangle($pen, (Px 6), (Px 7), (Px 16), (Px 12))
        $g.DrawLine($pen, (Px 14), (Px 19), (Px 14), (Px 22))
        $g.DrawLine($pen, (Px 10), (Px 22), (Px 18), (Px 22))
      } elseif ($item.kind -eq 'phone') {
        $g.DrawRectangle($pen, (Px 9), (Px 5), (Px 10), (Px 18))
        $g.DrawLine($pen, (Px 12), (Px 20), (Px 16), (Px 20))
      } else {
        $g.DrawRectangle($pen, (Px 7), (Px 6), (Px 14), (Px 16))
        $g.DrawLine($pen, (Px 12), (Px 20), (Px 16), (Px 20))
      }
      $pen.Dispose()
    })
    $info = New-Object System.Windows.Forms.Panel
    $info.Location = (Pt (Px 70) (Px 8)); $info.Size = Sz ($cardW - (Px 80)) (Px 42); $info.Tag = $it
    $nm = New-Object System.Windows.Forms.Label
    $nm.Text = $it.label; $nm.Font = $f95b
    $nm.ForeColor = $(if ($it.online) { $text } else { $sub })
    $nm.Location = (Pt 0 0); $nm.Size = Sz $info.Width (Px 20); $nm.Tag = $it
    $sr = New-Object System.Windows.Forms.Label
    $sr.Text = $it.status; $sr.Font = $f85; $sr.AutoEllipsis = $true
    $sr.ForeColor = $(if ($it.online) { $devOk } else { $devOff })
    $sr.Location = (Pt 0 (Px 22)); $sr.Size = Sz $info.Width (Px 18); $sr.Tag = $it
    $info.Controls.AddRange(@($nm, $sr))
    $card.Tag = @{ devItem = $it; cb = $cb; ic = $ic }
    $card.Controls.AddRange(@($cb, $ic, $info))
    $card.Add_Click({ param($s, $e) Toggle-DevItem $s.Tag.devItem $s })
    foreach ($ch in @($cb, $ic, $info, $nm, $sr)) {
      $ch.Add_Click({ param($s, $e) Toggle-DevItem $s.Tag (Find-DevCard $s) })
    }
    return $card
  }

  function Rebuild-DevList {
    foreach ($c in @($devFlow.Controls)) { try { $c.Dispose() } catch {} }
    $devFlow.Controls.Clear()
    $q = $txtDevSearch.Text.Trim()
    if ($q -eq $UI.devHintSearch) { $q = '' }
    $shown = @($script:devItems | Where-Object {
      ($q -eq '') -or ($_.label -like ('*' + $q + '*')) -or ($_.serial -like ('*' + $q + '*'))
    })
    if ($shown.Count -eq 0) {
      $msg = New-Object System.Windows.Forms.Label
      $msg.Text = $(if ($script:devItems.Count -eq 0) { $UI.devEmpty } else { $UI.devNoMatch })
      $msg.Font = $f85; $msg.ForeColor = $devOff; $msg.AutoSize = $true
      $msg.Margin = Pad (Px 4) (Px 28) 0 0
      $devFlow.Controls.Add($msg)
      Update-DevCounters
      return
    }
    $cardW = Px 268
    foreach ($it in $shown) { $devFlow.Controls.Add((New-DevCard $it $cardW)) }
    Update-DevCounters
  }

  function Refresh-Devices {
    if (-not (Get-Command HG-Scan-Devices -ErrorAction SilentlyContinue)) { return }
    if (-not $script:devAdb) { $script:devAdb = HG-Find-Adb }
    $saved = @(HG-Read-Saved $SELFILE)
    $items = @(HG-Scan-Devices $script:devAdb $HGDIR $saved $UI)
    $script:devItems = New-Object System.Collections.ArrayList
    foreach ($it in $items) { [void]$script:devItems.Add($it) }
    Rebuild-DevList
  }

  $txtDevSearch.Add_TextChanged({ param($s, $e) Rebuild-DevList })
  $btnDevScan.Add_Click({
    param($s, $e)
    $s.Text = $UI.devScanning; $s.Enabled = $false; $form.Refresh()
    try { Refresh-Devices } catch { Log ('scan devices failed: ' + $_.Exception.Message) }
    $s.Text = $UI.devScan; $s.Enabled = $true
    Rebuild-DevList
  })
  $lnkDevAll.Add_Click({
    param($s, $e)
    foreach ($it in $script:devItems) { $it.checked = $true }
    Rebuild-DevList; Save-DevSelection
  })
  $lnkDevClear.Add_Click({
    param($s, $e)
    foreach ($it in $script:devItems) { $it.checked = $false }
    Rebuild-DevList; Save-DevSelection
  })

  function New-ActBtn([string]$caption, [int]$btnW, [bool]$primary, $tagObj) {
    $b = New-UiButton $caption $btnW 28 $(if ($primary) { 'primary' } else { 'secondary' })
    $b.Tag = $tagObj
    return $b
  }

  function Build-Cards {
    foreach ($c in @($script:cardRefs)) {
      try { $body.Controls.Remove($c); $c.Dispose() } catch {}
    }
    $script:cardRefs = @()
    $script:features = @(Discover)
    foreach ($f in $script:features) {
      $card = New-Object System.Windows.Forms.Panel
      $card.Size = Sz (Px 440) (Px 148)
      $card.BorderStyle = 'FixedSingle'; $card.BackColor = $cardBg

      $nameLbl = New-Object System.Windows.Forms.Label
      $nameLbl.Text = $f.name; $nameLbl.Font = $f11b; $nameLbl.ForeColor = $text
      $nameLbl.Location = (Pt (Px 16) (Px 12)); $nameLbl.Size = Sz (Px 280) (Px 24)
      $nameLbl.AutoSize = $false

      $groupLbl = New-Object System.Windows.Forms.Label
      $groupLbl.Text = $f.group; $groupLbl.Font = $f85; $groupLbl.ForeColor = $sub
      $groupLbl.Size = Sz (Px 64) (Px 24); $groupLbl.AutoSize = $false
      $groupLbl.BackColor = $tagBg
      $groupLbl.Padding = Pad (Px 6) (Px 3) (Px 6) (Px 3)
      $groupLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter

      $descLbl = New-Object System.Windows.Forms.Label
      $descLbl.Text = $f.desc; $descLbl.Font = $f9; $descLbl.ForeColor = $sub
      $descLbl.Location = (Pt (Px 16) (Px 42)); $descLbl.Size = Sz (Px 408) (Px 20)
      $descLbl.AutoEllipsis = $true

      $dot = New-Object System.Windows.Forms.Panel
      $dot.Size = Sz (Px 8) (Px 8); $dot.Location = (Pt (Px 16) (Px 75)); $dot.BackColor = $off
      Set-Round $dot (Px 4)
      $badge = New-Object System.Windows.Forms.Label
      $badge.Font = $f9; $badge.AutoSize = $true
      $badge.Location = (Pt (Px 30) (Px 70)); $badge.Text = $UI.stopped; $badge.ForeColor = $off

      $row = New-Object System.Windows.Forms.FlowLayoutPanel
      $row.Location = (Pt (Px 16) (Px 98)); $row.Size = Sz (Px 408) (Px 34)
      $row.WrapContents = $false; $row.AutoScroll = $false; $row.Padding = Pad 0 0 0 (Px 3)
      $bToggle = New-ActBtn $UI.start 96 $true $f
      $bOpen = New-ActBtn $UI.openDir 88 $false $f
      $bLog = New-ActBtn $UI.log 64 $false $f
      $bToggle.Add_Click({
        param($sender, $e)
        Invoke-Toggle $sender.Tag
      })
      $bOpen.Add_Click({
        param($sender, $e)
        $d2 = $sender.Tag.dir
        try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $d2 + '"') }
        catch { try { Invoke-Item -LiteralPath $d2 } catch { Log ('open dir failed: ' + $_.Exception.Message) } }
      })
      $bLog.Add_Click({
        param($sender, $e)
        $script:selected = $sender.Tag
        Update-Log
        $lg = $sender.Tag.log
        if ($lg -and (Test-Path -LiteralPath $lg)) {
          try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $lg + '"') } catch {}
        } else {
          [System.Windows.Forms.MessageBox]::Show($UI.noLog)
        }
      })
      $row.Controls.AddRange(@($bToggle, $bOpen, $bLog))

      $card.Controls.AddRange(@($nameLbl, $groupLbl, $descLbl, $dot, $badge, $row))
      $body.Controls.Add($card)
      $script:cardRefs += $card
      $f.ui = @{ card = $card; name = $nameLbl; group = $groupLbl; desc = $descLbl; row = $row; dot = $dot; badge = $badge; toggleBtn = $bToggle }
    }
    Size-Form
    Layout-All
    if ($script:features.Count -gt 0 -and -not $script:selected) { $script:selected = $script:features[0] }
    Update-Cards
    Update-Log
  }

  function Layout-Cards {
    $n = $script:features.Count
    if ($n -eq 0) { return }
    $gap = Px 12
    $cardH = Px 148; $stride = Px 160
    $avail = $body.ClientSize.Width - (Px 32)
    $minW = Px 340
    $cols = [Math]::Max(1, [int][Math]::Floor(($avail + $gap) / ($minW + $gap)))
    if ($cols -gt $n) { $cols = $n }
    $rows = [int][Math]::Ceiling($n / $cols)
    $cardW = [int][Math]::Floor(($avail - $gap * ($cols - 1)) / $cols)
    if ($cardW -lt (Px 200)) { $cardW = Px 200 }
    $inner = $cardW - (Px 32)
    for ($i = 0; $i -lt $n; $i++) {
      $f = $script:features[$i]
      $u = $f.ui
      if (-not $u) { continue }
      $c = $i % $cols; $r = [int][Math]::Floor($i / $cols)
      $u.card.Location = (Pt ((Px 16) + $c * ($cardW + $gap)) ((Px 16) + $r * $stride))
      $u.card.Size = Sz $cardW $cardH
      $u.group.Location = (Pt ($cardW - (Px 16) - $u.group.Width) (Px 10))
      $u.desc.Size = Sz $inner (Px 20)
      $u.row.Size = Sz $inner (Px 34)
    }
    $devTop = (Px 16) + $rows * $stride + (Px 8)
    $devH = Px 158
    $devPanel.Location = (Pt (Px 16) $devTop)
    $devPanel.Size = Sz $avail $devH
    $dw = $devPanel.ClientSize.Width
    $btnDevScan.Location = (Pt ($dw - (Px 16) - $btnDevScan.Width) (Px 8))
    $searchW = [Math]::Min((Px 190), ($dw - (Px 16) - $btnDevScan.Width - (Px 8) - (Px 175)))
    if ($searchW -lt (Px 110)) { $searchW = Px 110 }
    $txtDevSearch.Location = (Pt ($btnDevScan.Left - (Px 8) - $searchW) (Px 8))
    $txtDevSearch.Size = Sz $searchW (Px 28)
    $devTitleLbl.Location = (Pt (Px 16) (Px 11))
    $devActiveLbl.Location = (Pt (Px 16) (Px 45))
    $lnkDevClear.Location = (Pt ($dw - (Px 16) - $lnkDevClear.Width) (Px 40))
    $lnkDevAll.Location = (Pt ($lnkDevClear.Left - (Px 8) - $lnkDevAll.Width) (Px 40))
    $devCountLbl.Size = Sz (Px 110) (Px 22)
    $devCountLbl.Location = (Pt ($lnkDevAll.Left - (Px 8) - $devCountLbl.Width) (Px 43))
    $devActiveLbl.MaximumSize = Sz ($lnkDevAll.Left - (Px 32)) (Px 20)
    $devActiveLbl.AutoEllipsis = $true
    $devFlow.Location = (Pt (Px 16) (Px 72))
    $devFlow.Size = Sz ($dw - (Px 32)) ($devH - (Px 80))

    $logY = $devTop + $devH + (Px 8)
    $logBoxY = $logY + (Px 26)
    $logLabel.Location = (Pt (Px 16) $logY)
    $logLabel.Size = Sz $avail (Px 20)
    $logBox.Location = (Pt (Px 16) $logBoxY)
    $logH = $body.ClientSize.Height - $logBoxY - (Px 16)
    if ($logH -lt (Px 80)) { $logH = Px 80 }
    $logBox.Size = Sz $avail $logH
  }

  function Size-Form {
    $n = $script:features.Count
    if ($n -eq 0) { return }
    $cols = [Math]::Min($n, 3)
    $target = $cols * (Px 444) + (Px 36)
    $minW = Px 480; $maxW = Px 980
    if ($target -lt $minW) { $target = $minW }
    if ($target -gt $maxW) { $target = $maxW }
    $form.Width = $target
  }

  function Layout-All {
    $cw = $form.ClientSize.Width
    $ch = $form.ClientSize.Height
    $hh = Px 68
    $header.Location = (Pt 0 0); $header.Size = Sz $cw $hh
    $divider.Location = (Pt 0 $hh); $divider.Size = Sz $cw 1
    $by = $hh + 1
    $body.Location = (Pt 0 $by); $body.Size = Sz $cw ($ch - $by)
    $chkStartup.Location = (Pt ($cw - (Px 132)) (Px 22))
    $btnRefresh.Location = (Pt ($cw - (Px 222)) (Px 18))
    Layout-Cards
  }

  function Update-Cards {
    foreach ($f in $script:features) {
      $u = $f.ui
      if (-not $u) { continue }
      if ($f.pending) {
        $mid = $(if ($f.pending -eq 'start') { $UI.starting } else { $UI.stopping })
        $u.badge.Text = $mid
        $u.badge.ForeColor = $accent; $u.dot.BackColor = $accent
        $u.toggleBtn.Text = $mid
        $u.toggleBtn.Enabled = $false
        Style-UiButton $u.toggleBtn 'disabled'
        continue
      }
      if ($f.running) {
        $u.badge.Text = $UI.running + '  ' + $UI.pid + ' ' + $f.pid
        $u.badge.ForeColor = $ok; $u.dot.BackColor = $ok
        $u.toggleBtn.Text = $UI.stop
      } else {
        $u.badge.Text = $UI.stopped
        $u.badge.ForeColor = $off; $u.dot.BackColor = $off
        $u.toggleBtn.Text = $UI.start
      }
      $u.toggleBtn.Enabled = $true
      Style-UiButton $u.toggleBtn 'primary'
    }
  }

  function Update-Log {
    if (-not $script:selected) { $logBox.Text = $UI.noLog; return }
    $logLabel.Text = $UI.logTitle + ' - ' + $script:selected.name
    $txt = Get-Tail $script:selected.log 60
    if ($logBox.Text -ne $txt) {
      $logBox.Text = $txt
      $logBox.SelectionStart = $logBox.TextLength
      $logBox.ScrollToCaret()
    }
  }

  $menu = New-Object System.Windows.Forms.ContextMenuStrip
  function Build-Menu {
    $menu.Items.Clear()
    $it = New-Object System.Windows.Forms.ToolStripMenuItem($UI.show)
    $it.Add_Click({ param($sender, $e) Show-Main })
    [void]$menu.Items.Add($it)
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    foreach ($f in $script:features) {
      $cap = $f.name + ' - ' + $(if ($f.running) { $UI.menuStop } else { $UI.menuStart })
      $mi = New-Object System.Windows.Forms.ToolStripMenuItem($cap)
      $mi.Tag = $f
      $mi.Add_Click({
        param($sender, $e)
        Invoke-Toggle $sender.Tag
      })
      [void]$menu.Items.Add($mi)
    }
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $ex = New-Object System.Windows.Forms.ToolStripMenuItem($UI.exit)
    $ex.Add_Click({ param($sender, $e) Exit-App })
    [void]$menu.Items.Add($ex)
  }

  $ni = New-Object System.Windows.Forms.NotifyIcon
  $ni.Icon = Get-AppIcon
  $ni.Text = $UI.trayTip
  $ni.Visible = $true
  $ni.ContextMenuStrip = $menu
  $ni.Add_DoubleClick({ param($sender, $e) Show-Main })

  function Show-Main {
    $form.Show()
    if ($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) {
      $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    }
    $form.BringToFront()
    $logBox.SelectionStart = $logBox.TextLength
    $logBox.ScrollToCaret()
  }
  function Stop-AllForExit {
    $active = @($script:features | Where-Object { $_.running })
    if ($active.Count -eq 0) { return }
    foreach ($f in $active) {
      try {
        $a = Arg-Str $f.stopArgs
        if ($a) { Start-Process -FilePath $f.stopCmd -ArgumentList $a -WorkingDirectory $f.dir -WindowStyle Hidden }
        else { Start-Process -FilePath $f.stopCmd -WorkingDirectory $f.dir -WindowStyle Hidden }
        Log ('exit stop ' + $f.id)
      } catch { Log ('exit stop failed ' + $f.id + ': ' + $_.Exception.Message) }
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 4) {
      Start-Sleep -Milliseconds 200
      try { Update-Status } catch {}
      if (@($script:features | Where-Object { $_.running }).Count -eq 0) { break }
    }
  }
  function Exit-App {
    $script:exiting = $true
    $script:timer.Stop()
    try { $script:fast.Stop() } catch {}
    try { Stop-AllForExit } catch { Log ('exit stop error: ' + $_.Exception.Message) }
    $ni.Visible = $false
    $ni.Dispose()
    [System.Windows.Forms.Application]::Exit()
  }

  $form.Add_FormClosing({
    param($sender, $e)
    if (-not $script:exiting) { $e.Cancel = $true; $form.Hide() }
  })
  $form.Add_Resize({
    param($sender, $e)
    try { Layout-All } catch {}
  })
  $form.Add_Shown({ param($sender, $e) try { Layout-All } catch {} })

  $startupDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
  $startupLnk = Join-Path $startupDir 'uFrog Toys.lnk'
  foreach ($legacy in @('U-Frog Toys.lnk', 'Script Hub.lnk')) {
    $oldStartupLnk = Join-Path $startupDir $legacy
    if ((Test-Path -LiteralPath $oldStartupLnk) -and -not (Test-Path -LiteralPath $startupLnk)) {
      try { Move-Item -LiteralPath $oldStartupLnk -Destination $startupLnk -Force } catch {}
    }
  }
  $chkStartup.Checked = (Test-Path -LiteralPath $startupLnk)
  $chkStartup.Add_CheckedChanged({
    param($sender, $e)
    try {
      if ($sender.Checked) {
        $ws = New-Object -ComObject WScript.Shell
        $sc = $ws.CreateShortcut($startupLnk)
        $sc.TargetPath = Join-Path $BASE 'start-hub.bat'
        $sc.WorkingDirectory = $BASE
        $sc.WindowStyle = 7
        $sc.Description = $UI.title
        $sc.Save()
      } elseif (Test-Path -LiteralPath $startupLnk) {
        Remove-Item -LiteralPath $startupLnk -Force
      }
    } catch { Log ('startup toggle failed: ' + $_.Exception.Message) }
  })

  function Refresh-All {
    Update-Status
    $now = Get-Date
    $busy = $false
    foreach ($f in $script:features) {
      if (-not $f.pending) { continue }
      $want = ($f.pending -eq 'start')
      $elapsed = 0
      if ($f.pendAt) { $elapsed = ($now - $f.pendAt).TotalSeconds }
      if ($f.running -eq $want) {
        $f.pending = ''; $f.pendAt = $null
        Log ('confirmed ' + $f.id + ' running=' + $f.running + ' in ' + [Math]::Round($elapsed, 1) + 's')
      } elseif ($elapsed -ge $(if ($f.elevated) { 40 } else { 12 })) {
        $f.pending = ''; $f.pendAt = $null
        Log ('timeout ' + $f.id + ' running=' + $f.running)
      } else { $busy = $true }
    }
    if ($script:fast) {
      try {
        if ($busy -and -not $script:fast.Enabled) { $script:fast.Start() }
        elseif (-not $busy -and $script:fast.Enabled) { $script:fast.Stop() }
      } catch {}
    }
    Update-Cards
    $sig = ($script:features | ForEach-Object { $_.id + ':' + [string]$_.running }) -join '|'
    if ($sig -ne $script:lastSig) { Build-Menu; $script:lastSig = $sig }
    Update-Log
  }
  $btnRefresh.Add_Click({ param($sender, $e) Build-Cards; $script:lastSig = ''; Refresh-All })

  $script:exiting = $false
  $script:selected = $null
  $script:lastSig = ''
  Build-Cards
  if ($DemoDevices) {
    [void]$script:devItems.Add([pscustomobject]@{ serial = '127.0.0.1:5555'; label = [string]$UI.emulator; kind = 'pc'; online = $true; checked = $true; status = '127.0.0.1:5555' + $UI.sep + $UI.online })
    [void]$script:devItems.Add([pscustomobject]@{ serial = '192.168.31.55:37011'; label = 'Redmi_K70'; kind = 'tablet'; online = $true; checked = $true; status = '192.168.31.55:37011' + $UI.sep + $UI.wireless })
    [void]$script:devItems.Add([pscustomobject]@{ serial = 'USB123456'; label = 'iPad_Air'; kind = 'phone'; online = $false; checked = $false; status = 'USB123456' + $UI.sep + $UI.offline })
    Rebuild-DevList
  } else {
    try { Refresh-Devices } catch { Log ('initial device scan failed: ' + $_.Exception.Message) }
  }
  Refresh-All
  $script:timer = New-Object System.Windows.Forms.Timer
  $script:timer.Interval = 3000
  $script:timer.Add_Tick({ param($sender, $e) try { Refresh-All } catch { Log ('tick: ' + $_.Exception.Message) } })
  $script:timer.Start()
  $script:fast = New-Object System.Windows.Forms.Timer
  $script:fast.Interval = 250
  $script:fast.Add_Tick({ param($sender, $e) try { Refresh-All } catch { Log ('fast tick: ' + $_.Exception.Message) } })

  if ($SelfShot) {
    $form.StartPosition = 'Manual'
    $form.Location = (Pt (Px 20) (Px 20))
    $form.Show(); $form.Update()
    Start-Sleep -Milliseconds 400
    $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
    $bmp.Save((Join-Path $BASE 'ui_self.png'), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    $form.Hide()
  }
  if (-not $TrayOnly) { Show-Main }
  Log ('tray started, features=' + $script:features.Count)
  [System.Windows.Forms.Application]::Run()
} catch {
  Log ('FATAL: ' + $_.Exception.ToString())
  throw
}
