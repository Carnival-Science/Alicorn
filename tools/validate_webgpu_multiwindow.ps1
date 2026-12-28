param(
    [string]$Odin,
    [ValidateSet('d3d12', 'vulkan')]
    [string]$Backend = 'd3d12',
    [string]$OutputDirectory = 'out\webgpu-multiwindow'
)

# Builds the production WebGPU SDL3 host around the retained-workload fixture,
# opens its auxiliary window, and verifies both Hosted_Runtime instances step.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$AccessKit = Get-AlicornAccessKit
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null

$Executable = Join-Path $OutputDirectory 'workload_matrix.exe'
$BuildLog = Join-Path $OutputDirectory 'build.txt'
$LogPath = Join-Path $OutputDirectory "multiwindow-$Backend.txt"
$previousErrorAction = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $Odin build (Join-Path $RepoRoot 'benchmarks\workload_matrix') `
    "-collection:alicorn=$RepoRoot" -define:WGPU_SHARED=true -o:speed `
    "-out:$Executable" @($AccessKit.CompilerArguments) 2>&1 |
    Tee-Object -LiteralPath $BuildLog
$BuildExit = $LASTEXITCODE
$ErrorActionPreference = $previousErrorAction
if ($BuildExit -ne 0) { throw "Workload matrix build failed; see $BuildLog." }

$OdinRoot = Split-Path -Parent $Odin
Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll') `
    -Destination (Join-Path $OutputDirectory 'SDL3.dll') -Force
Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll') `
    -Destination (Join-Path $OutputDirectory 'wgpu_native.dll') -Force

# The auxiliary window closes 1.5 s after the first frame. Where the system asks for
# reduced motion nothing is drawn in between, so the hold must be longer than that.
$Arguments = @(
    '--smoke', '--workload=multiwindow', '--frames=1',
    '--smoke-hold-ms=3000', "--backend=$Backend", '--timings'
)
$StartInfo = New-Object System.Diagnostics.ProcessStartInfo
$StartInfo.FileName = $Executable
$StartInfo.Arguments = ($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
$StartInfo.UseShellExecute = $false
$StartInfo.CreateNoWindow = $true
$StartInfo.RedirectStandardOutput = $true
$StartInfo.RedirectStandardError = $true
$Process = New-Object System.Diagnostics.Process
$Process.StartInfo = $StartInfo
try {
    if (-not $Process.Start()) { throw 'The native multiwindow fixture did not start.' }
    $StdoutTask = $Process.StandardOutput.ReadToEndAsync()
    $StderrTask = $Process.StandardError.ReadToEndAsync()
    if (-not $Process.WaitForExit(45000)) {
        try { $Process.Kill() } catch {}
        throw "Native WebGPU multiwindow fixture timed out; see $LogPath."
    }
    $Process.WaitForExit()
    $Stdout = $StdoutTask.GetAwaiter().GetResult()
    $Stderr = $StderrTask.GetAwaiter().GetResult()
    $Log = ($Stdout.TrimEnd() + [Environment]::NewLine + $Stderr.TrimEnd()).TrimEnd() + [Environment]::NewLine
    [IO.File]::WriteAllText($LogPath, $Log, [Text.UTF8Encoding]::new($false))
    if ($Stdout) { Write-Output $Stdout.TrimEnd() }
    if ($Stderr) { Write-Output $Stderr.TrimEnd() }
    if ($Process.ExitCode -ne 0) {
        throw "Native WebGPU multiwindow fixture exited with $($Process.ExitCode); see $LogPath."
    }
}
finally {
    $Process.Dispose()
}

$ExpectedBackend = if ($Backend -eq 'd3d12') { 'D3D12' } else { 'Vulkan' }
if ($Log -notmatch "\[alicorn-webgpu\] adapter backend=$ExpectedBackend\b") {
    throw "The fixture did not report the requested $ExpectedBackend adapter; see $LogPath."
}
if ($Log -notmatch '\[alicorn-workload\] role=auxiliary scenario=multiwindow describe_calls=1 wake_deliveries=0 frames_planned=1') {
    throw "The auxiliary Hosted_Runtime did not describe exactly once; see $LogPath."
}
if ($Log -match 'secondary window setup failed|secondary_window.*open_failed|secondary window did not open') {
    throw "The secondary window reported a setup failure; see $LogPath."
}
if ($Log -match 'FAIL workload auxiliary window') {
    throw "The auxiliary window did not present; see $LogPath."
}
# Once at startup and once when the other window closes: its on_stop may have
# changed state this window shows (#317). More would mean the windows wake each other.
if ($Log -notmatch '\[alicorn-workload\] role=primary scenario=multiwindow describe_calls=2 wake_deliveries=1 frames_planned=1') {
    throw "The primary Hosted_Runtime did not complete its scheduled close wake; see $LogPath."
}
$PresentationMatch = [regex]::Match($Log, '\[alicorn-webgpu-workload\] frames_presented=(\d+)')
if (-not $PresentationMatch.Success -or [int]$PresentationMatch.Groups[1].Value -lt 2) {
    throw "The primary WebGPU surface did not present multiple frames; see $LogPath."
}

Write-Output "PASS backend=$ExpectedBackend primary_descriptions=2 auxiliary_descriptions=1 primary_frames=$($PresentationMatch.Groups[1].Value) log=$LogPath"
