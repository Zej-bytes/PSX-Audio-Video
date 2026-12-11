# Live Win32 GUI visual capture & clean-teardown probe (isolated %TEMP% workspace)
$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$GuiExe   = Join-Path $RepoRoot "bin\psxdec_gui.exe"
if (-not (Test-Path $GuiExe)) {
    throw "GUI binary not found: $GuiExe"
}

$ProbeDir = Join-Path $env:TEMP "psx_audio_video_probe"
New-Item -ItemType Directory -Force -Path $ProbeDir | Out-Null
$ShotPath = Join-Path $ProbeDir "gui_probe.png"
if (Test-Path $ShotPath) { Remove-Item $ShotPath -Force }

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class Win32Probe {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    public const uint WM_CLOSE = 0x0010;
    public const uint PW_RENDERFULLCONTENT = 0x00000002;
}
"@

# Launch from isolated %TEMP% directory to verify <exe_dir> asset resolution independent of CWD
$Proc = Start-Process -FilePath $GuiExe -WorkingDirectory $ProbeDir -PassThru
try {
    $Hwnd = [IntPtr]::Zero
    for ($i = 0; $i -lt 50; $i++) {
        Start-Sleep -Milliseconds 100
        $Proc.Refresh()
        if ($Proc.HasExited) {
            throw "GUI exited prematurely with code $($Proc.ExitCode)"
        }
        if ($Proc.MainWindowHandle -ne [IntPtr]::Zero) {
            $Hwnd = $Proc.MainWindowHandle
            break
        }
    }
    if ($Hwnd -eq [IntPtr]::Zero) {
        throw "Timed out waiting for psxdec_gui.exe MainWindowHandle"
    }

    Start-Sleep -Milliseconds 300
    $Rect = New-Object Win32Probe+RECT
    if (-not [Win32Probe]::GetWindowRect($Hwnd, [ref]$Rect)) {
        throw "GetWindowRect failed"
    }
    $W = $Rect.Right - $Rect.Left
    $H = $Rect.Bottom - $Rect.Top
    if ($W -lt 400 -or $H -lt 300) {
        throw "Unexpected GUI window dimensions: ${W}x${H}"
    }

    $Bmp = New-Object System.Drawing.Bitmap($W, $H)
    $Gfx = [System.Drawing.Graphics]::FromImage($Bmp)
    try {
        $Hdc = $Gfx.GetHdc()
        try {
            $Ok = [Win32Probe]::PrintWindow($Hwnd, $Hdc, [Win32Probe]::PW_RENDERFULLCONTENT)
            if (-not $Ok) {
                $Ok = [Win32Probe]::PrintWindow($Hwnd, $Hdc, 0)
            }
            if (-not $Ok) {
                throw "PrintWindow failed"
            }
        } finally {
            $Gfx.ReleaseHdc($Hdc)
        }
        $Bmp.Save($ShotPath, [System.Drawing.Imaging.ImageFormat]::Png)

        # Sample a grid of pixels to confirm non-blank rendering
        $Colors = New-Object System.Collections.Generic.HashSet[int]
        for ($y = 10; $y -lt $H - 10; $y += [Math]::Max(1, [int]($H / 20))) {
            for ($x = 10; $x -lt $W - 10; $x += [Math]::Max(1, [int]($W / 20))) {
                [void]$Colors.Add($Bmp.GetPixel($x, $y).ToArgb())
            }
        }
        if ($Colors.Count -lt 3) {
            throw "Captured GUI window appears blank/monochrome (distinct colors: $($Colors.Count))"
        }
        Write-Host "[PROBE PASS] GUI rendered ${W}x${H} ($($Colors.Count) distinct sampled colors) -> $ShotPath"
    } finally {
        $Gfx.Dispose()
        $Bmp.Dispose()
    }

    # Verify clean WM_CLOSE teardown
    [void][Win32Probe]::PostMessageW($Hwnd, [Win32Probe]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero)
    if (-not $Proc.WaitForExit(5000)) {
        throw "GUI did not exit cleanly within 5s after WM_CLOSE"
    }
    if ($Proc.ExitCode -ne 0) {
        throw "GUI exited with non-zero code $($Proc.ExitCode)"
    }
    Write-Host "[PROBE PASS] Clean WM_CLOSE teardown (exit code 0)"
} finally {
    if (-not $Proc.HasExited) {
        $Proc.Kill()
    }
}
