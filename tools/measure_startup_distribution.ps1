param(
    [string]$Odin = 'C:\odin\odin.exe',
    [string]$Executable = '',
    [string]$OutputDirectory = 'out\issue-292\startup',
    [int]$Runs = 12,
    [int]$ColdRuns = 10,
    [int]$IdleSeconds = 5,
    [int]$TimeoutSeconds = 45,
    [switch]$SkipBuild,
    [switch]$SkipCold,
    [switch]$SkipIdle,
    [switch]$SkipSustained,
    [switch]$SkipModuleAudit,
    [switch]$IncludeSdlGpu,
    [switch]$SkipWarm,
    [string[]]$CaseNames = @()
)

# Issue #292 M3 startup-distribution harness for the hosted WebGPU host.
# Uses the host's opt-in --timings startup attribution line
# ([alicorn-webgpu-startup]) plus the existing presenter/workload timing lines.
#
# Warm runs: fresh processes in interleaved rounds with the normal user profile
# (OS file cache and driver shader caches warm).
# Cold proxy runs: each process launches from a unique unbuffered copy of the
# executable and staged DLLs, with fresh APPDATA/LOCALAPPDATA directories. This
# removes the app-file and per-user driver cache from the run without a reboot;
# OS system DLLs and GPU driver kernel caches remain warm. It is a cold-cache
# proxy, not a reboot-cold measurement.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$OutputDirectory = [IO.Path]::GetFullPath((Join-Path $RepoRoot $OutputDirectory))
New-Item -ItemType Directory -Force -Path $OutputDirectory, (Join-Path $OutputDirectory 'logs') | Out-Null

$OdinRoot = Split-Path -Parent $Odin
$AppDirectory = Join-Path $OutputDirectory 'app'
if ([string]::IsNullOrWhiteSpace($Executable)) {
    New-Item -ItemType Directory -Force -Path $AppDirectory | Out-Null
    $Executable = Join-Path $AppDirectory '16_native_webgpu_ui.exe'
    if (-not $SkipBuild) {
        if (-not (Test-Path -LiteralPath $Odin -PathType Leaf)) { $Odin = Resolve-AlicornOdin -Requested $Odin }
        $AccessKit = Get-AlicornAccessKit -Linkage Static
        $buildArgs = @(
            'build', (Join-Path $RepoRoot 'examples\16_native_webgpu_ui'),
            "-collection:alicorn=$RepoRoot", '-define:WGPU_SHARED=true', '-o:speed',
            "-out:$Executable"
        ) + @($AccessKit.CompilerArguments)
        $previous = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $Odin @buildArgs 2>&1 | ForEach-Object { Write-Output $_ }
        $code = $LASTEXITCODE
        $ErrorActionPreference = $previous
        if ($code -ne 0) { throw "startup fixture build failed (exit $code)" }
    }
    Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll') -Destination (Join-Path $AppDirectory 'SDL3.dll') -Force
    Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll') -Destination (Join-Path $AppDirectory 'wgpu_native.dll') -Force
}
$Executable = (Resolve-Path -LiteralPath $Executable).Path
$AppWorkingDirectory = Split-Path -Parent $Executable
$AppFiles = @(Get-ChildItem -LiteralPath $AppWorkingDirectory -File | Where-Object {
    $_.Extension -ieq '.exe' -or $_.Extension -ieq '.dll'
})

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class AlicornColdCopy {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CopyFileExW(string source, string destination,
        IntPtr progress, IntPtr cancel, IntPtr data, uint flags);
    public static bool CopyUnbuffered(string source, string destination) {
        // COPY_FILE_NO_BUFFERING = 0x08.
        return CopyFileExW(source, destination, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, 0x08);
    }
}
public static class AlicornModules {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct MODULEENTRY32W {
        public uint dwSize;
        public uint th32ModuleID;
        public uint th32ProcessID;
        public uint GlblcntUsage;
        public uint ProccntUsage;
        public IntPtr modBaseAddr;
        public uint modBaseSize;
        public IntPtr hModule;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)]
        public string szModule;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)]
        public string szExePath;
    }
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr CreateToolhelp32Snapshot(uint flags, uint pid);
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool Module32FirstW(IntPtr snapshot, ref MODULEENTRY32W entry);
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool Module32NextW(IntPtr snapshot, ref MODULEENTRY32W entry);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr handle);
    public static string[] List(int pid) {
        var names = new List<string>();
        IntPtr snapshot = CreateToolhelp32Snapshot(0x00000008 | 0x00000010, (uint)pid);
        if (snapshot == IntPtr.Zero || snapshot == new IntPtr(-1)) return names.ToArray();
        try {
            var entry = new MODULEENTRY32W();
            entry.dwSize = (uint)Marshal.SizeOf(typeof(MODULEENTRY32W));
            if (Module32FirstW(snapshot, ref entry)) {
                do { names.Add(entry.szModule.ToLowerInvariant()); }
                while (Module32NextW(snapshot, ref entry));
            }
        } finally { CloseHandle(snapshot); }
        return names.ToArray();
    }
}
'@

