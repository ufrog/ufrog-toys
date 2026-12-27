# Ask the elevated topmost loop to stop (ASCII + CRLF only).
# No admin rights needed: the elevated worker watches for stop.flag, clears
# TOPMOST on pinned windows and exits within ~1 second.
$BASE = $PSScriptRoot
$LOG = Join-Path $BASE 'topmost.log'
$STOP = Join-Path $BASE 'stop.flag'
$PIDFILE = Join-Path $BASE 'topmost.pid'
Set-Content -LiteralPath $STOP -Value 'stop' -Encoding Ascii
$gone = $false
for ($i = 0; $i -lt 32; $i++) {
  Start-Sleep -Milliseconds 250
  $alive = $false
  if (Test-Path -LiteralPath $PIDFILE) {
    $raw = ''
    try { $raw = (Get-Content -LiteralPath $PIDFILE -Raw -ErrorAction SilentlyContinue) } catch {}
    $n = 0
    if ($raw -and [int]::TryParse($raw.Trim(), [ref]$n) -and $n -gt 0) {
      try { $null = Get-Process -Id $n -ErrorAction Stop; $alive = $true } catch {}
    }
  }
  if (-not $alive) { $gone = $true; break }
}
if ($gone) {
  try { if (Test-Path -LiteralPath $PIDFILE) { Remove-Item -LiteralPath $PIDFILE -Force } } catch {}
  try { if (Test-Path -LiteralPath $STOP) { Remove-Item -LiteralPath $STOP -Force } } catch {}
}
$line = (Get-Date -Format 'HH:mm:ss') + ' stop ' + $(if ($gone) { 'ok' } else { 'pending (worker still alive)' })
$line | Add-Content -LiteralPath $LOG -Encoding utf8
Write-Host $line
