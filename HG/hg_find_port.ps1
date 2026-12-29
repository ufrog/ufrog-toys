# HG/hg_find_port.ps1 - child process helper for Hub pairing flow.
# Scans the tablet IP for the wireless-debugging connect listener and writes
# "OPEN <port>" lines plus a final "DONE" marker to -Out. Pure ASCII + CRLF.
param(
  [Parameter(Mandatory = $true)][string]$Ip,
  [Parameter(Mandatory = $true)][string]$Out,
  [int]$Start = 30000,
  [int]$Stop = 61000
)
$ErrorActionPreference = 'SilentlyContinue'
$lines = New-Object System.Collections.ArrayList
try {
  . (Join-Path $PSScriptRoot 'hg_devices.ps1')
  $ports = @(HG-Find-Connect-Port -Ip $Ip -Start $Start -Stop $Stop)
  foreach ($p in $ports) { [void]$lines.Add('OPEN ' + $p) }
} catch {
  try { [void]$lines.Add('ERR ' + $_.Exception.Message) } catch {}
}
[void]$lines.Add('DONE')
try {
  [System.IO.File]::WriteAllLines($Out, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
} catch {}