function Get-Percentile {
    param([double[]]$Values, [double]$Fraction)
    if ($null -eq $Values -or $Values.Length -eq 0) { return $null }
    $ordered = @($Values | Sort-Object)
    if ($ordered.Length -eq 1) { return $ordered[0] }
    $position = $Fraction * ($ordered.Length - 1)
    $lower = [int][Math]::Floor($position)
    $upper = [int][Math]::Ceiling($position)
    if ($lower -eq $upper) { return $ordered[$lower] }
    $weight = $position - $lower
    return $ordered[$lower] * (1.0 - $weight) + $ordered[$upper] * $weight
}

function Get-Summary {
    param([object[]]$Samples, [string]$Metric)
    $values = @()
    foreach ($sample in $Samples) {
        $property = $sample.PSObject.Properties[$Metric]
        if ($null -eq $property) { continue }
        if ($null -eq $property.Value) { continue }
        $values += [double]$property.Value
    }
    if ($values.Length -eq 0) { return $null }
    return [pscustomobject]@{
        n = $values.Length
        median = Get-Percentile $values 0.50
        p95 = Get-Percentile $values 0.95
        worst = ($values | Measure-Object -Maximum).Maximum
        best = ($values | Measure-Object -Minimum).Minimum
    }
}

function ConvertFrom-KeyValues {
    param([string]$Line)
    $result = @{}
    foreach ($match in [regex]::Matches($Line, '([A-Za-z0-9_]+)=([^\s]+)')) {
        $result[$match.Groups[1].Value] = $match.Groups[2].Value
    }
    return $result
}

function Convert-Fields {
    param([hashtable]$Values, [string[]]$Keys)
    $result = @{}
    foreach ($key in $Keys) {
        if ($Values.ContainsKey($key)) {
            $parsed = 0.0
            if ([double]::TryParse($Values[$key], [Globalization.NumberStyles]::Float,
                [Globalization.CultureInfo]::InvariantCulture, [ref]$parsed)) {
                $result[$key] = $parsed
            }
        }
    }
    return $result
}

function Get-GpuProcessMemory {
    param([int]$ProcessId)
    $dedicated = 0.0
    $shared = 0.0
    try {
        $samples = @((Get-Counter '\GPU Process Memory(*)\Dedicated Usage' -ErrorAction SilentlyContinue).CounterSamples)
        foreach ($sample in $samples) {
            if ($sample.InstanceName -like "pid_$($ProcessId)_*") { $dedicated += [double]$sample.CookedValue }
        }
        $samples = @((Get-Counter '\GPU Process Memory(*)\Shared Usage' -ErrorAction SilentlyContinue).CounterSamples)
        foreach ($sample in $samples) {
            if ($sample.InstanceName -like "pid_$($ProcessId)_*") { $shared += [double]$sample.CookedValue }
        }
    } catch { }
    return [pscustomobject]@{ dedicated = $dedicated; shared = $shared }
}

function Get-ProcessModules {
    param([int]$ProcessId)
    try { return @([AlicornModules]::List($ProcessId)) } catch { return @() }
}

