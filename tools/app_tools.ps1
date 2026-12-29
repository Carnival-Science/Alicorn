. "$PSScriptRoot\common.ps1"

function Resolve-AlicornAppTarget {
    param(
        [Parameter(Mandatory)][string]$Target,
        [switch]$File,
        [string]$Output,
        [Parameter(Mandatory)][string]$AlicornRoot
    )

    $Path = [IO.Path]::GetFullPath($Target)
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        if ([IO.Path]::GetExtension($Path) -ine '.odin') { throw "Expected an Odin source file: '$Target'." }
        $Source = (Resolve-Path -LiteralPath $Path).Path
        $PackageRoot = Split-Path -Parent $Source
        if ($File) {
            $OdinTarget = @($Source, '-file')
            $Name = [IO.Path]::GetFileNameWithoutExtension($Source)
        } else {
            $OdinTarget = @($PackageRoot)
            $Name = Split-Path -Leaf $PackageRoot
        }
    } elseif (Test-Path -LiteralPath $Path -PathType Container) {
        if ($File) { throw '-File requires an Odin source file target.' }
        $PackageRoot = (Resolve-Path -LiteralPath $Path).Path
        $Source = $null
        $OdinTarget = @($PackageRoot)
        $Name = Split-Path -Leaf $PackageRoot
    } else {
        throw "Package or Odin source file not found: '$Target'."
    }

    if (-not [string]::IsNullOrWhiteSpace($Output)) {
        $Executable = [IO.Path]::GetFullPath($Output)
    } else {
        $Root = [IO.Path]::GetFullPath($AlicornRoot).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
        $Prefix = $Root + [IO.Path]::DirectorySeparatorChar
        if ($PackageRoot.StartsWith($Prefix, [StringComparison]::OrdinalIgnoreCase)) {
            $Relative = $PackageRoot.Substring($Prefix.Length)
            $Executable = Join-Path $Root (Join-Path 'out\apps' (Join-Path $Relative $Name))
        } else {
            $Executable = Join-Path $PackageRoot (Join-Path 'build' $Name)
        }
    }
    if ([IO.Path]::GetExtension($Executable) -ine '.exe') { $Executable += '.exe' }
    $TestExecutable = Join-Path (Split-Path -Parent $Executable) (([IO.Path]::GetFileNameWithoutExtension($Executable)) + '-tests.exe')
    return [pscustomobject]@{
        PackageRoot = $PackageRoot
        Source = $Source
        Name = $Name
        OdinTarget = $OdinTarget
        Executable = $Executable
        TestExecutable = $TestExecutable
    }
}

function Get-AlicornAppCollections {
    param(
        [Parameter(Mandatory)][string]$PackageRoot,
        [Parameter(Mandatory)][string]$AlicornRoot,
        [string]$AliKitRoot
    )
    $Collections = @("-collection:alicorn=$AlicornRoot")
    $Gallery = [IO.Path]::GetFullPath((Join-Path $AlicornRoot 'examples\08_control_gallery'))
    if (-not [string]::IsNullOrWhiteSpace($AliKitRoot) -or
        $env:ALIKIT_ROOT -or
        [string]::Equals($PackageRoot, $Gallery, [StringComparison]::OrdinalIgnoreCase)) {
        $AliKit = Resolve-AliKitRoot -Requested $AliKitRoot -RepoRoot $AlicornRoot
        $Collections += "-collection:alikit=$AliKit"
    }
    return ,$Collections
}

