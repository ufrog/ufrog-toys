# uFrog Toys UI standard - design tokens and reusable WinForms primitives.
# PowerShell 5.1 + WinForms, pure ASCII + CRLF. Every control in the Hub must
# come from this module so color, typography, spacing and radius stay identical.
# Dot-source AFTER System.Windows.Forms / System.Drawing are loaded and $script:scale is set.

if (-not ('HubUi' -as [type])) {
  Add-Type -ReferencedAssemblies @('System.Drawing', 'System.Windows.Forms') -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
public class RoundInfo {
  public int Radius;
  public Color Border;
  public RoundInfo(int r, Color b) { Radius = r; Border = b; }
}
public static class HubUi {
  private static readonly System.Runtime.CompilerServices.ConditionalWeakTable<Control, RoundInfo> Meta =
    new System.Runtime.CompilerServices.ConditionalWeakTable<Control, RoundInfo>();
  public static GraphicsPath RoundPath(int w, int h, int r) {
    if (r < 1) r = 1;
    int d = Math.Min(w, h);
    if (r * 2 > d) r = (int)Math.Floor(d / 2.0);
    GraphicsPath p = new GraphicsPath();
    p.AddArc(0, 0, r * 2, r * 2, 180, 90);
    p.AddArc(w - r * 2, 0, r * 2, r * 2, 270, 90);
    p.AddArc(w - r * 2, h - r * 2, r * 2, r * 2, 0, 90);
    p.AddArc(0, h - r * 2, r * 2, r * 2, 90, 90);
    p.CloseFigure();
    return p;
  }
  public static void ApplyRound(Control c, int r) {
    if (c == null || c.Width <= 0 || c.Height <= 0) return;
    using (GraphicsPath p = RoundPath(c.Width, c.Height, r)) {
      Region old = c.Region;
      c.Region = new Region(p);
      if (old != null) old.Dispose();
    }
  }
  public static EventHandler RoundResizeHandler(int r) {
    return delegate(object s, EventArgs e) { ApplyRound((Control)s, r); };
  }
  // Single source of truth for rounded clip + 1px painted border. Both radius
  // and color live in C# so event handlers never depend on PowerShell scopes.
  public static void AttachRounded(Control c, int r, Color border) {
    if (c == null) return;
    Meta.Remove(c);
    Meta.Add(c, new RoundInfo(r, border));
    ApplyRound(c, r);
    c.Resize += delegate(object s, EventArgs e) {
      RoundInfo i;
      if (Meta.TryGetValue((Control)s, out i)) ApplyRound((Control)s, i.Radius);
    };
    c.Paint += delegate(object s, PaintEventArgs e) {
      Control cc = (Control)s;
      RoundInfo i;
      if (!Meta.TryGetValue(cc, out i) || cc.Width <= 1 || cc.Height <= 1) return;
      e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
      using (GraphicsPath p = RoundPath(cc.Width - 1, cc.Height - 1, i.Radius))
      using (Pen pen = new Pen(i.Border, 1))
        e.Graphics.DrawPath(pen, p);
    };
  }
  public static void SetBorder(Control c, Color border) {
    if (c == null) return;
    RoundInfo i;
    if (Meta.TryGetValue(c, out i)) { i.Border = border; c.Invalidate(); }
  }
  public static void Forget(Control c) {
    if (c != null) Meta.Remove(c);
  }
}
'@
}

