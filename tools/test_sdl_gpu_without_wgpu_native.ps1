param(
    [string]$Odin,
    [switch]$BuildOnly
)

# Prove that the explicit SDL_GPU override builds (and can smoke) without the
# shared wgpu-native runtime or its import library. The default ui.run path is
# now WebGPU; -define:ALICORN_RENDERER=sdl_gpu selects the reference SDL_GPU
# host and must not link the shared wgpu library. It also selects the SDL_GPU
# offscreen capture path so an SDL_GPU capture build links no WebGPU compositor.
# Odin's static vendor:wgpu
# package files remain present (wgpu-native is now a standard dependency), so
# the check hides only the shared runtime/import library, runs a negative
# control against a default WebGPU consumer, builds explicit SDL_GPU consumers,
# and restores the files in finally.

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$OdinRoot = Split-Path -Parent $Odin
$WgpuLibraryDirectory = Join-Path $OdinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib'
$OutputRoot = Join-Path $RepoRoot 'out\without-wgpu'
$SharedWgpuFiles = @('wgpu_native.dll', 'wgpu_native.dll.lib')

if (-not (Test-Path -LiteralPath (Join-Path $OdinRoot 'vendor\wgpu\wgpu.odin') -PathType Leaf)) {
    throw "Odin vendor:wgpu package was not found under '$OdinRoot'."
}
foreach ($Name in $SharedWgpuFiles) {
    $Real = Join-Path $WgpuLibraryDirectory $Name
    $Hidden = Join-Path $WgpuLibraryDirectory ($Name + '.alicorn-disabled')
    if (Test-Path -LiteralPath $Hidden) {
        if (Test-Path -LiteralPath $Real) {
            throw "Both '$Real' and '$Hidden' exist; refusing to guess which is the real library."
        }
        Move-Item -LiteralPath $Hidden -Destination $Real
        Write-Host "Restored a shared wgpu-native file left hidden by an earlier interrupted run: $Name"
    }
}

$AccessKit = Get-AlicornAccessKit
$CheckArguments = @($AccessKit.CompilerArguments | Where-Object { $_ -notlike '-extra-linker-flags*' })
$BuildArguments = @($AccessKit.CompilerArguments)

New-Item -ItemType Directory -Force -Path $OutputRoot | Out-Null

# Odin writes compiler warnings to stderr, which Windows PowerShell 5.1 turns
# into a terminating error under ErrorActionPreference=Stop. Run native tools
# under Continue and decide success from their exit code instead.
function Invoke-OdinChecked {
    param(
        [Parameter(Mandatory)][string]$Description,
        [Parameter(Mandatory)][string[]]$Arguments
    )
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $Odin @Arguments
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }
    if ($code -ne 0) { throw "$Description failed (exit $code)." }
}

