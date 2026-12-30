param(
    [string]$Odin = 'C:\odin\odin.exe',
    [ValidateSet('d3d12', 'vulkan')][string[]]$Backends = @('d3d12', 'vulkan'),
    [ValidateSet(1, 2)][int[]]$Scales = @(1, 2),
    [ValidateSet('continuous', 'oscillate', 'both', 'idle', 'all')][string]$Scenario = 'both',
    [int]$ContinuousSeconds = 75,
    [int]$OscillateSeconds = 180,
    [int]$IdleControlSeconds = 30,
    [int]$SettleSeconds = 8,
    [int]$SampleIntervalMs = 500,
    [int]$BaselineSeconds = 2,
    [int]$DragStepMs = 12,
    [string]$OutputDir = 'out\vulkan-resize-memory',
    [string]$RunName = '',
    [string]$Executable = '',
    [switch]$NoTrace,
    [switch]$SkipBuild
)

# Issue #292 Vulkan resize memory growth probe.
#
# Runs the #211/#229 live-resize fixture (examples/16_native_webgpu_ui
# --live-resize-smoke --interactive --test-live-resize-trace) through the same
# scripted real Windows edge drags as the reliability matrix, while sampling
# process private bytes / working set / handle count and the #292 GPU Process
# Memory counters every SampleIntervalMs. Two gestures are covered:
#   continuous  the 75 s reliability drag (760..1320 outer width, 5 s triangle)
#   oscillate   a longer session mixing slow oscillation with rapid bursts
#               that force back-to-back swapchain reconfigurations.
# Every live_resize_frame trace line is saved, and over-budget geometry frames
# (geometry_to_present_ns > 16.666 ms) are printed with their full stage split
# so the tail can be attributed.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if ([string]::IsNullOrWhiteSpace($RunName)) { $RunName = Get-Date -Format 'yyyyMMdd-HHmmss' }
$OutputRoot = if ([IO.Path]::IsPathRooted($OutputDir)) { $OutputDir } else { Join-Path $RepoRoot $OutputDir }
$RunDir = Join-Path $OutputRoot $RunName
New-Item -ItemType Directory -Force -Path $RunDir | Out-Null

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class ResizeMemoryWin32 {
    private delegate bool EnumWindowsProc(IntPtr hwnd, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr data);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr hwnd, StringBuilder name, int count);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr hwnd, StringBuilder name, int count);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int command);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint attach, uint attachTo, bool value);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, UIntPtr wparam, IntPtr lparam);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
    [DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll", SetLastError = true)] private static extern uint SendInput(uint count, INPUT[] inputs, int size);
    [DllImport("user32.dll", SetLastError = true)] private static extern bool SystemParametersInfo(uint action, uint param, IntPtr data, uint winini);
    [DllImport("user32.dll")] public static extern IntPtr MonitorFromPoint(POINT pt, uint flags);
    [DllImport("shcore.dll")] public static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint dx, out uint dy);
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);

    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public InputUnion data; }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT {
        public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo;
    }
    [StructLayout(LayoutKind.Explicit, Size = 32)] struct InputUnion { [FieldOffset(0)] public MOUSEINPUT mi; }

    const uint INPUT_MOUSE = 0;
    const uint MOUSEEVENTF_LEFTDOWN = 0x0002;
    const uint MOUSEEVENTF_LEFTUP = 0x0004;
    public const uint WM_CLOSE = 0x0010;

    public static void MakeDpiAware() { try { SetProcessDpiAwarenessContext(new IntPtr(-4)); } catch { } }
    public static string TitleOf(IntPtr hwnd) { var sb = new StringBuilder(512); GetWindowText(hwnd, sb, 512); return sb.ToString(); }
    public static string ClassOf(IntPtr hwnd) { var sb = new StringBuilder(256); GetClassName(hwnd, sb, 256); return sb.ToString(); }

    public static IntPtr[] SdlWindows(int processId) {
        var found = new List<IntPtr>();
        EnumWindows(delegate(IntPtr hwnd, IntPtr data) {
            uint pid; GetWindowThreadProcessId(hwnd, out pid);
            if (pid == processId && ClassOf(hwnd) == "SDL_app" && IsWindowVisible(hwnd)) found.Add(hwnd);
            return true;
        }, IntPtr.Zero);
        return found.ToArray();
    }

    public static IntPtr FindSdlWindow(int processId, IntPtr exclude) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr hwnd, IntPtr data) {
            uint pid; GetWindowThreadProcessId(hwnd, out pid);
            if (pid != processId || hwnd == exclude) return true;
            if (ClassOf(hwnd) != "SDL_app") return true;
            found = hwnd;
            return false;
        }, IntPtr.Zero);
        return found;
    }
    public static bool Show(IntPtr hwnd) { return ShowWindow(hwnd, 5); }

    public static int[] Rect(IntPtr hwnd) {
        RECT r; if (!GetWindowRect(hwnd, out r)) return new int[] { 0, 0, 0, 0 };
        return new int[] { r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top };
    }
    public static bool SetPos(IntPtr hwnd, int x, int y, int w, int h) {
        return SetWindowPos(hwnd, IntPtr.Zero, x, y, w, h, 0x0004);
    }
    public static bool PostClose(IntPtr hwnd) { return PostMessage(hwnd, WM_CLOSE, UIntPtr.Zero, IntPtr.Zero); }

    public static bool Focus(IntPtr hwnd) {
        if (hwnd == IntPtr.Zero) return false;
        for (int attempt = 0; attempt < 20; attempt++) {
            IntPtr foreground = GetForegroundWindow();
            uint foregroundPid, targetPid;
            uint foregroundThread = foreground != IntPtr.Zero ? GetWindowThreadProcessId(foreground, out foregroundPid) : 0;
            uint targetThread = GetWindowThreadProcessId(hwnd, out targetPid);
            bool attached = foregroundThread != 0 && targetThread != 0 && foregroundThread != targetThread &&
                AttachThreadInput(foregroundThread, targetThread, true);
            ShowWindow(hwnd, 9);
            // Keep the fixture above other windows on this shared desktop and
            // make it the foreground target before the scripted drag.
            SetWindowPos(hwnd, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0040);
            BringWindowToTop(hwnd);
            SetForegroundWindow(hwnd);
            SetFocus(hwnd);
            if (attached) AttachThreadInput(foregroundThread, targetThread, false);
            if (GetForegroundWindow() == hwnd) return true;
            // Release the foreground lock when another process owns it.
            keybd_event(0x12, 0, 0, UIntPtr.Zero);
            keybd_event(0x12, 0, 2, UIntPtr.Zero);
            Thread.Sleep(60);
        }
        return GetForegroundWindow() == hwnd;
    }

    static INPUT MouseInput(uint flags) {
        var input = new INPUT(); input.type = INPUT_MOUSE; input.data.mi.dwFlags = flags; return input;
    }
    static bool SendMouse(uint flags) {
        return SendInput(1, new INPUT[] { MouseInput(flags) }, Marshal.SizeOf(typeof(INPUT))) == 1;
    }
    public static bool LeftDown() { return SendMouse(MOUSEEVENTF_LEFTDOWN); }
    public static bool LeftUp() { return SendMouse(MOUSEEVENTF_LEFTUP); }

    public static int GetLogicalDpiOverride() {
        IntPtr buffer = Marshal.AllocHGlobal(8);
        try {
            Marshal.WriteInt32(buffer, 0);
            if (!SystemParametersInfo(0x009E, 0, buffer, 0)) return 0;
            return Marshal.ReadInt32(buffer);
        } finally { Marshal.FreeHGlobal(buffer); }
    }
    public static bool SetLogicalDpiOverride(int value) {
        return SystemParametersInfo(0x009F, (uint)value, IntPtr.Zero, 0x01 | 0x02);
    }
    public static string MonitorDpiAt(int x, int y) {
        IntPtr monitor = MonitorFromPoint(new POINT { X = x, Y = y }, 1);
        uint dx, dy;
        int hr = GetDpiForMonitor(monitor, 0, out dx, out dy);
        return hr + ":" + dx + "x" + dy;
    }
}