$global:UFrogTheme = @{
  colors = @{
    bg = '#F5F7FB'
    surface = '#FFFFFF'
    navBg = '#EEF2F8'
    line = '#E8EBF0'
    lineBtn = '#DCE1E8'
    text = '#202124'
    body = '#3C4043'
    sub = '#5F6368'
    muted = '#9AA0A6'
    accent = '#1A73E8'
    accentHover = '#1765C1'
    accentPress = '#1254A3'
    accentSoft = '#F0F6FF'
    accentLine = '#B6D4FA'
    ok = '#1E8E3E'
    okSoft = '#E6F4EA'
    danger = '#C5221F'
    softBg = '#F7F9FC'
    chipBg = '#F1F3F6'
    iconBg = '#EEF4FF'
    disBg = '#F1F3F4'
    btnHover = '#E9F0FB'
    btnPress = '#DCE7F8'
  }
  metrics = @{
    headerH = 68
    navW = 196
    navPadX = 12
    navPadTop = 14
    navPadBottom = 16
    navItemH = 40
    navGap = 6
    navRadius = 8
    navItemPadX = 12
    actionH = 62
    contentPad = 16
    contentGap = 12
    radiusSurface = 12
    radiusCard = 8
    radiusControl = 8
    radiusBadge = 6
    btnH = 30
    inputH = 30
    dot = 8
    gap = 8
  }
  fonts = @{
    title = (New-Object System.Drawing.Font('Microsoft YaHei UI', 13, [System.Drawing.FontStyle]::Bold))
    heading = (New-Object System.Drawing.Font('Microsoft YaHei UI', 11.5, [System.Drawing.FontStyle]::Bold))
    subhead = (New-Object System.Drawing.Font('Microsoft YaHei UI', 11, [System.Drawing.FontStyle]::Bold))
    nav = (New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold))
    button = (New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold))
    body = (New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5))
    caption = (New-Object System.Drawing.Font('Microsoft YaHei UI', 9))
    log = (New-Object System.Drawing.Font('Consolas', 9))
  }
}

function Px([int]$v) { return [int][Math]::Round($v * $script:scale) }
function TCol([string]$key) {
  $hex = $global:UFrogTheme.colors[$key]
  if (-not $hex) { $hex = '#000000' }
  return [System.Drawing.Color]::FromArgb(
    [Convert]::ToInt32($hex.Substring(1, 2), 16),
    [Convert]::ToInt32($hex.Substring(3, 2), 16),
    [Convert]::ToInt32($hex.Substring(5, 2), 16))
}
function TFont([string]$key) {
  $f = $global:UFrogTheme.fonts[$key]
  if (-not $f) { $f = $global:UFrogTheme.fonts['body'] }
  return $f
}
function Pt([int]$x, [int]$y) { return (New-Object System.Drawing.Point($x, $y)) }
function Sz([int]$w, [int]$h) { return (New-Object System.Drawing.Size($w, $h)) }
function Pad([int]$l, [int]$t, [int]$r, [int]$b) {
  return (New-Object System.Windows.Forms.Padding($l, $t, $r, $b))
}

function Round-Path([int]$w, [int]$h, [int]$r) {
  return [HubUi]::RoundPath($w, $h, $r)
}
function Set-Round($c, [int]$r) {
  [HubUi]::ApplyRound($c, $r)
}
function Bind-Round($c, [int]$r) {
  Set-Round $c $r
  $c.Add_Resize([HubUi]::RoundResizeHandler($r))
}

# Rounded surface with a 1px painted border; clip and border share one C# source.
function New-UiSurface([int]$r, [string]$borderKey, [string]$fillKey) {
  $p = New-Object System.Windows.Forms.Panel
  $p.BackColor = TCol $fillKey
  $p.BorderStyle = 'None'
  [HubUi]::AttachRounded($p, $r, (TCol $borderKey))
  return $p
}
function Style-UiSurface($p, [string]$borderKey, [string]$fillKey) {
  if ($null -eq $p) { return }
  [HubUi]::SetBorder($p, (TCol $borderKey))
  $p.BackColor = TCol $fillKey
  $p.Invalidate()
}
function Remove-UiControl($c) {
  if ($null -eq $c) { return }
  [HubUi]::Forget($c)
  foreach ($ch in @($c.Controls)) { Remove-UiControl $ch }
}

function New-UiLabel([string]$text, [string]$fontKey, [string]$colorKey, [bool]$autoSize = $true) {
  $l = New-Object System.Windows.Forms.Label
  $l.Text = $text
  $l.Font = TFont $fontKey
  $l.ForeColor = TCol $colorKey
  $l.AutoSize = $autoSize
  return $l
}

