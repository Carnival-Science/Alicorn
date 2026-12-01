<#
Records the Control Gallery showcase from the real native window.

Two takes are captured with ffmpeg's Desktop Duplication source (ddagrab) at
60 fps, each cropped strictly inside the gallery's own window rectangle so no
other desktop content can enter the frame:

  1. The default 1180x756 logical window: Workbench, Controls, Overlays, and
     the three treatments.
  2. A narrow 520-unit window showing the compact top-bar layout.

The narrow take is padded to the wide frame and appended. The gallery is
driven by ordinary Windows mouse and keyboard input, clamped to the window.
Coordinates assume a 100% display scale; see showcase-manifest.md.

  .\examples\08_control_gallery\media\record_showcase.ps1 -Exe out\alicorn_widget_gallery.exe
#>
param(
	[Parameter(Mandatory)] [string]$Exe,
	[string]$Out = (Join-Path $PSScriptRoot 'control-gallery-showcase.mp4'),
	[int]$OriginX = 80,
	[int]$OriginY = 80
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class Drive {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint flags);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int d, UIntPtr e);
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

# PowerShell names are case-insensitive: window state lives in $script:Win*
# and helpers use distinct parameter names.
$script:WinHandle = [IntPtr]::Zero
$script:WinW = 0
$script:WinH = 0

