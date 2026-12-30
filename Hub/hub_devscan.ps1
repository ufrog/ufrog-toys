# Background device discovery helper for the Hub.
# Runs adb queries in a hidden child process so the WinForms UI thread never
# blocks on adb connect / mdns / getprop timeouts. Writes one JSON atomically.
param(
  [string]$Adb,
  [string]$Base,
  [string]$Selected,
  [string]$Out,
  [string]$UiFile
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch {}
. (Join-Path $Base 'hg_devices.ps1')
$UI = Get-Content -Raw -Encoding UTF8 -LiteralPath $UiFile | ConvertFrom-Json
$saved = @(HG-Read-Saved $Selected)
$items = @(HG-Scan-Devices $Adb $Base $saved $UI)
$rows = @($items | ForEach-Object {
  [pscustomobject]@{
    serial = [string]$_.serial
    label = [string]$_.label
    kind = [string]$_.kind
    online = [bool]$_.online
    checked = [bool]$_.checked
    status = [string]$_.status
  }
})
$json = ConvertTo-Json -InputObject $rows -Compress -Depth 4
$tmp = $Out + '.tmp'
[System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
Move-Item -LiteralPath $tmp -Destination $Out -Force
