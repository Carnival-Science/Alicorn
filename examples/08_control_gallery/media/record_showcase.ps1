<#
Records the Control Gallery showcase from the real native window.

The script launches the gallery at its default 1180x756 logical size, pins it
above a solid backdrop so nothing else on the desktop enters the capture
rectangle, drives it with ordinary Windows mouse and keyboard input, and
captures the window rectangle at 60 fps with ffmpeg's Desktop Duplication
(ddagrab) source. Coordinates assume 100% display scale and the default
window size; see showcase-manifest.md for the recorded configuration.

  .\examples\08_control_gallery\media\record_showcase.ps1 -Exe out\alicorn_widget_gallery.exe
#>
param(
	[Parameter(Mandatory)] [string]$Exe,
	[string]$Out = (Join-Path $PSScriptRoot 'control-gallery-showcase.mp4'),
	[int]$X = 80,
	[int]$Y = 80
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class Drive {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint flags);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint f, UIntPtr e);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  public static IntPtr Find(uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h)) {
        var sb = new System.Text.StringBuilder(256); GetClassName(h, sb, 256);
        if (sb.ToString().StartsWith("SDL")) { found = h; return false; }
      }
      return true;
    }, IntPtr.Zero);
    return found;
  }
}
"@
[Drive]::SetProcessDPIAware() | Out-Null
$TOPMOST = [IntPtr](-1)
$W = 1196; $H = 795 # window rectangle for the default 1180x756 logical size at 100%

$backdrop = New-Object System.Windows.Forms.Form
$backdrop.FormBorderStyle = 'None'
$backdrop.StartPosition = 'Manual'
$backdrop.BackColor = [System.Drawing.Color]::FromArgb(24, 22, 20)
$backdrop.ShowInTaskbar = $false
$backdrop.TopMost = $true
$backdrop.Bounds = New-Object System.Drawing.Rectangle ($X-40), ($Y-40), ($W+80), ($H+80)
$backdrop.Show()
[System.Windows.Forms.Application]::DoEvents()

$app = Start-Process -FilePath $Exe -ArgumentList @('--section=0', '--theme=ember') -PassThru -NoNewWindow `
	-WorkingDirectory (Split-Path (Resolve-Path $Exe))
$ffmpeg = $null
try {
	$h = [IntPtr]::Zero
	for ($i = 0; $i -lt 150 -and $h -eq [IntPtr]::Zero; $i++) { Start-Sleep -Milliseconds 100; $h = [Drive]::Find([uint32]$app.Id) }
	if ($h -eq [IntPtr]::Zero) { throw 'gallery window not found' }
	[Drive]::SetWindowPos($h, $TOPMOST, $X, $Y, $W, $H, 0x0040) | Out-Null
	[Drive]::SetForegroundWindow($h) | Out-Null
	Start-Sleep -Milliseconds 1500

	function Move-To([double]$x, [double]$y) { [Drive]::SetCursorPos([int]($X+$x), [int]($Y+$y)) | Out-Null }
	function Click([double]$x, [double]$y) {
		Move-To $x $y; Start-Sleep -Milliseconds 60
		[Drive]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 50
		[Drive]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
	}
	function Glide([double]$x0, [double]$y0, [double]$x1, [double]$y1, [int]$ms, [switch]$Drag) {
		Move-To $x0 $y0; Start-Sleep -Milliseconds 80
		if ($Drag) { [Drive]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero) }
		$clock = [Diagnostics.Stopwatch]::StartNew()
		do {
			$t = [Math]::Min([double]$clock.Elapsed.TotalMilliseconds/[double]$ms, [double]1); $e = 0.5-0.5*[Math]::Cos([Math]::PI*$t)
			Move-To ($x0+($x1-$x0)*$e) ($y0+($y1-$y0)*$e); Start-Sleep -Milliseconds 8
		} while ($t -lt 1)
		if ($Drag) { [Drive]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero) }
	}
	function Key([byte]$vk) { [Drive]::keybd_event($vk, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 40; [Drive]::keybd_event($vk, 0, 2, [UIntPtr]::Zero) }
	function Hold([int]$ms) {
		# Keep the backdrop's message queue serviced while waiting.
		$clock = [Diagnostics.Stopwatch]::StartNew()
		while ($clock.ElapsedMilliseconds -lt $ms) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
	}
	function Log([string]$step) { Add-Content -Path "$Out.steps.log" -Value ("{0:HH:mm:ss.fff} {1}" -f (Get-Date), $step) }

	Move-To 1100 760
	# libx264 needs even dimensions; the extra row is the backdrop below the window.
	$region = "ddagrab=output_idx=0:framerate=60:draw_mouse=1:offset_x=$($X):offset_y=$($Y):video_size=$($W)x$($H+1)"
	$info = New-Object Diagnostics.ProcessStartInfo 'ffmpeg'
	$info.Arguments = "-hide_banner -loglevel error -y -f lavfi -i `"$region`" -vf hwdownload,format=bgra,format=yuv420p " +
		"-c:v libx264 -preset slow -crf 20 -r 60 -t 40 -movflags +faststart `"$Out`""
	$info.UseShellExecute = $false
	$info.RedirectStandardInput = $true
	$info.CreateNoWindow = $true
	$ffmpeg = [Diagnostics.Process]::Start($info)
	Log 'recording' 
	Hold 1400

	# Workbench: knobs, scrub, frequency.
	Glide 336 590 340 530 900 -Drag; Hold 250
	Glide 320 300 1090 300 1700 -Drag; Hold 300
	Glide 565 590 568 540 800 -Drag; Hold 250
	Glide 795 590 796 560 700 -Drag; Hold 700

	Log 'workbench done'
	# Controls, then a fit-content dialog with Escape and focus restoration.
	Click 52 170; Hold 1100
	Click 501 288; Hold 700
	Click 53 284; Hold 800
	Click 330 210; Hold 1500
	Key 0x1B; Hold 900

	Log 'overlays done'
	# Three treatments over one state: turning a knob in one card moves all three.
	Click 78 322; Hold 1300
	Glide 599 229 600 270 900 -Drag; Hold 700
	Click 628 394; Hold 1600
	Click 934 405; Hold 1200
	Click 73 130; Hold 900
	Glide 321 519 323 470 800 -Drag; Hold 300
	Glide 260 260 1100 260 1400 -Drag; Hold 900

	Log 'treatments done'
	# Responsive layout: narrow to the compact top bar and back.
	for ($w = $W; $w -ge 520; $w -= 24) { [Drive]::SetWindowPos($h, $TOPMOST, $X, $Y, $w, $H, 0x0040) | Out-Null; Start-Sleep -Milliseconds 16 }
	Hold 1300
	for ($w = 520; $w -le $W; $w += 24) { [Drive]::SetWindowPos($h, $TOPMOST, $X, $Y, $w, $H, 0x0040) | Out-Null; Start-Sleep -Milliseconds 16 }
	[Drive]::SetWindowPos($h, $TOPMOST, $X, $Y, $W, $H, 0x0040) | Out-Null
	Hold 1200
	Log 'done'
} finally {
	if ($ffmpeg -and -not $ffmpeg.HasExited) {
		# ffmpeg finalizes the file on 'q'; fall back to a hard stop.
		$ffmpeg.StandardInput.Write('q'); $ffmpeg.StandardInput.Close()
		if (-not $ffmpeg.WaitForExit(15000)) { Stop-Process -Id $ffmpeg.Id -Force }
	}
	if (-not $app.HasExited) { Stop-Process -Id $app.Id -Force }
	$backdrop.Close()
}