function Invoke-AppRun {
    param(
        [string]$Label,
        [string]$CaseName,
        [string]$Phase,
        [int]$Index,
        [string]$ExecutablePath,
        [string[]]$Arguments,
        [string]$WorkingDirectory,
        [hashtable]$Environment,
        [switch]$AuditModules,
        [int]$ModuleAuditMs = 4000
    )
    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $ExecutablePath
    $startInfo.Arguments = ($Arguments -join ' ')
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    if ($null -ne $Environment) {
        foreach ($key in $Environment.Keys) {
            if ($null -eq $Environment[$key] -or [string]::IsNullOrEmpty([string]$Environment[$key])) {
                [void]$startInfo.Environment.Remove($key)
            } else {
                $startInfo.Environment[$key] = [string]$Environment[$key]
            }
        }
    }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    $watch = [Diagnostics.Stopwatch]::StartNew()
    if (-not $process.Start()) { throw "could not start $Label $CaseName $Phase $Index" }
    $startUtc = $null
    try { $startUtc = $process.StartTime.ToUniversalTime() } catch { }
    $stdoutLines = [Collections.Generic.List[string]]::new()
    $stderrLines = [Collections.Generic.List[string]]::new()
    $stdoutRead = $process.StandardOutput.ReadLineAsync()
    $stderrRead = $process.StandardError.ReadLineAsync()
    $moduleFirstSeen = @{}
    $peakWorkingSet = [int64]0
    $peakPrivate = [int64]0
    $lastWorkingSet = [int64]0
    $lastPrivate = [int64]0
    $moduleWatch = [Diagnostics.Stopwatch]::StartNew()
    $timedOut = $false
    while (-not $process.HasExited) {
        $process.Refresh()
        try {
            $lastWorkingSet = [int64]$process.WorkingSet64
            $lastPrivate = [int64]$process.PrivateMemorySize64
            if ($lastWorkingSet -gt $peakWorkingSet) { $peakWorkingSet = $lastWorkingSet }
            if ($lastPrivate -gt $peakPrivate) { $peakPrivate = $lastPrivate }
        } catch { }
        if ($null -ne $stdoutRead -and $stdoutRead.IsCompleted) {
            if ($stdoutRead.IsFaulted -or $null -eq $stdoutRead.Result) {
                $stdoutRead = $null
            } else {
                $stdoutLines.Add($stdoutRead.Result)
                $stdoutRead = $process.StandardOutput.ReadLineAsync()
            }
        }
        if ($null -ne $stderrRead -and $stderrRead.IsCompleted) {
            if ($stderrRead.IsFaulted -or $null -eq $stderrRead.Result) {
                $stderrRead = $null
            } else {
                $stderrLines.Add($stderrRead.Result)
                $stderrRead = $process.StandardError.ReadLineAsync()
            }
        }
        if ($AuditModules -and $moduleWatch.ElapsedMilliseconds -lt $ModuleAuditMs) {
            $elapsedMs = $moduleWatch.Elapsed.TotalMilliseconds
            foreach ($name in (Get-ProcessModules $process.Id)) {
                if (-not $moduleFirstSeen.ContainsKey($name)) { $moduleFirstSeen[$name] = $elapsedMs }
            }
        }
        if ($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
            $timedOut = $true
            try { $process.Kill($true) } catch { }
            break
        }
        Start-Sleep -Milliseconds 5
    }
    try { $process.WaitForExit() } catch { }
    $watch.Stop()
    # Drain remaining lines.
    $deadline = [DateTime]::UtcNow.AddSeconds(2)
    while ($null -ne $stdoutRead -and [DateTime]::UtcNow -lt $deadline) {
        if (-not $stdoutRead.Wait(20)) { break }
        if ($stdoutRead.IsFaulted -or $null -eq $stdoutRead.Result) { $stdoutRead = $null; break }
        $stdoutLines.Add($stdoutRead.Result)
        $stdoutRead = $process.StandardOutput.ReadLineAsync()
    }
    while ($null -ne $stderrRead -and [DateTime]::UtcNow -lt $deadline) {
        if (-not $stderrRead.Wait(20)) { break }
        if ($stderrRead.IsFaulted -or $null -eq $stderrRead.Result) { $stderrRead = $null; break }
        $stderrLines.Add($stderrRead.Result)
        $stderrRead = $process.StandardError.ReadLineAsync()
    }
    $cpuSeconds = $null
    try { $cpuSeconds = $process.TotalProcessorTime.TotalSeconds } catch { }
    $exitCode = $null
    try { $exitCode = $process.ExitCode } catch { }
    $process.Dispose()
    $stdout = ($stdoutLines.ToArray()) -join [Environment]::NewLine
    $stderr = ($stderrLines.ToArray()) -join [Environment]::NewLine
    $logName = '{0}-{1}-{2}-{3:D2}.log' -f $CaseName, $Phase, $Label, $Index
    $logPath = Join-Path (Join-Path $OutputDirectory 'logs') $logName
    [IO.File]::WriteAllText($logPath, ($stdout + [Environment]::NewLine + $stderr), [Text.UTF8Encoding]::new($false))

    $startup = $null
    $timing = @{}
    $workload = @{}
    $liveResize = @{}
    $adapter = $null
    $sdlPass = $null
    $enabledBackends = $null
    foreach ($line in $stdoutLines) {
        if ($line.StartsWith('[alicorn-webgpu-startup] ')) {
            $startup = ConvertFrom-KeyValues $line
        } elseif ($line.StartsWith('[alicorn-webgpu-timing] ')) {
            foreach ($match in [regex]::Matches($line, '([A-Za-z0-9_]+)=([-0-9]+)')) {
                $timing[$match.Groups[1].Value] = [double]$match.Groups[2].Value
            }
        } elseif ($line.StartsWith('[alicorn-webgpu-workload] frames_presented=')) {
            $workload = ConvertFrom-KeyValues $line
        } elseif ($line.StartsWith('webgpu_live_resize ')) {
            $tokens = $line -split '\s+'
            for ($i = 1; $i + 1 -lt $tokens.Length; $i += 2) {
                $parsed = 0.0
                if ([double]::TryParse($tokens[$i + 1], [Globalization.NumberStyles]::Float,
                    [Globalization.CultureInfo]::InvariantCulture, [ref]$parsed)) {
                    $liveResize[$tokens[$i]] = $parsed
                }
            }
        } elseif ($line -match '^\[alicorn-webgpu\] adapter backend=(\S+) type=(\S+) vendor=(.*?) architecture=(.*?) device=(.*?) description=(.*)$') {
            $adapter = [pscustomobject]@{
                backend = $Matches[1]
                type = $Matches[2]
                vendor = $Matches[3]
                device = $Matches[5]
                description = $Matches[6]
            }
        } elseif ($line -match '^\[alicorn-webgpu\] instance backend_policy=(\S+) enabled_backends=(\S+) candidates=(\d+) max_bindings=(\d+)') {
            $enabledBackends = $Matches[2]
        } elseif ($line.StartsWith('SDL application PASS ')) {
            $tokens = @($line -split '\s+' | Where-Object { $_ -ne '' })
            $sdlPass = @{}
            for ($i = 3; $i + 1 -lt $tokens.Length; $i += 2) {
                $sdlPass[$tokens[$i]] = $tokens[$i + 1]
            }
        }
    }
    if ($null -eq $adapter -and $null -eq $sdlPass) {
        throw "run $CaseName $Phase $Index produced neither adapter nor SDL PASS output (exit $exitCode, timedOut $timedOut): $logPath`n$stderr"
    }

    $row = [ordered]@{
        case = $CaseName
        phase = $Phase
        run = $Index
        exit_code = $exitCode
        timed_out = $timedOut
        process_wall_ms = $watch.Elapsed.TotalMilliseconds
        cpu_total_ms = if ($null -ne $cpuSeconds) { $cpuSeconds * 1000.0 } else { $null }
        peak_working_set_bytes = $peakWorkingSet
        peak_private_bytes = $peakPrivate
        adapter_backend = if ($null -ne $adapter) { $adapter.backend } else { 'Direct3D12' }
        adapter_type = if ($null -ne $adapter) { $adapter.type } else { $null }
        adapter_device = if ($null -ne $adapter) { $adapter.device } else { $null }
        enabled_backends = $enabledBackends
        frames_presented = if ($workload.ContainsKey('frames_presented')) { [int]$workload['frames_presented'] } else { $null }
        log = $logPath
    }
    if ($null -ne $sdlPass) {
        foreach ($key in @(
            'sdl_init_ns', 'window_create_ns', 'gpu_device_create_ns', 'gpu_claim_window_ns',
            'runtime_init_ns', 'host_loop_setup_ns', 'fonts_ns', 'renderers_make_ns',
            'window_shown_ns', 'first_input_ready_ns', 'first_application_submit_ns',
            'wall_ns', 'idle_after_last_submit_ns'
        )) {
            if ($sdlPass.ContainsKey($key)) { $row[$key] = [double]$sdlPass[$key] }
        }
        if ($sdlPass.ContainsKey('first_application_submit_ns')) {
            $row['first_present_ns'] = [double]$sdlPass['first_application_submit_ns']
        }
        if ($sdlPass.ContainsKey('first_input_ready_ns')) {
            $row['first_interactive_ns'] = [double]$sdlPass['first_input_ready_ns']
        }
        if ($sdlPass.ContainsKey('gpu_device_create_ns')) {
            $row['device_window_ns'] = [double]$sdlPass['gpu_device_create_ns']
        }
    }
    if ($null -ne $startup) {
        $fields = Convert-Fields $startup @(
            'startup_origin_unix_ns', 'sdl_init_ns', 'window_create_ns', 'instance_create_ns',
            'surface_create_ns', 'adapter_request_ns', 'adapter_ready_ns', 'device_request_ns',
            'device_ready_ns', 'adapter_details_ns', 'application_init_ns', 'window_shown_ns',
            'first_present_ns', 'first_input_ready_ns', 'first_interactive_ns'
        )
        foreach ($key in $fields.Keys) { $row[$key] = $fields[$key] }
        if ($fields.ContainsKey('startup_origin_unix_ns') -and $null -ne $startUtc) {
            $originMs = $fields['startup_origin_unix_ns'] / 1000000.0
            $startMs = ([DateTimeOffset]$startUtc).ToUnixTimeMilliseconds()
            $row['pre_origin_ms'] = $originMs - $startMs
        }
        if ($fields.ContainsKey('adapter_request_ns') -and $fields.ContainsKey('adapter_ready_ns')) {
            $row['adapter_enumeration_ns'] = $fields['adapter_ready_ns'] - $fields['adapter_request_ns']
        }
        if ($fields.ContainsKey('device_request_ns') -and $fields.ContainsKey('device_ready_ns')) {
            $row['device_creation_ns'] = $fields['device_ready_ns'] - $fields['device_request_ns']
        }
        if ($fields.ContainsKey('device_ready_ns') -and $fields.ContainsKey('adapter_details_ns')) {
            $row['adapter_details_phase_ns'] = $fields['adapter_details_ns'] - $fields['device_ready_ns']
        }
        if ($fields.ContainsKey('adapter_details_ns') -and $fields.ContainsKey('application_init_ns')) {
            $row['application_init_phase_ns'] = $fields['application_init_ns'] - $fields['adapter_details_ns']
        }
        if ($fields.ContainsKey('application_init_ns') -and $fields.ContainsKey('window_shown_ns')) {
            $row['window_show_phase_ns'] = $fields['window_shown_ns'] - $fields['application_init_ns']
        }
        if ($fields.ContainsKey('window_shown_ns') -and $fields.ContainsKey('first_present_ns')) {
            $row['first_present_after_show_ns'] = $fields['first_present_ns'] - $fields['window_shown_ns']
        }
        if ($fields.ContainsKey('first_present_ns') -and $fields.ContainsKey('first_interactive_ns')) {
            $row['present_to_interactive_ns'] = $fields['first_interactive_ns'] - $fields['first_present_ns']
        }
    }
    foreach ($key in $timing.Keys) { $row['timing_' + $key] = $timing[$key] }
    foreach ($key in $liveResize.Keys) { $row[$key] = $liveResize[$key] }
    if ($AuditModules) {
        $row['loaded_modules'] = @($moduleFirstSeen.Keys | Sort-Object)
        $row['module_first_seen_ms'] = $moduleFirstSeen
        $row['module_audit_duration_ms'] = $moduleWatch.Elapsed.TotalMilliseconds
    }
    return [pscustomobject]$row
}

