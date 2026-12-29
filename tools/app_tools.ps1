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
        [string]$Renderer = '',
        [switch]$Release
    )
    $Prefix = '-extra-linker-flags:'
    $Own = @($OdinArgs | Where-Object { $_ })
    $RendererArgs = Get-AlicornRendererArguments -Arguments $Own -WebGPU:$WebGPU -Renderer $Renderer
    $Combined = @($Collections) + @($AccessKit.CompilerArguments) + @($RendererArgs)
    if ($Release -and @($Own | Where-Object { $_ -match '^-o:' }).Count -eq 0) { $Combined += '-o:speed' }
    $LinkerFlags = @(@($Own) + @($AccessKit.CompilerArguments) |
        Where-Object { $_.StartsWith($Prefix) } |
        ForEach-Object { $_.Substring($Prefix.Length).Trim() } |
        Where-Object { $_ })
    $Result = @($Combined | Where-Object { -not $_.StartsWith($Prefix) })
    if ($LinkerFlags.Count -gt 0) { $Result += $Prefix + ($LinkerFlags -join ' ') }
    return ,$Result
}
