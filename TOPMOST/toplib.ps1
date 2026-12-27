# Shared Win32 helpers for the topmost feature (ASCII + CRLF only).
$ErrorActionPreference = 'SilentlyContinue'
if (-not ('WinTop' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

public static class WinTop
{
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowTextW(IntPtr h, StringBuilder sb, int max);
    [DllImport("user32.dll", SetLastError = true)] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] static extern int GetWindowLongW(IntPtr h, int idx);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int L; public int T; public int R; public int B; }

    const uint SWP_FLAGS = 0x0001 | 0x0002 | 0x0010;

    public static long[] Find(string kw, string procName)
    {
        List<long> found = new List<long>();
        EnumWindows(delegate(IntPtr h, IntPtr l)
        {
            if (!IsWindowVisible(h)) return true;
            StringBuilder sb = new StringBuilder(512);
            GetWindowTextW(h, sb, 512);
            string t = sb.ToString();
            if (t.Length == 0 || t.IndexOf(kw, StringComparison.OrdinalIgnoreCase) < 0) return true;
            RECT r;
            if (!GetWindowRect(h, out r)) return true;
            if (r.R - r.L < 120 || r.B - r.T < 120) return true;
            if (procName.Length > 0)
            {
                uint pid;
                GetWindowThreadProcessId(h, out pid);
                try
                {
                    Process p = Process.GetProcessById((int)pid);
                    if (!string.Equals(p.ProcessName, procName, StringComparison.OrdinalIgnoreCase)) return true;
                }
                catch { return true; }
            }
            found.Add(h.ToInt64());
            return true;
        }, IntPtr.Zero);
        return found.ToArray();
    }
    public static bool IsTop(long h)
    {
        return (GetWindowLongW(new IntPtr(h), -20) & 0x8) != 0;
    }
    public static bool SetTop(long h)
    {
        return SetWindowPos(new IntPtr(h), new IntPtr(-1), 0, 0, 0, 0, SWP_FLAGS);
    }
    public static bool ClearTop(long h)
    {
        return SetWindowPos(new IntPtr(h), new IntPtr(-2), 0, 0, 0, 0, SWP_FLAGS);
    }
    public static string Title(long h)
    {
        StringBuilder sb = new StringBuilder(512);
        GetWindowTextW(new IntPtr(h), sb, 512);
        return sb.ToString();
    }
    public static int LastErr() { return Marshal.GetLastWin32Error(); }
    public static string Hx(long h)
    {
        return "0x" + h.ToString("X");
    }
}
'@
}
# Window title keyword "HongGuo" as codepoints to keep this file pure ASCII.
$script:PKW = -join ([char[]](0x7EA2, 0x679C))
$script:PPROC = 'Androws'
function Get-RedWindows {
  $r = @()
  foreach ($h in [WinTop]::Find($script:PKW, $script:PPROC)) { $r += [long]$h }
  return $r
}
