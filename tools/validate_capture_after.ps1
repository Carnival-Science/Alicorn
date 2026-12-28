# Checks --capture-after on real windows, on the SDL_GPU and WebGPU hosts. No
# input is sent, so an idle window captures only if the host wakes for the
# deadline itself. Needs a Direct3D 12 driver.
#
# Do not add --idle-validation-seconds or --smoke here: both wake the host, which
# would hide a capture deadline that the host forgets to wait for.
param(
    [string]$Odin,
    [ValidateSet('sdl_gpu', 'webgpu')]
    [string[]]$Hosts = @('sdl_gpu', 'webgpu'),
    [int]$CaptureAfter = 3,
    [string]$OutputDirectory = 'out\capture-after'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$AccessKit = Get-AlicornAccessKit
$OdinRoot = Split-Path -Parent $Odin
$Output = Join-Path $RepoRoot $OutputDirectory
New-Item -ItemType Directory -Force -Path $Output | Out-Null
Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll') -Destination (Join-Path $Output 'SDL3.dll') -Force

function Build-Fixture {
    param([string]$HostName)
    $Fixture = if ($HostName -eq 'webgpu') { 'capture_after_webgpu' } else { 'capture_after' }
    $Executable = Join-Path $Output "$Fixture.exe"
    $Arguments = @('build', (Join-Path $RepoRoot "tests\fixtures\$Fixture"),
        "-collection:alicorn=$RepoRoot", "-out:$Executable") + @($AccessKit.CompilerArguments)
    if ($HostName -eq 'webgpu') {
        $Arguments += '-define:WGPU_SHARED=true'
        Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll') `
            -Destination (Join-Path $Output 'wgpu_native.dll') -Force
    } else {
        # The default ui.run host is WebGPU; the reference comparison host is
        # selected explicitly through the SDL_GPU development override.
        $Arguments += '-define:ALICORN_RENDERER=sdl_gpu'
    }
    & $Odin @Arguments | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Fixture build failed: $Fixture" }
    return $Executable
}

function Get-Bundles {
    param([string]$Directory)
    # The host's event log has a directory of its own beside the bundles.
    if (-not (Test-Path -LiteralPath $Directory)) { return @() }
    return @(Get-ChildItem -LiteralPath $Directory -Directory |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'diagnostics.json') })
}