public class ResizeMemoryCapture {
    Thread outThread;
    Thread errThread;
    public string Out = "";
    public string Err = "";
    public int LineCount = 0;
    public static ResizeMemoryCapture Start(Process process) {
        ResizeMemoryCapture capture = new ResizeMemoryCapture();
        capture.outThread = new Thread(delegate() {
            try {
                string line;
                while ((line = process.StandardOutput.ReadLine()) != null) {
                    lock (capture) { capture.Out += line + "\n"; }
                    capture.LineCount++;
                }
            } catch { }
        });
        capture.errThread = new Thread(delegate() {
            try { capture.Err = process.StandardError.ReadToEnd(); } catch { }
        });
        capture.outThread.IsBackground = true;
        capture.errThread.IsBackground = true;
        capture.outThread.Start();
        capture.errThread.Start();
        return capture;
    }
    public void Wait() {
        try { if (outThread != null) outThread.Join(5000); } catch { }
        try { if (errThread != null) errThread.Join(5000); } catch { }
    }
    public string Text() { lock (this) { return Out; } }
}

public class GpuMemorySampler {
    [StructLayout(LayoutKind.Sequential)] struct PDH_FMT_COUNTERVALUE_ITEM { public IntPtr szName; public uint CStatus; public double doubleValue; }
    [DllImport("pdh.dll", CharSet = CharSet.Unicode)] static extern uint PdhOpenQueryW(string source, IntPtr user, out IntPtr query);
    [DllImport("pdh.dll", CharSet = CharSet.Unicode)] static extern uint PdhAddEnglishCounterW(IntPtr query, string path, IntPtr user, out IntPtr counter);
    [DllImport("pdh.dll")] static extern uint PdhCollectQueryData(IntPtr query);
    [DllImport("pdh.dll", CharSet = CharSet.Unicode)] static extern uint PdhGetFormattedCounterArrayW(IntPtr counter, uint format, ref uint bufferSize, ref uint itemCount, IntPtr buffer);
    [DllImport("pdh.dll")] static extern uint PdhCloseQuery(IntPtr query);
    const uint PDH_FMT_DOUBLE_NOSCALE = 0x200 | 0x1000 | 0x8000;
    IntPtr query = IntPtr.Zero;
    IntPtr dedicated = IntPtr.Zero, shared = IntPtr.Zero, committed = IntPtr.Zero;
    IntPtr adapterDedicated = IntPtr.Zero, adapterShared = IntPtr.Zero;
    public bool Available;
    public GpuMemorySampler() {
        try {
            PdhOpenQueryW(null, IntPtr.Zero, out query);
            PdhAddEnglishCounterW(query, "\\GPU Process Memory(*)\\Dedicated Usage", IntPtr.Zero, out dedicated);
            PdhAddEnglishCounterW(query, "\\GPU Process Memory(*)\\Shared Usage", IntPtr.Zero, out shared);
            PdhAddEnglishCounterW(query, "\\GPU Process Memory(*)\\Total Committed", IntPtr.Zero, out committed);
            PdhAddEnglishCounterW(query, "\\GPU Adapter Memory(*)\\Dedicated Usage", IntPtr.Zero, out adapterDedicated);
            PdhAddEnglishCounterW(query, "\\GPU Adapter Memory(*)\\Shared Usage", IntPtr.Zero, out adapterShared);
            PdhCollectQueryData(query);
            Available = query != IntPtr.Zero && dedicated != IntPtr.Zero;
        } catch { Available = false; }
    }
    double Sum(IntPtr counter, string prefix, out string matchedName) {
        matchedName = "";
        if (counter == IntPtr.Zero) return 0;
        uint size = 0, count = 0;
        PdhGetFormattedCounterArrayW(counter, PDH_FMT_DOUBLE_NOSCALE, ref size, ref count, IntPtr.Zero);
        if (size == 0) return 0;
        IntPtr buf = Marshal.AllocHGlobal((int)size);
        try {
            uint status = PdhGetFormattedCounterArrayW(counter, PDH_FMT_DOUBLE_NOSCALE, ref size, ref count, buf);
            if (status != 0) return 0;
            int stride = Marshal.SizeOf(typeof(PDH_FMT_COUNTERVALUE_ITEM));
            double total = 0;
            for (uint i = 0; i < count; i++) {
                IntPtr item = new IntPtr(buf.ToInt64() + (long)i * stride);
                PDH_FMT_COUNTERVALUE_ITEM value = (PDH_FMT_COUNTERVALUE_ITEM)Marshal.PtrToStructure(item, typeof(PDH_FMT_COUNTERVALUE_ITEM));
                if (value.szName == IntPtr.Zero) continue;
                string name = Marshal.PtrToStringUni(value.szName);
                if (name != null && name.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) {
                    if (matchedName.Length == 0) matchedName = name;
                    double v = value.doubleValue;
                    if (!double.IsNaN(v) && !double.IsInfinity(v) && v > 0) total += v;
                }
            }
            return total;
        } finally { Marshal.FreeHGlobal(buf); }
    }
    public double[] Sample(int pid) {
        PdhCollectQueryData(query);
        string procPrefix = "pid_" + pid + "_";
        string matched;
        double procDedicated = Sum(dedicated, procPrefix, out matched);
        double procShared = Sum(shared, procPrefix, out matched);
        double procCommitted = Sum(committed, procPrefix, out matched);
        string luid = matched.Length > procPrefix.Length ? matched.Substring(procPrefix.Length) : "";
        string adapterName;
        double adapterDedVal = 0, adapterSharedVal = 0;
        if (luid.Length > 0) {
            adapterDedVal = Sum(adapterDedicated, luid, out adapterName);
            adapterSharedVal = Sum(adapterShared, luid, out adapterName);
        }
        return new double[] { procDedicated, procShared, procCommitted, adapterDedVal, adapterSharedVal };
    }
    public void Dispose() { if (query != IntPtr.Zero) { PdhCloseQuery(query); query = IntPtr.Zero; } }
}