function Invoke-IdleSample {
    param([string]$CaseName, [string[]]$BaseArguments, [string]$WorkingDirectory, [hashtable]$Environment)
    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $Executable
    $startInfo.Arguments = ((@('--interactive', '--timings') + @($BaseArguments)) -join ' ')
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    $startWatch = [Diagnostics.Stopwatch]::StartNew()
    if (-not $process.Start()) { throw "could not start idle sample $CaseName" }
    $stdoutLines = [Collections.Generic.List[string]]::new()
    $stderrLines = [Collections.Generic.List[string]]::new()
    $stdoutRead = $process.StandardOutput.ReadLineAsync()
    $stderrRead = $process.StandardError.ReadLineAsync()
    $adapterSeen = $false
    $moduleFirstSeen = @{}
    $moduleWatch = [Diagnostics.Stopwatch]::StartNew()
    while (-not $process.HasExited) {
        if ($null -ne $stdoutRead -and $stdoutRead.IsCompleted) {
            if ($stdoutRead.IsFaulted -or $null -eq $stdoutRead.Result) { $stdoutRead = $null }
            else {
                $stdoutLines.Add($stdoutRead.Result)
                if ($stdoutRead.Result -match '^\[alicorn-webgpu\] adapter backend=') { $adapterSeen = $true }
                $stdoutRead = $process.StandardOutput.ReadLineAsync()
            }
        }
        if ($null -ne $stderrRead -and $stderrRead.IsCompleted) {
            if ($stderrRead.IsFaulted -or $null -eq $stderrRead.Result) { $stderrRead = $null }
            else {
                $stderrLines.Add($stderrRead.Result)
                $stderrRead = $process.StandardError.ReadLineAsync()
            }
        }
        if ($adapterSeen) { break }
        if ($startWatch.Elapsed.TotalSeconds -gt 20) { break }
        if ($moduleWatch.ElapsedMilliseconds -lt 6000) {
            $elapsedMs = $moduleWatch.Elapsed.TotalMilliseconds
            foreach ($name in (Get-ProcessModules $process.Id)) {
                if (-not $moduleFirstSeen.ContainsKey($name)) { $moduleFirstSeen[$name] = $elapsedMs }
            }
        }
        Start-Sleep -Milliseconds 2
    }
    if (-not $process.HasExited) {
        # Allow first presentation and settling while continuing module sampling.
        while ($moduleWatch.ElapsedMilliseconds -lt 1500) {
            if ($process.HasExited) { break }
            $elapsedMs = $moduleWatch.Elapsed.TotalMilliseconds
            foreach ($name in (Get-ProcessModules $process.Id)) {
                if (-not $moduleFirstSeen.ContainsKey($name)) { $moduleFirstSeen[$name] = $elapsedMs }
            }
            Start-Sleep -Milliseconds 2
        }
        $process.Refresh()
        $private0 = [int64]$process.PrivateMemorySize64
        $working0 = [int64]$process.WorkingSet64
        $cpu0 = $process.TotalProcessorTime.TotalMilliseconds
        $gpu0 = Get-GpuProcessMemory -ProcessId $process.Id
        $idleWatch = [Diagnostics.Stopwatch]::StartNew()
        Start-Sleep -Milliseconds ($IdleSeconds * 1000)
        $idleWatch.Stop()
        $process.Refresh()
        $private1 = [int64]$process.PrivateMemorySize64
        $working1 = [int64]$process.WorkingSet64
        $cpu1 = $process.TotalProcessorTime.TotalMilliseconds
        $gpu1 = Get-GpuProcessMemory -ProcessId $process.Id
        $idleElapsedMs = $idleWatch.Elapsed.TotalMilliseconds
        $idleCpuMs = $cpu1 - $cpu0
        $closeSent = $false
        try {
            $process.Refresh()
            if ($process.MainWindowHandle -ne 0) { $closeSent = $process.CloseMainWindow() }
        } catch { }
        if (-not $process.WaitForExit(10000)) {
            try { $process.Kill($true) } catch { }
            $process.WaitForExit(5000) | Out-Null
        }
    } else {
        $private0 = $null; $working0 = $null; $cpu0 = $null; $gpu0 = $null
        $private1 = $null; $working1 = $null; $cpu1 = $null; $gpu1 = $null
        $idleElapsedMs = $null; $idleCpuMs = $null; $closeSent = $false
    }
    $cpuSeconds = $null
    try { $cpuSeconds = $process.TotalProcessorTime.TotalSeconds } catch { }
    $exitCode = $null
    try { $exitCode = $process.ExitCode } catch { }
    try { $process.WaitForExit(5000) | Out-Null } catch { }
    $drainDeadline = [DateTime]::UtcNow.AddSeconds(2)
    while ($null -ne $stdoutRead -and [DateTime]::UtcNow -lt $drainDeadline) {
        if (-not $stdoutRead.Wait(20)) { break }
        if ($stdoutRead.IsFaulted -or $null -eq $stdoutRead.Result) { $stdoutRead = $null; break }
        $stdoutLines.Add($stdoutRead.Result)
        $stdoutRead = $process.StandardOutput.ReadLineAsync()
    }
    while ($null -ne $stderrRead -and [DateTime]::UtcNow -lt $drainDeadline) {
        if (-not $stderrRead.Wait(20)) { break }
        if ($stderrRead.IsFaulted -or $null -eq $stderrRead.Result) { $stderrRead = $null; break }
        $stderrLines.Add($stderrRead.Result)
        $stderrRead = $process.StandardError.ReadLineAsync()
    }
    $stdout = ($stdoutLines.ToArray()) -join [Environment]::NewLine
    $stderr = ($stderrLines.ToArray()) -join [Environment]::NewLine
    $logPath = Join-Path (Join-Path $OutputDirectory 'logs') ("idle-{0}.log" -f $CaseName)
    [IO.File]::WriteAllText($logPath, ($stdout + [Environment]::NewLine + $stderr), [Text.UTF8Encoding]::new($false))
    $startup = $null
    foreach ($line in $stdoutLines) {
        if ($line.StartsWith('[alicorn-webgpu-startup] ')) { $startup = ConvertFrom-KeyValues $line }
    }
    $row = [ordered]@{
        case = $CaseName
        exit_code = $exitCode
        close_requested = $closeSent
        idle_seconds = if ($null -ne $idleElapsedMs) { $idleElapsedMs / 1000.0 } else { $null }
        idle_cpu_ms = $idleCpuMs
        idle_cpu_percent_of_one_core = if ($null -ne $idleCpuMs -and $idleElapsedMs -gt 0) { 100.0 * $idleCpuMs / $idleElapsedMs } else { $null }
        private_bytes_before = $private0
        private_bytes_after = $private1
        working_set_bytes_before = $working0
        working_set_bytes_after = $working1
        gpu_dedicated_bytes_before = if ($null -ne $gpu0) { $gpu0.dedicated } else { $null }
        gpu_dedicated_bytes_after = if ($null -ne $gpu1) { $gpu1.dedicated } else { $null }
        gpu_shared_bytes_before = if ($null -ne $gpu0) { $gpu0.shared } else { $null }
        gpu_shared_bytes_after = if ($null -ne $gpu1) { $gpu1.shared } else { $null }
        total_process_cpu_ms = if ($null -ne $cpuSeconds) { $cpuSeconds * 1000.0 } else { $null }
        loaded_modules = @($moduleFirstSeen.Keys | Sort-Object)
        module_first_seen_ms = $moduleFirstSeen
        log = $logPath
    }
    if ($null -ne $startup) {
        $fields = Convert-Fields $startup @('first_present_ns', 'first_interactive_ns', 'window_shown_ns')
        foreach ($key in $fields.Keys) { $row[$key] = $fields[$key] }
    }
    return [pscustomobject]$row
}

