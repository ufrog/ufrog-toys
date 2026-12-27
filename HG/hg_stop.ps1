# Stop any running hg_skip.ps1 loop (ASCII + CRLF only)
# Match only real launchers: "-File ...hg_skip.ps1" or "& '...hg_skip.ps1'".
# This avoids killing the caller whose command text merely mentions the file.
$pat = '-File\s+[^\r\n]*hg_skip\.ps1|&\s+[^\r\n]*hg_skip\.ps1'
$p = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match $pat -and $_.CommandLine -notmatch 'hg_stop' }
if ($p) { $p | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }; 'stopped PID: ' + ($p.ProcessId -join ',') } else { 'not running' }