public class SystemMemorySampler {
    [StructLayout(LayoutKind.Sequential)] struct MEMORYSTATUSEX {
        public uint dwLength, dwMemoryLoad;
        public ulong ullTotalPhys, ullAvailPhys, ullTotalPageFile, ullAvailPageFile;
        public ulong ullTotalVirtual, ullAvailVirtual, ullAvailExtendedVirtual;
    }
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX status);

    [StructLayout(LayoutKind.Sequential)] struct NVML_MEMORY { public ulong total, free, used; }
    [DllImport("nvml.dll")] static extern int nvmlInit_v2();
    [DllImport("nvml.dll")] static extern int nvmlDeviceGetHandleByIndex_v2(uint index, out IntPtr device);
    [DllImport("nvml.dll")] static extern int nvmlDeviceGetMemoryInfo(IntPtr device, out NVML_MEMORY memory);
    [DllImport("nvml.dll")] static extern int nvmlShutdown();
    IntPtr nvmlDevice = IntPtr.Zero;
    public bool NvmlAvailable;
    public SystemMemorySampler() {
        try {
            if (nvmlInit_v2() == 0 && nvmlDeviceGetHandleByIndex_v2(0, out nvmlDevice) == 0) NvmlAvailable = true;
        } catch { NvmlAvailable = false; }
    }
    public double[] Sample() {
        MEMORYSTATUSEX status = new MEMORYSTATUSEX();
        status.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
        double ramUsed = 0, commitUsed = 0, nvmlUsed = 0;
        if (GlobalMemoryStatusEx(ref status)) {
            ramUsed = (double)(status.ullTotalPhys - status.ullAvailPhys);
            commitUsed = (double)(status.ullTotalPageFile - status.ullAvailPageFile);
        }
        if (NvmlAvailable) {
            NVML_MEMORY memory;
            if (nvmlDeviceGetMemoryInfo(nvmlDevice, out memory) == 0) nvmlUsed = memory.used;
        }
        return new double[] { ramUsed, commitUsed, nvmlUsed };
    }
    public void Dispose() { if (NvmlAvailable) { try { nvmlShutdown(); } catch { } } }
}

// Runs the real modal edge drag on its own thread while PowerShell samples.
public class ResizeGestureDriver {
    Thread thread;
    volatile bool stop;
    public volatile bool engaged;
    public volatile int lastWidth;
    public volatile string failure = "";
    public string Mode = "continuous";
    IntPtr hwnd;
    int durationMs, minWidth, maxWidth, stepDelayMs;

    public bool Start(IntPtr window, string mode, int durationMs, int minWidth, int maxWidth, int stepDelayMs) {
        hwnd = window; Mode = mode; this.durationMs = durationMs; this.minWidth = minWidth; this.maxWidth = maxWidth; this.stepDelayMs = stepDelayMs;
        stop = false; engaged = false;
        thread = new Thread(Run);
        thread.IsBackground = true;
        thread.Start();
        return true;
    }
    public void Stop() {
        stop = true;
        try { if (thread != null) thread.Join(2000); } catch { }
    }

