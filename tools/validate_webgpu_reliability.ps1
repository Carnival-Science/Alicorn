param(
    [string]$Odin,
    [ValidateSet('d3d12', 'vulkan')][string[]]$Backends = @('d3d12', 'vulkan'),
    [string]$OutputDir = 'out\webgpu-reliability',
    [string]$RunName = '',
    [int]$LaunchRuns = 20,
    [int]$ResizeContractRuns = 1,
    [int]$ContinuousResizeSeconds = 75,
    [int]$MinimizeRuns = 20,
    [int]$SecondaryRuns = 20,
    [int]$DpiRuns = 10,
    [int]$RecreationRuns = 10,
    [int]$DiskStressRuns = 5,
    [int]$DiskStressStreams = 4,
    [int]$DiskStressSizeMB = 512,
    [string]$PatchedWgpuDirectory = 'out\wgpu-target\release',
    [switch]$SkipBuild,
    [switch]$SkipChrome,
    [switch]$SkipDiskStress,
    [switch]$SkipContinuousResize,
    [switch]$SkipRemovalHarness,
    [switch]$SkipRealDisplayScale,
    [switch]$SkipLaunch,
    [switch]$SkipMinimize,
    [switch]$SkipSecondary,
    [switch]$SkipDpi,
    [switch]$SkipRecreation
)