function Log([string]$step) { Add-Content -Path "$Out.steps.log" -Value ("{0:HH:mm:ss.fff} {1}" -f (Get-Date), $step) }
function Hold([int]$ms) { Start-Sleep -Milliseconds $ms }
# SDL ignores the click that activates its window, so the window is activated
# once, before capture, with a click on empty space; actions never re-focus it.
function Activate-Once {
	[Drive]::SetForegroundWindow($script:WinHandle) | Out-Null
	Start-Sleep -Milliseconds 200
	Move-To 120 100; Start-Sleep -Milliseconds 60
	[Drive]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 50
	[Drive]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 400
}
function Move-To([double]$px, [double]$py) {
	# Every synthetic pointer position stays inside the gallery window.
	$sx = [Math]::Min([Math]::Max([int]($OriginX+$px), $OriginX+4), $OriginX+$script:WinW-5)
	$sy = [Math]::Min([Math]::Max([int]($OriginY+$py), $OriginY+4), $OriginY+$script:WinH-5)
	[Drive]::SetCursorPos($sx, $sy) | Out-Null
}
function Click([double]$px, [double]$py) {
	Move-To $px $py; Start-Sleep -Milliseconds 60
	[Drive]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 50
	[Drive]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
}
# -Drag presses before and releases after the glide. -Press and -Release split
# one gesture across several glides, so a single drag can change direction.
function Glide([double]$x0, [double]$y0, [double]$x1, [double]$y1, [int]$ms, [switch]$Drag, [switch]$Press, [switch]$Release) {
	if (-not $Release -or $Press) { Move-To $x0 $y0; Start-Sleep -Milliseconds 80 }
	if ($Drag -or $Press) { [Drive]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero) }
	$clock = [Diagnostics.Stopwatch]::StartNew()
	do {
		$t = [Math]::Min([double]$clock.Elapsed.TotalMilliseconds/[double]$ms, [double]1)
		$e = 0.5-0.5*[Math]::Cos([Math]::PI*$t)
		Move-To ($x0+($x1-$x0)*$e) ($y0+($y1-$y0)*$e); Start-Sleep -Milliseconds 8
	} while ($t -lt 1)
	if ($Drag -or $Release) { [Drive]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero) }
}
function Wheel([double]$px, [double]$py, [int]$notches) {
	Move-To $px $py
	$step = if ($notches -lt 0) { -120 } else { 120 }
	for ($n = 0; $n -lt [Math]::Abs($notches); $n++) { [Drive]::mouse_event(0x0800, 0, 0, $step, [UIntPtr]::Zero); Start-Sleep -Milliseconds 180 }
}
function Key([byte]$vk) {
	if ([Drive]::GetForegroundWindow() -ne $script:WinHandle) { Log 'skipped key: gallery not foreground'; return }
	[Drive]::keybd_event($vk, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 40
	[Drive]::keybd_event($vk, 0, 2, [UIntPtr]::Zero)
}

# Record-Take launches the gallery at a window size, waits for it, records the
# window's interior (dimensions rounded down to even for H.264) while
# $Timeline runs, and returns the clip path.
function Record-Take([string[]]$AppArgs, [int]$Width, [int]$Height, [string]$Clip, [scriptblock]$Timeline) {
	$app = Start-Process -FilePath $Exe -ArgumentList $AppArgs -PassThru -NoNewWindow `
		-WorkingDirectory (Split-Path (Resolve-Path $Exe))
	$ffmpeg = $null
	try {
		$script:WinHandle = [IntPtr]::Zero
		for ($i = 0; $i -lt 150 -and $script:WinHandle -eq [IntPtr]::Zero; $i++) {
			Start-Sleep -Milliseconds 100; $script:WinHandle = [Drive]::Find([uint32]$app.Id)
		}
		if ($script:WinHandle -eq [IntPtr]::Zero) { throw 'gallery window not found' }
		$script:WinW = $Width; $script:WinH = $Height
		[Drive]::SetWindowPos($script:WinHandle, $TOPMOST, $OriginX, $OriginY, $Width, $Height, 0x0040) | Out-Null
		Start-Sleep -Milliseconds 1200
		Activate-Once
		Move-To ($Width-60) 60
		$captureW = $Width - ($Width % 2)
		$captureH = $Height - ($Height % 2)
		if ($captureW -gt $Width -or $captureH -gt $Height -or $captureW -lt 200 -or $captureH -lt 200) {
			throw "capture region does not fit the window: ${captureW}x${captureH}"
		}
		$region = "ddagrab=output_idx=0:framerate=60:draw_mouse=1:offset_x=${OriginX}:offset_y=${OriginY}:video_size=${captureW}x${captureH}"
		Log $region
		$info = New-Object Diagnostics.ProcessStartInfo 'ffmpeg'
		$info.Arguments = "-hide_banner -loglevel error -y -f lavfi -i `"$region`" -vf hwdownload,format=bgra,format=yuv420p " +
			"-c:v libx264 -preset slow -crf 20 -r 60 -t 60 `"$Clip`""
		$info.UseShellExecute = $false
		$info.RedirectStandardInput = $true
		$info.CreateNoWindow = $true
		$ffmpeg = [Diagnostics.Process]::Start($info)
		Hold 1200
		& $Timeline
		Log "take done: $Clip"
	} finally {
		if ($ffmpeg -and -not $ffmpeg.HasExited) {
			$ffmpeg.StandardInput.Write('q'); $ffmpeg.StandardInput.Close()
			if (-not $ffmpeg.WaitForExit(15000)) { Stop-Process -Id $ffmpeg.Id -Force }
		}
		if (-not $app.HasExited) { Stop-Process -Id $app.Id -Force }
	}
}

$wide = "$Out.wide.mp4"
Record-Take @('--section=0', '--theme=ember') 1196 795 $wide {
	# Workbench: knobs, scrub, frequency, phase.
	Glide 337 620 340 560 900 -Drag; Hold 250
	Glide 300 300 1090 300 1600 -Drag; Hold 300
	Glide 565 620 568 572 800 -Drag; Hold 250
	Glide 793 620 796 588 700 -Drag; Hold 600
	Log 'workbench'
	# Controls, then a fit-content dialog dismissed with Escape.
	Click 52 170; Hold 1000
	Click 501 288; Hold 700
	Click 53 284; Hold 700
	Click 330 210; Hold 1400
	Key 0x1B; Hold 800
	Log 'overlays'
	# One state, three treatments. One drag on the Paper card's Gain knob sweeps
	# the shared value up, down, and back; all three cards follow it. A drag on
	# the Hardware card's Pitch knob then moves the Ember and Paper cards too.
	Click 78 322; Hold 1100
	Glide 599 229 600 190 700 -Press
	Glide 600 190 600 290 1300
	Glide 600 290 600 245 600 -Release; Hold 500
	Glide 1006 215 1008 175 900 -Drag; Hold 700
	Log 'shared value'
	# Use switches the whole app to Paper, then to Hardware.
	Click 628 394; Hold 1500
	Click 934 409; Hold 1100
	Click 73 130; Hold 900
	Glide 335 590 338 540 800 -Drag; Hold 300
	Glide 260 280 1100 280 1400 -Drag; Hold 1100
	Log 'treatments'
}

$narrow = "$Out.narrow.mp4"
Record-Take @('--section=0', '--theme=hardware') 536 795 $narrow {
	# Compact top bar and stacked panels; scroll through the page and back.
	Wheel 268 500 -4; Hold 900
	Wheel 268 500 4; Hold 900
}

# Pad the narrow take to the wide frame in the Hardware window color, then join.
$probe = & ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 $wide
$size = ($probe -split ',')
$filter = "[1:v]pad=$($size[0]):$($size[1]):(ow-iw)/2:0:color=0x272824,setsar=1[n];[0:v]setsar=1[w];[w][n]concat=n=2:v=1[v]"
& ffmpeg -hide_banner -loglevel error -y -i $wide -i $narrow -filter_complex $filter -map '[v]' -c:v libx264 -preset slow -crf 20 -r 60 -movflags +faststart $Out
if ($LASTEXITCODE -ne 0) { throw 'joining the takes failed' }
Remove-Item $wide, $narrow
Log "done: $Out"