$cases = @(
    [pscustomobject]@{
        Name = 'd3d12'
        Args = @('--smoke', '--timings')
        ExpectBackend = 'D3D12'
        ExpectType = 'DiscreteGPU'
    },
    [pscustomobject]@{
        Name = 'vulkan'
        Args = @('--smoke', '--timings', '--backend=vulkan')
        ExpectBackend = 'Vulkan'
        ExpectType = 'DiscreteGPU'
    },
    [pscustomobject]@{
        Name = 'd3d12-igpu'
        Args = @('--smoke', '--timings', '--backend=d3d12', '--wgpu-power-pref=low')
        ExpectBackend = 'D3D12'
        ExpectType = 'IntegratedGPU'
    },
    [pscustomobject]@{
        Name = 'vulkan-igpu'
        Args = @('--smoke', '--timings', '--backend=vulkan', '--wgpu-power-pref=low')
        ExpectBackend = 'Vulkan'
        ExpectType = 'IntegratedGPU'
    }
)
if ($IncludeSdlGpu) {
    $cases += [pscustomobject]@{
        Name = 'sdl-gpu'
        Args = @('--smoke', '--backend=sdl-gpu')
        ExpectBackend = 'Direct3D12'
        ExpectType = $null
    }
}
if ($CaseNames.Count -gt 0) {
    $cases = @($cases | Where-Object { $_.Name -in $CaseNames })
}

