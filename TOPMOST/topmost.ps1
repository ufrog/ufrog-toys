# Keep the HongGuo window always on top (ASCII + CRLF only).
# Polls every second and pins matching Androws windows with
# SetWindowPos(HWND_TOPMOST); never activates, moves or resizes them.
$BASE = $PSScriptRoot
. (Join-Path $BASE 'toplib.ps1')
$LOG = Join-Path $BASE 'topmost.log'
$POLL_MS = 1000
$script:lastHb = Get-Date
$script:failAt = $null
function Note($m) { $s = (Get-Date -Format 'HH:mm:ss') + ' ' + $m; $s | Add-Content -LiteralPath $LOG -Encoding utf8; Write-Host $s }
$pinned = @{}
Note 'started topmost loop'
while ($true) {
  try {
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
            Note ('PIN-FAIL ' + [WinTop]::Hx($h) + ' ' + [WinTop]::Title($h))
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
