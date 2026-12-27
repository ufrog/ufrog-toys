# Stop the topmost loop and clear TOPMOST on matched windows (ASCII + CRLF only).
$BASE = $PSScriptRoot
. (Join-Path $BASE 'toplib.ps1')
$LOG = Join-Path $BASE 'topmost.log'
# Match only real launchers of topmost.ps1 (not this stop script).
$pat = '-File\s+[^\r\n]*topmost\.ps1|&\s+[^\r\n]*topmost\.ps1'
$p = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match $pat -and $_.CommandLine -notmatch 'topmost_stop' }
$stopped = @()
if ($p) { $p | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }; $stopped = @($p | ForEach-Object { $_.ProcessId }) }
$text = 'not running'
if ($stopped.Count -gt 0) { $text = 'stopped PID: ' + ($stopped -join ',') }
$cleared = 0
foreach ($h in @(Get-RedWindows)) {
  $hh = [long]$h
  if ([WinTop]::IsTop($hh)) {
    if ([WinTop]::ClearTop($hh)) { $cleared++ }
  }
}
$line = (Get-Date -Format 'HH:mm:ss') + ' stop ' + $text + ' unpinned=' + $cleared
$line | Add-Content -LiteralPath $LOG -Encoding utf8
Write-Host $line