# Runs one window: waits, checks its bundles without touching it, closes it the
# way a user would and checks the exit. Returns a line describing what happened
# and throws when the run is wrong.
function Invoke-Case {
    param(
        [string]$HostName,
        [string]$Executable,
        [string]$Name,
        [int]$Seconds,
        [int]$ExpectedBundles,
        [string[]]$Extra = @()
    )
    $Directory = Join-Path $Output "$HostName-$Name"
    if (Test-Path -LiteralPath $Directory) { Remove-Item -LiteralPath $Directory -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $Directory | Out-Null

    $Info = New-Object System.Diagnostics.ProcessStartInfo
    $Info.FileName = $Executable
    $Info.Arguments = (@("--capture-after=$Seconds", "`"--capture-dir=$Directory`"") + $Extra) -join ' '
    $Info.WorkingDirectory = $Output
    $Info.UseShellExecute = $false
    $Info.CreateNoWindow = $true
    $Info.RedirectStandardOutput = $true
    $Info.RedirectStandardError = $true
    $Process = [System.Diagnostics.Process]::Start($Info)
    $Stdout = $Process.StandardOutput.ReadToEndAsync()
    $Stderr = $Process.StandardError.ReadToEndAsync()
    try {
        $Started = $Process.StartTime
        $Elapsed = $null
        $IdleCpuMs = $null
        # Watch past the deadline, both for the first bundle and for a second one.
        $WatchSeconds = if ($ExpectedBundles -gt 0) { $CaptureAfter + 8 } else { $CaptureAfter }
        while (((Get-Date) - $Started).TotalSeconds -lt $WatchSeconds) {
            if ($Process.HasExited) { throw "$HostName $Name`: the program exited on its own with $($Process.ExitCode)." }
            if ($null -eq $Elapsed) {
                # The host starts its event log shortly before the capture
                # clock, which leaves driver start-up out of the figure.
                $Bundles = Get-Bundles $Directory
                $EventLog = @(Get-ChildItem -LiteralPath $Directory -Directory -Filter 'events-*')
                if ($Bundles.Count -gt 0 -and $EventLog.Count -gt 0) {
                    $Elapsed = ($Bundles[0].CreationTime - $EventLog[0].CreationTime).TotalSeconds
                }
            }
            Start-Sleep -Milliseconds 50
        }
        $Count = (Get-Bundles $Directory).Count
        if ($Count -ne $ExpectedBundles) {
            throw "$HostName $Name`: expected $ExpectedBundles capture bundle(s) after $WatchSeconds s without input, found $Count."
        }
        if ($ExpectedBundles -gt 0) {
            if ($null -eq $Elapsed -or $Elapsed -lt ($Seconds - 0.25) -or $Elapsed -gt ($Seconds + 2.5)) {
                throw ("$HostName $Name`: captured {0:N2} s after start, expected about $Seconds s." -f $Elapsed)
            }
            # An idle host that polls or keeps drawing after the capture shows up
            # as CPU time over a quiet two seconds.
            if ($Extra.Count -eq 0) {
                $Process.Refresh()
                $Before = $Process.TotalProcessorTime.TotalMilliseconds
                Start-Sleep -Seconds 2
                $Process.Refresh()
                $IdleCpuMs = $Process.TotalProcessorTime.TotalMilliseconds - $Before
                if ($IdleCpuMs -gt 500) {
                    throw ("$HostName $Name`: used {0:N0} ms of CPU in 2 idle seconds." -f $IdleCpuMs)
                }
            }
        }

        $Process.Refresh()
        if (-not $Process.CloseMainWindow()) { throw "$HostName $Name`: no window to close." }
        if (-not $Process.WaitForExit(15000)) { throw "$HostName $Name`: did not exit within 15 s of closing its window." }
        $Process.WaitForExit()
        if ($Process.ExitCode -ne 0) { throw "$HostName $Name`: exited with $($Process.ExitCode)." }
        if ((Get-Bundles $Directory).Count -ne $ExpectedBundles) { throw "$HostName $Name`: closing the window wrote another bundle." }
    }
    finally {
        if (-not $Process.HasExited) { $Process.Kill(); $Process.WaitForExit() }
        Set-Content -LiteralPath (Join-Path $Directory 'stdout.log') -Value $Stdout.GetAwaiter().GetResult() -Encoding utf8
        Set-Content -LiteralPath (Join-Path $Directory 'stderr.log') -Value $Stderr.GetAwaiter().GetResult() -Encoding utf8
        $Process.Dispose()
    }

    $Summary = "PASS host=$HostName case=$Name bundles=$ExpectedBundles"
    if ($null -ne $Elapsed) { $Summary += ' captured_after_s={0:N2}' -f $Elapsed }
    if ($null -ne $IdleCpuMs) { $Summary += ' idle_cpu_ms_over_2s={0:N0}' -f $IdleCpuMs }
    return $Summary
}

$Failures = @()
foreach ($HostName in $Hosts) {
    $Executable = Build-Fixture $HostName
    $Cases = @(
        @{ Name = 'idle'; Seconds = $CaptureAfter; ExpectedBundles = 1 },
        @{ Name = 'active'; Seconds = $CaptureAfter; ExpectedBundles = 1; Extra = @('--active') },
        @{ Name = 'closed-before-deadline'; Seconds = 600; ExpectedBundles = 0 }
    )
    foreach ($Case in $Cases) {
        try { Write-Output (Invoke-Case -HostName $HostName -Executable $Executable @Case) }
        catch {
            Write-Output "FAIL $($_.Exception.Message)"
            $Failures += $_.Exception.Message
        }
    }
}
if ($Failures.Count -gt 0) { throw "$($Failures.Count) --capture-after case(s) failed." }
