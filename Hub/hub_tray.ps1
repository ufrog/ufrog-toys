# uFrog Toys - Windows Tray UI (PowerShell 5.1 + WinForms, pure ASCII + CRLF only)
# Visual system: 12px surface radius, 10px card radius, 8px control radius,
# 1px #E8EBF0 borders on every surface, accents reserved for primary actions and selection.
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
  # Palette (matches the Ardot prototype)
  $bg = Col '#F5F7FB'
  $cardBg = Col '#FFFFFF'
  $line = Col '#E8EBF0'
  $lineBtn = Col '#DCE1E8'
  $text = Col '#202124'
  $sub = Col '#5F6368'
  $bodyText = Col '#3C4043'
  $ok = Col '#1E8E3E'
  $off = Col '#9AA0A6'
  $accent = Col '#1A73E8'
  $tagBg = Col '#F1F3F6'
  $iconBg = Col '#EEF4FF'
  $disBg = Col '#F1F3F4'
  $ctlBg = Col '#F7F9FC'
  $logBg = Col '#F7F9FC'
  $logFg = Col '#5F6368'
  $danger = Col '#C5221F'

  # Font sizes are in points; WinForms scales them with DPI automatically.
  $f16b = New-Object System.Drawing.Font('Microsoft YaHei UI', 13, [System.Drawing.FontStyle]::Bold)
  $f13b = New-Object System.Drawing.Font('Microsoft YaHei UI', 11.5, [System.Drawing.FontStyle]::Bold)
  $f12b = New-Object System.Drawing.Font('Microsoft YaHei UI', 11, [System.Drawing.FontStyle]::Bold)
  $f95b = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
  $f9 = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)
  $f85 = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
  $flog = New-Object System.Drawing.Font('Consolas', 9)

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

  # Shared rounded surface with 1px painted border (Region clips the corners).
  # Global scope: the closure created by GetNewClosure has its own $script: scope.
  $global:UFrogSurfaceBorders = @{}
  function New-RoundSurface([int]$r, [string]$borderHex, [string]$fillHex) {
    $p = New-Object System.Windows.Forms.Panel
    $p.BackColor = Col $fillHex
    $p.BorderStyle = 'None'
    $global:UFrogSurfaceBorders[$p] = Col $borderHex
    Bind-Round $p $r
    $paint = {
      param($s, $e)
      $c = $global:UFrogSurfaceBorders[$s]
      if ($null -eq $c -or $s.Width -le 1 -or $s.Height -le 1) { return }
      $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $path = Round-Path ($s.Width - 1) ($s.Height - 1) $r
      $pen = New-Object System.Drawing.Pen($c, 1)
      $e.Graphics.DrawPath($pen, $path)
      $pen.Dispose(); $path.Dispose()
    }.GetNewClosure()
    $p.Add_Paint($paint)
    return $p
  }
  function Style-RoundSurface($p, [string]$borderHex, [string]$fillHex) {
    $global:UFrogSurfaceBorders[$p] = Col $borderHex
    $p.BackColor = Col $fillHex
    $p.Invalidate()
  }

  # Rounded input: the surface panel draws border/fill, the inner borderless
  # TextBox is sized to its natural single-line height and centered vertically
  # with horizontal padding (so placeholder/text never hugs the border).
  function New-InputField([string]$placeholder) {
    $p = New-RoundSurface (Px 8) '#DCE1E8' '#F7F9FC'
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.AutoSize = $false; $tb.BorderStyle = 'None'
    $tb.BackColor = $ctlBg; $tb.ForeColor = $off; $tb.Font = $f85
    $tb.Text = $placeholder
    $p.Controls.Add($tb); $p.Tag = $tb
    $p.Add_Click({ param($s, $e) try { [void]$s.Tag.Focus() } catch {} })
    return $p
  }
  function Fit-InputField($p) {
    $tb = $p.Tag
    if ($null -eq $tb) { return }
    $padX = Px 10
    $tb.Width = [Math]::Max((Px 10), $p.Width - 2 * $padX)
    $tb.Height = $tb.PreferredHeight
    $y = [int][Math]::Floor(($p.Height - $tb.Height) / 2)
    if ($y -lt 0) { $y = 0 }
    $tb.Location = (Pt $padX $y)
  }

  # One button system: 30px height, 8px radius, 1px painted border, same font.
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
  $form.Width = (Px 924); $form.Height = (Px 700)
  $form.MinimumSize = Sz (Px 680) (Px 620)
  $form.StartPosition = 'CenterScreen'
  $form.BackColor = $bg
  $form.Font = $f9
  $form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
  $form.ShowInTaskbar = $true

  $header = New-Object System.Windows.Forms.Panel
  $header.BackColor = $cardBg

  $logo = New-RoundSurface (Px 9) '#1A73E8' '#1A73E8'
  $logo.Size = Sz (Px 34) (Px 34); $logo.Location = (Pt (Px 18) (Px 17))
  foreach ($spec in @(@(9, 10, 16), @(9, 17, 16), @(9, 24, 10))) {
    $bar = New-Object System.Windows.Forms.Panel
    $bar.Size = Sz (Px $spec[2]) (Px 3); $bar.Location = (Pt (Px $spec[0]) (Px $spec[1]))
    $bar.BackColor = $cardBg
    $logo.Controls.Add($bar)
  }

  $titleLbl = New-Object System.Windows.Forms.Label
  $titleLbl.Text = $UI.title; $titleLbl.Font = $f16b; $titleLbl.ForeColor = $text
  $titleLbl.Location = (Pt (Px 64) (Px 13)); $titleLbl.AutoSize = $true

  $subLbl = New-Object System.Windows.Forms.Label
  $subLbl.Text = $UI.subtitle; $subLbl.Font = $f85; $subLbl.ForeColor = $sub
  $subLbl.Location = (Pt (Px 64) (Px 42)); $subLbl.AutoSize = $true

  $btnRefresh = New-UiButton $UI.refresh 64 30 'secondary'
  $chkStartup = New-Object System.Windows.Forms.CheckBox
  $chkStartup.Text = $UI.startup; $chkStartup.AutoSize = $true
  $chkStartup.Font = $f9; $chkStartup.ForeColor = $bodyText
  $header.Controls.AddRange(@($logo, $titleLbl, $subLbl, $btnRefresh, $chkStartup))
  $form.Controls.Add($header)

  $divider = New-Object System.Windows.Forms.Panel
  $divider.Height = 1; $divider.BackColor = $line
  $form.Controls.Add($divider)

  $body = New-Object System.Windows.Forms.Panel
  $body.BackColor = $bg
  $form.Controls.Add($body)

  # ---- Feature section header ----
  $featTitleLbl = New-Object System.Windows.Forms.Label
  $featTitleLbl.Text = $UI.featSection; $featTitleLbl.Font = $f95b; $featTitleLbl.ForeColor = $text
  $featTitleLbl.AutoSize = $true
  $featMetaLbl = New-Object System.Windows.Forms.Label
  $featMetaLbl.Font = $f85; $featMetaLbl.ForeColor = $off
  $featMetaLbl.AutoSize = $true

  # ---- Inline device manager ----
  $devPanel = New-RoundSurface (Px 12) '#E8EBF0' '#FFFFFF'
  $devTitleLbl = New-Object System.Windows.Forms.Label
  $devTitleLbl.Text = $UI.devTitle; $devTitleLbl.Font = $f12b
  $devTitleLbl.ForeColor = $text; $devTitleLbl.AutoSize = $true

  $activeBar = New-RoundSurface (Px 8) '#F0F6FF' '#F0F6FF'
  $devActiveLbl = New-Object System.Windows.Forms.Label
  $devActiveLbl.Font = $f85; $devActiveLbl.ForeColor = $accent
  $devActiveLbl.AutoSize = $false
  $activeBar.Controls.Add($devActiveLbl)

  $searchBox = New-InputField $UI.devHintSearch
  $txtDevSearch = $searchBox.Tag
  $txtDevSearch.Add_Enter({ param($s, $e) if ($s.Text -eq $UI.devHintSearch) { $s.Text = ''; $s.ForeColor = $text } })
  $txtDevSearch.Add_Leave({
    param($s, $e)
    if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Text = $UI.devHintSearch; $s.ForeColor = $off }
  })

  $btnDevScan = New-UiButton $UI.devScan 100 30 'secondary'

  $btnDevPair = New-UiButton $UI.devPair 100 30 'secondary'
  $pairPanel = New-RoundSurface (Px 8) '#DCE1E8' '#FFFFFF'
  $pairPanel.Visible = $false
  $pairHint = New-Object System.Windows.Forms.Label
  $pairHint.Text = $UI.devPairHint; $pairHint.Font = $f85; $pairHint.ForeColor = $off
  $pairHint.AutoSize = $false; $pairHint.AutoEllipsis = $true

  $pairAddrBox = New-InputField $UI.devPairAddr
  $txtPairAddr = $pairAddrBox.Tag
  $txtPairAddr.Add_Enter({ param($s, $e) if ($s.Text -eq $UI.devPairAddr) { $s.Text = ''; $s.ForeColor = $text } })
  $txtPairAddr.Add_Leave({ param($s, $e) if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Text = $UI.devPairAddr; $s.ForeColor = $off } })

  $pairCodeBox = New-InputField $UI.devPairCode
  $txtPairCode = $pairCodeBox.Tag
  $txtPairCode.Add_Enter({ param($s, $e) if ($s.Text -eq $UI.devPairCode) { $s.Text = ''; $s.ForeColor = $text } })
  $txtPairCode.Add_Leave({ param($s, $e) if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Text = $UI.devPairCode; $s.ForeColor = $off } })

  $btnPairGo = New-UiButton $UI.devPairGo 72 30 'primary'
  $pairStatus = New-Object System.Windows.Forms.Label
  $pairStatus.Text = $UI.devPairStatus; $pairStatus.Font = $f85; $pairStatus.ForeColor = $sub
  $pairStatus.AutoSize = $false; $pairStatus.AutoEllipsis = $true
  $pairPanel.Controls.AddRange(@($pairHint, $pairAddrBox, $pairCodeBox, $btnPairGo, $pairStatus))
  $devCountLbl = New-Object System.Windows.Forms.Label
  $devCountLbl.Font = $f85; $devCountLbl.ForeColor = $sub
  $devCountLbl.AutoSize = $false; $devCountLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
  $lnkDevAll = New-UiButton $UI.devAll 52 30 'secondary'
  $lnkDevClear = New-UiButton $UI.devClear 52 30 'secondary'

  $devFlow = New-Object System.Windows.Forms.FlowLayoutPanel
  $devFlow.FlowDirection = [System.Windows.Forms.FlowDirection]::LeftToRight
  $devFlow.WrapContents = $true; $devFlow.AutoScroll = $true
  $devFlow.Padding = Pad 0 0 0 0; $devFlow.BackColor = $cardBg

  $devPanel.Controls.AddRange(@($devTitleLbl, $devCountLbl, $lnkDevAll, $lnkDevClear,
    $activeBar, $searchBox, $btnDevScan, $btnDevPair, $pairPanel, $devFlow))
  $body.Controls.AddRange(@($featTitleLbl, $featMetaLbl, $devPanel))

  # ---- Log panel (light surface, same design language) ----
  $logPanel = New-RoundSurface (Px 12) '#E8EBF0' '#FFFFFF'
  $logLabel = New-Object System.Windows.Forms.Label
  $logLabel.ForeColor = $sub; $logLabel.Font = $f95b; $logLabel.AutoSize = $true
  $logRecent = New-Object System.Windows.Forms.Label
  $logRecent.Text = $UI.logRecent; $logRecent.ForeColor = $off; $logRecent.Font = $f85
  $logRecent.AutoSize = $true

  $logBox = New-Object System.Windows.Forms.TextBox
  $logBox.Multiline = $true; $logBox.ReadOnly = $true
  $logBox.BackColor = $logBg; $logBox.ForeColor = $logFg; $logBox.Font = $flog
  $logBox.BorderStyle = 'None'; $logBox.ScrollBars = 'Both'
  $logBox.Padding = Pad (Px 10) (Px 10) (Px 10) (Px 10)
  Bind-Round $logBox (Px 8)
  $logPanel.Controls.AddRange(@($logLabel, $logRecent, $logBox))
  $body.Controls.Add($logPanel)

  $script:devItems = New-Object System.Collections.ArrayList
  $script:devAdb = ''
  $script:devSig = ''
  $script:pairOpen = $false
  $script:portScan = $null

  function Test-HostAlive([string]$ip) {
    try {
      $ping = New-Object System.Net.NetworkInformation.Ping
      $rep = $ping.Send($ip, 900)
      return ($null -ne $rep -and $rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success)
    } catch { return $false }
  }

  function Stop-PortScan {
    if ($script:portScan) {
      try { if ($script:portScan.proc -and -not $script:portScan.proc.HasExited) { $script:portScan.proc.Kill() } } catch {}
      try { Remove-Item -LiteralPath $script:portScan.out -Force -ErrorAction SilentlyContinue } catch {}
      $script:portScan = $null
    }
    if ($btnPairGo -and -not $btnPairGo.Enabled) { $btnPairGo.Enabled = $true; Style-UiButton $btnPairGo 'primary' }
    if ($btnDevScan -and -not $btnDevScan.Enabled) { $btnDevScan.Enabled = $true; $btnDevScan.Text = $UI.devScan; Style-UiButton $btnDevScan 'secondary' }
  }

  # mode 'pair': launched right after adb pair succeeded (pairStatus feedback)
  # mode 'scan': launched from the scan button when a saved wireless endpoint is offline
  function Start-PortScan([string]$ip, [string]$mode) {
    Stop-PortScan
    if ($ip -notmatch '^[0-9A-Za-z_.\-]+$') { return }
    $out = Join-Path ([System.IO.Path]::GetTempPath()) ('ufrog_port_' + [Guid]::NewGuid().ToString('N').Substring(0, 8) + '.txt')
    $script:portScan = @{ proc = $null; out = $out; ip = $ip; mode = $mode; deadline = (Get-Date).AddSeconds(90); busy = $false }
    try {
      $psExe = Join-Path $PSHOME 'powershell.exe'
      $helper = Join-Path $HGDIR 'hg_find_port.ps1'
      $script:portScan.proc = Start-Process -FilePath $psExe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $helper, '-Ip', $ip, '-Out', $out) -WindowStyle Hidden -PassThru
    } catch {
      Log ('port scan spawn failed: ' + $_.Exception.Message)
      $script:portScan = $null
      if ($mode -eq 'pair') { $pairStatus.ForeColor = $danger; $pairStatus.Text = $UI.devPairNoPort }
      return
    }
    if ($mode -eq 'pair') {
      $btnPairGo.Enabled = $false; Style-UiButton $btnPairGo 'disabled'
      $pairStatus.ForeColor = $accent; $pairStatus.Text = $UI.devPairLocating
    } else {
      $btnDevScan.Enabled = $false; $btnDevScan.Text = $UI.devScanning; Style-UiButton $btnDevScan 'disabled'
    }
    Log ('port scan start: ' + $ip + ' (' + $mode + ')')
  }

  function Update-PortScan {
    if (-not $script:portScan) { return }
    $ps = $script:portScan
    if ($ps.busy) { return }
    $done = $false; $ports = @()
    if (Test-Path -LiteralPath $ps.out) {
      $lines = @(Get-Content -LiteralPath $ps.out -ErrorAction SilentlyContinue)
      if ($lines -contains 'DONE') {
        $done = $true
        foreach ($ln in $lines) { if ($ln -match '^OPEN (\d+)$') { $ports += [int]$Matches[1] } }
      }
    }
    if (-not $done) {
      $expired = ((Get-Date) -gt $ps.deadline)
      $dead = $false
      if ($ps.proc) { try { $dead = $ps.proc.HasExited } catch { $dead = $true } }
      if ($dead -or $expired) { $done = $true } else { return }
    }
    $ps.busy = $true
    try {
      $linked = ''
      if ($ports.Count -gt 0) {
        if (-not $script:devAdb) { $script:devAdb = HG-Find-Adb }
        foreach ($pt in $ports) {
          $ep = $ps.ip + ':' + $pt
          try {
            if (HG-Connect-Endpoint $script:devAdb $ep) { $linked = $ep; break }
          } catch { Log ('port connect failed ' + $ep + ': ' + $_.Exception.Message) }
        }
      }
      if ($linked) {
        try { HG-Save-Endpoint $HGDIR $linked } catch { Log ('save endpoint failed: ' + $_.Exception.Message) }
        Log ('port linked: ' + $linked)
      } elseif ($ps.mode -eq 'pair') {
        Log ('port scan none, open ports=' + ($ports -join ','))
      }
      if ($ps.mode -eq 'pair') {
        if ($linked) {
          $pairStatus.ForeColor = $ok; $pairStatus.Text = ($UI.devPairLinked -f $linked)
          try { Refresh-Devices } catch { Log ('pair refresh failed: ' + $_.Exception.Message) }
        } else {
          $pairStatus.ForeColor = $danger; $pairStatus.Text = $UI.devPairNoPort
        }
      } else {
        if ($linked) { try { Refresh-Devices } catch { Log ('scan refresh failed: ' + $_.Exception.Message) } }
      }
    } finally {
      Stop-PortScan
    }
  }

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
    if ($it.checked) { Style-RoundSurface $card '#B6D4FA' '#F5F9FF' }
    else { Style-RoundSurface $card '#E8EBF0' '#FFFFFF' }
    $card.Tag.cb.Invalidate(); $card.Tag.ic.Invalidate()
    Save-DevSelection
  }

  function New-DevCard($it, [int]$cardW) {
    $card = New-RoundSurface (Px 10) $(if ($it.checked) { '#B6D4FA' } else { '#E8EBF0' }) $(if ($it.checked) { '#F5F9FF' } else { '#FFFFFF' })
    $card.Size = Sz $cardW (Px 62)
    $card.Margin = Pad 0 0 (Px 10) (Px 10)
    $cb = New-Object System.Windows.Forms.Panel
    $cb.Size = Sz (Px 18) (Px 18); $cb.Location = (Pt (Px 10) (Px 22)); $cb.Tag = $it
    $cb.Add_Paint({
      param($s, $e)
      $g = $e.Graphics; $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $on = [bool]$s.Tag.checked
      $p = Round-Path ($s.Width - 1) ($s.Height - 1) (Px 5)
      $br = New-Object System.Drawing.SolidBrush($(if ($on) { $accent } else { $cardBg }))
      $g.FillPath($br, $p); $br.Dispose()
      $pen = New-Object System.Drawing.Pen($(if ($on) { $accent } else { $lineBtn }), 1)
      $g.DrawPath($pen, $p); $pen.Dispose(); $p.Dispose()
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
    $ic.Size = Sz (Px 28) (Px 28); $ic.Location = (Pt (Px 34) (Px 17)); $ic.Tag = $it
    $ic.Add_Paint({
      param($s, $e)
      $g = $e.Graphics; $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $item = $s.Tag
      $p = Round-Path $s.Width $s.Height (Px 8)
      $br = New-Object System.Drawing.SolidBrush($(if ($item.checked) { $cardBg } else { $ctlBg }))
      $g.FillPath($br, $p); $br.Dispose(); $p.Dispose()
      $pen = New-Object System.Drawing.Pen($(if ($item.online) { $accent } else { $off }), 1.4)
      if ($item.kind -eq 'pc') {
        $g.DrawRectangle($pen, (Px 5), (Px 6), (Px 18), (Px 13))
        $g.DrawLine($pen, (Px 14), (Px 19), (Px 14), (Px 22))
        $g.DrawLine($pen, (Px 10.5), (Px 22), (Px 17.5), (Px 22))
      } elseif ($item.kind -eq 'phone') {
        $g.DrawRectangle($pen, (Px 9), (Px 5), (Px 10), (Px 18))
        $g.DrawLine($pen, (Px 12.5), (Px 20), (Px 15.5), (Px 20))
      } else {
        $g.DrawRectangle($pen, (Px 7), (Px 5), (Px 14), (Px 18))
        $g.DrawLine($pen, (Px 12), (Px 20), (Px 16), (Px 20))
      }
      $pen.Dispose()
    })
    $info = New-Object System.Windows.Forms.Panel
    $info.Location = (Pt (Px 70) (Px 9)); $info.Size = Sz ($cardW - (Px 80)) (Px 44); $info.Tag = $it
    $nm = New-Object System.Windows.Forms.Label
    $nm.Text = $it.label; $nm.Font = $f95b
    $nm.ForeColor = $(if ($it.online) { $text } else { $sub })
    $nm.Location = (Pt 0 0); $nm.Size = Sz $info.Width (Px 20); $nm.Tag = $it
    $sr = New-Object System.Windows.Forms.Label
    $sr.Text = $it.status; $sr.Font = $f85; $sr.AutoEllipsis = $true
    $sr.ForeColor = $(if ($it.online) { $ok } else { $off })
    $sr.Location = (Pt 0 (Px 21)); $sr.Size = Sz $info.Width (Px 18); $sr.Tag = $it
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
      $msg.Font = $f85; $msg.ForeColor = $off; $msg.AutoSize = $true
      $msg.Margin = Pad (Px 4) (Px 20) 0 0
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
    $sig = ($items | ForEach-Object {
      $_.serial + '|' + $_.label + '|' + $_.kind + '|' + [string]$_.online + '|' + [string]$_.checked + '|' + $_.status
    }) -join ';'
    if ($sig -eq $script:devSig -and $script:devItems.Count -eq $items.Count) { return }
    $script:devSig = $sig
    $script:devItems = New-Object System.Collections.ArrayList
    foreach ($it in $items) { [void]$script:devItems.Add($it) }
    Rebuild-DevList
  }

  $txtDevSearch.Add_TextChanged({ param($s, $e) Rebuild-DevList })
  $btnDevScan.Add_Click({
    param($s, $e)
    $s.Text = $UI.devScanning; $s.Enabled = $false; Style-UiButton $s 'disabled'; $form.Refresh()
    try { Refresh-Devices } catch { Log ('scan devices failed: ' + $_.Exception.Message) }
    $off = @($script:devItems | Where-Object { (-not $_.online) -and ($_.serial -match '^[0-9A-Za-z_.\-]+:\d+$') })
    if ($off.Count -gt 0 -and (Test-HostAlive ($off[0].serial -replace ':\d+$', ''))) {
      Start-PortScan ($off[0].serial -replace ':\d+$', '') 'scan'
      return
    }
    $s.Text = $UI.devScan; $s.Enabled = $true; Style-UiButton $s 'secondary'
    Rebuild-DevList
  })

  $btnDevPair.Add_Click({
    param($s, $e)
    $script:pairOpen = -not $script:pairOpen
    $s.Text = $(if ($script:pairOpen) { $UI.devPairClose } else { $UI.devPair })
    if ($script:pairOpen -and $form.Height -lt (Px 840)) { $form.Height = Px 840 }
    Layout-Cards
    if ($script:pairOpen) { [void]$txtPairAddr.Focus() }
  })
  $txtPairAddr.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress = $true; [void]$txtPairCode.Focus() }
  })
  $txtPairCode.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress = $true; $btnPairGo.PerformClick() }
  })
  $btnPairGo.Add_Click({
    param($s, $e)
    if (-not $script:devAdb) { $script:devAdb = HG-Find-Adb }
    $addr = $txtPairAddr.Text.Trim(); if ($addr -eq $UI.devPairAddr) { $addr = '' }
    $code = $txtPairCode.Text.Trim(); if ($code -eq $UI.devPairCode) { $code = '' }
    $s.Enabled = $false; Style-UiButton $s 'disabled'
    $pairStatus.ForeColor = $accent; $pairStatus.Text = $UI.devPairing; $form.Refresh()
    $res = $null
    try { $res = HG-Pair-Device $script:devAdb $addr $code } catch { $res = @{ ok = $false; reason = 'adb'; message = $_.Exception.Message } }
    $s.Enabled = $true; Style-UiButton $s 'primary'
    if ($res.ok) {
      $pairStatus.ForeColor = $ok; $pairStatus.Text = $UI.devPairOk
      $txtPairAddr.Text = $UI.devPairAddr; $txtPairAddr.ForeColor = $off
      $txtPairCode.Text = $UI.devPairCode; $txtPairCode.ForeColor = $off
      Log ('pair ok: ' + $addr)
      Start-PortScan ($addr -replace ':\d+$', '') 'pair'
    } else {
      $map = @{ empty = $UI.devPairEmpty; addr = $UI.devPairBadAddr; code = $UI.devPairBadCode }
      if ($map.ContainsKey($res.reason)) { $msg = $map[$res.reason] }
      else { $msg = ($UI.devPairFail -f $(if ($res.message) { $res.message } else { 'adb pair failed' })) }
      $pairStatus.ForeColor = $danger; $pairStatus.Text = $msg
      Log ('pair failed: ' + $res.reason + ' ' + $res.message)
    }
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
    $b = New-UiButton $caption $btnW 30 $(if ($primary) { 'primary' } else { 'secondary' })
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
      $card = New-RoundSurface (Px 12) '#E8EBF0' '#FFFFFF'
      $card.Size = Sz (Px 440) (Px 148)

      $icBox = New-RoundSurface (Px 8) '#EEF4FF' '#EEF4FF'
      $icBox.Size = Sz (Px 28) (Px 28); $icBox.Location = (Pt (Px 16) (Px 14))
      $icBox.Tag = $(if ($f.id -eq 'topmost') { 'window' } else { 'phone' })
      $icBox.Add_Paint({
        param($s, $e)
        $g = $e.Graphics; $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $pen = New-Object System.Drawing.Pen($accent, 1.5)
        if ($s.Tag -eq 'window') {
          $g.DrawRectangle($pen, (Px 5), (Px 7), (Px 18), (Px 13))
          $g.DrawLine($pen, (Px 14), (Px 20), (Px 14), (Px 23))
          $g.DrawLine($pen, (Px 10.5), (Px 23), (Px 17.5), (Px 23))
        } else {
          $g.DrawRectangle($pen, (Px 6), (Px 5), (Px 16), (Px 18))
          $g.DrawLine($pen, (Px 11), (Px 14), (Px 17), (Px 14))
        }
        $pen.Dispose()
      })

      $nameLbl = New-Object System.Windows.Forms.Label
      $nameLbl.Text = $f.name; $nameLbl.Font = $f13b; $nameLbl.ForeColor = $text
      $nameLbl.Location = (Pt (Px 52) (Px 15)); $nameLbl.Size = Sz (Px 260) (Px 26)
      $nameLbl.AutoSize = $false

      $groupLbl = New-RoundSurface (Px 6) '#F1F3F6' '#F1F3F6'
      $groupLbl.Size = Sz (Px 44) (Px 22)
      $groupTxt = New-Object System.Windows.Forms.Label
      $groupTxt.Text = $f.group; $groupTxt.Font = $f85; $groupTxt.ForeColor = $sub
      $groupTxt.Dock = 'Fill'; $groupTxt.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
      $groupLbl.Controls.Add($groupTxt)

      $descLbl = New-Object System.Windows.Forms.Label
      $descLbl.Text = $f.desc; $descLbl.Font = $f9; $descLbl.ForeColor = $sub
      $descLbl.Location = (Pt (Px 16) (Px 48)); $descLbl.Size = Sz (Px 408) (Px 20)
      $descLbl.AutoEllipsis = $true

      $dot = New-Object System.Windows.Forms.Panel
      $dot.Size = Sz (Px 8) (Px 8); $dot.Location = (Pt (Px 16) (Px 79)); $dot.BackColor = $off
      Set-Round $dot (Px 4)
      $badge = New-Object System.Windows.Forms.Label
      $badge.Font = $f85; $badge.AutoSize = $true
      $badge.Location = (Pt (Px 30) (Px 74)); $badge.Text = $UI.stopped; $badge.ForeColor = $off

      $row = New-Object System.Windows.Forms.FlowLayoutPanel
      $row.Location = (Pt (Px 16) (Px 102)); $row.Size = Sz (Px 408) (Px 30)
      $row.WrapContents = $false; $row.AutoScroll = $false; $row.Padding = Pad 0 0 0 0
      $bToggle = New-ActBtn $UI.start 96 $true $f
      $bOpen = New-ActBtn $UI.openDir 92 $false $f
      $bLog = New-ActBtn $UI.log 64 $false $f
      $bToggle.Add_Click({ param($sender, $e) Invoke-Toggle $sender.Tag })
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

      $card.Controls.AddRange(@($icBox, $nameLbl, $groupLbl, $descLbl, $dot, $badge, $row))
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
    for ($i = 0; $i -lt $n; $i++) {
      $f = $script:features[$i]
      $u = $f.ui
      if (-not $u) { continue }
      $c = $i % $cols; $r = [int][Math]::Floor($i / $cols)
      $u.card.Location = (Pt ((Px 16) + $c * ($cardW + $gap)) ((Px 44) + $r * $stride))
      $u.card.Size = Sz $cardW $cardH
      $u.group.Location = (Pt ($cardW - (Px 16) - $u.group.Width) (Px 17))
      $u.desc.Size = Sz ($cardW - (Px 32)) (Px 20)
      $u.row.Size = Sz ($cardW - (Px 32)) (Px 30)
    }
    $devTop = (Px 44) + $rows * $stride
    $pairH = Px 102
    $devH = Px 220
    if ($script:pairOpen) { $devH += $pairH + (Px 8) }
    $devPanel.Location = (Pt (Px 16) $devTop)
    $devPanel.Size = Sz $avail $devH
    $dw = $devPanel.ClientSize.Width
    $devTitleLbl.Location = (Pt (Px 16) (Px 18))
    $lnkDevClear.Location = (Pt ($dw - (Px 16) - $lnkDevClear.Width) (Px 16))
    $lnkDevAll.Location = (Pt ($lnkDevClear.Left - (Px 8) - $lnkDevAll.Width) (Px 16))
    $devCountLbl.Size = Sz (Px 110) (Px 30)
    $devCountLbl.Location = (Pt ($lnkDevAll.Left - (Px 8) - $devCountLbl.Width) (Px 16))
    $activeBar.Location = (Pt (Px 16) (Px 54))
    $activeBar.Size = Sz ($dw - (Px 32)) (Px 30)
    $devActiveLbl.Location = (Pt (Px 10) (Px 6))
    $devActiveLbl.Size = Sz ($activeBar.Width - (Px 20)) (Px 18)
    $devActiveLbl.AutoEllipsis = $true
    $btnDevScan.Location = (Pt ($dw - (Px 16) - $btnDevScan.Width) (Px 94))
    $btnDevPair.Location = (Pt ($btnDevScan.Left - (Px 8) - $btnDevPair.Width) (Px 94))
    $searchBox.Location = (Pt (Px 16) (Px 94))
    $searchBox.Size = Sz ($btnDevPair.Left - (Px 8) - (Px 16)) (Px 30)
    Fit-InputField $searchBox
    $pairPanel.Visible = [bool]$script:pairOpen
    if ($script:pairOpen) {
      $pairPanel.Location = (Pt (Px 16) (Px 134))
      $pairPanel.Size = Sz ($dw - (Px 32)) $pairH
      $pw = $pairPanel.ClientSize.Width
      $pairHint.Location = (Pt (Px 10) (Px 9))
      $pairHint.Size = Sz ($pw - (Px 20)) (Px 18)
      $btnPairGo.Location = (Pt ($pw - (Px 10) - $btnPairGo.Width) (Px 33))
      $pairCodeBox.Location = (Pt ($btnPairGo.Left - (Px 8) - (Px 118)) (Px 33))
      $pairCodeBox.Size = Sz (Px 118) (Px 30)
      Fit-InputField $pairCodeBox
      $pairAddrBox.Location = (Pt (Px 10) (Px 33))
      $pairAddrBox.Size = Sz ($pairCodeBox.Left - (Px 8) - (Px 10)) (Px 30)
      Fit-InputField $pairAddrBox
      $pairStatus.Location = (Pt (Px 10) (Px 71))
      $pairStatus.Size = Sz ($pw - (Px 20)) (Px 18)
    }
    $devFlow.Location = (Pt (Px 16) $(if ($script:pairOpen) { (Px 134) + $pairH + (Px 8) } else { (Px 134) }))
    $devFlow.Size = Sz ($dw - (Px 32)) (Px 72)

    $logTop = $devTop + $devH + (Px 12)
    $logPanel.Location = (Pt (Px 16) $logTop)
    $logPanel.Size = Sz $avail ($body.ClientSize.Height - $logTop - (Px 16))
    $lw = $logPanel.ClientSize.Width
    $lh = $logPanel.ClientSize.Height
    $logLabel.Location = (Pt (Px 14) (Px 14))
    $logRecent.Location = (Pt ($lw - (Px 14) - $logRecent.Width) (Px 14))
    $logBox.Location = (Pt (Px 14) (Px 38))
    $logBox.Size = Sz ($lw - (Px 28)) ($lh - (Px 52))
  }

  function Size-Form {
    $n = $script:features.Count
    if ($n -eq 0) { return }
    $cols = [Math]::Min($n, 3)
    $target = $cols * (Px 444) + (Px 36)
    $minW = Px 480; $maxW = Px 980
    if ($target -lt $minW) { $target = $minW }
    if ($target -gt $maxW) { $target = $maxW }
    if ($form.Width -lt $target) { $form.Width = $target }
  }

  function Update-FeatureMeta {
    $run = @($script:features | Where-Object { $_.running }).Count
    $featMetaLbl.Text = $UI.featMeta -f $script:features.Count, $run
  }

  function Layout-All {
    $cw = $form.ClientSize.Width
    $ch = $form.ClientSize.Height
    $hh = Px 68
    $header.Location = (Pt 0 0); $header.Size = Sz $cw $hh
    $divider.Location = (Pt 0 $hh); $divider.Size = Sz $cw 1
    $by = $hh + 1
    $body.Location = (Pt 0 $by); $body.Size = Sz $cw ($ch - $by)
    $featTitleLbl.Location = (Pt (Px 16) (Px 16))
    $featMetaLbl.Location = (Pt ($cw - (Px 16) - $featMetaLbl.Width) (Px 17))
    $btnRefresh.Location = (Pt ($cw - (Px 16) - $btnRefresh.Width) (Px 19))
    $chkStartup.Location = (Pt ($btnRefresh.Left - (Px 12) - $chkStartup.Width) (Px 25))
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
    Update-FeatureMeta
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
      $mi.Add_Click({ param($sender, $e) Invoke-Toggle $sender.Tag })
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
    if ($script:portScan) {
      try { if ($script:portScan.proc -and -not $script:portScan.proc.HasExited) { $script:portScan.proc.Kill() } } catch {}
    }
    try { Stop-AllForExit } catch { Log ('exit stop error: ' + $_.Exception.Message) }
    $ni.Visible = $false
    $ni.Dispose()
    [System.Windows.Forms.Application]::Exit()
  }

  $form.Add_FormClosing({
    param($sender, $e)
    if (-not $script:exiting) { $e.Cancel = $true; $form.Hide() }
  })
  $form.Add_Resize({ param($sender, $e) try { Layout-All } catch {} })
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
  $script:devTick = 0
  $script:timer.Add_Tick({
    param($sender, $e)
    try { Update-PortScan } catch { Log ('port scan tick failed: ' + $_.Exception.Message) }
    try { Refresh-All } catch { Log ('tick: ' + $_.Exception.Message) }
    $script:devTick++
    if ($script:devTick -ge 5 -and -not $DemoDevices) {
      $script:devTick = 0
      try { Refresh-Devices } catch { Log ('auto scan devices failed: ' + $_.Exception.Message) }
    }
  })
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
