# Draws synthetic screens, a minimal app and the Control Gallery to PNG and JSON
# without a window, and leaves them in out\captures. Needs a Direct3D 12 or
# Vulkan driver. The gallery needs AliKit; run tools\bootstrap_alikit.ps1 once.
#
# It also checks that no window appears while capturing. To show that the check
# can see a window, it opens the minimal app once and closes it again.
param([string]$Odin, [string]$AliKitRoot)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AlicornWindows {
    delegate bool EnumProc(IntPtr window, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc callback, IntPtr data);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    public static int Visible(uint wanted) {
        int count = 0;
        EnumWindows(delegate(IntPtr window, IntPtr data) {
            uint process;
            GetWindowThreadProcessId(window, out process);
            if (process == wanted && IsWindowVisible(window)) count++;
            return true;
        }, IntPtr.Zero);
        return count;
    }
}
'@

# Runs a program to completion, watching for windows of its own, and returns its
# exit code, its stderr and whether a window was ever visible.
function Invoke-Watched {
    param([string]$Executable, [string[]]$Arguments, [string]$ErrorFile)
    $Info = New-Object System.Diagnostics.ProcessStartInfo
    $Info.FileName = $Executable
    $Info.Arguments = ($Arguments | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' }) -join ' '
    $Info.WorkingDirectory = $RepoRoot
    $Info.UseShellExecute = $false
    $Info.RedirectStandardError = $true
    $Process = [System.Diagnostics.Process]::Start($Info)
    $Errors = $Process.StandardError.ReadToEndAsync()
    $Shown = $false
    while (-not $Process.HasExited) {
        if ([AlicornWindows]::Visible([uint32]$Process.Id) -gt 0) { $Shown = $true }
        Start-Sleep -Milliseconds 5
    }
    $Text = $Errors.GetAwaiter().GetResult()
    if ($ErrorFile) { Set-Content -LiteralPath $ErrorFile -Value $Text -Encoding utf8 }
    return @{ ExitCode = $Process.ExitCode; Errors = $Text; Shown = $Shown }
}

function Assert-SameFile {
    param([string]$First, [string]$Second)
    if ((Get-FileHash -LiteralPath $First).Hash -ne (Get-FileHash -LiteralPath $Second).Hash) {
        throw "A repeated capture differs: $First and $Second"
    }
}

Push-Location $RepoRoot
try {
    $AccessKit = Get-AlicornAccessKit
    New-Item -ItemType Directory -Force out, out\captures | Out-Null
    $SDL3 = Join-Path (Split-Path -Parent $Odin) 'vendor\sdl3\SDL3.dll'
    if (-not (Test-Path -LiteralPath $SDL3 -PathType Leaf)) { throw "SDL3.dll not found at '$SDL3'." }
    Copy-Item -LiteralPath $SDL3 -Destination out\SDL3.dll -Force

    & $Odin test testui\capture "-collection:alicorn=$RepoRoot" -define:CAPTURE_TEST_DIR=out/captures -out:out\alicorn_capture_tests.exe @($AccessKit.CompilerArguments)
    if ($LASTEXITCODE -ne 0) { throw 'The capture tests failed.' }
    # The WebGPU renderer must draw the same frame, so that applications moving
    # to it can still be inspected without a window.
    & $Odin test testui\capture\webgpu "-collection:alicorn=$RepoRoot" -define:CAPTURE_TEST_DIR=out/captures -out:out\alicorn_capture_webgpu_tests.exe @($AccessKit.CompilerArguments)
    if ($LASTEXITCODE -ne 0) { throw 'The WebGPU capture test failed.' }

    & $Odin build tests\fixtures\capture_app "-collection:alicorn=$RepoRoot" -define:ALICORN_CAPTURE=true -out:out\alicorn_capture_app.exe @($AccessKit.CompilerArguments)
    if ($LASTEXITCODE -ne 0) { throw 'The capture app did not build.' }
    $App = Join-Path $RepoRoot 'out\alicorn_capture_app.exe'

    foreach ($Name in 'app', 'again\app') {
        $Run = Invoke-Watched -Executable $App -Arguments '--capture', "out/captures/$($Name.Replace('\','/'))", '--click', 'Count: 0', '--press', 'Tab'
        if ($Run.ExitCode -ne 0) { throw "The capture app failed: $($Run.Errors)" }
        if ($Run.Shown) { throw 'A window appeared while capturing.' }
    }
    Assert-SameFile out\captures\app.png out\captures\again\app.png
    Assert-SameFile out\captures\app.json out\captures\again\app.json

    # The window check must be able to fail: the same program without --capture
    # opens a window.
    $Window = Start-Process -FilePath $App -PassThru -WorkingDirectory $RepoRoot
    try {
        $Deadline = (Get-Date).AddSeconds(30)
        while ([AlicornWindows]::Visible([uint32]$Window.Id) -eq 0) {
            if ($Window.HasExited -or (Get-Date) -gt $Deadline) { throw 'The window check saw no window from a windowed run, so it proves nothing.' }
            Start-Sleep -Milliseconds 20
        }
    } finally {
        if (-not $Window.HasExited) { $Window.Kill(); $Window.WaitForExit() }
    }

    foreach ($Name in 'gallery-dialog', 'again/gallery-dialog') {
        & (Join-Path $PSScriptRoot 'run_example.ps1') -Example 08_control_gallery -Odin $Odin -AliKitRoot $AliKitRoot `
            -AppArgs '--capture', "out/captures/$Name", '--size', '900x640', '--scale', '2', '--click', 'Overlays', '--click', 'Open confirmation dialog', '--press', 'Tab'
        if ($LASTEXITCODE -ne 0) { throw 'The Control Gallery capture failed.' }
    }
    Assert-SameFile out\captures\gallery-dialog.png out\captures\again\gallery-dialog.png
    Assert-SameFile out\captures\gallery-dialog.json out\captures\again\gallery-dialog.json

    $Missing = Invoke-Watched -Executable $App -Arguments '--capture', 'out/captures/missing', '--click', 'Nowhere' -ErrorFile out\captures\missing.txt
    if ($Missing.ExitCode -eq 0) { throw 'A missing target must fail the capture.' }
    if (-not $Missing.Errors.Contains('cannot click "Nowhere": nothing matches')) { throw "Unexpected message for a missing target: $($Missing.Errors)" }

    # SDL takes its hints from the environment, so naming a driver that does not
    # exist stands in for a machine without one.
    $Previous = $env:SDL_GPU_DRIVER
    $env:SDL_GPU_DRIVER = 'none'
    try {
        $NoDriver = Invoke-Watched -Executable $App -Arguments '--capture', 'out/captures/no-gpu' -ErrorFile out\captures\no-gpu.txt
    } finally {
        $env:SDL_GPU_DRIVER = $Previous
    }
    if ($NoDriver.ExitCode -eq 0) { throw 'A capture without a graphics driver must fail.' }
    if (-not $NoDriver.Errors.Contains('nothing can be drawn')) { throw "Unexpected message without a graphics driver: $($NoDriver.Errors)" }

    'Captures are in out\captures.'
} finally { Pop-Location }
