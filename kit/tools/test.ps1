param([string]$Odin)

$ErrorActionPreference = 'Stop'
$KitRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $KitRoot '..')).Path
. (Join-Path $RepoRoot 'tools\common.ps1')
$Odin = Resolve-AlicornOdin -Requested $Odin
$AccessKit = Get-AlicornAccessKit
$PythonCommand = Get-Command -Name python3 -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$PythonArguments = @()
if (-not $PythonCommand) {
    $PythonCommand = Get-Command -Name python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
}
if (-not $PythonCommand) {
    $PythonCommand = Get-Command -Name py -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $PythonArguments = @('-3')
}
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

$Packages = @(
    'palette_model', 'tree_model', 'theme_contract', 'selection',
    'radio_group', 'progress', 'segmented', 'examples/selection_styles',
    'notices', 'sidebar', 'table', 'examples/table', 'data_grid',
    'examples/data_grid', 'scroll_area', 'menu', 'dialog',
    'command_palette', 'tree_view', 'palette_parts', 'icon_picker'
)

Push-Location $RepoRoot
try {
    foreach ($Package in $Packages) {
        $Name = $Package.Replace('/', '_')
        Write-Host "Testing Kit package $Package"
        $Arguments = @(
            'test', "kit/$Package", '-define:ODIN_TEST_THREADS=1',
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
            'build', "kit/examples/$($Example.Name)",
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