# A package manager's shim is not beside Odin's libraries, so ask the compiler.
function Get-AlicornOdinRoot {
    param([Parameter(Mandatory)][string]$Odin)
    $Root = (& $Odin root | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($Root)) { throw "Could not resolve the Odin root from '$Odin'." }
    return [IO.Path]::GetFullPath($Root).TrimEnd('\', '/')
}

function Assert-AlicornSdlRuntime {
    param(
        [Parameter(Mandatory)][string]$Odin
    )
    $OdinRoot = Get-AlicornOdinRoot -Odin $Odin
    $SDL3 = Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll'
    if (-not (Test-Path -LiteralPath $SDL3 -PathType Leaf)) {
        throw "SDL3.dll not found at '$SDL3'. Use an Odin distribution that includes vendor/sdl3."
    }
    if ((Get-Item -LiteralPath $SDL3).Length -lt 100000) {
        throw "SDL3.dll at '$SDL3' appears to be a Git LFS pointer. Run 'git lfs pull' in the Odin checkout."
    }
    return $SDL3
}

function Stage-AlicornSdlRuntime {
    param(
        [Parameter(Mandatory)][string]$Odin,
        [Parameter(Mandatory)][string]$Executable
    )
    $SDL3 = Assert-AlicornSdlRuntime -Odin $Odin
    $ExecutableDirectory = Split-Path -Parent $Executable
    New-Item -ItemType Directory -Force -Path $ExecutableDirectory | Out-Null
    Copy-Item -LiteralPath $SDL3 -Destination (Join-Path $ExecutableDirectory 'SDL3.dll') -Force
}

function Test-AlicornWgpuShared {
    param(
        [string[]]$Arguments = @(),
        [switch]$WebGPU
    )
    $Definitions = @($Arguments | Where-Object { $_ -match '(?i)^-define:WGPU_SHARED=(true|false)$' })
    if ($Definitions.Count -gt 0) { return $Definitions[-1] -match '(?i)=true$' }
    return [bool]$WebGPU
}

function Assert-AlicornWgpuRuntime {
    param([Parameter(Mandatory)][string]$Odin)
    $Wgpu = Join-Path (Get-AlicornOdinRoot -Odin $Odin) 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll'
    if (-not (Test-Path -LiteralPath $Wgpu -PathType Leaf) -or (Get-Item -LiteralPath $Wgpu).Length -lt 100000) {
        throw "Shared wgpu-native DLL not found at '$Wgpu'. Install Odin's pinned WebGPU runtime used by PR #282."
    }
    $ExpectedSha256 = '5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7'
    $ActualSha256 = (Get-FileHash -LiteralPath $Wgpu -Algorithm SHA256).Hash
    if ($ActualSha256 -ine $ExpectedSha256) {
        throw "Odin's wgpu-native DLL does not match the v29.0.1.1 artifact coordinated with PR #282. Expected $ExpectedSha256; got $ActualSha256."
    }
    return $Wgpu
}

function Stage-AlicornWgpuRuntime {
    param(
        [Parameter(Mandatory)][string]$Odin,
        [Parameter(Mandatory)][string]$Executable
    )
    $Wgpu = Assert-AlicornWgpuRuntime -Odin $Odin
    $ExecutableDirectory = Split-Path -Parent $Executable
    New-Item -ItemType Directory -Force -Path $ExecutableDirectory | Out-Null
    Copy-Item -LiteralPath $Wgpu -Destination (Join-Path $ExecutableDirectory 'wgpu_native.dll') -Force
}

function Get-AlicornRendererArguments {
    param(
        [string[]]$Arguments = @(),
        [switch]$WebGPU
    )
    $Result = @($Arguments)
    $HasWgpuShared = @($Result | Where-Object { $_ -like '-define:WGPU_SHARED=*' }).Count -gt 0
    if ($WebGPU -and -not $HasWgpuShared) {
        $Result += '-define:WGPU_SHARED=true'
    }
    return ,$Result
}

# The one place that decides which compiler arguments an Alicorn build needs, so
# that a build and build.ps1 -PrintConfig cannot disagree.
#
# Odin accepts -extra-linker-flags once. Any the application passes are merged
# with Alicorn's, the application's first so that its library paths win.
function Get-AlicornOdinArguments {
    param(
        [Parameter(Mandatory)][string[]]$Collections,
        [Parameter(Mandatory)]$AccessKit,
        [string[]]$OdinArgs = @(),
        [switch]$WebGPU,
        [switch]$Release
    )
    $Prefix = '-extra-linker-flags:'
    $Own = @($OdinArgs | Where-Object { $_ })
    $Renderer = Get-AlicornRendererArguments -Arguments $Own -WebGPU:$WebGPU
    $Combined = @($Collections) + @($AccessKit.CompilerArguments) + @($Renderer)
    if ($Release -and @($Own | Where-Object { $_ -match '^-o:' }).Count -eq 0) { $Combined += '-o:speed' }
    $LinkerFlags = @(@($Own) + @($AccessKit.CompilerArguments) |
        Where-Object { $_.StartsWith($Prefix) } |
        ForEach-Object { $_.Substring($Prefix.Length).Trim() } |
        Where-Object { $_ })
    $Result = @($Combined | Where-Object { -not $_.StartsWith($Prefix) })
    if ($LinkerFlags.Count -gt 0) { $Result += $Prefix + ($LinkerFlags -join ' ') }
    return ,$Result
}
