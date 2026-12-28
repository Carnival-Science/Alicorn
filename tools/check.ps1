param(
    [Parameter(Position=0)][string]$Target,
    [string]$Odin,
    [string]$AliKitRoot,
    [switch]$File,
    [switch]$WebGPU,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [string[]]$OdinArgs = @()
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
if (-not [string]::IsNullOrWhiteSpace($Target)) {
    $TargetedParameters = @{
        Target = $Target
        Odin = $Odin
        AliKitRoot = $AliKitRoot
        File = $File
        WebGPU = $WebGPU
        Renderer = $Renderer
        OdinArgs = @($OdinArgs)
    }
    & (Join-Path $PSScriptRoot 'check_package.ps1') @TargetedParameters
    exit $LASTEXITCODE
}
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot 'tests\main.odin') -PathType Leaf)) {
    throw 'The full repository checks require the full Alicorn checkout. Pass a package target to check it.'
}
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
New-Item -ItemType Directory -Force -Path (Join-Path $RepoRoot 'out') | Out-Null

# Odin's current CLI has no separate formatter command. `git diff --check` is
# the non-mutating style gate; the package builds below are the syntax/type gate.
& git diff --check
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $Odin build benchmarks -out:out\alicorn_benchmarks.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& "$PSScriptRoot\build_examples.ps1" -Odin $Odin -AliKitRoot $AliKitRoot
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$FixtureOutput = Join-Path $RepoRoot 'out\fixtures'
New-Item -ItemType Directory -Force -Path $FixtureOutput | Out-Null
$AccessKit = Get-AlicornAccessKit
$FixturePackages = @(
    Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'tests\fixtures') -Directory
    Get-Item -LiteralPath (Join-Path $RepoRoot 'tools\runa_text')
)
foreach ($Fixture in $FixturePackages) {
    $Main = Join-Path $Fixture.FullName 'main.odin'
    if (-not (Test-Path -LiteralPath $Main -PathType Leaf)) { continue }
    $Output = Join-Path $FixtureOutput ($Fixture.Name + '.exe')
    # The default native renderer is WebGPU. AccessKit's Rust static library and
    # Odin's static wgpu-native both define rust_eh_personality, so use the
    # shared WGPU library for every fixture that links the default ui.run path.
    $FixtureArguments = @('-define:WGPU_SHARED=true')
    & $Odin build $Fixture.FullName "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) @FixtureArguments "-out:$Output"
    if ($LASTEXITCODE -ne 0) { throw "Fixture build failed: $($Fixture.Name)" }
}

# Reuse the canonical test path; it stages SDL3 before running native tests.
& "$PSScriptRoot\test.ps1" -Odin $Odin
exit $LASTEXITCODE