    void Run() {
        try {
            int[] rect = null;
            bool acquired = false;
            for (int attempt = 0; attempt < 3 && !acquired && !stop; attempt++) {
                rect = ResizeMemoryWin32.Rect(hwnd);
                if (rect[2] <= 0 || rect[3] <= 0) { Thread.Sleep(150); continue; }
                int probeX = rect[0] + rect[2] - 2;
                int probeY = rect[1] + rect[3] / 2;
                ResizeMemoryWin32.SetCursorPos(probeX, probeY);
                Thread.Sleep(150);
                if (!ResizeMemoryWin32.LeftDown()) { failure = "SendInput left down failed"; continue; }
                Thread.Sleep(120);
                for (int probe = 0; probe < 12 && !acquired; probe++) {
                    int dx = (probe % 2 == 0) ? -24 : 16;
                    ResizeMemoryWin32.SetCursorPos(probeX + dx, probeY);
                    Thread.Sleep(60);
                    int[] current = ResizeMemoryWin32.Rect(hwnd);
                    if (current[1] == rect[1] && current[0] == rect[0] && current[2] != rect[2]) acquired = true;
                }
                if (!acquired) {
                    ResizeMemoryWin32.LeftUp();
                    failure = "drag acquisition did not move window edge";
                    Thread.Sleep(200);
                }
            }
            if (!acquired) { return; }
            failure = "";
            engaged = true;
            rect = ResizeMemoryWin32.Rect(hwnd);
            int left = rect[0];
            int edgeY = rect[1] + rect[3] / 2;
            int screenW = ResizeMemoryWin32.GetSystemMetrics(0);
            var sw = Stopwatch.StartNew();
            long lastMatchMs = 0;
            try {
                while (!stop && sw.ElapsedMilliseconds < durationMs) {
                    double t = sw.Elapsed.TotalSeconds;
                    int width;
                    int delay = stepDelayMs;
                    if (Mode == "continuous") {
                        double cycle = (t % 5.0) / 5.0;
                        double tri = cycle < 0.5 ? cycle * 2.0 : (1.0 - cycle) * 2.0;
                        width = minWidth + (int)((maxWidth - minWidth) * tri);
                    } else {
                        // 180 s + session: 25 s blocks. First 12 s is the slow
                        // reliability triangle, then 13 s of rapid churn: 1 s
                        // sweeps of the full width range with a 4 ms step, and
                        // every other second a short hold at the min/max edge
                        // so alternating swapchain sizes are reconfigured
                        // back-to-back.
                        double block = t % 25.0;
                        if (block < 12.0) {
                            double cycle = (block % 5.0) / 5.0;
                            double tri = cycle < 0.5 ? cycle * 2.0 : (1.0 - cycle) * 2.0;
                            width = minWidth + (int)((maxWidth - minWidth) * tri);
                        } else {
                            double rt = block - 12.0;
                            double rapidCycle = (rt % 1.0);
                            double tri = rapidCycle < 0.5 ? rapidCycle * 2.0 : (1.0 - rapidCycle) * 2.0;
                            width = minWidth + (int)((maxWidth - minWidth) * tri);
                            delay = 4;
                        }
                    }
                    int right = left + width;
                    if (right > screenW - 40) right = screenW - 40;
                    ResizeMemoryWin32.SetCursorPos(right - 2, edgeY);
                    lastWidth = right - left;
                    if (delay >= 10) {
                        int[] current = ResizeMemoryWin32.Rect(hwnd);
                        int actualRight = current[0] + current[2];
                        if (Math.Abs(actualRight - right) <= 24) lastMatchMs = sw.ElapsedMilliseconds;
                    } else {
                        lastMatchMs = sw.ElapsedMilliseconds;
                    }
                    // If another process stole the foreground/mouse capture,
                    // the modal resize loop ended silently. Re-acquire once it
                    // has been out of sync for a second.
                    if (sw.ElapsedMilliseconds - lastMatchMs > 1000) {
                        try { ResizeMemoryWin32.LeftUp(); } catch { }
                        Thread.Sleep(120);
                        bool reacquired = false;
                        for (int attempt = 0; attempt < 5 && !reacquired && !stop; attempt++) {
                            ResizeMemoryWin32.Focus(hwnd);
                            int[] again = ResizeMemoryWin32.Rect(hwnd);
                            if (again[2] <= 0 || again[3] <= 0) { Thread.Sleep(120); continue; }
                            int ax = again[0] + again[2] - 2;
                            int ay = again[1] + again[3] / 2;
                            ResizeMemoryWin32.SetCursorPos(ax, ay);
                            Thread.Sleep(120);
                            if (!ResizeMemoryWin32.LeftDown()) { Thread.Sleep(120); continue; }
                            Thread.Sleep(100);
                            for (int probe = 0; probe < 12 && !reacquired; probe++) {
                                int dx = (probe % 2 == 0) ? -24 : 16;
                                ResizeMemoryWin32.SetCursorPos(ax + dx, ay);
                                Thread.Sleep(60);
                                int[] now = ResizeMemoryWin32.Rect(hwnd);
                                if (now[1] == again[1] && now[0] == again[0] && now[2] != again[2]) reacquired = true;
                            }
                            if (reacquired) {
                                int[] now = ResizeMemoryWin32.Rect(hwnd);
                                left = now[0];
                                edgeY = now[1] + now[3] / 2;
                            } else {
                                ResizeMemoryWin32.LeftUp();
                                Thread.Sleep(150);
                            }
                        }
                        if (!reacquired) { failure = "drag re-acquisition failed"; break; }
                        lastMatchMs = sw.ElapsedMilliseconds;
                    }
                    Thread.Sleep(delay);
                }
            } finally {
                Thread.Sleep(80);
                ResizeMemoryWin32.LeftUp();
            }
        } catch (Exception ex) {
            failure = ex.Message;
            try { ResizeMemoryWin32.LeftUp(); } catch { }
        } finally {
            engaged = false;
        }
    }
}
'@

[void][ResizeMemoryWin32]::MakeDpiAware()

function Build-Fixture {
    if (-not [string]::IsNullOrWhiteSpace($Executable)) { return }
    $script:ExePath = Join-Path $RepoRoot 'out\vulkan-resize-memory\bin\16_native_webgpu_ui.exe'
    if ($SkipBuild -and (Test-Path -LiteralPath $script:ExePath)) { return }
    $binDir = Split-Path -Parent $script:ExePath
    New-Item -ItemType Directory -Force -Path $binDir | Out-Null
    $accessKit = Get-AlicornAccessKit
    Push-Location $RepoRoot
    try {
        $previous = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $Odin build 'examples\16_native_webgpu_ui' "-collection:alicorn=$RepoRoot" @($accessKit.CompilerArguments) -define:WGPU_SHARED=true "-out:$($script:ExePath)" 2>&1 | ForEach-Object { Write-Host $_ }
        $code = $LASTEXITCODE
        $ErrorActionPreference = $previous
        if ($code -ne 0) { throw "memory probe fixture build failed (exit $code)" }
    } finally { Pop-Location }
    $odinRoot = Split-Path -Parent $Odin
    Copy-Item -LiteralPath (Join-Path $odinRoot 'vendor\sdl3\SDL3.dll') -Destination $binDir -Force
    Copy-Item -LiteralPath (Join-Path $odinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll') -Destination $binDir -Force
}

function Get-Percentile {
    param([double[]]$Values, [double]$Fraction)
    if ($null -eq $Values -or $Values.Length -eq 0) { return 0.0 }
    $ordered = @($Values | Sort-Object)
    if ($ordered.Length -eq 1) { return [double]$ordered[0] }
    $index = [int][Math]::Floor($Fraction * ($ordered.Length - 1))
    if ($index -lt 0) { $index = 0 }
    if ($index -ge $ordered.Length) { $index = $ordered.Length - 1 }
    return [double]$ordered[$index]
}

function Get-TraceNumber {
    param([string]$Line, [string]$Key)
    if ($Line -match ('(?:^|\s)' + [regex]::Escape($Key) + '=(-?[0-9]+)')) { return [double]$Matches[1] }
    return -1.0
}

function Read-Sample {
    param([Diagnostics.Process]$Process, [GpuMemorySampler]$Gpu, [SystemMemorySampler]$SystemMemory, [double]$ElapsedSeconds, [string]$Phase)
    $Process.Refresh()
    $gpuSample = $Gpu.Sample($Process.Id)
    $systemSample = $SystemMemory.Sample()
    return [pscustomobject]@{
        elapsed_s = [math]::Round($ElapsedSeconds, 3)
        phase = $Phase
        private_mib = [math]::Round($Process.PrivateMemorySize64 / 1MB, 2)
        working_set_mib = [math]::Round($Process.WorkingSet64 / 1MB, 2)
        gpu_dedicated_mib = [math]::Round($gpuSample[0] / 1MB, 2)
        gpu_shared_mib = [math]::Round($gpuSample[1] / 1MB, 2)
        gpu_committed_mib = [math]::Round($gpuSample[2] / 1MB, 2)
        adapter_dedicated_mib = [math]::Round($gpuSample[3] / 1MB, 2)
        adapter_shared_mib = [math]::Round($gpuSample[4] / 1MB, 2)
        ram_used_mib = [math]::Round($systemSample[0] / 1MB, 2)
        commit_used_mib = [math]::Round($systemSample[1] / 1MB, 2)
        nvml_used_mib = [math]::Round($systemSample[2] / 1MB, 2)
        handles = $Process.HandleCount
        threads = $Process.Threads.Count
        heap_mib = [math]::Round($Process.PagedSystemMemorySize64 / 1MB, 2)
    }
}

function Wait-Window {
    param([Diagnostics.Process]$Process, [int]$TimeoutMs)
    $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ($Process.HasExited) { return [IntPtr]::Zero }
        $hwnd = [ResizeMemoryWin32]::FindSdlWindow($Process.Id, [IntPtr]::Zero)
        if ($hwnd -ne [IntPtr]::Zero) {
            # A shell launched hidden can leave the first SDL ShowWindow overridden
            # to SW_HIDE; show the SDL window explicitly so it is interactive.
            if (-not [ResizeMemoryWin32]::IsWindowVisible($hwnd)) { [void][ResizeMemoryWin32]::Show($hwnd) }
            if ([ResizeMemoryWin32]::IsWindowVisible($hwnd)) { return $hwnd }
        }
        Start-Sleep -Milliseconds 50
    }
    return [IntPtr]::Zero
}

