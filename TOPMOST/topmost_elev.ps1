# Start/stop the topmost watcher with administrator rights (ASCII + CRLF only).
# Androws runs elevated, and SetWindowPos on an elevated window is blocked by
# UIPI for normal processes, so this small wrapper re-launches the worker via
# UAC (a single prompt per start/stop). The elevated worker is the process
# matched by the Hub as "topmost.ps1".
param([string]$Action = 'start')
$BASE = $PSScriptRoot
$LOG = Join-Path $BASE 'topmost.log'
function Note($m) { $s = (Get-Date -Format 'HH:mm:ss') + ' ' + $m; $s | Add-Content -LiteralPath $LOG -Encoding utf8 }
if ($Action -eq 'stop') { $target = Join-Path $BASE 'topmost_stop.ps1' } else { $target = Join-Path $BASE 'topmost.ps1' }
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Note ('elev ' + $Action + ' already admin, run directly')
  & $target
  exit
}
$argline = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $target + '"'
try {
  Note ('elev ' + $Action + ' requesting UAC')
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -ArgumentList $argline
  Note ('elev ' + $Action + ' launched')
} catch {
  Note ('elevate failed (' + $Action + '): ' + $_.Exception.Message)
  exit 1
}
