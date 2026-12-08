# Windows run of benchmarks/gpu_frame (issue #168).
#
#   .\tools\bench_gpu_frame.ps1 [-Odin PATH] [-Repetitions 5] [-Frames 600]
#       [-Compare TREE] [-Driver direct3d12|vulkan] [-Parity]
#
# Each case runs in a fresh process; repetitions are interleaved across cases and
# builds. out\gpu_frame\raw.txt keeps every line, and summary.csv the median of
# each metric over the repetitions. -Compare also builds the renderer found in
# another checkout (with this checkout's fixture) and measures it alongside.
# -Parity compares rendered pixels between the builds and between D3D12 and
# Vulkan instead of timing.
param(
    [string]$Odin,
    [int]$Repetitions = 5,
    [int]$Frames = 600,
    [string]$Compare,
    [ValidateSet('direct3d12', 'vulkan')][string]$Driver = 'direct3d12',
    [string[]]$Scales = @('1', '1.25', '1.5', '2'),
    [string[]]$CompareScales = @('1', '2'),
    [switch]$Parity
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Odin = Resolve-AlicornOdin -Requested $Odin
$AccessKit = Get-AlicornAccessKit
Initialize-AlicornMsvcEnvironment
$Out = Join-Path $Root 'out\gpu_frame'
New-Item -ItemType Directory -Force -Path $Out | Out-Null
Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $Odin) 'vendor\sdl3\SDL3.dll') -Destination $Out -Force

function Build-Fixture([string]$Tree, [string]$Name) {
    $Executable = Join-Path $Out "$Name.exe"
    & $Odin build (Join-Path $Tree 'benchmarks\gpu_frame') "-collection:alicorn=$Tree" @($AccessKit.CompilerArguments) -o:speed "-out:$Executable" | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Building $Name failed." }
    return $Executable
}

$Builds = [ordered]@{ current = Build-Fixture $Root 'current' }
if ($Compare) {
    $Tree = (Resolve-Path -LiteralPath $Compare).Path
    New-Item -ItemType Directory -Force -Path (Join-Path $Tree 'benchmarks\gpu_frame') | Out-Null
    Copy-Item -Path (Join-Path $Root 'benchmarks\gpu_frame\*.odin') -Destination (Join-Path $Tree 'benchmarks\gpu_frame') -Force
    $Builds.compare = Build-Fixture $Tree 'compare'
}

$Cases = @('unchanged', 'typing', 'selection', 'scroll', 'tabs', 'resize', 'theme', 'dense', 'mixed', 'meters', 'tab_motion', 'damage_floor') |
    ForEach-Object { @{ name = $_; interaction = $_; extra = @() } }
foreach ($Count in 100, 1000, 3000) {
    foreach ($Kind in 'grid_one', 'grid_all') {
        $Cases += @{ name = "$Kind-$Count"; interaction = $Kind; extra = @("--primitives=$Count") }
    }
}

if ($Parity) {
    function Get-Pixels([string]$Executable, $Case, [string]$Scale, [string]$Backend) {
        $Path = Join-Path $Out 'readback.rgba'
        & $Executable "--interaction=$($Case.interaction)" "--scale=$Scale" "--driver=$Backend" '--frames=120' "--readback=$Path" @($Case.extra) | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "$($Case.name) at $Scale on $Backend failed." }
        return , [IO.File]::ReadAllBytes($Path)
    }
    function Measure-Difference([byte[]]$A, [byte[]]$B) {
        if ($A.Length -ne $B.Length) { throw 'Readbacks differ in size.' }
        $Pixels = 0; $Delta = 0
        if ([Convert]::ToBase64String($A) -ne [Convert]::ToBase64String($B)) {
            for ($i = 0; $i -lt $A.Length; $i += 4) {
                $Local = 0
                for ($k = 0; $k -lt 4; $k++) { $Local = [Math]::Max($Local, [Math]::Abs($A[$i + $k] - $B[$i + $k])) }
                if ($Local -gt 0) { $Pixels++; $Delta = [Math]::Max($Delta, $Local) }
            }
        }
        return @{ pixels = $Pixels; delta = $Delta }
    }
    $Rows = foreach ($Case in $Cases) {
        if ($Case.name -eq 'damage_floor') { continue }
        foreach ($Scale in $Scales) {
            $Reference = Get-Pixels $Builds.current $Case $Scale 'direct3d12'
            $Row = [ordered]@{ case = $Case.name; scale = $Scale }
            if ($Compare) {
                $Other = Measure-Difference $Reference (Get-Pixels $Builds.compare $Case $Scale 'direct3d12')
                $Row.compare_pixels = $Other.pixels; $Row.compare_max_delta = $Other.delta
            }
            $Vulkan = Measure-Difference $Reference (Get-Pixels $Builds.current $Case $Scale 'vulkan')
            $Row.vulkan_pixels = $Vulkan.pixels; $Row.vulkan_max_delta = $Vulkan.delta
            Write-Host ($Row.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" })
            [pscustomobject]$Row
        }
    }
    $Rows | Export-Csv -LiteralPath (Join-Path $Out 'parity.csv') -NoTypeInformation
    return
}

$Suffix = if ($Driver -eq 'direct3d12') { '' } else { "-$Driver" }
$Raw = Join-Path $Out "raw$Suffix.txt"
Set-Content -LiteralPath $Raw -Value $null
$Samples = @{}
for ($Repetition = 1; $Repetition -le $Repetitions; $Repetition++) {
    Write-Host "repetition $Repetition of $Repetitions"
    foreach ($Case in $Cases) {
        foreach ($Scale in $Scales) {
            foreach ($Build in $Builds.Keys) {
                if ($Build -eq 'compare' -and $CompareScales -notcontains $Scale) { continue }
                $Line = & $Builds[$Build] "--interaction=$($Case.interaction)" "--scale=$Scale" "--frames=$Frames" "--driver=$Driver" '--gpu-batch' @($Case.extra)
                if ($LASTEXITCODE -ne 0) { throw "$Build $($Case.name) at $Scale failed." }
                Add-Content -LiteralPath $Raw -Value "build $Build case $($Case.name) $Line"
                $Key = "$Build|$($Case.name)|$Scale"
                if (-not $Samples.ContainsKey($Key)) { $Samples[$Key] = New-Object System.Collections.ArrayList }
                $Fields = $Line.Trim() -split ' +'
                $Values = [ordered]@{ build = $Build; case = $Case.name }
                for ($i = 1; $i + 1 -lt $Fields.Length; $i += 2) { $Values[$Fields[$i]] = $Fields[$i + 1] }
                [void]$Samples[$Key].Add($Values)
            }
        }
    }
}

$Summary = foreach ($Key in ($Samples.Keys | Sort-Object)) {
    $Runs = $Samples[$Key]
    $Row = [ordered]@{}
    foreach ($Name in $Runs[0].Keys) {
        $Number = 0.0
        if ([double]::TryParse($Runs[0][$Name], [ref]$Number)) {
            $Sorted = @($Runs | ForEach-Object { [double]$_[$Name] } | Sort-Object)
            $Row[$Name] = $Sorted[[int][Math]::Floor(($Sorted.Count - 1) / 2)]
        } else {
            $Row[$Name] = $Runs[0][$Name]
        }
    }
    [pscustomobject]$Row
}
$Summary | Export-Csv -LiteralPath (Join-Path $Out "summary$Suffix.csv") -NoTypeInformation
Write-Host "Wrote $Raw and $(Join-Path $Out "summary$Suffix.csv")"