# Rounded input: surface draws border/fill, inner borderless TextBox is vertically
# centered with 10px horizontal padding so placeholder never hugs the border.
function New-UiInput([string]$placeholder) {
  $r = Px $global:UFrogTheme.metrics.radiusControl
  $p = New-UiSurface $r 'lineBtn' 'softBg'
  $tb = New-Object System.Windows.Forms.TextBox
  $tb.AutoSize = $false; $tb.BorderStyle = 'None'
  $tb.BackColor = TCol 'softBg'; $tb.ForeColor = TCol 'muted'; $tb.Font = TFont 'caption'
  $tb.Text = $placeholder
  $p.Controls.Add($tb); $p.Tag = $tb
  $p.Add_Click({ param($s, $e) try { [void]$s.Tag.Focus() } catch {} })
  return $p
}
function Fit-UiInput($p) {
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
function Style-UiButton($b, [string]$role) {
  $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
  $b.FlatAppearance.BorderSize = 0
  $b.Font = TFont 'button'
  $b.Padding = Pad 0 0 0 0
  $b.Margin = Pad 0 0 (Px $global:UFrogTheme.metrics.gap) 0
  $b.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
  $b.Cursor = [System.Windows.Forms.Cursors]::Hand
  $b.UseVisualStyleBackColor = $false
  if ($role -eq 'primary') {
    $b.BackColor = TCol 'accent'; $b.ForeColor = TCol 'surface'
    $bc = TCol 'accent'
    $b.FlatAppearance.MouseOverBackColor = TCol 'accentHover'
    $b.FlatAppearance.MouseDownBackColor = TCol 'accentPress'
  } elseif ($role -eq 'disabled') {
    $b.BackColor = TCol 'disBg'; $b.ForeColor = TCol 'muted'
    $bc = TCol 'lineBtn'
    $b.FlatAppearance.MouseOverBackColor = TCol 'disBg'
    $b.FlatAppearance.MouseDownBackColor = TCol 'disBg'
  } else {
    $b.BackColor = TCol 'surface'; $b.ForeColor = TCol 'body'
    $bc = TCol 'lineBtn'
    $b.FlatAppearance.MouseOverBackColor = TCol 'btnHover'
    $b.FlatAppearance.MouseDownBackColor = TCol 'btnPress'
  }
  [HubUi]::SetBorder($b, $bc)
  $b.Invalidate()
}
function New-UiButton([string]$caption, [int]$w, [string]$role, [int]$h = 0) {
  if ($h -le 0) { $h = $global:UFrogTheme.metrics.btnH }
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $caption
  $b.Size = Sz (Px $w) (Px $h)
  [HubUi]::AttachRounded($b, (Px $global:UFrogTheme.metrics.radiusControl), (TCol 'lineBtn'))
  Style-UiButton $b $role
  return $b
}

# Status dot: accent when enabled, muted when stopped.
function New-UiDot([bool]$on) {
  $d = Px $global:UFrogTheme.metrics.dot
  $dot = New-Object System.Windows.Forms.Panel
  $dot.Size = Sz $d $d
  $dot.BackColor = TCol $(if ($on) { 'accent' } else { 'muted' })
  Set-Round $dot ([int][Math]::Floor($d / 2))
  $dot.Tag = [bool]$on
  return $dot
}
function Set-UiDot($dot, [bool]$on) {
  if ($null -eq $dot) { return }
  $dot.BackColor = TCol $(if ($on) { 'accent' } else { 'muted' })
  $dot.Tag = [bool]$on
}

# Status badge with semantic palette: running / stopped / pending.
function New-UiBadge([string]$text, [string]$state) {
  $p = New-UiSurface (Px $global:UFrogTheme.metrics.radiusBadge) 'line' 'chipBg'
  $p.Height = Px 24
  $dot = New-Object System.Windows.Forms.Panel
  $dot.Size = Sz (Px 6) (Px 6)
  $dot.Location = (Pt (Px 10) (Px 9))
  $l = New-UiLabel $text 'caption' 'sub'
  $l.AutoSize = $true
  $l.Location = (Pt (Px 20) (Px 3))
  $p.Controls.AddRange(@($dot, $l))
  $p.Tag = @{ dot = $dot; label = $l }
  Set-UiBadge $p $text $state
  return $p
}
function Set-UiBadge($p, [string]$text, [string]$state) {
  if ($null -eq $p -or $null -eq $p.Tag) { return }
  $dot = $p.Tag.dot; $l = $p.Tag.label
  $l.Text = $text
  if ($state -eq 'running') {
    $l.ForeColor = TCol 'ok'; $dot.BackColor = TCol 'ok'
    Style-UiSurface $p 'okSoft' 'okSoft'
  } elseif ($state -eq 'pending') {
    $l.ForeColor = TCol 'accent'; $dot.BackColor = TCol 'accent'
    Style-UiSurface $p 'iconBg' 'iconBg'
  } else {
    $l.ForeColor = TCol 'sub'; $dot.BackColor = TCol 'muted'
    Style-UiSurface $p 'chipBg' 'chipBg'
  }
  $dot.Location = (Pt (Px 10) ([int][Math]::Floor(($p.Height - $dot.Height) / 2)))
  $l.Location = (Pt (Px 20) ([int][Math]::Floor(($p.Height - $l.Height) / 2)))
  $p.Width = $l.Width + (Px 30)
}

# Small pill tag (e.g. "Admin required").
function New-UiTag([string]$text, [string]$fillKey, [string]$foreKey) {
  $p = New-UiSurface (Px $global:UFrogTheme.metrics.radiusBadge) $fillKey $fillKey
  $l = New-UiLabel $text 'caption' $foreKey
  $l.AutoSize = $true
  $l.Location = (Pt (Px 8) (Px 2))
  $p.Controls.Add($l)
  $p.Size = Sz ($l.Width + (Px 16)) (Px 22)
  return $p
}

# Two-line metric card (label + value).
function New-UiStatCard([string]$label, [string]$value, [int]$w, [int]$h) {
  $m = $global:UFrogTheme.metrics
  $card = New-UiSurface (Px $m.radiusCard) 'line' 'surface'
  $card.Size = Sz (Px $w) (Px $h)
  $lbl = New-UiLabel $label 'caption' 'muted'
  $lbl.Location = (Pt (Px 12) (Px 10))
  $val = New-UiLabel $value 'body' 'text'
  $val.Location = (Pt (Px 12) (Px 30))
  $val.Size = Sz ($card.Width - (Px 24)) (Px 20)
  $val.AutoEllipsis = $true
  $card.Controls.AddRange(@($lbl, $val))
  $card.Tag = @{ label = $lbl; value = $val }
  return $card
}

# Soft notice strip.
function New-UiNotice([string]$text) {
  $p = New-UiSurface (Px $global:UFrogTheme.metrics.radiusCard) 'softBg' 'softBg'
  $l = New-UiLabel $text 'caption' 'sub'
  $l.AutoSize = $false
  $l.Location = (Pt (Px 12) (Px 8))
  $p.Controls.Add($l)
  $p.Tag = $l
  return $p
}

# 1px horizontal divider.
function New-UiDivider() {
  $d = New-Object System.Windows.Forms.Panel
  $d.Height = 1
  $d.BackColor = TCol 'line'
  return $d
}

# Live log surface with header and scrollable monospace body.
function New-UiLogPanel([string]$title, [string]$range) {
  $m = $global:UFrogTheme.metrics
  $panel = New-UiSurface (Px $m.radiusSurface) 'line' 'surface'
  $label = New-UiLabel $title 'button' 'sub'
  $label.Location = (Pt (Px 14) (Px 14))
  $recent = New-UiLabel $range 'caption' 'muted'
  $box = New-Object System.Windows.Forms.TextBox
  $box.Multiline = $true; $box.ReadOnly = $true
  $box.BackColor = TCol 'softBg'; $box.ForeColor = TCol 'sub'; $box.Font = TFont 'log'
  $box.BorderStyle = 'None'; $box.ScrollBars = 'Both'
  $box.Padding = Pad (Px 10) (Px 10) (Px 10) (Px 10)
  Bind-Round $box (Px $m.radiusControl)
  $panel.Controls.AddRange(@($label, $recent, $box))
  return @{ panel = $panel; label = $label; recent = $recent; box = $box }
}