$allSamples = [Collections.Generic.List[object]]::new()
$warmOrder = @()
if (-not $SkipWarm) {
    # Warmup each case once, then interleave measured rounds.
    foreach ($case in $cases) {
        $warmup = Invoke-AppRun -Label 'warmup' -CaseName $case.Name -Phase 'warmup' -Index 1 `
            -ExecutablePath $Executable -Arguments $case.Args -WorkingDirectory $AppWorkingDirectory
        Write-Output ("warmup {0}: exit {1}, first_present {2:N1} ms, first_interactive {3:N1} ms" -f `
            $case.Name, $warmup.exit_code, ([double]$warmup.first_present_ns / 1e6), ([double]$warmup.first_interactive_ns / 1e6))
    }
    foreach ($round in 1..$Runs) {
        foreach ($case in $cases) {
            $sample = Invoke-AppRun -Label 'run' -CaseName $case.Name -Phase 'warm-order' -Index $round `
                -ExecutablePath $Executable -Arguments $case.Args -WorkingDirectory $AppWorkingDirectory
            $allSamples.Add($sample)
            Write-Output ("warm {0} #{1:D2}: present {2:N1} ms, interactive {3:N1} ms, enum {4:N1} ms, device {5:N1} ms, adapter={6}/{7}" -f `
                $case.Name, $round, ([double]$sample.first_present_ns / 1e6),
                ([double]$sample.first_interactive_ns / 1e6),
                ([double]$sample.adapter_enumeration_ns / 1e6),
                ([double]$sample.device_creation_ns / 1e6),
                $sample.adapter_backend, $sample.adapter_type)
        }
    }
}

