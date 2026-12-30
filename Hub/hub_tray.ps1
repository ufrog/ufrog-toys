# uFrog Toys - Windows Tray UI (PowerShell 5.1 + WinForms, pure ASCII + CRLF)
# UI standard lives in hub_theme.ps1: tokens (colors/fonts/metrics) and all
# reusable primitives. This file only composes them into the workspace shell.
param([switch]$TrayOnly, [switch]$SelfShot, [switch]$DemoDevices, [string]$ShotFeature, [switch]$ShotPair)
$ErrorActionPreference = 'Stop'

# Must run before WinForms creates any control, otherwise Windows bitmap-scales
# the whole form on high-DPI displays and clips CJK text.
if (-not ('HubNative' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HubNative {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern uint GetDpiForSystem();
  [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);
  private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
  [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int maxCount);
  [DllImport("user32.dll")] private static extern int GetWindowTextLength(IntPtr hWnd);
  public static string FindWindowByTitle(string keyword) {
    string found = null;
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      if (!IsWindowVisible(h)) return true;
      int len = GetWindowTextLength(h);
      if (len <= 0) return true;
      StringBuilder sb = new StringBuilder(len + 1);
      GetWindowText(h, sb, sb.Capacity);
      string t = sb.ToString();
      if (t.IndexOf(keyword, StringComparison.OrdinalIgnoreCase) >= 0) { found = t; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
}
'@
}
# WMI process enumeration is slow (hundreds of ms, seconds under load). Run it
# on a ThreadPool worker and let the UI thread only read the cached result.
if (-not ('HubProcScan' -as [type])) {
  Add-Type -ReferencedAssemblies @('System.Management') -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Management;
using System.Threading;
public static class HubProcScan {
  private static string[] _rows = new string[0];
  private static DateTime _at = DateTime.MinValue;
  private static int _busy = 0;
  public static void RefreshSync() {
    List<string> list = new List<string>();
    using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT ProcessId, CommandLine FROM Win32_Process")) {
      foreach (ManagementObject o in s.Get()) {
        using (o) {
          string cl = o["CommandLine"] as string;
          if (!string.IsNullOrEmpty(cl)) list.Add(Convert.ToString(o["ProcessId"]) + "\t" + cl);
        }
      }
    }
    _rows = list.ToArray();
    _at = DateTime.UtcNow;
  }
  public static void Request() {
    if (Interlocked.Exchange(ref _busy, 1) != 0) return;
    ThreadPool.QueueUserWorkItem(delegate(object state) {
      try { RefreshSync(); } catch { }
      finally { Interlocked.Exchange(ref _busy, 0); }
    });
  }
  public static string[] Rows { get { return _rows; } }
  public static DateTime AtUtc { get { return _at; } }
}
'@
}
[void][HubNative]::SetProcessDPIAware()
try { [void][HubNative]::SetCurrentProcessExplicitAppUserModelID('Ufrog.Toys') } catch {}
$script:scale = 1.0
try { $script:scale = [Math]::Max(1.0, [HubNative]::GetDpiForSystem() / 96.0) } catch {
  $lp = (Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name LogPixels -ErrorAction SilentlyContinue).LogPixels
  if ($lp) { $script:scale = [Math]::Max(1.0, [double]$lp / 96.0) }
}

$BASE = $PSScriptRoot
$ROOT = Split-Path -Parent $BASE
$ERRLOG = Join-Path $BASE 'hub_tray.log'
$UIFILE = Join-Path $BASE 'hub_ui.json'
$DEVSCAN_OUT = Join-Path $BASE 'devscan.json'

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
  try { [System.Windows.Forms.Application]::EnableVisualStyles() } catch {}
  try { [System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false) } catch {}

  $UI = Get-Content -Raw -Encoding UTF8 -LiteralPath $UIFILE | ConvertFrom-Json
  . (Join-Path $BASE 'hub_theme.ps1')

  $HGDIR = Join-Path $ROOT 'HG'
  $SELFILE = Join-Path $HGDIR 'selected.txt'
  try { . (Join-Path $HGDIR 'hg_devices.ps1') } catch { Log ('load hg_devices failed: ' + $_.Exception.Message) }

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
        }
      } catch { Log ('bad feature.json ' + $file + ': ' + $_.Exception.Message) }
    }
    return @($list | Sort-Object { $_.name })
  }

  function Update-Status([bool]$request = $true) {
    if ($request) { try { [HubProcScan]::Request() } catch {} }
    $rows = @([HubProcScan]::Rows)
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
        foreach ($row in $rows) {
          $tab = $row.IndexOf("`t")
          if ($tab -lt 0) { continue }
          if ($re.IsMatch($row.Substring($tab + 1))) {
            $f.running = $true; $f.pid = [int]$row.Substring(0, $tab); break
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
    if (-not $f -or $f.pending) { return }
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
    $blue = New-Object System.Drawing.SolidBrush((TCol 'accent'))
    $white = New-Object System.Drawing.SolidBrush((TCol 'surface'))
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

  # ---- Window shell: full-width header + left nav + right content ----
  $m = $global:UFrogTheme.metrics
  $form = New-Object System.Windows.Forms.Form
  $form.Text = $UI.title
  $form.Icon = Get-AppIcon
  $form.ShowIcon = $true
  $form.Width = (Px 924); $form.Height = (Px 700)
  $form.MinimumSize = Sz (Px 680) (Px 620)
  $form.StartPosition = 'CenterScreen'
  $form.BackColor = TCol 'bg'
  $form.Font = TFont 'body'
  $form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
  $form.ShowInTaskbar = $true

  $header = New-Object System.Windows.Forms.Panel
  $header.BackColor = TCol 'surface'

  $logo = New-UiSurface (Px 9) 'accent' 'accent'
  $logo.Size = Sz (Px 34) (Px 34); $logo.Location = (Pt (Px 18) (Px 17))
  foreach ($spec in @(@(9, 10, 16), @(9, 17, 16), @(9, 24, 10))) {
    $bar = New-Object System.Windows.Forms.Panel
    $bar.Size = Sz (Px $spec[2]) (Px 3); $bar.Location = (Pt (Px $spec[0]) (Px $spec[1]))
    $bar.BackColor = TCol 'surface'
    $logo.Controls.Add($bar)
  }
  $titleLbl = New-UiLabel $UI.title 'title' 'text'
  $titleLbl.Location = (Pt (Px 64) (Px 13))
  $subLbl = New-UiLabel $UI.subtitle 'caption' 'sub'
  $subLbl.Location = (Pt (Px 64) (Px 42))
  $btnRefresh = New-UiButton $UI.refresh 64 'secondary'
  $chkStartup = New-Object System.Windows.Forms.CheckBox
  $chkStartup.Text = $UI.startup; $chkStartup.AutoSize = $true
  $chkStartup.Font = TFont 'body'; $chkStartup.ForeColor = TCol 'body'
  $header.Controls.AddRange(@($logo, $titleLbl, $subLbl, $btnRefresh, $chkStartup))
  $form.Controls.Add($header)

  $divider = New-UiDivider
  $form.Controls.Add($divider)

  $mainRow = New-Object System.Windows.Forms.Panel
  $mainRow.BackColor = TCol 'bg'
  $form.Controls.Add($mainRow)

  # Left navigation: one item per feature, dot = enabled state.
  $navPanel = New-Object System.Windows.Forms.Panel
  $navPanel.BackColor = TCol 'navBg'
  $mainRow.Controls.Add($navPanel)
  $navHeadWrap = New-Object System.Windows.Forms.Panel
  $navHeadWrap.BackColor = TCol 'navBg'
  $navHeadWrap.Location = (Pt (Px 12) (Px 14))
  $navHead = New-UiLabel $UI.featSection 'caption' 'muted'
  $navHead.Location = (Pt (Px 12) 0)
  $navHeadWrap.Controls.Add($navHead)
  $navList = New-Object System.Windows.Forms.FlowLayoutPanel
  $navList.FlowDirection = [System.Windows.Forms.FlowDirection]::TopDown
  $navList.WrapContents = $false; $navList.AutoScroll = $true
  $navList.Padding = Pad 0 0 0 0; $navList.BackColor = TCol 'navBg'
  $navPanel.Controls.AddRange(@($navHeadWrap, $navList))
  $script:navItems = @{}

  # Right content: action bar + feature panel + live log.
  $contentPanel = New-Object System.Windows.Forms.Panel
  $contentPanel.BackColor = TCol 'bg'
  $mainRow.Controls.Add($contentPanel)

  $actionBar = New-UiSurface (Px $m.radiusSurface) 'line' 'surface'
  $abTitle = New-UiLabel '' 'heading' 'text'
  $abTitle.Location = (Pt (Px 16) (Px 10))
  $abDesc = New-UiLabel '' 'caption' 'sub'
  $abDesc.Location = (Pt (Px 16) (Px 34))
  $abDesc.AutoSize = $false; $abDesc.AutoEllipsis = $true
  $abBadge = New-UiBadge $UI.stopped 'stopped'
  $btnToggle = New-UiButton $UI.start 96 'primary'
  $btnOpenDir = New-UiButton $UI.openDir 92 'secondary'
  $btnViewLog = New-UiButton $UI.log 64 'secondary'
  $actionBar.Controls.AddRange(@($abTitle, $abDesc, $abBadge, $btnToggle, $btnOpenDir, $btnViewLog))

  # ---- Dedicated panel: HG device manager ----
  $devPanel = New-UiSurface (Px $m.radiusSurface) 'line' 'surface'
  $devTitleLbl = New-UiLabel $UI.devTitle 'subhead' 'text'
  $devTitleLbl.Location = (Pt (Px 16) (Px 18))
  $activeBar = New-UiSurface (Px $m.radiusCard) 'accentSoft' 'accentSoft'
  $devActiveLbl = New-UiLabel '' 'caption' 'accent'
  $devActiveLbl.AutoSize = $false
  $activeBar.Controls.Add($devActiveLbl)
  $searchBox = New-UiInput $UI.devHintSearch
  $txtDevSearch = $searchBox.Tag
  $txtDevSearch.Add_Enter({ param($s, $e) if ($s.Text -eq $UI.devHintSearch) { $s.Text = ''; $s.ForeColor = TCol 'text' } })
  $txtDevSearch.Add_Leave({
    param($s, $e)
    if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Text = $UI.devHintSearch; $s.ForeColor = TCol 'muted' }
  })
  $btnDevScan = New-UiButton $UI.devScan 100 'secondary'
  $btnDevPair = New-UiButton $UI.devPair 100 'secondary'
  $pairPanel = New-UiSurface (Px $m.radiusCard) 'lineBtn' 'surface'
  $pairPanel.Visible = $false
  $pairHint = New-UiLabel $UI.devPairHint 'caption' 'muted'
  $pairHint.AutoSize = $false; $pairHint.AutoEllipsis = $true
  $pairAddrBox = New-UiInput $UI.devPairAddr
  $txtPairAddr = $pairAddrBox.Tag
  $txtPairAddr.Add_Enter({ param($s, $e) if ($s.Text -eq $UI.devPairAddr) { $s.Text = ''; $s.ForeColor = TCol 'text' } })
  $txtPairAddr.Add_Leave({ param($s, $e) if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Text = $UI.devPairAddr; $s.ForeColor = TCol 'muted' } })
  $pairCodeBox = New-UiInput $UI.devPairCode
  $txtPairCode = $pairCodeBox.Tag
  $txtPairCode.Add_Enter({ param($s, $e) if ($s.Text -eq $UI.devPairCode) { $s.Text = ''; $s.ForeColor = TCol 'text' } })
  $txtPairCode.Add_Leave({ param($s, $e) if ([string]::IsNullOrWhiteSpace($s.Text)) { $s.Text = $UI.devPairCode; $s.ForeColor = TCol 'muted' } })
  $btnPairGo = New-UiButton $UI.devPairGo 72 'primary'
  $pairStatus = New-UiLabel $UI.devPairStatus 'caption' 'sub'
  $pairStatus.AutoSize = $false; $pairStatus.AutoEllipsis = $true
  $pairPanel.Controls.AddRange(@($pairHint, $pairAddrBox, $pairCodeBox, $btnPairGo, $pairStatus))
  $devCountLbl = New-UiLabel '' 'caption' 'sub'
  $devCountLbl.AutoSize = $false; $devCountLbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
  $lnkDevAll = New-UiButton $UI.devAll 52 'secondary'
  $lnkDevClear = New-UiButton $UI.devClear 52 'secondary'
  $devFlow = New-Object System.Windows.Forms.FlowLayoutPanel
  $devFlow.FlowDirection = [System.Windows.Forms.FlowDirection]::LeftToRight
  $devFlow.WrapContents = $true; $devFlow.AutoScroll = $true
  $devFlow.Padding = Pad 0 0 0 0; $devFlow.BackColor = TCol 'surface'
  $devPanel.Controls.AddRange(@($devTitleLbl, $devCountLbl, $lnkDevAll, $lnkDevClear,
    $activeBar, $searchBox, $btnDevScan, $btnDevPair, $pairPanel, $devFlow))

  # ---- Dedicated panel: TOPMOST status ----
  $topPanel = New-UiSurface (Px $m.radiusSurface) 'line' 'surface'
  $topTitle = New-UiLabel $UI.topmostTitle 'subhead' 'text'
  $topTag = New-UiTag $UI.topmostAdmin 'chipBg' 'sub'
  $topNotice = New-UiNotice $UI.topmostHint
  $topNotice.Tag.AutoSize = $false
  $topCard1 = New-UiStatCard $UI.topmostWindow $UI.topmostNoWindow 250 66
  $topCard2 = New-UiStatCard $UI.topmostProc $UI.topmostProcStopped 250 66
  $topPanel.Controls.AddRange(@($topTitle, $topTag, $topNotice, $topCard1, $topCard2))

  # ---- Live log (follows selected feature) ----
  $logUi = New-UiLogPanel ($UI.logTitle + ' - ' + $UI.title) $UI.logRecent
  $logPanel = $logUi.panel; $logLabel = $logUi.label; $logBox = $logUi.box
  $contentPanel.Controls.AddRange(@($actionBar, $devPanel, $topPanel, $logPanel))

  $script:devItems = New-Object System.Collections.ArrayList
  $script:devAdb = ''
  $script:devSig = ''
  $script:devScanProc = $null
  $script:devScanAt = [DateTime]::MinValue
  $script:devScanRead = [DateTime]::MinValue
  $script:devScanManual = $false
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
    $script:devScanManual = $false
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
      if ($mode -eq 'pair') { $pairStatus.ForeColor = TCol 'danger'; $pairStatus.Text = $UI.devPairNoPort }
      return
    }
    if ($mode -eq 'pair') {
      $btnPairGo.Enabled = $false; Style-UiButton $btnPairGo 'disabled'
      $pairStatus.ForeColor = TCol 'accent'; $pairStatus.Text = $UI.devPairLocating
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
          $pairStatus.ForeColor = TCol 'ok'; $pairStatus.Text = ($UI.devPairLinked -f $linked)
          try { Start-DevScan $true } catch { Log ('pair refresh failed: ' + $_.Exception.Message) }
        } else {
          $pairStatus.ForeColor = TCol 'danger'; $pairStatus.Text = $UI.devPairNoPort
        }
      } else {
        if ($linked) { try { Start-DevScan $true } catch { Log ('scan refresh failed: ' + $_.Exception.Message) } }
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
    if ($it.checked) { Style-UiSurface $card 'accentLine' 'accentSoft' }
    else { Style-UiSurface $card 'line' 'surface' }
    $card.Tag.cb.Invalidate(); $card.Tag.ic.Invalidate()
    Save-DevSelection
  }

  function New-DevCard($it, [int]$cardW) {
    $card = New-UiSurface (Px $m.radiusCard) $(if ($it.checked) { 'accentLine' } else { 'line' }) $(if ($it.checked) { 'accentSoft' } else { 'surface' })
    $card.Size = Sz $cardW (Px 62)
    $card.Margin = Pad 0 0 (Px 10) (Px 10)
    $cb = New-Object System.Windows.Forms.Panel
    $cb.Size = Sz (Px 18) (Px 18); $cb.Location = (Pt (Px 10) (Px 22)); $cb.Tag = $it
    $cb.Add_Paint({
      param($s, $e)
      $g = $e.Graphics; $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
      $on = [bool]$s.Tag.checked
      $p = [HubUi]::RoundPath(($s.Width - 1), ($s.Height - 1), (Px 5))
      $br = New-Object System.Drawing.SolidBrush($(if ($on) { TCol 'accent' } else { TCol 'surface' }))
      $g.FillPath($br, $p); $br.Dispose()
      $pen = New-Object System.Drawing.Pen($(if ($on) { TCol 'accent' } else { TCol 'lineBtn' }), 1)
      $g.DrawPath($pen, $p); $pen.Dispose(); $p.Dispose()
      if ($on) {
        $wp = New-Object System.Drawing.Pen((TCol 'surface'), 2)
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
      $p = [HubUi]::RoundPath($s.Width, $s.Height, (Px 8))
      $br = New-Object System.Drawing.SolidBrush($(if ($item.checked) { TCol 'surface' } else { TCol 'softBg' }))
      $g.FillPath($br, $p); $br.Dispose(); $p.Dispose()
      $pen = New-Object System.Drawing.Pen($(if ($item.online) { TCol 'accent' } else { TCol 'muted' }), 1.4)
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
    $nm = New-UiLabel $it.label 'button' $(if ($it.online) { 'text' } else { 'sub' })
    $nm.Location = (Pt 0 0); $nm.Size = Sz $info.Width (Px 20); $nm.Tag = $it
    $sr = New-UiLabel $it.status 'caption' $(if ($it.online) { 'ok' } else { 'muted' })
    $sr.AutoSize = $false; $sr.AutoEllipsis = $true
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
    foreach ($c in @($devFlow.Controls)) { Remove-UiControl $c }
    $devFlow.Controls.Clear()
    $q = $txtDevSearch.Text.Trim()
    if ($q -eq $UI.devHintSearch) { $q = '' }
    $shown = @($script:devItems | Where-Object {
      ($q -eq '') -or ($_.label -like ('*' + $q + '*')) -or ($_.serial -like ('*' + $q + '*'))
    })
    if ($shown.Count -eq 0) {
      $msg = New-UiLabel $(if ($script:devItems.Count -eq 0) { $UI.devEmpty } else { $UI.devNoMatch }) 'caption' 'muted'
      $msg.Margin = Pad (Px 4) (Px 20) 0 0
      $devFlow.Controls.Add($msg)
      Update-DevCounters
      return
    }
    $cardW = Px 268
    foreach ($it in $shown) { $devFlow.Controls.Add((New-DevCard $it $cardW)) }
    Update-DevCounters
  }

  # adb connect / mdns / getprop can block for many seconds on stale endpoints.
  # Run the whole discovery in a hidden child process and consume its JSON here.
  function Start-DevScan([bool]$force = $false) {
    if (-not (Get-Command HG-Scan-Devices -ErrorAction SilentlyContinue)) { return }
    if (-not $script:devAdb) { $script:devAdb = HG-Find-Adb }
    $proc = $script:devScanProc
    if ($proc) {
      $exited = $false
      try { $exited = $proc.HasExited } catch { $exited = $true }
      $age = ((Get-Date) - $script:devScanAt).TotalSeconds
      if (-not $exited -and $age -lt 45) {
        if (-not $force) { return }
        try { $proc.Kill() } catch {}
        $script:devScanProc = $null
      } elseif ($exited -or $age -ge 45) { $script:devScanProc = $null }
    }
    try {
      $psExe = Join-Path $PSHOME 'powershell.exe'
      $helper = Join-Path $BASE 'hub_devscan.ps1'
      $argLine = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Quote-Arg $helper),
        '-Adb', (Quote-Arg $script:devAdb), '-Base', (Quote-Arg $HGDIR),
        '-Selected', (Quote-Arg $SELFILE), '-Out', (Quote-Arg $DEVSCAN_OUT),
        '-UiFile', (Quote-Arg $UIFILE)) -join ' '
      $script:devScanProc = Start-Process -FilePath $psExe -ArgumentList $argLine -WindowStyle Hidden -PassThru
      $script:devScanAt = Get-Date
    } catch { Log ('dev scan spawn failed: ' + $_.Exception.Message) }
  }

  function Apply-DevScan {
    if ($script:devScanManual -and $script:devScanProc) {
      $dead = $false; try { $dead = $script:devScanProc.HasExited } catch { $dead = $true }
      if ($dead -and ((Get-Date) - $script:devScanAt).TotalSeconds -ge 45) {
        $script:devScanManual = $false; $script:devScanProc = $null
        $btnDevScan.Text = $UI.devScan; $btnDevScan.Enabled = $true; Style-UiButton $btnDevScan 'secondary'
      }
    }
    if (-not (Test-Path -LiteralPath $DEVSCAN_OUT)) { return }
    $fi = Get-Item -LiteralPath $DEVSCAN_OUT -ErrorAction SilentlyContinue
    if (-not $fi -or $fi.LastWriteTimeUtc -le $script:devScanRead) { return }
    $script:devScanRead = $fi.LastWriteTimeUtc
    $raw = ''
    try { $raw = [System.IO.File]::ReadAllText($DEVSCAN_OUT, [System.Text.Encoding]::UTF8) } catch { return }
    if (-not $raw) { return }
    $items = @()
    try { $items = @(ConvertFrom-Json -InputObject $raw) } catch { Log ('dev scan parse failed: ' + $_.Exception.Message); return }
    $sig = ($items | ForEach-Object {
      $_.serial + '|' + $_.label + '|' + $_.kind + '|' + [string]$_.online + '|' + [string]$_.checked + '|' + $_.status
    }) -join ';'
    if ($sig -ne $script:devSig -or $script:devItems.Count -ne $items.Count) {
      $script:devSig = $sig
      $script:devItems = New-Object System.Collections.ArrayList
      foreach ($it in $items) { [void]$script:devItems.Add($it) }
      Rebuild-DevList
    }
    if ($script:devScanManual) {
      $script:devScanManual = $false
      $btnDevScan.Text = $UI.devScan; $btnDevScan.Enabled = $true; Style-UiButton $btnDevScan 'secondary'
    }
  }

  $txtDevSearch.Add_TextChanged({ param($s, $e) Rebuild-DevList })
  $btnDevScan.Add_Click({
    param($s, $e)
    $s.Text = $UI.devScanning; $s.Enabled = $false; Style-UiButton $s 'disabled'; $form.Refresh()
    $script:devScanManual = $true
    try { Start-DevScan $true } catch { Log ('scan devices failed: ' + $_.Exception.Message) }
    $offDev = @($script:devItems | Where-Object { (-not $_.online) -and ($_.serial -match '^[0-9A-Za-z_.\-]+:\d+$') })
    if ($offDev.Count -gt 0) {
      $hostIp = $offDev[0].serial -replace ':\d+$', ''
      # Loopback is the local Androws emulator: probing 30000-61000 here only
      # picks up unrelated Windows services and leaves stale adb connections.
      if ($hostIp -ne '127.0.0.1' -and $hostIp -ne 'localhost' -and (Test-HostAlive $hostIp)) {
        Start-PortScan $hostIp 'scan'
      }
    }
  })

  $btnDevPair.Add_Click({
    param($s, $e)
    $script:pairOpen = -not $script:pairOpen
    $s.Text = $(if ($script:pairOpen) { $UI.devPairClose } else { $UI.devPair })
    if ($script:pairOpen -and $form.Height -lt (Px 840)) { $form.Height = Px 840 }
    Layout-Content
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
    $pairStatus.ForeColor = TCol 'accent'; $pairStatus.Text = $UI.devPairing; $form.Refresh()
    $res = $null
    try { $res = HG-Pair-Device $script:devAdb $addr $code } catch { $res = @{ ok = $false; reason = 'adb'; message = $_.Exception.Message } }
    $s.Enabled = $true; Style-UiButton $s 'primary'
    if ($res.ok) {
      $pairStatus.ForeColor = TCol 'ok'; $pairStatus.Text = $UI.devPairOk
      $txtPairAddr.Text = $UI.devPairAddr; $txtPairAddr.ForeColor = TCol 'muted'
      $txtPairCode.Text = $UI.devPairCode; $txtPairCode.ForeColor = TCol 'muted'
      Log ('pair ok: ' + $addr)
      Start-PortScan ($addr -replace ':\d+$', '') 'pair'
    } else {
      $map = @{ empty = $UI.devPairEmpty; addr = $UI.devPairBadAddr; code = $UI.devPairBadCode }
      if ($map.ContainsKey($res.reason)) { $msg = $map[$res.reason] }
      else { $msg = ($UI.devPairFail -f $(if ($res.message) { $res.message } else { 'adb pair failed' })) }
      $pairStatus.ForeColor = TCol 'danger'; $pairStatus.Text = $msg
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

  $btnToggle.Add_Click({ param($s, $e) Invoke-Toggle $script:selected })
  $btnOpenDir.Add_Click({
    param($s, $e)
    $d2 = $script:selected.dir
    try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $d2 + '"') }
    catch { try { Invoke-Item -LiteralPath $d2 } catch { Log ('open dir failed: ' + $_.Exception.Message) } }
  })
  $btnViewLog.Add_Click({
    param($s, $e)
    $lg = $script:selected.log
    if ($lg -and (Test-Path -LiteralPath $lg)) {
      try { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $lg + '"') } catch {}
    } else {
      [System.Windows.Forms.MessageBox]::Show($UI.noLog)
    }
  })

  # ---- Feature composition: nav item, action bar, dedicated panel ----
  function Select-Feature($f) {
    if (-not $f) { return }
    $script:selected = $f
    $abTitle.Text = $f.name
    $prop = $UI.featDesc.PSObject.Properties[$f.id]
    $abDesc.Text = $(if ($prop) { [string]$prop.Value } else { $f.desc })
    Update-NavSelection
    Update-Cards
    Update-Log
    Update-TopPanel
    Layout-Content
  }

  function Style-NavItem($item, [bool]$selected) {
    if ($null -eq $item -or $null -eq $item.Tag) { return }
    $item.BackColor = TCol $(if ($selected) { 'surface' } else { 'navBg' })
    $item.Tag.name.ForeColor = TCol $(if ($selected) { 'accent' } else { 'body' })
  }

  function Build-Nav {
    foreach ($c in @($navList.Controls)) { Remove-UiControl $c }
    $navList.Controls.Clear()
    $script:navItems = @{}
    $w = $navPanel.Width - (Px ($m.navPadX * 2))
    foreach ($f in $script:features) {
      $item = New-Object System.Windows.Forms.Panel
      $item.Size = Sz $w (Px $m.navItemH)
      $item.Margin = Pad 0 0 0 (Px $m.navGap)
      Bind-Round $item (Px $m.navRadius)
      $dot = New-UiDot $f.running
      $dot.Location = (Pt (Px $m.navItemPadX) (Px 16))
      $name = New-UiLabel $f.name 'nav' 'body'
      $name.Location = (Pt (Px 28) (Px 10))
      $name.Size = Sz ($w - (Px 40)) (Px 20)
      $item.Controls.AddRange(@($dot, $name))
      $item.Tag = @{ feature = $f; dot = $dot; name = $name }
      $item.Add_Click({ param($s, $e) Select-Feature $s.Tag.feature })
      $dot.Add_Click({ param($s, $e) Select-Feature $s.Parent.Tag.feature })
      $name.Add_Click({ param($s, $e) Select-Feature $s.Parent.Tag.feature })
      $navList.Controls.Add($item)
      $script:navItems[$f.id] = $item
    }
    Update-NavSelection
  }

  function Update-NavSelection {
    foreach ($f in $script:features) {
      $item = $script:navItems[$f.id]
      if (-not $item) { continue }
      Style-NavItem $item ($script:selected -and $script:selected.id -eq $f.id)
      Set-UiDot $item.Tag.dot $f.running
    }
  }

  function Update-TopPanel {
    $f = $script:selected
    if (-not $f -or $f.id -ne 'topmost') { return }
    $title = ''
    try { $title = [HubNative]::FindWindowByTitle([string]$UI.topmostKeyword) } catch {}
    if ([string]::IsNullOrWhiteSpace($title)) { $title = $UI.topmostNoWindow }
    $topCard1.Tag.value.Text = $title
    if ($f.running) { $topCard2.Tag.value.Text = ($UI.topmostProcRunning -f $f.pid) }
    else { $topCard2.Tag.value.Text = $UI.topmostProcStopped }
  }

  function Layout-ActionBar {
    $right = $actionBar.ClientSize.Width - (Px 16)
    $btnViewLog.Location = (Pt ($right - $btnViewLog.Width) (Px 16))
    $btnOpenDir.Location = (Pt ($btnViewLog.Left - (Px 8) - $btnOpenDir.Width) (Px 16))
    $btnToggle.Location = (Pt ($btnOpenDir.Left - (Px 8) - $btnToggle.Width) (Px 16))
    $abBadge.Location = (Pt ($btnToggle.Left - (Px 8) - $abBadge.Width) (Px 19))
    $abDesc.Size = Sz ([Math]::Max((Px 100), $abBadge.Left - (Px 32))) (Px 18)
    $abTitle.Size = Sz ($actionBar.ClientSize.Width - (Px 32)) (Px 22)
  }

  function Layout-DevPanel {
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
    Fit-UiInput $searchBox
    $pairPanel.Visible = [bool]$script:pairOpen
    if ($script:pairOpen) {
      $pairPanel.Location = (Pt (Px 16) (Px 134))
      $pairPanel.Size = Sz ($dw - (Px 32)) (Px 102)
      $pw = $pairPanel.ClientSize.Width
      $pairHint.Location = (Pt (Px 10) (Px 9))
      $pairHint.Size = Sz ($pw - (Px 20)) (Px 18)
      $btnPairGo.Location = (Pt ($pw - (Px 10) - $btnPairGo.Width) (Px 33))
      $pairCodeBox.Location = (Pt ($btnPairGo.Left - (Px 8) - (Px 118)) (Px 33))
      $pairCodeBox.Size = Sz (Px 118) (Px 30)
      Fit-UiInput $pairCodeBox
      $pairAddrBox.Location = (Pt (Px 10) (Px 33))
      $pairAddrBox.Size = Sz ($pairCodeBox.Left - (Px 8) - (Px 10)) (Px 30)
      Fit-UiInput $pairAddrBox
      $pairStatus.Location = (Pt (Px 10) (Px 71))
      $pairStatus.Size = Sz ($pw - (Px 20)) (Px 18)
    }
    $devFlow.Location = (Pt (Px 16) $(if ($script:pairOpen) { (Px 134) + (Px 102) + (Px 8) } else { (Px 134) }))
    $devFlow.Size = Sz ($dw - (Px 32)) (Px 72)
  }

  function Layout-TopPanel {
    $tw = $topPanel.ClientSize.Width
    $topTitle.Location = (Pt (Px 16) (Px 15))
    $topTag.Location = (Pt ($topTitle.Right + (Px 10)) (Px 14))
    $topNotice.Location = (Pt (Px 16) (Px 48))
    $topNotice.Size = Sz ($tw - (Px 32)) (Px 36)
    $topNotice.Tag.Location = (Pt (Px 12) (Px 8))
    $topNotice.Tag.Size = Sz ($topNotice.Width - (Px 24)) (Px 20)
    $cardW = [int][Math]::Floor(($tw - (Px 32) - (Px 8)) / 2)
    $topCard1.Location = (Pt (Px 16) (Px 96))
    $topCard1.Size = Sz $cardW (Px 66)
    $topCard2.Location = (Pt ((Px 16) + $cardW + (Px 8)) (Px 96))
    $topCard2.Size = Sz $cardW (Px 66)
    foreach ($c in @($topCard1, $topCard2)) { $c.Tag.value.Size = Sz ($c.Width - (Px 24)) (Px 20) }
  }

  function Layout-LogPanel {
    $lw = $logPanel.ClientSize.Width
    $lh = $logPanel.ClientSize.Height
    $logLabel.Location = (Pt (Px 14) (Px 14))
    $logUi.recent.Location = (Pt ($lw - (Px 14) - $logUi.recent.Width) (Px 14))
    $logBox.Location = (Pt (Px 14) (Px 38))
    $logBox.Size = Sz ($lw - (Px 28)) ($lh - (Px 52))
  }

  function Layout-Content {
    $cw = $contentPanel.ClientSize.Width
    $ch = $contentPanel.ClientSize.Height
    $pad = Px $m.contentPad
    $gap = Px $m.contentGap
    $innerW = $cw - 2 * $pad
    if ($innerW -lt (Px 100)) { return }
    $actionBar.Location = (Pt $pad $pad)
    $actionBar.Size = Sz $innerW (Px $m.actionH)
    Layout-ActionBar
    $curY = $pad + (Px $m.actionH) + $gap
    $showDev = ($script:selected -and $script:selected.id -eq 'hg')
    $showTop = ($script:selected -and $script:selected.id -eq 'topmost')
    $devPanel.Visible = $showDev
    $topPanel.Visible = $showTop
    if ($showDev) {
      $devH = $(if ($script:pairOpen) { Px 330 } else { Px 220 })
      $devPanel.Location = (Pt $pad $curY)
      $devPanel.Size = Sz $innerW $devH
      Layout-DevPanel
      $curY += $devH + $gap
    } elseif ($showTop) {
      $topPanel.Location = (Pt $pad $curY)
      $topPanel.Size = Sz $innerW (Px 178)
      Layout-TopPanel
      $curY += (Px 178) + $gap
    }
    $logH = [Math]::Max((Px 80), $ch - $curY - $pad)
    $logPanel.Location = (Pt $pad $curY)
    $logPanel.Size = Sz $innerW $logH
    Layout-LogPanel
  }

  function Layout-All {
    $cw = $form.ClientSize.Width
    $ch = $form.ClientSize.Height
    $hh = Px $m.headerH
    $header.Location = (Pt 0 0); $header.Size = Sz $cw $hh
    $divider.Location = (Pt 0 $hh); $divider.Size = Sz $cw 1
    $by = $hh + 1
    $mainRow.Location = (Pt 0 $by); $mainRow.Size = Sz $cw ($ch - $by)
    $navPanel.Location = (Pt 0 0); $navPanel.Size = Sz (Px $m.navW) $mainRow.Height
    $navHeadWrap.Size = Sz ($navPanel.Width - (Px ($m.navPadX * 2))) (Px 20)
    $navList.Location = (Pt (Px $m.navPadX) (Px 40))
    $navList.Size = Sz ($navPanel.Width - (Px ($m.navPadX * 2))) ($navPanel.Height - (Px 56))
    $contentPanel.Location = (Pt (Px $m.navW) 0)
    $contentPanel.Size = Sz ($cw - (Px $m.navW)) $mainRow.Height
    $btnRefresh.Location = (Pt ($cw - (Px 16) - $btnRefresh.Width) (Px 19))
    $chkStartup.Location = (Pt ($btnRefresh.Left - (Px 12) - $chkStartup.Width) (Px 25))
    foreach ($f in $script:features) {
      $item = $script:navItems[$f.id]
      if ($item) { $item.Width = $navList.Width - (Px 2) }
    }
    Layout-Content
  }

  function Update-Cards {
    $f = $script:selected
    if ($f) {
      if ($f.pending) {
        $mid = $(if ($f.pending -eq 'start') { $UI.starting } else { $UI.stopping })
        Set-UiBadge $abBadge $mid 'pending'
        $btnToggle.Text = $mid
        $btnToggle.Enabled = $false
        Style-UiButton $btnToggle 'disabled'
      } else {
        if ($f.running) {
          Set-UiBadge $abBadge ($UI.running + '  ' + $UI.pid + ' ' + $f.pid) 'running'
        } else {
          Set-UiBadge $abBadge $UI.stopped 'stopped'
        }
        $btnToggle.Text = $(if ($f.running) { $UI.stop } else { $UI.start })
        $btnToggle.Enabled = $true
        Style-UiButton $btnToggle 'primary'
      }
    }
    Update-NavSelection
    Layout-ActionBar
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
      try { [HubProcScan]::RefreshSync(); Update-Status $false } catch {}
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
    if ($script:devScanProc) {
      try { if (-not $script:devScanProc.HasExited) { $script:devScanProc.Kill() } } catch {}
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
  $form.Add_Resize({ param($sender, $e) try { Layout-All } catch { Log ('layout resize: ' + $_.Exception.Message) } })
  $form.Add_Shown({ param($sender, $e) try { Layout-All } catch { Log ('layout shown: ' + $_.Exception.Message) } })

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

  $script:tickBusy = $false
  function Refresh-All([bool]$quick = $false) {
    if ($script:tickBusy) { return }
    $script:tickBusy = $true
    try {
      Update-Status $true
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
      if (-not $quick) { Update-Log; Update-TopPanel }
    } finally { $script:tickBusy = $false }
  }
  $btnRefresh.Add_Click({ param($sender, $e) Build-Nav; $script:lastSig = ''; Refresh-All; Select-Feature $script:selected })

  $script:exiting = $false
  $script:selected = $null
  $script:lastSig = ''
  $script:features = @(Discover)
  Build-Nav
  if ($ShotFeature) {
    $pick = @($script:features | Where-Object { $_.id -eq $ShotFeature })
    if ($pick.Count -gt 0) { $script:selected = $pick[0] }
  }
  if (-not $script:selected -and $script:features.Count -gt 0) { $script:selected = $script:features[0] }
  try { [HubProcScan]::RefreshSync() } catch {}
  Update-Status $false
  Select-Feature $script:selected
  if ($DemoDevices) {
    [void]$script:devItems.Add([pscustomobject]@{ serial = '127.0.0.1:5555'; label = [string]$UI.emulator; kind = 'pc'; online = $true; checked = $true; status = '127.0.0.1:5555' + $UI.sep + $UI.online })
    [void]$script:devItems.Add([pscustomobject]@{ serial = '192.168.31.55:37011'; label = 'Redmi_K70'; kind = 'tablet'; online = $true; checked = $true; status = '192.168.31.55:37011' + $UI.sep + $UI.wireless })
    [void]$script:devItems.Add([pscustomobject]@{ serial = 'USB123456'; label = 'iPad_Air'; kind = 'phone'; online = $false; checked = $false; status = 'USB123456' + $UI.sep + $UI.offline })
    Rebuild-DevList
  } else {
    try { Remove-Item -LiteralPath $DEVSCAN_OUT -Force -ErrorAction SilentlyContinue } catch {}
    try { Start-DevScan $true } catch { Log ('initial device scan failed: ' + $_.Exception.Message) }
  }
  Refresh-All
  $script:timer = New-Object System.Windows.Forms.Timer
  $script:timer.Interval = 3000
  $script:devTick = 0
  $script:timer.Add_Tick({
    param($sender, $e)
    try { Apply-DevScan } catch { Log ('dev scan tick failed: ' + $_.Exception.Message) }
    try { Update-PortScan } catch { Log ('port scan tick failed: ' + $_.Exception.Message) }
    try { Refresh-All } catch { Log ('tick: ' + $_.Exception.Message) }
    $script:devTick++
    if ($script:devTick -ge 5 -and -not $DemoDevices) {
      $script:devTick = 0
      try { Start-DevScan } catch { Log ('auto scan devices failed: ' + $_.Exception.Message) }
    }
  })
  $script:timer.Start()
  $script:fast = New-Object System.Windows.Forms.Timer
  $script:fast.Interval = 600
  $script:fast.Add_Tick({ param($sender, $e) try { Refresh-All $true } catch { Log ('fast tick: ' + $_.Exception.Message) } })

  if ($SelfShot -and $ShotPair) {
    $script:pairOpen = $true
    $btnDevPair.Text = $UI.devPairClose
    if ($form.Height -lt (Px 840)) { $form.Height = Px 840 }
  }
  if ($SelfShot) {
    $form.StartPosition = 'Manual'
    $form.Location = (Pt (Px 20) (Px 20))
    $form.Show(); $form.Update()
    # Let the background device scan finish so real-device screenshots show the list.
    if (-not $DemoDevices) {
      $sw = [System.Diagnostics.Stopwatch]::StartNew()
      while ($sw.Elapsed.TotalSeconds -lt 15 -and -not (Test-Path -LiteralPath $DEVSCAN_OUT)) {
        Start-Sleep -Milliseconds 200
      }
      try { Apply-DevScan } catch {}
      Start-Sleep -Milliseconds 300
    }
    Layout-All
    Start-Sleep -Milliseconds 400
    $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
    $shotName = $(if ($ShotPair) { 'ui_self_pair.png' } elseif ($ShotFeature) { 'ui_self_' + $ShotFeature + '.png' } else { 'ui_self.png' })
    $bmp.Save((Join-Path $BASE $shotName), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    $form.Hide()
    if ($TrayOnly) {
      try { $ni.Visible = $false; $ni.Dispose() } catch {}
      [System.Windows.Forms.Application]::Exit()
      return
    }
  }
  if (-not $TrayOnly) { Show-Main }
  Log ('tray started, features=' + $script:features.Count)
  [System.Windows.Forms.Application]::Run()
} catch {
  Log ('FATAL: ' + $_.Exception.ToString())
  throw
}
