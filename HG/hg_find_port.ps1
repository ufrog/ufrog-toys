# HG/hg_find_port.ps1 - child process helper for Hub pairing flow.
# Scans the tablet IP for the wireless-debugging connect listener and writes
# "OPEN <port>" lines plus a final "DONE" marker to -Out. Pure ASCII + CRLF.
param(
  [Parameter(Mandatory = $true)][string]$Ip,
  [Parameter(Mandatory = $true)][string]$Out,
  [string]$Adb = '',
  [string]$Base = '',
  [int]$Start = 30000,
  [int]$Stop = 61000
)
$ErrorActionPreference = 'SilentlyContinue'
$lines = New-Object System.Collections.ArrayList
try {
  . (Join-Path $PSScriptRoot 'hg_devices.ps1')
  $ports = @(HG-Find-Connect-Port -Ip $Ip -Start $Start -Stop $Stop)
  foreach ($p in $ports) { [void]$lines.Add('OPEN ' + $p) }
  # Try adb connect here in the child process. Adb handshakes on non-adb ports
  # can stall for many seconds each; doing them on the UI thread freezes Hub.
  if ($Adb -and $ports.Count -gt 0) {
    $tries = [Math]::Min($ports.Count, 8)
    for ($i = 0; $i -lt $tries; $i++) {
      $ep = $Ip + ':' + $ports[$i]
      try {
        if (HG-Connect-Endpoint $Adb $ep) {
          if ($Base) { try { HG-Save-Endpoint $Base $ep } catch {} }
          [void]$lines.Add('LINKED ' + $ep)
          break
        }
      } catch {}
    }
  }
} catch {
  try { [void]$lines.Add('ERR ' + $_.Exception.Message) } catch {}
}
[void]$lines.Add('DONE')
try {
  [System.IO.File]::WriteAllLines($Out, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
} catch {}