$coldRows = @()
if (-not $SkipCold) {
    $coldRoot = Join-Path $OutputDirectory 'cold'
    New-Item -ItemType Directory -Force -Path $coldRoot | Out-Null
    foreach ($round in 1..$ColdRuns) {
        foreach ($case in $cases) {
            if ($case.Name -eq 'sdl-gpu') { continue }
            $runRoot = Join-Path $coldRoot ("{0}-{1:D2}" -f $case.Name, $round)
            if (Test-Path -LiteralPath $runRoot) { Remove-Item -LiteralPath $runRoot -Recurse -Force }
            $stageDir = Join-Path $runRoot 'app'
            $profileDir = Join-Path $runRoot 'profile'
            New-Item -ItemType Directory -Force -Path $stageDir, $profileDir | Out-Null
            foreach ($file in $AppFiles) {
                $destination = Join-Path $stageDir $file.Name
                if (-not [AlicornColdCopy]::CopyUnbuffered($file.FullName, $destination)) {
                    throw "unbuffered cold copy failed: $($file.FullName)"
                }
            }
            $environment = @{
                APPDATA = $profileDir
                LOCALAPPDATA = $profileDir
            }
            $exePath = Join-Path $stageDir (Split-Path -Leaf $Executable)
            $sample = Invoke-AppRun -Label 'cold' -CaseName $case.Name -Phase 'cold-proxy' -Index $round `
                -ExecutablePath $exePath -Arguments $case.Args -WorkingDirectory $stageDir -Environment $environment
            $allSamples.Add($sample)
            $coldRows += $sample
            Remove-Item -LiteralPath $runRoot -Recurse -Force -ErrorAction SilentlyContinue
            Write-Output ("cold {0} #{1:D2}: present {2:N1} ms, interactive {3:N1} ms, enum {4:N1} ms, device {5:N1} ms" -f `
                $case.Name, $round, ([double]$sample.first_present_ns / 1e6),
                ([double]$sample.first_interactive_ns / 1e6),
                ([double]$sample.adapter_enumeration_ns / 1e6),
                ([double]$sample.device_creation_ns / 1e6))
        }
    }
}