function Invoke-ResizeRun {
    param(
        [string]$Backend,
        [int]$Scale,
        [string]$Mode,
        [int]$Seconds,
        [string]$Label
    )
    $runName = "$Label-$Backend-${Scale}x"
    Write-Host ("[run] {0} backend={1} scale={2}x mode={3} seconds={4}" -f $runName, $Backend, $Scale, $Mode, $Seconds)
    $originalDpi = [ResizeMemoryWin32]::GetLogicalDpiOverride()
    $dpiBefore = [ResizeMemoryWin32]::MonitorDpiAt(100, 100)
    $dpiApplied = $false
    $errorText = ''
    $proc = $null
    $capture = $null
    $samples = New-Object System.Collections.Generic.List[object]
    $traceLines = New-Object System.Collections.Generic.List[string]
    $stdout = ''
    $stderr = ''
    $exit = -1
    $driveFailure = ''
    $timer = [Diagnostics.Stopwatch]::StartNew()
    try {
        if ($Scale -eq 2) {
            # SPI_SETLOGICALDPIOVERRIDE index 4 = 192 DPI (200 %).
            if (-not [ResizeMemoryWin32]::SetLogicalDpiOverride(4)) { throw 'could not set 200 % logical DPI override' }
            $dpiApplied = $true
            Start-Sleep -Milliseconds 400
        }
        $dpiActive = [ResizeMemoryWin32]::MonitorDpiAt(100, 100)

        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $script:ExePath
        $traceArgument = if ($NoTrace) { '' } else { ' --test-live-resize-trace' }
        $psi.Arguments = "--live-resize-smoke --interactive$traceArgument --backend=$Backend"
        $psi.WorkingDirectory = Split-Path -Parent $script:ExePath
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $proc = [Diagnostics.Process]::new()
        $proc.StartInfo = $psi
        [void]$proc.Start()
        $capture = [ResizeMemoryCapture]::Start($proc)
        $hwnd = Wait-Window -Process $proc -TimeoutMs 15000
        if ($hwnd -eq [IntPtr]::Zero) { throw 'fixture window did not appear' }
        [void][ResizeMemoryWin32]::SetPos($hwnd, 120, 120, 1100, 700)
        Start-Sleep -Milliseconds 400
        $focused = $false
        for ($try = 0; $try -lt 10 -and -not $focused; $try++) {
            $focused = [ResizeMemoryWin32]::Focus($hwnd)
            if (-not $focused) { Start-Sleep -Milliseconds 150 }
        }
        if (-not $focused) { throw 'could not focus fixture window' }
        $gpu = [GpuMemorySampler]::new()
        $systemMemory = [SystemMemorySampler]::new()
        if (-not $gpu.Available) { Write-Host '[warn] PDH GPU process counters unavailable' }
        if (-not $systemMemory.NvmlAvailable) { Write-Host '[warn] NVML unavailable; driver total not sampled' }

        # Baseline idle window before the drag.
        $baselineEnd = [DateTime]::UtcNow.AddSeconds($BaselineSeconds)
        while ([DateTime]::UtcNow -lt $baselineEnd) {
            if ($proc.HasExited) { throw 'fixture exited during baseline' }
            $samples.Add((Read-Sample -Process $proc -Gpu $gpu -SystemMemory $systemMemory -ElapsedSeconds $timer.Elapsed.TotalSeconds -Phase 'baseline'))
            Start-Sleep -Milliseconds $SampleIntervalMs
        }

        if ($Mode -eq 'idle') {
            $holdEnd = [DateTime]::UtcNow.AddSeconds($Seconds)
            while ([DateTime]::UtcNow -lt $holdEnd -and -not $proc.HasExited) {
                $samples.Add((Read-Sample -Process $proc -Gpu $gpu -SystemMemory $systemMemory -ElapsedSeconds $timer.Elapsed.TotalSeconds -Phase 'idle'))
                Start-Sleep -Milliseconds $SampleIntervalMs
            }
            $dragEndElapsed = $timer.Elapsed.TotalSeconds
        } else {
            $driver = [ResizeGestureDriver]::new()
            [void]$driver.Start($hwnd, $Mode, $Seconds * 1000, 760, 1320, $DragStepMs)
            $dragDeadline = [DateTime]::UtcNow.AddSeconds($Seconds + 3)
            while (-not $driver.engaged -and -not $proc.HasExited -and [DateTime]::UtcNow -lt $dragDeadline) { Start-Sleep -Milliseconds 50 }
            if (-not $driver.engaged -and -not $proc.HasExited) {
                $driveFailure = 'driver never acquired drag'
            }
            while ($proc.HasExited -eq $false -and $driver.engaged) {
                $samples.Add((Read-Sample -Process $proc -Gpu $gpu -SystemMemory $systemMemory -ElapsedSeconds $timer.Elapsed.TotalSeconds -Phase 'drag'))
                Start-Sleep -Milliseconds $SampleIntervalMs
            }
            if ($driver.engaged -or $driver.failure -ne '') { $driver.Stop() }
            if ($driver.failure -ne '') { $driveFailure = $driver.failure }
            $dragEndElapsed = $timer.Elapsed.TotalSeconds
        }

        # Post-drag settle: no window input; the fixture keeps its retained
        # motion animating, so the surface stays live but must not reconfigure.
        $settleEnd = [DateTime]::UtcNow.AddSeconds($SettleSeconds)
        while ([DateTime]::UtcNow -lt $settleEnd -and -not $proc.HasExited) {
            $samples.Add((Read-Sample -Process $proc -Gpu $gpu -SystemMemory $systemMemory -ElapsedSeconds $timer.Elapsed.TotalSeconds -Phase 'settle'))
            Start-Sleep -Milliseconds $SampleIntervalMs
        }
        $gpu.Dispose()
        $systemMemory.Dispose()
        Start-Sleep -Milliseconds 200
        [void][ResizeMemoryWin32]::PostClose($hwnd)
        $exitDeadline = [DateTime]::UtcNow.AddSeconds(15)
        while (-not $proc.HasExited -and [DateTime]::UtcNow -lt $exitDeadline) { Start-Sleep -Milliseconds 50 }
        if (-not $proc.HasExited) { $proc.Kill() }
        $proc.WaitForExit(5000) | Out-Null
        $exit = $proc.ExitCode
    } catch {
        $errorText = $_.Exception.Message
        if ($proc -ne $null -and -not $proc.HasExited) { try { $proc.Kill() } catch { } }
    } finally {
        if ($capture -ne $null) { $capture.Wait(); $stdout = $capture.Text(); $stderr = $capture.Err }
        if ($dpiApplied) {
            [void][ResizeMemoryWin32]::SetLogicalDpiOverride($originalDpi)
            Start-Sleep -Milliseconds 400
        }
        $restoredDpi = [ResizeMemoryWin32]::MonitorDpiAt(100, 100)
        if ($proc -ne $null) { $proc.Dispose() }
    }
    $timer.Stop()

    if ($stdout.Length -gt 0) {
        [IO.File]::WriteAllText((Join-Path $RunDir "$runName.log"), ($stdout + "`n--- stderr ---`n" + $stderr), [Text.UTF8Encoding]::new($false))
    }
    $allTrace = @($stdout -split "`r?`n" | Where-Object { $_.StartsWith('live_resize_frame ') })
    $allTrace | Set-Content -LiteralPath (Join-Path $RunDir "$runName-frames.log") -Encoding UTF8
    $samples | Export-Csv -NoTypeInformation -LiteralPath (Join-Path $RunDir "$runName-memory.csv")

    $g2p = New-Object System.Collections.Generic.List[double]
    $configures = New-Object System.Collections.Generic.List[double]
    $intervals = New-Object System.Collections.Generic.List[double]
    $adopt = New-Object System.Collections.Generic.List[double]
    $present = New-Object System.Collections.Generic.List[double]
    $overBudget = New-Object System.Collections.Generic.List[object]
    $slowConfigure = New-Object System.Collections.Generic.List[object]
    $slowPresent = New-Object System.Collections.Generic.List[object]
    $geometryFrames = 0
    $geometryAdoptions = 0
    $frameIndex = 0
    foreach ($line in $allTrace) {
        $frameIndex++
        $interval = Get-TraceNumber $line 'interval_ns'
        if ($interval -gt 0) { $intervals.Add($interval) }
        $g = Get-TraceNumber $line 'geometry_to_present_ns'
        if ($g -gt 0) {
            $geometryFrames++
            $g2p.Add($g)
            if ($g -gt 16666667) {
                $overBudget.Add([pscustomobject]@{
                    frame = $frameIndex
                    geometry_to_present_ms = [math]::Round($g / 1e6, 3)
                    interval_ms = [math]::Round($interval / 1e6, 3)
                    cause = if ($line -match 'cause=(\S+)') { $Matches[1] } else { '' }
                    reconfigure_ms = [math]::Round((Get-TraceNumber $line 'reconfigure_ns') / 1e6, 3)
                    adopt_ms = [math]::Round((Get-TraceNumber $line 'adopt_ns') / 1e6, 3)
                    resize_configure_ms = [math]::Round((Get-TraceNumber $line 'resize_configure_ns') / 1e6, 3)
                    resize_metrics_ms = [math]::Round((Get-TraceNumber $line 'resize_metrics_ns') / 1e6, 3)
                    resize_visibility_ms = [math]::Round((Get-TraceNumber $line 'resize_visibility_ns') / 1e6, 3)
                    resize_presenter_ms = [math]::Round((Get-TraceNumber $line 'resize_presenter_ns') / 1e6, 3)
                    resize_sync_chrome_ms = [math]::Round((Get-TraceNumber $line 'resize_sync_chrome_ns') / 1e6, 3)
                    description_ms = [math]::Round((Get-TraceNumber $line 'description_ns') / 1e6, 3)
                    acquire_ms = [math]::Round((Get-TraceNumber $line 'acquire_ns') / 1e6, 3)
                    encode_ms = [math]::Round((Get-TraceNumber $line 'encode_ns') / 1e6, 3)
                    submit_ms = [math]::Round((Get-TraceNumber $line 'submit_ns') / 1e6, 3)
                    present_ms = [math]::Round((Get-TraceNumber $line 'present_ns') / 1e6, 3)
                    poll_ms = [math]::Round((Get-TraceNumber $line 'poll_ns') / 1e6, 3)
                    frame_ms = [math]::Round((Get-TraceNumber $line 'frame_ns') / 1e6, 3)
                    line = $line
                })
            }
        }
        $rc = Get-TraceNumber $line 'resize_configure_ns'
        if ($rc -ge 0) { $configures.Add($rc) }
        $a = Get-TraceNumber $line 'adopt_ns'
        if ($a -gt 0) { $adopt.Add($a) }
        $p = Get-TraceNumber $line 'present_ns'
        if ($p -gt 0) { $present.Add($p) }
    }
    $summaryLine = @($stdout -split "`r?`n" | Where-Object { $_.StartsWith('webgpu_live_resize ') } | Select-Object -Last 1)
    $summaryText = if ($summaryLine) { $summaryLine[0] } else { '' }
    function SummaryValue([string]$Text, [string]$Key) {
        if ($Text -match ('(?:^|\s)' + [regex]::Escape($Key) + '(?:=|\s+)(-?[0-9]+)')) { return [long]$Matches[1] }
        return 0
    }
    $surfaceConfigures = SummaryValue $summaryText 'surface_configures'
    $framesReported = SummaryValue $summaryText 'frames'
    $geometryAdoptions = SummaryValue $summaryText 'geometry_adoptions'
    $stepFailures = SummaryValue $summaryText 'step_failures'
    $presentGapsOverFrame = SummaryValue $summaryText 'present_gaps_over_frame'
    $presentGapsOverTwo = SummaryValue $summaryText 'present_gaps_over_two_frames'
    $smokePass = [bool]($stdout -match 'live_resize_smoke PASS')

    $dragSamples = @($samples | Where-Object { $_.phase -eq 'drag' -or $_.phase -eq 'idle' })
    $baselineSamples = @($samples | Where-Object { $_.phase -eq 'baseline' })
    $settleSamples = @($samples | Where-Object { $_.phase -eq 'settle' })
    $firstDrag = if ($dragSamples.Count -gt 0) { $dragSamples[0] } else { $null }
    $lastDrag = if ($dragSamples.Count -gt 0) { $dragSamples[-1] } else { $null }
    $lastSettle = if ($settleSamples.Count -gt 0) { $settleSamples[-1] } else { $null }
    $baseAvg = if ($baselineSamples.Count -gt 0) {
        [pscustomobject]@{
            private_mib = [math]::Round(($baselineSamples | Measure-Object private_mib -Average).Average, 2)
            gpu_dedicated_mib = [math]::Round(($baselineSamples | Measure-Object gpu_dedicated_mib -Average).Average, 2)
            gpu_shared_mib = [math]::Round(($baselineSamples | Measure-Object gpu_shared_mib -Average).Average, 2)
            adapter_dedicated_mib = [math]::Round(($baselineSamples | Measure-Object adapter_dedicated_mib -Average).Average, 2)
            adapter_shared_mib = [math]::Round(($baselineSamples | Measure-Object adapter_shared_mib -Average).Average, 2)
            ram_used_mib = [math]::Round(($baselineSamples | Measure-Object ram_used_mib -Average).Average, 2)
            commit_used_mib = [math]::Round(($baselineSamples | Measure-Object commit_used_mib -Average).Average, 2)
            nvml_used_mib = [math]::Round(($baselineSamples | Measure-Object nvml_used_mib -Average).Average, 2)
            handles = [math]::Round(($baselineSamples | Measure-Object handles -Average).Average, 1)
        }
    } else { $null }

    $g2pArr = $g2p.ToArray()
    $cfgArr = $configures.ToArray()
    $intArr = $intervals.ToArray()
    $over16 = @($g2pArr | Where-Object { $_ -gt 16666667 }).Count
    $over33 = @($g2pArr | Where-Object { $_ -gt 33333333 }).Count
    $result = [pscustomobject]@{
        run = $runName
        backend = $Backend
        scale = $Scale
        mode = $Mode
        seconds = $Seconds
        dpi_before = $dpiBefore
        dpi_active = $dpiActive
        dpi_restored = $restoredDpi
        exit = $exit
        smoke_pass = $smokePass
        error = $errorText
        drive_failure = $driveFailure
        frames = $framesReported
        geometry_frames = $geometryFrames
        geometry_adoptions = $geometryAdoptions
        surface_configures = $surfaceConfigures
        step_failures = $stepFailures
        present_gaps_over_frame = $presentGapsOverFrame
        present_gaps_over_two_frames = $presentGapsOverTwo
        g2p_p50_ms = [math]::Round((Get-Percentile $g2pArr 0.5) / 1e6, 2)
        g2p_p95_ms = [math]::Round((Get-Percentile $g2pArr 0.95) / 1e6, 2)
        g2p_p99_ms = [math]::Round((Get-Percentile $g2pArr 0.99) / 1e6, 2)
        g2p_max_ms = [math]::Round((($g2pArr | Measure-Object -Maximum).Maximum) / 1e6, 2)
        g2p_over_16_7ms = $over16
        g2p_over_33_3ms = $over33
        configure_p95_ms = [math]::Round((Get-Percentile $cfgArr 0.95) / 1e6, 2)
        configure_max_ms = [math]::Round((($cfgArr | Measure-Object -Maximum).Maximum) / 1e6, 2)
        interval_p50_ms = [math]::Round((Get-Percentile $intArr 0.5) / 1e6, 2)
        interval_p95_ms = [math]::Round((Get-Percentile $intArr 0.95) / 1e6, 2)
        interval_max_ms = [math]::Round((($intArr | Measure-Object -Maximum).Maximum) / 1e6, 2)
        samples = $samples.Count
        baseline_private_mib = if ($baseAvg) { $baseAvg.private_mib } else { 0 }
        baseline_gpu_dedicated_mib = if ($baseAvg) { $baseAvg.gpu_dedicated_mib } else { 0 }
        baseline_gpu_shared_mib = if ($baseAvg) { $baseAvg.gpu_shared_mib } else { 0 }
        baseline_adapter_dedicated_mib = if ($baseAvg) { $baseAvg.adapter_dedicated_mib } else { 0 }
        baseline_adapter_shared_mib = if ($baseAvg) { $baseAvg.adapter_shared_mib } else { 0 }
        baseline_ram_used_mib = if ($baseAvg) { $baseAvg.ram_used_mib } else { 0 }
        baseline_commit_used_mib = if ($baseAvg) { $baseAvg.commit_used_mib } else { 0 }
        baseline_nvml_used_mib = if ($baseAvg) { $baseAvg.nvml_used_mib } else { 0 }
        baseline_handles = if ($baseAvg) { $baseAvg.handles } else { 0 }
        drag_first_private_mib = if ($firstDrag) { $firstDrag.private_mib } else { 0 }
        drag_first_gpu_dedicated_mib = if ($firstDrag) { $firstDrag.gpu_dedicated_mib } else { 0 }
        drag_last_private_mib = if ($lastDrag) { $lastDrag.private_mib } else { 0 }
        drag_last_gpu_dedicated_mib = if ($lastDrag) { $lastDrag.gpu_dedicated_mib } else { 0 }
        drag_last_gpu_shared_mib = if ($lastDrag) { $lastDrag.gpu_shared_mib } else { 0 }
        drag_last_adapter_dedicated_mib = if ($lastDrag) { $lastDrag.adapter_dedicated_mib } else { 0 }
        drag_last_adapter_shared_mib = if ($lastDrag) { $lastDrag.adapter_shared_mib } else { 0 }
        drag_last_ram_used_mib = if ($lastDrag) { $lastDrag.ram_used_mib } else { 0 }
        drag_last_commit_used_mib = if ($lastDrag) { $lastDrag.commit_used_mib } else { 0 }
        drag_last_nvml_used_mib = if ($lastDrag) { $lastDrag.nvml_used_mib } else { 0 }
        drag_last_handles = if ($lastDrag) { $lastDrag.handles } else { 0 }
        settle_private_mib = if ($lastSettle) { $lastSettle.private_mib } else { 0 }
        settle_gpu_dedicated_mib = if ($lastSettle) { $lastSettle.gpu_dedicated_mib } else { 0 }
        settle_gpu_shared_mib = if ($lastSettle) { $lastSettle.gpu_shared_mib } else { 0 }
        settle_adapter_dedicated_mib = if ($lastSettle) { $lastSettle.adapter_dedicated_mib } else { 0 }
        settle_adapter_shared_mib = if ($lastSettle) { $lastSettle.adapter_shared_mib } else { 0 }
        settle_ram_used_mib = if ($lastSettle) { $lastSettle.ram_used_mib } else { 0 }
        settle_commit_used_mib = if ($lastSettle) { $lastSettle.commit_used_mib } else { 0 }
        settle_nvml_used_mib = if ($lastSettle) { $lastSettle.nvml_used_mib } else { 0 }
        settle_handles = if ($lastSettle) { $lastSettle.handles } else { 0 }
        drag_seconds = [math]::Round($dragEndElapsed, 2)
        trace = Join-Path $RunDir "$runName-frames.log"
        memory_csv = Join-Path $RunDir "$runName-memory.csv"
        over_budget_frames = $overBudget
        summary_line = $summaryText
    }
    $result | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $RunDir "$runName.json") -Encoding UTF8
    if ($overBudget.Count -gt 0) {
        $overBudget | Select-Object -ExcludeProperty line | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $RunDir "$runName-overbudget.json") -Encoding UTF8
    }
    Write-Host ("[done] {0}: exit={1} smoke={2} frames={3} geometry_frames={4} configures={5} g2p p50/p95/p99/max={6}/{7}/{8}/{9}ms over16={10} over33={11} interval p95/max={12}/{13}ms" -f `
        $runName, $exit, $smokePass, $framesReported, $geometryFrames, $surfaceConfigures,
        $result.g2p_p50_ms, $result.g2p_p95_ms, $result.g2p_p99_ms, $result.g2p_max_ms, $over16, $over33,
        $result.interval_p95_ms, $result.interval_max_ms)
    Write-Host ("[memory] {0}: baseline priv/gpu_ded/gpu_sh/nvml/ram/commit/handles={1}/{2}/{3}/{4}/{5}/{6}/{7} -> active_end={8}/{9}/{10}/{11}/{12}/{13}/{14} -> settle={15}/{16}/{17}/{18}/{19}/{20}/{21}" -f `
        $runName, $result.baseline_private_mib, $result.baseline_gpu_dedicated_mib, $result.baseline_gpu_shared_mib, $result.baseline_nvml_used_mib, $result.baseline_ram_used_mib, $result.baseline_commit_used_mib, $result.baseline_handles,
        $result.drag_last_private_mib, $result.drag_last_gpu_dedicated_mib, $result.drag_last_gpu_shared_mib, $result.drag_last_nvml_used_mib, $result.drag_last_ram_used_mib, $result.drag_last_commit_used_mib, $result.drag_last_handles,
        $result.settle_private_mib, $result.settle_gpu_dedicated_mib, $result.settle_gpu_shared_mib, $result.settle_nvml_used_mib, $result.settle_ram_used_mib, $result.settle_commit_used_mib, $result.settle_handles)
    if ($errorText -ne '') { Write-Host ("[error] {0}: {1}" -f $runName, $errorText) }
    if ($driveFailure -ne '') { Write-Host ("[warn] {0}: {1}" -f $runName, $driveFailure) }
    return $result
}