# Windows WebGPU reliability matrix runner.
#
# Runs the P0 reliability matrix on a real GPT/driver stack and writes a
# per-scenario pass/fail + timing report. Scenarios:
#   launch_shutdown        fresh process launch/shutdown xN with --timings,
#                          --diagnostic-events, process memory and disk IO
#   continuous_resize      contract drag (validate_native_webgpu_resize) plus
#                          a continuous real edge drag for N seconds with
#                          per-frame #211/#229 stage attribution
#   minimize_restore       xN minimize/restore while idle and during retained
#                          motion (no catch-up storm, motion settles)
#   secondary_windows      xN secondary create/present/destroy processes plus
#                          closing the secondary while the primary resizes
#   dpi_transitions        synthetic WM_DPICHANGED/WM_DISPLAYCHANGE sweep xN
#                          and a real SPI_SETLOGICALDPIOVERRIDE scale change
#                          (96 -> 120 -> 96 DPI) restored in finally
#   device_recreation      simulated device loss/recovery xN per backend, and
#                          the induced D3D12 removal harness when the patched
#                          validation DLL is built
#   startup_disk_pressure  fresh launches while concurrent large unbuffered
#                          file copies saturate the system disk, compared with
#                          the warm launch baseline
#
# Every failure records the failing operation and its diagnostics (presenter
# retirement counters, startup phase attribution, frame stage times, or the
# host's own --diagnostics capture bundle per #193).
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if ([string]::IsNullOrWhiteSpace($RunName)) { $RunName = Get-Date -Format 'yyyyMMdd-HHmmss' }
$OutputRoot = if ([IO.Path]::IsPathRooted($OutputDir)) { $OutputDir } else { Join-Path $RepoRoot $OutputDir }
$RunDir = Join-Path $OutputRoot $RunName
$LogDir = Join-Path $RunDir 'logs'
$DiagDir = Join-Path $RunDir 'diagnostics'
$FrameDir = Join-Path $RunDir 'frames'
$BinDir = Join-Path $RepoRoot 'out\webgpu-reliability\bin'
foreach ($dir in @($RunDir, $LogDir, $DiagDir, $FrameDir, $BinDir)) {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
}
$script:Results = New-Object System.Collections.Generic.List[object]
$script:LaunchBaselines = @{}

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class ReliabilityWin32 {
    private delegate bool EnumWindowsProc(IntPtr hwnd, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr data);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr hwnd, StringBuilder name, int count);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr hwnd, StringBuilder name, int count);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int command);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint attach, uint attachTo, bool value);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, UIntPtr wparam, IntPtr lparam);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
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

    public static IntPtr FindSdlWindow(int processId, string titleContains, IntPtr exclude) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr hwnd, IntPtr data) {
            uint pid; GetWindowThreadProcessId(hwnd, out pid);
            if (pid != processId || hwnd == exclude) return true;
            if (ClassOf(hwnd) != "SDL_app" || !IsWindowVisible(hwnd)) return true;
            if (!String.IsNullOrEmpty(titleContains) && TitleOf(hwnd).IndexOf(titleContains, StringComparison.OrdinalIgnoreCase) < 0) return true;
            found = hwnd;
            return false;
        }, IntPtr.Zero);
        return found;
    }

    public static int[] Rect(IntPtr hwnd) {
        RECT r; if (!GetWindowRect(hwnd, out r)) return new int[] { 0, 0, 0, 0 };
        return new int[] { r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top };
    }
    public static int[] Client(IntPtr hwnd) {
        RECT r; if (!GetClientRect(hwnd, out r)) return new int[] { 0, 0 };
        return new int[] { r.Right - r.Left, r.Bottom - r.Top };
    }
    public static bool SetPos(IntPtr hwnd, int x, int y, int w, int h) {
        return SetWindowPos(hwnd, IntPtr.Zero, x, y, w, h, 0x0004);
    }
    public static bool PostClose(IntPtr hwnd) { return PostMessage(hwnd, WM_CLOSE, UIntPtr.Zero, IntPtr.Zero); }
    public static bool Minimize(IntPtr hwnd) { return ShowWindow(hwnd, 6); }
    public static bool Restore(IntPtr hwnd) { return ShowWindow(hwnd, 9); }

    public static bool Focus(IntPtr hwnd) {
        IntPtr foreground = GetForegroundWindow();
        uint foregroundPid, targetPid;
        uint foregroundThread = foreground != IntPtr.Zero ? GetWindowThreadProcessId(foreground, out foregroundPid) : 0;
        uint targetThread = hwnd != IntPtr.Zero ? GetWindowThreadProcessId(hwnd, out targetPid) : 0;
        bool attached = foregroundThread != 0 && targetThread != 0 && foregroundThread != targetThread &&
            AttachThreadInput(foregroundThread, targetThread, true);
        ShowWindow(hwnd, 9);
        BringWindowToTop(hwnd);
        SetForegroundWindow(hwnd);
        if (attached) AttachThreadInput(foregroundThread, targetThread, false);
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

    public static bool ContinuousResize(IntPtr hwnd, int durationMs, int minWidth, int maxWidth, int stepDelayMs) {
        for (int attempt = 0; attempt < 3; attempt++) {
            int[] rect = Rect(hwnd);
            if (rect[2] <= 0 || rect[3] <= 0) return false;
            int startX = rect[0] + rect[2] - 2;
            int edgeY = rect[1] + rect[3] / 2;
            SetCursorPos(startX, edgeY);
            Thread.Sleep(150);
            if (!LeftDown()) return false;
            Thread.Sleep(120);
            bool engaged = false;
            for (int probe = 0; probe < 8 && !engaged; probe++) {
                int dx = (probe % 2 == 0) ? -24 : 16;
                SetCursorPos(startX + dx, edgeY);
                Thread.Sleep(45);
                int[] current = Rect(hwnd);
                if (current[1] == rect[1] && current[0] == rect[0] && current[2] != rect[2]) engaged = true;
            }
            if (!engaged) {
                LeftUp();
                Thread.Sleep(150);
                continue;
            }
            rect = Rect(hwnd);
            int left = rect[0];
            edgeY = rect[1] + rect[3] / 2;
            int screenW = GetSystemMetrics(0);
            var sw = Stopwatch.StartNew();
            try {
                while (sw.ElapsedMilliseconds < durationMs) {
                    double t = sw.Elapsed.TotalSeconds;
                    double cycle = (t % 5.0) / 5.0;
                    double tri = cycle < 0.5 ? cycle * 2.0 : (1.0 - cycle) * 2.0;
                    int width = minWidth + (int)((maxWidth - minWidth) * tri);
                    int right = left + width;
                    if (right > screenW - 40) right = screenW - 40;
                    SetCursorPos(right - 2, edgeY);
                    Thread.Sleep(stepDelayMs);
                }
            } finally {
                Thread.Sleep(80);
                LeftUp();
            }
            return true;
        }
        return false;
    }

    public static bool ResizeAndCloseChild(IntPtr hwnd, IntPtr child, int steps, int delayMs) {
        int[] rect = Rect(hwnd);
        if (rect[2] <= 0 || rect[3] <= 0) return false;
        int edgeY = rect[1] + rect[3] / 2;
        int x = rect[0] + rect[2] - 2;
        SetCursorPos(x, edgeY);
        Thread.Sleep(120);
        if (!LeftDown()) return false;
        Thread.Sleep(100);
        try {
            for (int i = 1; i <= steps; i++) {
                x += 4;
                SetCursorPos(x, edgeY);
                if (i == steps / 2 && child != IntPtr.Zero) PostMessage(child, WM_CLOSE, UIntPtr.Zero, IntPtr.Zero);
                Thread.Sleep(delayMs);
            }
        } finally {
            Thread.Sleep(80);
            LeftUp();
        }
        return true;
    }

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

public class ProcessOutputCapture {
    Thread outThread;
    Thread errThread;
    public string Out = "";
    public string Err = "";
    public static ProcessOutputCapture Start(Process process) {
        ProcessOutputCapture capture = new ProcessOutputCapture();
        capture.outThread = new Thread(delegate() {
            try { capture.Out = process.StandardOutput.ReadToEnd(); } catch { }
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
}

public class ReliabilitySample {
    public double PeakWorkingSet;
    public double PeakPrivate;
    public ulong ReadBytes;
    public ulong WriteBytes;
    public int Samples;
}

public class ProcessSampler {
    [StructLayout(LayoutKind.Sequential)] struct IO_COUNTERS {
        public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount;
        public ulong ReadTransferCount, WriteTransferCount, OtherTransferCount;
    }
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetProcessIoCounters(IntPtr process, out IO_COUNTERS counters);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    Process process;
    IntPtr handle;
    Thread thread;
    volatile bool stop;
    ReliabilitySample result = new ReliabilitySample();
    public static ProcessSampler Start(int pid) {
        ProcessSampler sampler = new ProcessSampler();
        try {
            sampler.process = Process.GetProcessById(pid);
            sampler.handle = OpenProcess(0x1000, false, pid);
        } catch { }
        sampler.thread = new Thread(sampler.Loop);
        sampler.thread.IsBackground = true;
        sampler.thread.Start();
        return sampler;
    }
    void Loop() {
        while (!stop) {
            try {
                if (process != null) {
                    process.Refresh();
                    double ws = (double)process.WorkingSet64;
                    double priv = (double)process.PrivateMemorySize64;
                    if (ws > result.PeakWorkingSet) result.PeakWorkingSet = ws;
                    if (priv > result.PeakPrivate) result.PeakPrivate = priv;
                    if (process.HasExited) break;
                }
                if (handle != IntPtr.Zero) {
                    IO_COUNTERS io;
                    if (GetProcessIoCounters(handle, out io)) {
                        result.ReadBytes = io.ReadTransferCount;
                        result.WriteBytes = io.WriteTransferCount;
                    }
                }
                result.Samples++;
            } catch { }
            Thread.Sleep(5);
        }
    }
    public ReliabilitySample Stop() {
        stop = true;
        try { if (thread != null) thread.Join(500); } catch { }
        try { if (handle != IntPtr.Zero) CloseHandle(handle); } catch { }
        try { if (process != null) process.Dispose(); } catch { }
        return result;
    }
}

public static class DiskStress {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CopyFileExW(string source, string destination, IntPtr progress, IntPtr cancel, IntPtr data, uint flags);
    static volatile bool stop;
    static List<Thread> threads = new List<Thread>();
    public static void Start(string source, string directory, int streams) {
        stop = false;
        threads.Clear();
        for (int i = 0; i < streams; i++) {
            int index = i;
            Thread t = new Thread(delegate() {
                string dest = Path.Combine(directory, "stress-dst-" + index + ".bin");
                while (!stop) {
                    try { CopyFileExW(source, dest, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, 0x08); }
                    catch { Thread.Sleep(2); }
                }
            });
            t.IsBackground = true;
            t.Start();
            threads.Add(t);
        }
    }
    public static void Stop() {
        stop = true;
        foreach (Thread t in threads) { try { t.Join(1000); } catch { } }
        threads.Clear();
    }
}
'@

[void][ReliabilityWin32]::MakeDpiAware()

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

function Format-Ms([double]$Nanoseconds) { return ('{0:F2}' -f ($Nanoseconds / 1000000.0)) }

function Get-KeyValues([string]$Line) {
    $values = @{}
    foreach ($match in [regex]::Matches($Line, '([A-Za-z0-9_]+)=(-?[0-9]+)')) {
        $values[$match.Groups[1].Value] = [int64]$match.Groups[2].Value
    }
    return $values
}

function Record-Result {
    param([string]$Backend, [string]$Scenario, [bool]$Pass, [string]$Detail, [hashtable]$Metrics = @{})
    $metricText = (@($Metrics.Keys | Sort-Object | ForEach-Object { "$_=$($Metrics[$_])" }) -join ' ')
    $row = [pscustomobject]@{
        Backend = $Backend
        Scenario = $Scenario
        Status = $(if ($Pass) { 'PASS' } else { 'FAIL' })
        Detail = $Detail
        Metrics = $metricText
    }
    $script:Results.Add($row)
    Write-Host ("[{0}] {1}/{2}: {3} {4}" -f $row.Status, $Backend, $Scenario, $Detail, $metricText)
}

function Invoke-Captured {
    param(
        [string]$FilePath,
        [string[]]$Arguments = @(),
        [int]$TimeoutMs = 60000,
        [switch]$TrackSample,
        [string]$WorkingDirectory = ''
    )
    if ([string]::IsNullOrEmpty($WorkingDirectory)) { $WorkingDirectory = Split-Path -Parent $FilePath }
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $FilePath
    $psi.Arguments = ($Arguments | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::new()
    $p.StartInfo = $psi
    $sw = [Diagnostics.Stopwatch]::StartNew()
    if (-not $p.Start()) { throw "could not start $FilePath" }
    $capture = [ProcessOutputCapture]::Start($p)
    $sampler = if ($TrackSample) { [ProcessSampler]::Start($p.Id) } else { $null }
    $timedOut = $false
    if (-not $p.WaitForExit($TimeoutMs)) {
        $timedOut = $true
        try { $p.Kill() } catch { }
        try { [void]$p.WaitForExit(3000) } catch { }
    }
    $sw.Stop()
    $processSample = if ($null -ne $sampler) { $sampler.Stop() } else { $null }
    $exit = -1
    try { $exit = $p.ExitCode } catch { }
    $capture.Wait()
    $stdout = $capture.Out
    $stderr = $capture.Err
    $p.Dispose()
    return [pscustomobject]@{
        ExitCode = $exit; TimedOut = $timedOut; WallMs = $sw.Elapsed.TotalMilliseconds
        StdOut = $stdout; StdErr = $stderr; Sample = $processSample
    }
}

function Save-Log([string]$Path, $Run) {
    $text = ($Run.StdOut + "`n--- stderr ---`n" + $Run.StdErr)
    [IO.File]::WriteAllText($Path, $text, [Text.UTF8Encoding]::new($false))
}

function Wait-Window([int]$ProcessId, [string]$TitleContains = '', [IntPtr]$Exclude = [IntPtr]::Zero, [int]$TimeoutMs = 15000) {
    $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
    while ([DateTime]::UtcNow -lt $deadline) {
        $hwnd = [ReliabilityWin32]::FindSdlWindow($ProcessId, $TitleContains, $Exclude)
        if ($hwnd -ne [IntPtr]::Zero) { return $hwnd }
        Start-Sleep -Milliseconds 25
    }
    return [IntPtr]::Zero
}

function Wait-ProcessExit($Process, [int]$TimeoutMs) {
    if ($Process.WaitForExit($TimeoutMs)) { return $true }
    return $false
}

function Stop-ProcessTreeSafe($Process) {
    try { if (-not $Process.HasExited) { $Process.Kill() } } catch { }
    try { [void]$Process.WaitForExit(2000) } catch { }
}

function Get-StartupMetrics([string]$StdOut) {
    $line = ($StdOut -split "`r?`n" | Where-Object { $_.StartsWith('[alicorn-webgpu-startup] ') } | Select-Object -First 1)
    if (-not $line) { return $null }
    $v = Get-KeyValues $line
    $get = { param($key) if ($v.ContainsKey($key)) { $v[$key] } else { 0 } }
    $adapterEnum = if ($v.ContainsKey('adapter_enumeration_ns')) { $v['adapter_enumeration_ns'] } else { (& $get 'adapter_ready_ns') - (& $get 'adapter_request_ns') }
    $deviceCreate = if ($v.ContainsKey('device_creation_ns')) { $v['device_creation_ns'] } else { (& $get 'device_ready_ns') - (& $get 'device_request_ns') }
    return [pscustomobject]@{
        StartupLine = $line
        InstanceCreateMs = (& $get 'instance_create_ns') / 1e6
        AdapterEnumMs = $adapterEnum / 1e6
        DeviceCreateMs = $deviceCreate / 1e6
        AppInitPhaseMs = ((& $get 'application_init_ns') - (& $get 'adapter_details_ns')) / 1e6
        WindowShowMs = ((& $get 'window_shown_ns') - (& $get 'application_init_ns')) / 1e6
        FirstPresentMs = (& $get 'first_present_ns') / 1e6
        FirstInteractiveMs = (& $get 'first_interactive_ns') / 1e6
        AdapterRequestMs = (& $get 'adapter_request_ns') / 1e6
        DeviceRequestMs = (& $get 'device_request_ns') / 1e6
    }
}

function Get-HostErrorLines([string]$StdOut, [string]$StdErr) {
    $combined = $StdOut + "`n" + $StdErr
    return @($combined -split "`r?`n" | Where-Object { $_ -match 'in-flight presentation retirement|presentation retry timed out|primary presentation failed|secondary presentation failed|device request still pending|adapter request still pending|WebGPU device recovery failed|adapter/device initialization failed|smoke run timed out' })
}

function Build-App {
    if ($SkipBuild -and (Test-Path -LiteralPath (Join-Path $BinDir '16_native_webgpu_ui.exe')) -and
        (Test-Path -LiteralPath (Join-Path $BinDir 'dpi_transition.exe'))) { return }
    $accessKit = Get-AlicornAccessKit
    $exe = Join-Path $BinDir '16_native_webgpu_ui.exe'
    $dpiExe = Join-Path $BinDir 'dpi_transition.exe'
    Push-Location $RepoRoot
    try {
        $previous = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $Odin build 'examples\16_native_webgpu_ui' "-collection:alicorn=$RepoRoot" @($accessKit.CompilerArguments) -define:WGPU_SHARED=true "-out:$exe" 2>&1 | ForEach-Object { Write-Host $_ }
        $code = $LASTEXITCODE
        if ($code -eq 0) {
            & $Odin build 'tests\fixtures\dpi_transition' "-collection:alicorn=$RepoRoot" @($accessKit.CompilerArguments) -define:WGPU_SHARED=true "-out:$dpiExe" 2>&1 | ForEach-Object { Write-Host $_ }
            $code = $LASTEXITCODE
        }
        $ErrorActionPreference = $previous
        if ($code -ne 0) { throw "reliability fixture build failed (exit $code)" }
    } finally { Pop-Location }
    $odinRoot = Split-Path -Parent $Odin
    Copy-Item -LiteralPath (Join-Path $odinRoot 'vendor\sdl3\SDL3.dll') -Destination $BinDir -Force
    Copy-Item -LiteralPath (Join-Path $odinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll') -Destination $BinDir -Force
}

function Invoke-LaunchSample {
    param([string]$Executable, [string]$Backend, [int]$Index, [string]$Label, [switch]$Diagnostics)
    $diagDir = Join-Path $DiagDir ("{0}-{1}-{2:D2}" -f $Label, $Backend, $Index)
    $runArguments = @('--smoke', '--timings', "--backend=$Backend", '--diagnostic-events', "--capture-dir=$diagDir")
    if ($Diagnostics) { $runArguments += '--diagnostics'; $runArguments += '--capture-after=0' }
    $run = Invoke-Captured -FilePath $Executable -Arguments $runArguments -TimeoutMs 30000 -TrackSample
    $logPath = Join-Path $LogDir ("{0}-{1}-{2:D2}.log" -f $Label, $Backend, $Index)
    Save-Log $logPath $run
    $startup = Get-StartupMetrics $run.StdOut
    $errors = Get-HostErrorLines $run.StdOut $run.StdErr
    $workloadLine = ($run.StdOut -split "`r?`n" | Where-Object { $_ -like '[alicorn-webgpu-workload] frames_presented=*' } | Select-Object -First 1)
    $frames = 0
    if ($workloadLine -match 'frames_presented=(\d+)') { $frames = [int]$Matches[1] }
    $adapterLine = ($run.StdOut -split "`r?`n" | Where-Object { $_ -like '[alicorn-webgpu] adapter backend=*' } | Select-Object -First 1)
    $stall = $run.TimedOut -or ($null -ne $startup -and ($startup.AdapterEnumMs -gt 5000 -or $startup.DeviceCreateMs -gt 5000 -or $startup.FirstPresentMs -gt 8000)) -or ($run.WallMs -gt 12000)
    return [pscustomobject]@{
        Run = $run; Startup = $startup; Errors = $errors; Frames = $frames
        AdapterLine = $adapterLine; Log = $logPath; Stall = $stall
        ExitCode = $run.ExitCode; WallMs = $run.WallMs
    }
}

function Invoke-LaunchScenario {
    param([string]$Executable, [string]$Backend)
    $rows = New-Object System.Collections.Generic.List[object]
    $failures = 0
    $stalls = 0
    for ($i = 1; $i -le $LaunchRuns; $i++) {
        $sample = Invoke-LaunchSample -Executable $Executable -Backend $Backend -Index $i -Label 'launch'
        $ok = ($sample.ExitCode -eq 0) -and (-not $sample.Run.TimedOut) -and ($sample.Errors.Count -eq 0) -and (-not $sample.Stall) -and ($null -ne $sample.Startup)
        if (-not $ok) {
            $failures += 1
            if ($sample.Stall) { $stalls += 1 }
            $capture = Invoke-LaunchSample -Executable $Executable -Backend $Backend -Index $i -Label 'launch-capture' -Diagnostics
            Write-Host ("[FAIL] launch/{0} run {1}: exit={2} timedOut={3} wall={4:F0}ms adapternum={5:F0}ms device={6:F0}ms first={7:F0}ms diagnostics={8} log={9}" -f `
                $Backend, $i, $sample.ExitCode, $sample.Run.TimedOut, $sample.WallMs,
                $(if ($sample.Startup) { $sample.Startup.AdapterEnumMs } else { -1 }),
                $(if ($sample.Startup) { $sample.Startup.DeviceCreateMs } else { -1 }),
                $(if ($sample.Startup) { $sample.Startup.FirstPresentMs } else { -1 }),
                $capture.Log, $sample.Log)
            foreach ($errorLine in $sample.Errors) { Write-Host "  $errorLine" }
        }
        if ($null -ne $sample.Startup) {
            $rows.Add([pscustomobject]@{
                Backend = $Backend; Run = $i; OK = $ok; Exit = $sample.ExitCode
                WallMs = [math]::Round($sample.WallMs, 1)
                InstanceMs = [math]::Round($sample.Startup.InstanceCreateMs, 1)
                AdapterEnumMs = [math]::Round($sample.Startup.AdapterEnumMs, 1)
                DeviceCreateMs = [math]::Round($sample.Startup.DeviceCreateMs, 1)
                AppInitPhaseMs = [math]::Round($sample.Startup.AppInitPhaseMs, 1)
                FirstPresentMs = [math]::Round($sample.Startup.FirstPresentMs, 1)
                PeakWorkingSetMB = if ($sample.Run.Sample) { [math]::Round($sample.Run.Sample.PeakWorkingSet / 1MB, 1) } else { 0 }
                PeakPrivateMB = if ($sample.Run.Sample) { [math]::Round($sample.Run.Sample.PeakPrivate / 1MB, 1) } else { 0 }
                IoReadKB = if ($sample.Run.Sample) { [math]::Round($sample.Run.Sample.ReadBytes / 1KB, 1) } else { 0 }
                IoWriteKB = if ($sample.Run.Sample) { [math]::Round($sample.Run.Sample.WriteBytes / 1KB, 1) } else { 0 }
                Stall = $sample.Stall; Log = $sample.Log
            })
        }
    }
    $csvPath = Join-Path $RunDir ("launch-$Backend.csv")
    $rows | Export-Csv -NoTypeInformation -LiteralPath $csvPath
    $wall = [double[]]@($rows | ForEach-Object { $_.WallMs })
    $enum = [double[]]@($rows | ForEach-Object { $_.AdapterEnumMs })
    $device = [double[]]@($rows | ForEach-Object { $_.DeviceCreateMs })
    $first = [double[]]@($rows | ForEach-Object { $_.FirstPresentMs })
    $ws = [double[]]@($rows | ForEach-Object { $_.PeakWorkingSetMB })
    $io = [double[]]@($rows | ForEach-Object { $_.IoReadKB + $_.IoWriteKB })
    $metrics = @{
        runs = $LaunchRuns; failures = $failures; stalls = $stalls
        wall_p50_ms = [math]::Round((Get-Percentile $wall 0.5), 1)
        wall_p95_ms = [math]::Round((Get-Percentile $wall 0.95), 1)
        adapter_enum_p50_ms = [math]::Round((Get-Percentile $enum 0.5), 1)
        adapter_enum_p95_ms = [math]::Round((Get-Percentile $enum 0.95), 1)
        adapter_enum_max_ms = [math]::Round(($enum | Measure-Object -Maximum).Maximum, 1)
        device_create_p50_ms = [math]::Round((Get-Percentile $device 0.5), 1)
        device_create_max_ms = [math]::Round(($device | Measure-Object -Maximum).Maximum, 1)
        first_present_p50_ms = [math]::Round((Get-Percentile $first 0.5), 1)
        first_present_p95_ms = [math]::Round((Get-Percentile $first 0.95), 1)
        peak_working_set_p95_mb = [math]::Round((Get-Percentile $ws 0.95), 1)
        io_total_p50_kb = [math]::Round((Get-Percentile $io 0.5), 1)
        csv = $csvPath
    }
    $script:LaunchBaselines[$Backend] = $rows
    Record-Result -Backend $Backend -Scenario 'launch_shutdown' -Pass ($failures -eq 0) -Detail ("fresh launch/shutdown x{0}; exit0={1}/{0}; stalls={2}" -f $LaunchRuns, ($LaunchRuns - $failures), $stalls) -Metrics $metrics
}

function Get-TraceNumber([string]$Line, [string]$Key) {
    if ($Line -match ("(?:^|\s){0}=(-?[0-9]+)(?:\s|$)" -f [regex]::Escape($Key))) { return [double]$Matches[1] }
    return 0.0
}

function Invoke-ContinuousResizeScenario {
    param([string]$Executable, [string]$Backend)
    $contractDir = Join-Path $RunDir "resize-contract-$Backend"
    $contractPass = $true
    $contractDetail = ''
    $contractAttemptLimit = [Math]::Max(1, $ResizeContractRuns) + 1
    for ($attempt = 1; $attempt -le $contractAttemptLimit; $attempt++) {
        $wasStopped = $false
        $oldEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $contractOut = & (Join-Path $PSScriptRoot 'validate_native_webgpu_resize.ps1') -Executable $Executable -Backend $Backend -OutputDir $contractDir -DragSteps 24 -StepDelayMs 30 -FocusTimeoutMs 15000 *>&1
        $contractCode = $LASTEXITCODE
        $ErrorActionPreference = $oldEap
        $contractLog = Join-Path $LogDir "resize-contract-$Backend-$attempt.log"
        ($contractOut | Out-String) | Set-Content -LiteralPath $contractLog -Encoding UTF8
        $summaryLine = @($contractOut | Where-Object { $_ -match '^backend=.*failures=' } | Select-Object -Last 1)
        $failedChecks = @($contractOut | Where-Object { $_ -match '^\[FAIL\]' })
        if ($contractCode -ne 0 -or $failedChecks.Count -gt 0) {
            $contractPass = $false
            $contractDetail = ($failedChecks -join '; ')
            # SendInput can miss the caption-drag acquisition when another
            # foreground window is being animated; retry that harness flake once
            # only when every resize/layout check passed.
            $onlyMoveAcquisition = ($failedChecks.Count -gt 0) -and (@($failedChecks | Where-Object {
                $_ -notmatch 'drag-to-move on caption band' -and $_ -notmatch 'frames presented during modal move'
            }).Count -eq 0)
            if ($onlyMoveAcquisition -and $attempt -lt $contractAttemptLimit) {
                Start-Sleep -Milliseconds 250
                continue
            }
        } else {
            $contractDetail = if ($summaryLine) { $summaryLine } else { 'contract passed' }
        }
        if ($contractPass) { break }
    }
    $seconds = [Math]::Max(1, $ContinuousResizeSeconds)
    $runArguments = @('--live-resize-smoke', '--interactive', "--backend=$Backend", '--test-live-resize-trace')
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $Executable
    $psi.Arguments = ($runArguments -join ' ')
    $psi.WorkingDirectory = Split-Path -Parent $Executable
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::new(); $p.StartInfo = $psi
    $sw = [Diagnostics.Stopwatch]::StartNew()
    [void]$p.Start()
    $capture = [ProcessOutputCapture]::Start($p)
    $hwnd = Wait-Window $p.Id '' ([IntPtr]::Zero) 15000
    $dragOk = $false
    $focused = $false
    $exit = -1
    $framedLines = @()
    $stdout = ''
    if ($hwnd -eq [IntPtr]::Zero) {
        Stop-ProcessTreeSafe $p
    } else {
        [void][ReliabilityWin32]::SetPos($hwnd, 120, 120, 1100, 700)
        Start-Sleep -Milliseconds 400
        $focused = $false
        for ($try = 0; $try -lt 20 -and -not $focused; $try++) {
            $focused = [ReliabilityWin32]::Focus($hwnd)
            if (-not $focused) { Start-Sleep -Milliseconds 80 }
        }
        Start-Sleep -Milliseconds 200
        if ($focused) {
            $dragOk = [ReliabilityWin32]::ContinuousResize($hwnd, $seconds * 1000, 760, 1320, 12)
            Start-Sleep -Milliseconds 400
        }
        [void][ReliabilityWin32]::PostClose($hwnd)
        if (-not (Wait-ProcessExit $p 15000)) { Stop-ProcessTreeSafe $p }
    }
    $sw.Stop()
    try { $exit = $p.ExitCode } catch { }
    $capture.Wait()
    $stdout = $capture.Out
    $stderr = $capture.Err
    $p.Dispose()
    $logPath = Join-Path $LogDir "resize-continuous-$Backend.log"
    [IO.File]::WriteAllText($logPath, ($stdout + "`n--- stderr ---`n" + $stderr), [Text.UTF8Encoding]::new($false))
    $traceLines = @($stdout -split "`r?`n" | Where-Object { $_.StartsWith('live_resize_frame ') })
    $framePath = Join-Path $FrameDir "resize-continuous-$Backend.log"
    $traceLines | Set-Content -LiteralPath $framePath -Encoding UTF8
    $g2p = New-Object System.Collections.Generic.List[double]
    $reconfig = New-Object System.Collections.Generic.List[double]
    $resizeConfig = New-Object System.Collections.Generic.List[double]
    $adopt = New-Object System.Collections.Generic.List[double]
    $intervals = New-Object System.Collections.Generic.List[double]
    $frames = New-Object System.Collections.Generic.List[double]
    $poll = New-Object System.Collections.Generic.List[double]
    $geometryFrames = 0
    $tailOver16 = 0
    $tailOver33 = 0
    $maxG2pLine = ''
    $maxG2p = -1.0
    foreach ($line in $traceLines) {
        $interval = Get-TraceNumber $line 'interval_ns'
        if ($interval -gt 0) { $intervals.Add($interval) }
        $g = Get-TraceNumber $line 'geometry_to_present_ns'
        if ($g -gt 0) {
            $geometryFrames++
            $g2p.Add($g)
            if ($g -gt 16666667) { $tailOver16++ }
            if ($g -gt 33333333) { $tailOver33++ }
            if ($g -gt $maxG2p) { $maxG2p = $g; $maxG2pLine = $line }
        }
        $r = Get-TraceNumber $line 'reconfigure_ns'
        if ($r -gt 0) { $reconfig.Add($r) }
        $rc = Get-TraceNumber $line 'resize_configure_ns'
        if ($rc -gt 0) { $resizeConfig.Add($rc) }
        $a = Get-TraceNumber $line 'adopt_ns'
        if ($a -gt 0) { $adopt.Add($a) }
        $frames.Add((Get-TraceNumber $line 'frame_ns'))
        $poll.Add((Get-TraceNumber $line 'poll_ns'))
    }
    $summaryLine = @($stdout -split "`r?`n" | Where-Object { $_.StartsWith('webgpu_live_resize ') } | Select-Object -Last 1)
    $summary = if ($summaryLine) { $summaryLine } else { '' }
    $smokePass = [bool]($stdout -match 'live_resize_smoke PASS')
    $stepFailures = 0
    if ($summary -match 'step_failures (\d+)') { $stepFailures = [int]$Matches[1] }
    $liveFrames = 0
    if ($summary -match 'frames (\d+)') { $liveFrames = [int]$Matches[1] }
    $geoAdoptions = 0
    if ($summary -match 'geometry_adoptions (\d+)') { $geoAdoptions = [int]$Matches[1] }
    $errorLines = Get-HostErrorLines $stdout $stderr
    $passed = $contractPass -and $focused -and $exit -eq 0 -and $smokePass -and $stepFailures -eq 0 -and $errorLines.Count -eq 0 -and $geometryFrames -gt 0
    $g2pArr = $g2p.ToArray()
    $p95 = if ($g2pArr.Length -gt 0) { Get-Percentile $g2pArr 0.95 } else { 0 }
    if ($g2pArr.Length -gt 0 -and $p95 -gt 16666667) { $passed = $false }
    $metrics = @{
        seconds = $seconds; contract = $(if ($contractPass) { 'PASS' } else { 'FAIL' })
        frames = $liveFrames; geometry_frames = $geometryFrames; geometry_adoptions = $geoAdoptions
        step_failures = $stepFailures; exit = $exit
        g2p_p50_ms = [math]::Round((Get-Percentile $g2pArr 0.5) / 1e6, 2)
        g2p_p95_ms = [math]::Round($p95 / 1e6, 2)
        g2p_p99_ms = [math]::Round((Get-Percentile $g2pArr 0.99) / 1e6, 2)
        g2p_max_ms = [math]::Round($maxG2p / 1e6, 2)
        g2p_over_16_7ms = $tailOver16; g2p_over_33_3ms = $tailOver33
        reconfigure_p95_ms = [math]::Round((Get-Percentile $reconfig.ToArray() 0.95) / 1e6, 2)
        reconfigure_max_ms = [math]::Round((@($reconfig | Measure-Object -Maximum).Maximum) / 1e6, 2)
        resize_configure_p95_ms = [math]::Round((Get-Percentile $resizeConfig.ToArray() 0.95) / 1e6, 2)
        resize_configure_max_ms = [math]::Round((@($resizeConfig | Measure-Object -Maximum).Maximum) / 1e6, 2)
        adopt_p95_ms = [math]::Round((Get-Percentile $adopt.ToArray() 0.95) / 1e6, 2)
        inter_present_p95_ms = [math]::Round((Get-Percentile $intervals.ToArray() 0.95) / 1e6, 2)
        whole_frame_max_ms = [math]::Round((@($frames | Measure-Object -Maximum).Maximum) / 1e6, 2)
        poll_max_ms = [math]::Round((@($poll | Measure-Object -Maximum).Maximum) / 1e6, 3)
        trace = $framePath
    }
    $detail = ("contract={0} focused={1} live_resize_smoke={2} frames={3} geometry_frames={4} step_failures={5} exit={6}" -f `
        $metrics.contract, $focused, $smokePass, $liveFrames, $geometryFrames, $stepFailures, $exit)
    if (-not $contractPass -and $contractDetail) { $detail += " contract_fail=[$contractDetail]" }
    if ($errorLines.Count -gt 0) { $detail += " errors=[$($errorLines -join ' | ')]" }
    Record-Result -Backend $Backend -Scenario 'continuous_resize' -Pass $passed -Detail $detail -Metrics $metrics
    if ($maxG2pLine) {
        $worstPath = Join-Path $FrameDir "resize-worst-$Backend.log"
        Set-Content -LiteralPath $worstPath -Value $maxG2pLine -Encoding UTF8
    }
}

function Invoke-MinimizeRestoreScenario {
    param([string]$Executable, [string]$Backend)
    # Idle minimize/restore xN.
    $runArguments = @('--interactive', '--timings', "--backend=$Backend")
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $Executable; $psi.Arguments = ($runArguments -join ' '); $psi.WorkingDirectory = Split-Path -Parent $Executable
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::new(); $p.StartInfo = $psi
    [void]$p.Start()
    $idleCapture = [ProcessOutputCapture]::Start($p)
    $hwnd = Wait-Window $p.Id '' ([IntPtr]::Zero) 15000
    $idleCycles = 0; $idleIconicOk = 0; $idleRestoredOk = 0
    if ($hwnd -ne [IntPtr]::Zero) {
        Start-Sleep -Milliseconds 800
        for ($i = 0; $i -lt $MinimizeRuns; $i++) {
            if ($p.HasExited) { break }
            [void][ReliabilityWin32]::Minimize($hwnd)
            Start-Sleep -Milliseconds 70
            if ([ReliabilityWin32]::IsIconic($hwnd)) { $idleIconicOk++ }
            [void][ReliabilityWin32]::Restore($hwnd)
            Start-Sleep -Milliseconds 90
            if ([ReliabilityWin32]::IsWindowVisible($hwnd) -and -not [ReliabilityWin32]::IsIconic($hwnd)) { $idleRestoredOk++ }
            $idleCycles++
        }
        [void][ReliabilityWin32]::PostClose($hwnd)
        if (-not (Wait-ProcessExit $p 10000)) { Stop-ProcessTreeSafe $p }
    } else { Stop-ProcessTreeSafe $p }
    $idleExit = -1; try { $idleExit = $p.ExitCode } catch { }
    $idleCapture.Wait()
    $idleOut = $idleCapture.Out; $idleErr = $idleCapture.Err
    $p.Dispose()
    $idleLog = Join-Path $LogDir "minimize-idle-$Backend.log"
    [IO.File]::WriteAllText($idleLog, ($idleOut + "`n--- stderr ---`n" + $idleErr), [Text.UTF8Encoding]::new($false))
    $idleErrors = Get-HostErrorLines $idleOut $idleErr
    $idleFrames = 0
    if ($idleOut -match 'frames_presented=(\d+)') { $idleFrames = [int]$Matches[1] }
    $idlePass = ($idleCycles -eq $MinimizeRuns) -and ($idleIconicOk -eq $MinimizeRuns) -and ($idleRestoredOk -eq $MinimizeRuns) -and ($idleExit -eq 0) -and ($idleErrors.Count -eq 0)

    # Motion minimize/restore: baseline then minimized run.
    $baseline = Invoke-Captured -FilePath $Executable -Arguments @('--removal-motion-probe', '--timings', "--backend=$Backend") -TimeoutMs 20000
    $baseLog = Join-Path $LogDir "minimize-motion-baseline-$Backend.log"
    Save-Log $baseLog $baseline
    $baseFrames = 0
    if ($baseline.StdOut -match 'frames_presented=(\d+)') { $baseFrames = [int]$Matches[1] }
    $basePass = [bool]($baseline.StdOut -match 'motion_removal_smoke PASS')

    $psi2 = [Diagnostics.ProcessStartInfo]::new()
    $psi2.FileName = $Executable; $psi2.Arguments = ('--removal-motion-probe --timings --backend=' + $Backend); $psi2.WorkingDirectory = Split-Path -Parent $Executable
    $psi2.UseShellExecute = $false; $psi2.CreateNoWindow = $true; $psi2.RedirectStandardOutput = $true; $psi2.RedirectStandardError = $true
    $p2 = [Diagnostics.Process]::new(); $p2.StartInfo = $psi2
    $sw2 = [Diagnostics.Stopwatch]::StartNew()
    [void]$p2.Start()
    $motionCapture = [ProcessOutputCapture]::Start($p2)
    $hwnd2 = Wait-Window $p2.Id '' ([IntPtr]::Zero) 15000
    $motionCycles = 0; $motionIconic = 0; $motionRestored = 0
    if ($hwnd2 -ne [IntPtr]::Zero) {
        for ($i = 0; $i -lt $MinimizeRuns; $i++) {
            if ($p2.HasExited) { break }
            [void][ReliabilityWin32]::Minimize($hwnd2)
            Start-Sleep -Milliseconds 35
            if ([ReliabilityWin32]::IsIconic($hwnd2)) { $motionIconic++ }
            [void][ReliabilityWin32]::Restore($hwnd2)
            Start-Sleep -Milliseconds 35
            if ([ReliabilityWin32]::IsWindowVisible($hwnd2) -and -not [ReliabilityWin32]::IsIconic($hwnd2)) { $motionRestored++ }
            $motionCycles++
        }
        if (-not (Wait-ProcessExit $p2 20000)) {
            if ([ReliabilityWin32]::IsWindow($hwnd2)) { [void][ReliabilityWin32]::PostClose($hwnd2) }
            if (-not (Wait-ProcessExit $p2 5000)) { Stop-ProcessTreeSafe $p2 }
        }
    } else { Stop-ProcessTreeSafe $p2 }
    $sw2.Stop()
    $motionExit = -1; try { $motionExit = $p2.ExitCode } catch { }
    $motionCapture.Wait()
    $motionOut = $motionCapture.Out; $motionErr = $motionCapture.Err
    $p2.Dispose()
    $motionLog = Join-Path $LogDir "minimize-motion-$Backend.log"
    [IO.File]::WriteAllText($motionLog, ($motionOut + "`n--- stderr ---`n" + $motionErr), [Text.UTF8Encoding]::new($false))
    $motionErrors = Get-HostErrorLines $motionOut $motionErr
    $motionFrames = 0
    if ($motionOut -match 'frames_presented=(\d+)') { $motionFrames = [int]$Matches[1] }
    $activeTicks = 0
    if ($motionOut -match 'active_ticks (\d+)') { $activeTicks = [int]$Matches[1] }
    $motionSmoke = [bool]($motionOut -match 'motion_removal_smoke PASS')
    $catchUpOk = ($motionFrames -le ($baseFrames + 10))
    $motionPass = $basePass -and ($motionCycles -eq $MinimizeRuns) -and ($motionIconic -eq $MinimizeRuns) -and ($motionRestored -eq $MinimizeRuns) -and ($motionExit -eq 0) -and $motionSmoke -and ($motionErrors.Count -eq 0) -and $catchUpOk
    $metrics = @{
        idle_cycles = $idleCycles; idle_iconic_ok = $idleIconicOk; idle_restored_ok = $idleRestoredOk
        idle_exit = $idleExit; idle_frames = $idleFrames
        motion_cycles = $motionCycles; motion_iconic_ok = $motionIconic; motion_restored_ok = $motionRestored
        motion_exit = $motionExit; motion_smoke = $motionSmoke
        motion_frames = $motionFrames; baseline_frames = $baseFrames; active_ticks = $activeTicks
        catch_up_ok = $catchUpOk; motion_wall_ms = [math]::Round($sw2.Elapsed.TotalMilliseconds, 0)
    }
    $detail = "idle={0}/{1} exit={2}; motion={3}/{1} smoke={4} exit={5} frames={6}<=baseline+10({7})" -f $idleCycles, $MinimizeRuns, $idleExit, $motionCycles, $motionSmoke, $motionExit, $motionFrames, $baseFrames
    Record-Result -Backend $Backend -Scenario 'minimize_restore' -Pass ($idlePass -and $motionPass) -Detail $detail -Metrics $metrics
}

function Invoke-SecondaryScenario {
    param([string]$Executable, [string]$Backend)
    $okCount = 0
    $failures = 0
    $walls = New-Object System.Collections.Generic.List[double]
    for ($i = 1; $i -le $SecondaryRuns; $i++) {
        $run = Invoke-Captured -FilePath $Executable -Arguments @('--child-smoke', '--smoke', '--timings', "--backend=$Backend") -TimeoutMs 20000
        $logPath = Join-Path $LogDir ("secondary-$Backend-{0:D2}.log" -f $i)
        Save-Log $logPath $run
        $errors = Get-HostErrorLines $run.StdOut $run.StdErr
        $presentedChild = [bool]($run.StdOut -match 'secondary window presented')
        $ok = ($run.ExitCode -eq 0) -and (-not $run.TimedOut) -and ($errors.Count -eq 0) -and $presentedChild
        if ($ok) { $okCount++ } else {
            $failures++
            Write-Host ("[FAIL] secondary/{0} run {1}: exit={2} timeout={3} childPresented={4} log={5}" -f $Backend, $i, $run.ExitCode, $run.TimedOut, $presentedChild, $logPath)
        }
        $walls.Add($run.WallMs)
    }
    # Close the secondary while the primary is actively resizing/presenting.
    $closePass = $false
    $closeDetail = ''
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $Executable
    $psi.Arguments = "--live-resize-smoke --child-smoke --interactive --test-live-resize-trace --backend=$Backend"
    $psi.WorkingDirectory = Split-Path -Parent $Executable
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::new(); $p.StartInfo = $psi
    [void]$p.Start()
    $closeCapture = [ProcessOutputCapture]::Start($p)
    $primary = Wait-Window $p.Id '' ([IntPtr]::Zero) 15000
    $child = [IntPtr]::Zero
    if ($primary -ne [IntPtr]::Zero) {
        $child = Wait-Window $p.Id 'auxiliary' $primary 5000
        if ($child -ne [IntPtr]::Zero) {
            [void][ReliabilityWin32]::SetPos($primary, 120, 120, 1100, 700)
            Start-Sleep -Milliseconds 400
            for ($try = 0; $try -lt 20; $try++) { if ([ReliabilityWin32]::Focus($primary)) { break }; Start-Sleep -Milliseconds 80 }
            Start-Sleep -Milliseconds 150
            [void][ReliabilityWin32]::ResizeAndCloseChild($primary, $child, 18, 28)
            Start-Sleep -Milliseconds 250
            $childGone = (-not [ReliabilityWin32]::IsWindow($child)) -or (-not [ReliabilityWin32]::IsWindowVisible($child))
            $primaryAlive = -not $p.HasExited
            [void][ReliabilityWin32]::PostClose($primary)
            if (-not (Wait-ProcessExit $p 10000)) { Stop-ProcessTreeSafe $p }
            $exit = -1; try { $exit = $p.ExitCode } catch { }
            $closeCapture.Wait()
            $stdout = $closeCapture.Out; $stderr = $closeCapture.Err
            $logPath = Join-Path $LogDir "secondary-close-during-resize-$Backend.log"
            [IO.File]::WriteAllText($logPath, ($stdout + "`n--- stderr ---`n" + $stderr), [Text.UTF8Encoding]::new($false))
            $frameCount = @($stdout -split "`r?`n" | Where-Object { $_.StartsWith('live_resize_frame ') }).Count
            $errors = Get-HostErrorLines $stdout $stderr
            $closePass = ($exit -eq 0) -and $childGone -and $primaryAlive -and ($stdout -match 'live_resize_smoke PASS') -and ($frameCount -gt 0) -and ($errors.Count -eq 0)
            $closeDetail = "childClosedMidResize=$childGone primaryAlive=$primaryAlive exit=$exit frames=$frameCount"
        } else {
            Stop-ProcessTreeSafe $p
            $closeDetail = 'secondary window was not found'
        }
    } else {
        Stop-ProcessTreeSafe $p
        $closeDetail = 'primary window was not found'
    }
    $p.Dispose()
    $metrics = @{
        runs = $SecondaryRuns; passed = $okCount; failures = $failures
        wall_p50_ms = [math]::Round((Get-Percentile $walls.ToArray() 0.5), 0)
        wall_p95_ms = [math]::Round((Get-Percentile $walls.ToArray() 0.95), 0)
        close_during_resize = $closePass
    }
    Record-Result -Backend $Backend -Scenario 'secondary_windows' -Pass (($failures -eq 0) -and $closePass) -Detail ("create/present/destroy={0}/{1}; {2}" -f $okCount, $SecondaryRuns, $closeDetail) -Metrics $metrics
}

function Invoke-DpiScenario {
    param([string]$DpiExecutable, [string]$Backend)
    $passCount = 0
    $failures = 0
    $maxIterations = 0
    $maxElapsed = 0.0
    $walls = New-Object System.Collections.Generic.List[double]
    for ($i = 1; $i -le $DpiRuns; $i++) {
        $run = Invoke-Captured -FilePath $DpiExecutable -Arguments @("--backend=$Backend") -TimeoutMs 30000 -WorkingDirectory $RepoRoot
        $logPath = Join-Path $LogDir ("dpi-synthetic-$Backend-{0:D2}.log" -f $i)
        Save-Log $logPath $run
        $ok = ($run.ExitCode -eq 0) -and (-not $run.TimedOut) -and ($run.StdOut -match 'dpi_transition PASS') -and ($run.StdOut -match 'timeouts=0')
        if ($run.StdOut -match 'poll_retire calls=\d+ iterations=\d+ max_iterations=(\d+) max_elapsed_ns=(\d+) timeouts=(\d+)') {
            $mi = [int]$Matches[1]; $me = [double]$Matches[2]; $to = [int]$Matches[3]
            if ($mi -gt $maxIterations) { $maxIterations = $mi }
            if ($me -gt $maxElapsed) { $maxElapsed = $me }
            if ($to -ne 0) { $ok = $false }
        }
        if ($ok) { $passCount++ } else {
            $failures++
            Write-Host ("[FAIL] dpi/{0} run {1}: exit={2} timeout={3} log={4}" -f $Backend, $i, $run.ExitCode, $run.TimedOut, $logPath)
            foreach ($line in ($run.StdErr -split "`r?`n" | Where-Object { $_ -match 'dpi_transition|presenter' } | Select-Object -First 8)) { Write-Host "  $line" }
        }
        $walls.Add($run.WallMs)
    }
    $captures = @(Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'out') -Filter 'dpi-transition-*.ppm' -ErrorAction SilentlyContinue)
    $capturesOk = $captures.Count -ge 5
    $metrics = @{
        runs = $DpiRuns; passed = $passCount; failures = $failures
        poll_max_iterations = $maxIterations; poll_max_elapsed_ms = [math]::Round($maxElapsed / 1e6, 2)
        captures_ok = $capturesOk
        wall_p50_ms = [math]::Round((Get-Percentile $walls.ToArray() 0.5), 0)
        wall_p95_ms = [math]::Round((Get-Percentile $walls.ToArray() 0.95), 0)
    }
    Record-Result -Backend $Backend -Scenario 'dpi_synthetic' -Pass (($failures -eq 0) -and $capturesOk) -Detail ("synthetic WM_DPICHANGED/WM_DISPLAYCHANGE sweeps={0}/{1}; captures={2}; poll_max_iterations={3}" -f $passCount, $DpiRuns, $captures.Count, $maxIterations) -Metrics $metrics

    if (-not $SkipRealDisplayScale) {
        $original = [ReliabilityWin32]::GetLogicalDpiOverride()
        $beforeDpi = [ReliabilityWin32]::MonitorDpiAt(100, 100)
        $psi = [Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = Executable16
        $psi.Arguments = "--interactive --timings --backend=$Backend"
        $psi.WorkingDirectory = Split-Path -Parent $psi.FileName
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $p = [Diagnostics.Process]::new(); $p.StartInfo = $psi
        $realOk = $false; $realDetail = ''
        try {
            [void]$p.Start()
            $realCapture = [ProcessOutputCapture]::Start($p)
            $hwnd = Wait-Window $p.Id '' ([IntPtr]::Zero) 15000
            if ($hwnd -ne [IntPtr]::Zero) {
                Start-Sleep -Milliseconds 500
                $set125 = [ReliabilityWin32]::SetLogicalDpiOverride(1)
                Start-Sleep -Milliseconds 900
                $at125 = [ReliabilityWin32]::MonitorDpiAt(100, 100)
                $setBack = [ReliabilityWin32]::SetLogicalDpiOverride($original)
                Start-Sleep -Milliseconds 900
                $restored = [ReliabilityWin32]::MonitorDpiAt(100, 100)
                $windowStillThere = [ReliabilityWin32]::IsWindow($hwnd) -and -not $p.HasExited
                [void][ReliabilityWin32]::PostClose($hwnd)
                if (-not (Wait-ProcessExit $p 10000)) { Stop-ProcessTreeSafe $p }
                $exit = -1; try { $exit = $p.ExitCode } catch { }
                $realCapture.Wait()
                $stdout = $realCapture.Out; $stderr = $realCapture.Err
                $logPath = Join-Path $LogDir "dpi-real-scale-$Backend.log"
                [IO.File]::WriteAllText($logPath, ($stdout + "`n--- stderr ---`n" + $stderr), [Text.UTF8Encoding]::new($false))
                $errors = Get-HostErrorLines $stdout $stderr
                $dpiLine = ($stdout -split "`r?`n" | Where-Object { $_ -like 'webgpu_live_resize *' } | Select-Object -Last 1)
                $realOk = $set125 -and $setBack -and ($at125 -match ':120x120$') -and ($restored -eq $beforeDpi) -and $windowStillThere -and ($exit -eq 0) -and ($errors.Count -eq 0)
                $realDetail = "before=$beforeDpi at125=$at125 restored=$restored set125=$set125 setBack=$setBack windowAlive=$windowStillThere exit=$exit"
            } else {
                Stop-ProcessTreeSafe $p
                $realDetail = 'window not found for real display-scale transition'
            }
        } finally {
            [void][ReliabilityWin32]::SetLogicalDpiOverride($original)
            try { if (-not $p.HasExited) { Stop-ProcessTreeSafe $p } } catch { }
            $p.Dispose()
        }
        Record-Result -Backend $Backend -Scenario 'dpi_real_scale' -Pass $realOk -Detail $realDetail -Metrics @{ override_original = $original; dpi_120_observed = $realOk }
    }
}

function Executable16 {
    return (Join-Path $BinDir '16_native_webgpu_ui.exe')
}

function Invoke-RecreationScenario {
    param([string]$Executable, [string]$Backend)
    $passCount = 0
    $failures = 0
    $walls = New-Object System.Collections.Generic.List[double]
    for ($i = 1; $i -le $RecreationRuns; $i++) {
        $run = Invoke-Captured -FilePath $Executable -Arguments @('--smoke', '--test-simulate-unexpected-device-loss', '--timings', "--backend=$Backend") -TimeoutMs 30000
        $logPath = Join-Path $LogDir ("recreation-$Backend-{0:D2}.log" -f $i)
        Save-Log $logPath $run
        $recovered = [bool]($run.StdOut -match 'WebGPU device recovered')
        $frames = 0
        if ($run.StdOut -match 'frames_presented=(\d+)') { $frames = [int]$Matches[1] }
        $postFrame = ($frames -ge 2)
        $errors = Get-HostErrorLines $run.StdOut $run.StdErr
        $ok = ($run.ExitCode -eq 0) -and (-not $run.TimedOut) -and $recovered -and $postFrame -and ($errors.Count -eq 0)
        if ($ok) { $passCount++ } else {
            $failures++
            Write-Host ("[FAIL] recreation/{0} run {1}: exit={2} timeout={3} recovered={4} frames={5} log={6}" -f $Backend, $i, $run.ExitCode, $run.TimedOut, $recovered, $frames, $logPath)
        }
        $walls.Add($run.WallMs)
    }
    # Motion across recovery.
    $motion = Invoke-Captured -FilePath $Executable -Arguments @('--removal-motion-probe', '--test-simulate-unexpected-device-loss', '--timings', "--backend=$Backend") -TimeoutMs 30000
    $motionLog = Join-Path $LogDir "recreation-motion-$Backend.log"
    Save-Log $motionLog $motion
    $motionErrors = Get-HostErrorLines $motion.StdOut $motion.StdErr
    $motionOk = ($motion.ExitCode -eq 0) -and (-not $motion.TimedOut) -and ($motion.StdOut -match 'motion_removal_smoke PASS') -and ($motion.StdOut -match 'WebGPU device recovered') -and ($motionErrors.Count -eq 0)
    if (-not $motionOk) {
        Write-Host ("[FAIL] recreation-motion/{0}: exit={1} timeout={2} log={3}" -f $Backend, $motion.ExitCode, $motion.TimedOut, $motionLog)
    }
    $metrics = @{
        runs = $RecreationRuns; passed = $passCount; failures = $failures
        motion_recovery = $motionOk
        wall_p50_ms = [math]::Round((Get-Percentile $walls.ToArray() 0.5), 0)
        wall_p95_ms = [math]::Round((Get-Percentile $walls.ToArray() 0.95), 0)
    }
    Record-Result -Backend $Backend -Scenario 'device_recreation' -Pass (($failures -eq 0) -and $motionOk) -Detail ("simulated loss/recovery={0}/{1}; motion_across_recovery={2}" -f $passCount, $RecreationRuns, $motionOk) -Metrics $metrics
}

function Invoke-DiskPressureScenario {
    param([string]$Executable, [string]$Backend)
    $stressDir = Join-Path ([IO.Path]::GetTempPath()) 'alicorn-reliability-diskstress'
    New-Item -ItemType Directory -Force -Path $stressDir | Out-Null
    $src = Join-Path $stressDir 'src.bin'
    if (-not (Test-Path -LiteralPath $src) -or (Get-Item -LiteralPath $src).Length -lt ($DiskStressSizeMB * 1MB)) {
        $buffer = New-Object byte[] (1MB)
        $rng = New-Object Random(1234)
        $rng.NextBytes($buffer)
        $fs = [IO.File]::Create($src)
        try { for ($i = 0; $i -lt $DiskStressSizeMB; $i++) { $fs.Write($buffer, 0, $buffer.Length) } }
        finally { $fs.Dispose() }
    }
    [DiskStress]::Start($src, $stressDir, $DiskStressStreams)
    Start-Sleep -Milliseconds 1500
    $rows = New-Object System.Collections.Generic.List[object]
    $failures = 0
    $stalls = 0
    try {
        for ($i = 1; $i -le $DiskStressRuns; $i++) {
            $sample = Invoke-LaunchSample -Executable $Executable -Backend $Backend -Index $i -Label 'diskstress'
            $ok = ($sample.ExitCode -eq 0) -and (-not $sample.Run.TimedOut) -and ($sample.Errors.Count -eq 0) -and (-not $sample.Stall)
            if (-not $ok) {
                $failures++
                if ($sample.Stall) { $stalls++ }
                Write-Host ("[FAIL] diskstress/{0} run {1}: exit={2} wall={3:F0}ms stall={4} log={5}" -f $Backend, $i, $sample.ExitCode, $sample.WallMs, $sample.Stall, $sample.Log)
            }
            if ($null -ne $sample.Startup) {
                $rows.Add([pscustomobject]@{
                    Backend = $Backend; Run = $i; OK = $ok; Exit = $sample.ExitCode
                    WallMs = [math]::Round($sample.WallMs, 1)
                    AdapterEnumMs = [math]::Round($sample.Startup.AdapterEnumMs, 1)
                    DeviceCreateMs = [math]::Round($sample.Startup.DeviceCreateMs, 1)
                    AppInitPhaseMs = [math]::Round($sample.Startup.AppInitPhaseMs, 1)
                    FirstPresentMs = [math]::Round($sample.Startup.FirstPresentMs, 1)
                    PeakWorkingSetMB = if ($sample.Run.Sample) { [math]::Round($sample.Run.Sample.PeakWorkingSet / 1MB, 1) } else { 0 }
                    IoReadKB = if ($sample.Run.Sample) { [math]::Round($sample.Run.Sample.ReadBytes / 1KB, 1) } else { 0 }
                    IoWriteKB = if ($sample.Run.Sample) { [math]::Round($sample.Run.Sample.WriteBytes / 1KB, 1) } else { 0 }
                    Stall = $sample.Stall; Log = $sample.Log
                })
            }
        }
    } finally {
        [DiskStress]::Stop()
        for ($i = 0; $i -lt $DiskStressStreams; $i++) {
            Remove-Item -LiteralPath (Join-Path $stressDir ("stress-dst-$i.bin")) -Force -ErrorAction SilentlyContinue
        }
    }
    $csvPath = Join-Path $RunDir ("startup-disk-pressure-$Backend.csv")
    $rows | Export-Csv -NoTypeInformation -LiteralPath $csvPath
    $wall = [double[]]@($rows | ForEach-Object { $_.WallMs })
    $enum = [double[]]@($rows | ForEach-Object { $_.AdapterEnumMs })
    $first = [double[]]@($rows | ForEach-Object { $_.FirstPresentMs })
    $baselineEnum = 0.0
    if ($script:LaunchBaselines.ContainsKey($Backend) -and $script:LaunchBaselines[$Backend].Count -gt 0) {
        $baselineEnum = [double](Get-Percentile ([double[]]@($script:LaunchBaselines[$Backend] | ForEach-Object { $_.AdapterEnumMs })) 0.5)
    }
    $metrics = @{
        runs = $DiskStressRuns; failures = $failures; stalls = $stalls
        streams = $DiskStressStreams; source_mb = $DiskStressSizeMB
        adapter_enum_p50_ms = [math]::Round((Get-Percentile $enum 0.5), 1)
        adapter_enum_max_ms = [math]::Round((@($enum | Measure-Object -Maximum).Maximum), 1)
        baseline_adapter_enum_p50_ms = [math]::Round($baselineEnum, 1)
        first_present_p50_ms = [math]::Round((Get-Percentile $first 0.5), 1)
        wall_p50_ms = [math]::Round((Get-Percentile $wall 0.5), 1)
        wall_max_ms = [math]::Round((@($wall | Measure-Object -Maximum).Maximum), 1)
        csv = $csvPath
    }
    Record-Result -Backend $Backend -Scenario 'startup_disk_pressure' -Pass ($failures -eq 0) -Detail ("fresh launches x{0} under {1} concurrent unbuffered copies of {2} MB; adapter_enum p50 {3}ms vs warm {4}ms" -f $DiskStressRuns, $DiskStressStreams, $DiskStressSizeMB, $metrics.adapter_enum_p50_ms, $metrics.baseline_adapter_enum_p50_ms) -Metrics $metrics
}

function Invoke-RemovalHarnessScenario {
    param([string]$Backend = 'd3d12')
    $patchedDir = if ([IO.Path]::IsPathRooted($PatchedWgpuDirectory)) { $PatchedWgpuDirectory } else { Join-Path $RepoRoot $PatchedWgpuDirectory }
    $dll = Join-Path $patchedDir 'wgpu_native.dll'
    if ($SkipRemovalHarness -or -not (Test-Path -LiteralPath $dll)) {
        Record-Result -Backend 'd3d12' -Scenario 'induced_removal_harness' -Pass $true -Detail ("SKIP: patched validation DLL not found at {0}; build dependencies/patches/wgpu-native-v29.0.1.1-test-remove-d3d12-device.patch" -f $dll) -Metrics @{ skipped = 1 }
        return
    }
    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $outDir = Join-Path $RunDir 'induced-removal'
    $code = 1
    $out = @()
    try {
        $out = & (Join-Path $PSScriptRoot 'validate_wgpu_native_backend_removal.ps1') -Odin $Odin -PatchedWgpuDirectory $patchedDir -OutputDir $outDir -Backend $Backend -RemovalRepetitions 3 *>&1
        $code = $LASTEXITCODE
    } catch {
        $out = @($_.Exception.Message)
    }
    $ErrorActionPreference = $oldEap
    $logPath = Join-Path $LogDir 'induced-removal.log'
    ($out | Out-String) | Set-Content -LiteralPath $logPath -Encoding UTF8
    $passCount = @($out | Where-Object { $_ -match ': PASS \(' }).Count
    $failCount = @($out | Where-Object { $_ -match ': FAIL \(' }).Count
    Record-Result -Backend 'd3d12' -Scenario 'induced_removal_harness' -Pass ($code -eq 0 -and $failCount -eq 0) -Detail ("validate_wgpu_native_backend_removal.ps1 exit={0} cases_pass={1} cases_fail={2}" -f $code, $passCount, $failCount) -Metrics @{ exit = $code; cases_pass = $passCount; cases_fail = $failCount; log = $logPath }
}

function Invoke-ChromeScenario {
    param([string]$Executable, [string]$Backend)
    $outDir = Join-Path $RunDir "chrome-$Backend"
    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $code = 1
    $out = @()
    try {
        $out = & (Join-Path $PSScriptRoot 'validate_native_webgpu_chrome.ps1') -Executable $Executable -Backend $Backend -OutputDir $outDir -NoScreenshots *>&1
        $code = $LASTEXITCODE
    } catch {
        $out = @($_.Exception.Message)
    }
    $ErrorActionPreference = $oldEap
    $logPath = Join-Path $LogDir "chrome-$Backend.log"
    ($out | Out-String) | Set-Content -LiteralPath $logPath -Encoding UTF8
    $summary = @($out | Where-Object { $_ -match '^backend=.*failures=' } | Select-Object -Last 1)
    Record-Result -Backend $Backend -Scenario 'chrome_contract' -Pass ($code -eq 0) -Detail ("validate_native_webgpu_chrome.ps1 exit={0}; {1}" -f $code, $(if ($summary) { $summary } else { 'no summary' })) -Metrics @{ exit = $code; log = $logPath }
}

function Write-Report {
    $csvPath = Join-Path $RunDir 'reliability-summary.csv'
    $script:Results | Export-Csv -NoTypeInformation -LiteralPath $csvPath
    $jsonPath = Join-Path $RunDir 'reliability-summary.json'
    $script:Results | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $jsonPath -Encoding UTF8
    $mdPath = Join-Path $RunDir 'reliability-summary.md'
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# WebGPU reliability matrix summary')
    $lines.Add('')
    $lines.Add("Run: $RunName")
    $lines.Add('')
    $lines.Add('| Backend | Scenario | Status | Detail | Metrics |')
    $lines.Add('| --- | --- | --- | --- | --- |')
    foreach ($row in $script:Results) {
        $lines.Add(("| {0} | {1} | {2} | {3} | {4} |" -f $row.Backend, $row.Scenario, $row.Status, ($row.Detail -replace '\|', '/'), ($row.Metrics -replace '\|', '/')))
    }
    Set-Content -LiteralPath $mdPath -Value $lines -Encoding UTF8
    $failures = @($script:Results | Where-Object { $_.Status -ne 'PASS' }).Count
    Write-Host ("reliability summary: rows={0} failures={1}" -f $script:Results.Count, $failures)
    Write-Host "csv=$csvPath"
    Write-Host "md=$mdPath"
    return $failures
}

try {
    Build-App
    $exe = Executable16
    $dpiExe = Join-Path $BinDir 'dpi_transition.exe'
    foreach ($backend in $Backends) {
        if (-not $SkipLaunch) { Invoke-LaunchScenario -Executable $exe -Backend $backend }
        if (-not $SkipContinuousResize) { Invoke-ContinuousResizeScenario -Executable $exe -Backend $backend }
        if (-not $SkipMinimize) { Invoke-MinimizeRestoreScenario -Executable $exe -Backend $backend }
        if (-not $SkipSecondary) { Invoke-SecondaryScenario -Executable $exe -Backend $backend }
        if (-not $SkipDpi) { Invoke-DpiScenario -DpiExecutable $dpiExe -Backend $backend }
        if (-not $SkipRecreation) { Invoke-RecreationScenario -Executable $exe -Backend $backend }
        if (-not $SkipChrome) { Invoke-ChromeScenario -Executable $exe -Backend $backend }
        if (-not $SkipDiskStress) { Invoke-DiskPressureScenario -Executable $exe -Backend $backend }
    }
    if (-not $SkipRecreation) { Invoke-RemovalHarnessScenario }
} finally {
    try { [DiskStress]::Stop() } catch { }
    $failures = Write-Report
    if ($failures -ne 0) { exit 1 }
}