$HiddenFiles = @()
Push-Location $RepoRoot
try {
    foreach ($Name in $SharedWgpuFiles) {
        $Real = Join-Path $WgpuLibraryDirectory $Name
        if (Test-Path -LiteralPath $Real) {
            $Hidden = Join-Path $WgpuLibraryDirectory ($Name + '.alicorn-disabled')
            Move-Item -LiteralPath $Real -Destination $Hidden
            $HiddenFiles += [pscustomobject]@{ Real = $Real; Hidden = $Hidden }
            Write-Host "Temporarily hid shared wgpu-native file: $Real"
        }
    }

    # Negative control: a default WebGPU consumer must fail here. Otherwise the
    # proof would not demonstrate that the shared wgpu-native library was
    # actually unavailable. Odin writes the compile error to stderr, which
    # Windows PowerShell 5.1 turns into a terminating error under
    # ErrorActionPreference=Stop.
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $control = & $Odin check examples\16_native_webgpu_ui "-collection:alicorn=$RepoRoot" '-define:WGPU_SHARED=true' @CheckArguments 2>&1 | Out-String
        $controlExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }
    if ($controlExit -eq 0) {
        throw 'Negative control failed: a default WebGPU consumer compiled without the shared wgpu-native library.'
    }
    if ($control -notmatch 'WGPU Native library|wgpu_native') {
        throw "Negative control failed for an unexpected reason:`n$control"
    }
    Write-Host 'Negative control passed: the WebGPU consumer cannot find wgpu-native.'

    $HelloOutput = Join-Path $OutputRoot '01_hello.exe'
    Write-Host 'Building the explicit SDL_GPU ui.run starter without wgpu-native'
    $HelloArguments = @(
        'build', 'examples\01_hello', "-collection:alicorn=$RepoRoot", "-out:$HelloOutput", '-define:ALICORN_RENDERER=sdl_gpu'
    ) + $BuildArguments
    Invoke-OdinChecked 'examples/01_hello SDL_GPU build without wgpu-native' $HelloArguments
    Write-Host "Built $HelloOutput"

    $SmokeOutput = Join-Path $OutputRoot '03_async_list.exe'
    Write-Host 'Building the explicit SDL_GPU async-list example without wgpu-native'
    $SmokeArguments = @(
        'build', 'examples\03_async_list', "-collection:alicorn=$RepoRoot", "-out:$SmokeOutput", '-define:ALICORN_RENDERER=sdl_gpu'
    ) + $BuildArguments
    Invoke-OdinChecked 'examples/03_async_list SDL_GPU build without wgpu-native' $SmokeArguments

    # Capture follows the build's renderer at compile time: an SDL_GPU override
    # build must not link the WebGPU capture compositor or static wgpu-native.
    $CaptureOutput = Join-Path $OutputRoot 'capture_app.exe'
    Write-Host 'Building the SDL_GPU capture app without wgpu-native'
    $CaptureArguments = @(
        'build', 'tests\fixtures\capture_app', "-collection:alicorn=$RepoRoot", "-out:$CaptureOutput",
        '-define:ALICORN_RENDERER=sdl_gpu', '-define:ALICORN_CAPTURE=true'
    ) + $BuildArguments
    Invoke-OdinChecked 'capture_app SDL_GPU build without wgpu-native' $CaptureArguments

    $SDL3 = Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll'
    if (-not (Test-Path -LiteralPath $SDL3 -PathType Leaf)) {
        throw "SDL3.dll not found at '$SDL3'. Use an Odin distribution that includes vendor/sdl3."
    }
    Copy-Item -LiteralPath $SDL3 -Destination (Join-Path $OutputRoot 'SDL3.dll') -Force

    if (-not $BuildOnly) {
        Write-Host 'Running the SDL_GPU async-list --smoke lifecycle without wgpu-native'
        $previousErrorAction = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            & $SmokeOutput '--smoke'
            $smokeExit = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $previousErrorAction
        }
        if ($smokeExit -ne 0) { throw "examples/03_async_list --smoke failed without wgpu-native (exit $smokeExit)." }

        Write-Host 'Running the SDL_GPU capture app without wgpu-native'
        $CapturePath = Join-Path $OutputRoot 'capture-sdl-gpu'
        $previousErrorAction = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            & $CaptureOutput '--capture' $CapturePath '--click' 'Count: 0'
            $captureExit = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $previousErrorAction
        }
        if ($captureExit -ne 0) { throw "capture_app SDL_GPU capture failed without wgpu-native (exit $captureExit)." }
        $CaptureTree = Get-Content -LiteralPath ($CapturePath + '.json') -Raw
        if ($CaptureTree -notmatch '"renderer": "SDL_GPU ') {
            throw "capture_app SDL_GPU capture did not draw with SDL_GPU: $CaptureTree"
        }
    }

    Write-Host 'PASS: explicit SDL_GPU consumers and capture build and smoke without wgpu-native; default WebGPU consumers still require it.'
} finally {
    Pop-Location
    foreach ($Hidden in $HiddenFiles) {
        if (Test-Path -LiteralPath $Hidden.Hidden) {
            Move-Item -LiteralPath $Hidden.Hidden -Destination $Hidden.Real
            Write-Host "Restored shared wgpu-native file: $($Hidden.Real)"
        }
    }
}