$idleRows = @()
if (-not $SkipIdle) {
    foreach ($case in $cases) {
        $argsBase = @($case.Args | Where-Object { $_ -ne '--smoke' -and $_ -ne '--timings' })
        $idle = Invoke-IdleSample -CaseName $case.Name -BaseArguments $argsBase -WorkingDirectory $AppWorkingDirectory
        $idleRows += $idle
        Write-Output ("idle {0}: private {1:N1} MiB, WS {2:N1} MiB, GPU {3:N1}/{4:N1} MiB, CPU {5:N2} ms / {6:N1} s" -f `
            $case.Name, ([double]$idle.private_bytes_after / 1MB), ([double]$idle.working_set_bytes_after / 1MB),
            ([double]$idle.gpu_dedicated_bytes_after / 1MB), ([double]$idle.gpu_shared_bytes_after / 1MB),
            $idle.idle_cpu_ms, $idle.idle_seconds)
    }
}

$sustainedRows = @()
if (-not $SkipSustained) {
    foreach ($case in $cases) {
        # The fixture's retained-motion probe presents ~150 changed frames over
        # its bounded 120-tick run, then settles and exits by itself.
        $args = @($case.Args | Where-Object { $_ -ne '--smoke' -and $_ -ne '--timings' }) + @('--removal-motion-probe', '--timings')
        $sample = Invoke-AppRun -Label 'sustained' -CaseName $case.Name -Phase 'sustained' -Index 1 `
            -ExecutablePath $Executable -Arguments $args -WorkingDirectory $AppWorkingDirectory
        $sustainedRows += $sample
        Write-Output ("sustained {0}: present {1:N1} ms, runtime p50 {2:N3} ms, encode p50 {3:N3} ms, step-to-present p50 {4:N3} ms, frames {5}" -f `
            $case.Name, ([double]$sample.first_present_ns / 1e6),
            ($sample.timing_runtime_step_ns_p50 / 1e6), ($sample.timing_renderer_encode_ns_p50 / 1e6),
            ($sample.timing_step_to_present_ns_p50 / 1e6), $sample.frames_presented)
    }
}

$moduleRows = @()
if (-not $SkipModuleAudit) {
    foreach ($case in $cases) {
        if ($case.Name -eq 'sdl-gpu') { continue }
        $argsBase = @($case.Args | Where-Object { $_ -ne '--smoke' -and $_ -ne '--timings' })
        $audit = Invoke-IdleSample -CaseName ("modules-" + $case.Name) -BaseArguments $argsBase -WorkingDirectory $AppWorkingDirectory
        $moduleRows += [pscustomobject]@{
            case = $case.Name
            adapter = $null
            loaded_modules = $audit.loaded_modules
            module_first_seen_ms = $audit.module_first_seen_ms
            log = $audit.log
        }
    }
}

$metricNames = @(
    'process_wall_ms', 'pre_origin_ms', 'window_shown_ns', 'first_present_ns', 'first_interactive_ns',
    'adapter_enumeration_ns', 'device_creation_ns', 'adapter_details_phase_ns',
    'application_init_phase_ns', 'window_show_phase_ns', 'first_present_after_show_ns',
    'present_to_interactive_ns', 'sdl_init_ns', 'window_create_ns', 'instance_create_ns',
    'surface_create_ns', 'adapter_request_ns', 'adapter_ready_ns', 'device_request_ns',
    'device_ready_ns', 'adapter_details_ns', 'application_init_ns', 'first_input_ready_ns',
    'gpu_device_create_ns', 'gpu_claim_window_ns', 'fonts_ns', 'renderers_make_ns',
    'surface_configure_total_ns', 'surface_configure_last_ns',
    'timing_runtime_step_ns_p50', 'timing_renderer_encode_ns_p50', 'timing_queue_submit_ns_p50',
    'timing_surface_present_call_ns_p50', 'timing_step_to_present_ns_p50', 'timing_step_to_present_ns_p95',
    'frames_presented', 'peak_private_bytes', 'peak_working_set_bytes'
)
$summaryByCase = [ordered]@{}
foreach ($case in $cases) {
    $entry = [ordered]@{}
    foreach ($phase in @('warm-order', 'cold-proxy')) {
        $phaseSamples = @($allSamples | Where-Object { $_.case -eq $case.Name -and $_.phase -eq $phase })
        if ($phaseSamples.Count -eq 0) { continue }
        $metrics = [ordered]@{}
        foreach ($metric in $metricNames) {
            $value = Get-Summary -Samples $phaseSamples -Metric $metric
            if ($null -ne $value) { $metrics[$metric] = $value }
        }
        $entry[$phase] = [pscustomobject]@{
            n = $phaseSamples.Count
            metrics = $metrics
        }
    }
    $summaryByCase[$case.Name] = $entry
}

$script:HostInfo = [pscustomobject]@{
    os = (Get-CimInstance Win32_OperatingSystem | ForEach-Object { "$($_.Caption) build $($_.BuildNumber)" })
    cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
    logical_processors = [Environment]::ProcessorCount
    gpus = @(Get-CimInstance Win32_VideoController | Select-Object Name, DriverVersion, AdapterCompatibility)
    odin_version = (& $Odin version | Out-String).Trim()
    executable = $Executable
    executable_bytes = (Get-Item -LiteralPath $Executable).Length
    executable_sha256 = (Get-FileHash -LiteralPath $Executable -Algorithm SHA256).Hash.ToLowerInvariant()
    alicorn_commit = (& git -C $RepoRoot rev-parse HEAD | Out-String).Trim()
    generated_at = (Get-Date).ToUniversalTime().ToString('o')
    warm_protocol = "interleaved fresh processes, one warmup per case, $Runs measured warm-order rounds, normal user profile"
    cold_protocol = "unique unbuffered copy of executable and DLLs per run plus fresh APPDATA/LOCALAPPDATA; cold-cache proxy, not a reboot"
    definitions = [pscustomobject]@{
        first_present = 'host loop reports the first primary step whose WebGPU presentation (acquire + encode + submit + surface present) returned Ok; not scan-out/photons'
        first_interactive = 'first turn where the first primary present has returned AND the primary OS event pump has completed (host input loop live)'
        adapter_enumeration = 'adapter_request_ns to adapter_ready_ns: InstanceRequestAdapter through wgpu adapter enumeration/probing and callback, before device request'
        device_creation = 'device_request_ns to device_ready_ns: AdapterRequestDevice through device callback'
        origin = 'first statement of sdl3_webgpu_run; OS process load and Odin entry stub are reported separately as pre_origin_ms'
        timings = 'CPU wall time host markers; GPU execution and display scanout are not measured'
    }
}

$report = [pscustomobject]@{
    schema = 1
    host = $HostInfo
    cases = $cases | ForEach-Object { [pscustomobject]@{ name = $_.Name; args = @($_.Args) } }
    summary = $summaryByCase
    idle = $idleRows
    sustained = $sustainedRows
    module_audit = $moduleRows
    samples = $allSamples
}
$summaryPath = Join-Path $OutputDirectory 'summary.json'
$report | ConvertTo-Json -Depth 14 | Set-Content -LiteralPath $summaryPath -Encoding UTF8
$allSamples | Export-Csv -LiteralPath (Join-Path $OutputDirectory 'samples.csv') -NoTypeInformation -Encoding UTF8
Write-Output "summary: $summaryPath"
