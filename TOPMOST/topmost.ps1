# Keep the HongGuo window always on top (ASCII + CRLF only).
# Polls every second and pins matching Androws windows with
# SetWindowPos(HWND_TOPMOST); never activates, moves or resizes them.
# Runs elevated: the stop request is a flag file written by topmost_stop.ps1,
# so stopping needs no second UAC prompt.
$BASE = $PSScriptRoot
. (Join-Path $BASE 'toplib.ps1')
$LOG = Join-Path $BASE 'topmost.log'
$STOP = Join-Path $BASE 'stop.flag'
$PIDFILE = Join-Path $BASE 'topmost.pid'
$POLL_MS = 1000
$script:lastHb = Get-Date
$script:failAt = $null
function Note($m) { $s = (Get-Date -Format 'HH:mm:ss') + ' ' + $m; $s | Add-Content -LiteralPath $LOG -Encoding utf8; Write-Host $s }
if (Test-Path -LiteralPath $STOP) { Remove-Item -LiteralPath $STOP -Force }
$pinned = @{}
try { Set-Content -LiteralPath $PIDFILE -Value $PID -Encoding Ascii } catch {}
Note 'started topmost loop'
try {
while ($true) {
  try {
    if (Test-Path -LiteralPath $STOP) {
      Remove-Item -LiteralPath $STOP -Force
      foreach ($h in @($pinned.Keys)) {
        if ([WinTop]::ClearTop([long]$h)) { Note ('CLEAR ' + [WinTop]::Hx($h)) }
      }
      $pinned.Clear()
      Note 'stopped by flag'
      break
    }
    $wins = @(Get-RedWindows)
    foreach ($h in $wins) {
      $was = $pinned.ContainsKey($h)
      if (-not [WinTop]::IsTop($h)) {
        if ([WinTop]::SetTop($h)) {
          $pinned[$h] = $true
          Note ('PIN ' + [WinTop]::Hx($h) + ' ' + [WinTop]::Title($h))
        } else {
          $now = Get-Date
          if ($null -eq $script:failAt -or ($now - $script:failAt).TotalSeconds -ge 30) {
            $script:failAt = $now
            Note ('PIN-FAIL ' + [WinTop]::Hx($h) + ' ' + [WinTop]::Title($h) + ' err=' + [WinTop]::LastErr())
          }
        }
      } elseif (-not $was) {
        $pinned[$h] = $true
        Note ('PIN ok ' + [WinTop]::Hx($h) + ' ' + [WinTop]::Title($h) + ' (already top)')
      }
    }
    foreach ($h in @($pinned.Keys)) {
      if ($wins -notcontains $h) {
        $pinned.Remove($h)
        Note ('GONE ' + [WinTop]::Hx($h))
      }
    }
    if (((Get-Date) - $script:lastHb).TotalSeconds -ge 60) {
      $script:lastHb = Get-Date
      Note ('HB pinned=' + $pinned.Count + ' found=' + $wins.Count)
    }
  } catch {
    Note ('ERR @' + $_.InvocationInfo.ScriptLineNumber + ' ' + $_.Exception.Message)
  }
  Start-Sleep -Milliseconds $POLL_MS
}
} finally {
  try { if (Test-Path -LiteralPath $PIDFILE) { Remove-Item -LiteralPath $PIDFILE -Force } } catch {}
}
