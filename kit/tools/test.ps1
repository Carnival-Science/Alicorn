param([string]$Odin)

$ErrorActionPreference = 'Stop'
$KitRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $KitRoot '..')).Path
. (Join-Path $RepoRoot 'tools\app_tools.ps1')
$Odin = Resolve-AlicornOdin -Requested $Odin
$AccessKit = Get-AlicornAccessKit
$PythonCommand = $null
$PythonArguments = @()
foreach ($Candidate in @(
    @{ Name = 'python3'; Arguments = @() },
    @{ Name = 'python'; Arguments = @() },
    @{ Name = 'py'; Arguments = @('-3') }
)) {
    $Command = Get-Command -Name $Candidate.Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $Command) { continue }
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($Candidate.Arguments.Count -gt 0) {
            & $Command.Source @($Candidate.Arguments) '--version' *> $null
        } else {
            & $Command.Source '--version' *> $null
        }
        $pythonExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }
    if ($pythonExit -eq 0) {
        $PythonCommand = $Command
        $PythonArguments = @($Candidate.Arguments)
        break
    }
}
if (-not $PythonCommand) { throw 'Python 3 was not found. Install Python or add it to PATH.' }
& $PythonCommand.Source @PythonArguments (Join-Path $KitRoot 'tools\validate_registry.py') --root $RepoRoot
if ($LASTEXITCODE -ne 0) { throw 'Kit registry and dependency-layer validation failed.' }
$OutputRoot = Join-Path $RepoRoot 'out\kit'
New-Item -ItemType Directory -Force -Path $OutputRoot | Out-Null

# Native-linked test executables load SDL3 from their output directory.
$OdinRoot = (& $Odin root).Trim()
$SDL3 = Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll'
if (-not (Test-Path -LiteralPath $SDL3 -PathType Leaf) -or (Get-Item -LiteralPath $SDL3).Length -lt 100000) {
    throw "A valid SDL3.dll was not found under '$OdinRoot\vendor\sdl3'."
}
Copy-Item -LiteralPath $SDL3 -Destination $OutputRoot -Force
# Native-linked tests and examples in the default WebGPU build stage the shared
# wgpu-native runtime beside their executables.
Stage-AlicornWgpuRuntime -Odin $Odin -Executable (Join-Path $OutputRoot 'kit_placeholder.exe')

$Packages = @(
    'palette_model', 'tree_model', 'theme_contract', 'selection',
    'radio_group', 'progress', 'segmented', 'examples/selection_styles',
    'notices', 'sidebar', 'table', 'examples/table', 'data_grid',
    'examples/data_grid', 'scroll_area', 'menu', 'dialog',
    'command_palette', 'tree_view', 'palette_parts', 'icon_picker',
    'number_field', 'xy_pad'
)

Push-Location $RepoRoot
try {
    foreach ($Package in $Packages) {
        $Name = $Package.Replace('/', '_')
        Write-Host "Testing Kit package $Package"
        $Arguments = @(
            'test', "kit/$Package", '-define:ODIN_TEST_THREADS=1', '-define:WGPU_SHARED=true',
            "-collection:alicorn=$RepoRoot",
            "-out:$(Join-Path $OutputRoot "${Name}_tests.exe")"
        ) + @($AccessKit.CompilerArguments)
        & $Odin @Arguments
        if ($LASTEXITCODE -ne 0) { throw "Kit tests failed: $Package" }
    }

    $ExamplesRoot = Join-Path $KitRoot 'examples'
    foreach ($Example in Get-ChildItem -LiteralPath $ExamplesRoot -Directory | Sort-Object Name) {
        if (-not (Test-Path -LiteralPath (Join-Path $Example.FullName 'main.odin') -PathType Leaf)) { continue }
        Write-Host "Building Kit example $($Example.Name)"
        $Arguments = @(
            'build', "kit/examples/$($Example.Name)", '-define:WGPU_SHARED=true',
            "-collection:alicorn=$RepoRoot",
            "-out:$(Join-Path $OutputRoot "$($Example.Name)_example.exe")"
        ) + @($AccessKit.CompilerArguments)
        & $Odin @Arguments
        if ($LASTEXITCODE -ne 0) { throw "Kit example failed to compile: $($Example.Name)" }
    }
}
finally {
    Pop-Location
}
