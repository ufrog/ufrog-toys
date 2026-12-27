# Ask the elevated topmost loop to stop (ASCII + CRLF only).
# No admin rights needed: the elevated worker watches for stop.flag, clears
# TOPMOST on pinned windows and exits within ~1 second.
$BASE = $PSScriptRoot
$LOG = Join-Path $BASE 'topmost.log'
$STOP = Join-Path $BASE 'stop.flag'
Set-Content -LiteralPath $STOP -Value 'stop' -Encoding Ascii
$pat = '-File\s+[^\r\n]*topmost\.ps1|&\s+[^\r\n]*topmost\.ps1'
$gone = $false
for ($i = 0; $i -lt 24; $i++) {
  Start-Sleep -Milliseconds 250
  $p = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match $pat -and $_.CommandLine -notmatch 'topmost_stop' }
  if (-not $p) { $gone = $true; break }
}
$line = (Get-Date -Format 'HH:mm:ss') + ' stop ' + $(if ($gone) { 'ok' } else { 'pending (worker still alive)' })
$line | Add-Content -LiteralPath $LOG -Encoding utf8
Write-Host $line