Build-Fixture
if ([string]::IsNullOrWhiteSpace($Executable)) { $script:ExePath = Join-Path $RepoRoot 'out\vulkan-resize-memory\bin\16_native_webgpu_ui.exe' }
else { $script:ExePath = (Resolve-Path -LiteralPath $Executable).Path }

$results = New-Object System.Collections.Generic.List[object]
$scenarios = @()
if ($Scenario -in @('both', 'all', 'continuous')) { $scenarios += @{ Mode = 'continuous'; Seconds = $ContinuousSeconds; Label = 'continuous' } }
if ($Scenario -in @('both', 'all', 'oscillate')) { $scenarios += @{ Mode = 'oscillate'; Seconds = $OscillateSeconds; Label = 'oscillate' } }
if ($Scenario -in @('all', 'idle')) { $scenarios += @{ Mode = 'idle'; Seconds = $IdleControlSeconds; Label = 'idle' } }

try {
    foreach ($backend in $Backends) {
        foreach ($scale in $Scales) {
            foreach ($entry in $scenarios) {
                $results.Add((Invoke-ResizeRun -Backend $backend -Scale $scale -Mode $entry.Mode -Seconds $entry.Seconds -Label $entry.Label))
            }
        }
    }
} finally {
    $results | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $RunDir 'summary.json') -Encoding UTF8
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Vulkan resize memory probe summary')
    $lines.Add('')
    $lines.Add('| Run | Exit | Smoke | Frames | Geom | Configures | g2p p50/p95/max ms | over16/33 | Interval p95/max ms | Baseline priv/ded/shared/nvml/ram/handles | Active end priv/ded/shared/nvml/ram/handles | Settle priv/ded/shared/nvml/ram/handles |')
    $lines.Add('| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |')
    foreach ($r in $results) {
        $lines.Add(("| {0} | {1} | {2} | {3} | {4} | {5} | {6}/{7}/{8} | {9}/{10} | {11}/{12} | {13}/{14}/{15}/{16}/{17}/{18} | {19}/{20}/{21}/{22}/{23}/{24} | {25}/{26}/{27}/{28}/{29}/{30} |" -f `
            $r.run, $r.exit, $r.smoke_pass, $r.frames, $r.geometry_frames, $r.surface_configures,
            $r.g2p_p50_ms, $r.g2p_p95_ms, $r.g2p_max_ms, $r.g2p_over_16_7ms, $r.g2p_over_33_3ms,
            $r.interval_p95_ms, $r.interval_max_ms,
            $r.baseline_private_mib, $r.baseline_gpu_dedicated_mib, $r.baseline_gpu_shared_mib, $r.baseline_nvml_used_mib, $r.baseline_ram_used_mib, $r.baseline_handles,
            $r.drag_last_private_mib, $r.drag_last_gpu_dedicated_mib, $r.drag_last_gpu_shared_mib, $r.drag_last_nvml_used_mib, $r.drag_last_ram_used_mib, $r.drag_last_handles,
            $r.settle_private_mib, $r.settle_gpu_dedicated_mib, $r.settle_gpu_shared_mib, $r.settle_nvml_used_mib, $r.settle_ram_used_mib, $r.settle_handles))
    }
    $lines | Set-Content -LiteralPath (Join-Path $RunDir 'summary.md') -Encoding UTF8
    Write-Host "summary=$((Join-Path $RunDir 'summary.md'))"
}
