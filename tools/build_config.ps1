# Describes what tools/build.ps1 passes to Odin, and what the finished application
# needs beside it, for other build systems. build.ps1 loads this file for
# -PrintConfig. The contract is docs/build-contract.md.

$AlicornWgpuNativeVersion = '29.0.1.1'

# wgpu_native.dll imports Microsoft's C++ runtime, which Windows does not include.
# Only the copy in Visual Studio's Redist directory may be redistributed.
function Find-AlicornVCRuntime {
    $Roots = @()
    if ($env:VCToolsRedistDir) { $Roots += $env:VCToolsRedistDir.TrimEnd('\') }
    foreach ($ProgramFiles in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if ($ProgramFiles) { $Roots += Join-Path $ProgramFiles 'Microsoft Visual Studio\*\*\VC\Redist\MSVC\*' }
    }
    $Found = foreach ($Root in $Roots) {
        Get-ChildItem -Path (Join-Path $Root 'x64\Microsoft.VC*.CRT\vcruntime140.dll') -File -ErrorAction SilentlyContinue
    }
    return ($Found | Sort-Object { [version]$_.VersionInfo.FileVersionRaw } -Descending | Select-Object -First 1 -ExpandProperty FullName)
}

function New-AlicornRuntimeFile([string]$Component, [string]$Name, [string]$Source) {
    $Hash = if ($Source) { (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash.ToLowerInvariant() } else { $null }
    return [ordered]@{
        component = $Component
        name = $Name
        source = $(if ($Source) { $Source } else { $null })
        sha256 = $Hash
    }
}

function Get-AlicornConfigRevision([string]$AlicornRoot) {
    # Only a repository of Alicorn's own: vendored source reports nothing rather
    # than the revision of the application around it.
    $Revision = Get-GitHeadRevision -Path $AlicornRoot
    if ($Revision) { return $Revision }
    $Distribution = Join-Path $AlicornRoot 'CONSUMER-DISTRIBUTION.json'
    if (Test-Path -LiteralPath $Distribution -PathType Leaf) {
        return (Get-Content -LiteralPath $Distribution -Raw | ConvertFrom-Json).sourceRevision
    }
    return $null
}

function Get-AlicornBuildConfig {
    param(
        [Parameter(Mandatory)][string]$AlicornRoot,
        [Parameter(Mandatory)][string]$Odin,
        [Parameter(Mandatory)]$AccessKit,
        [Parameter(Mandatory)][string[]]$Arguments,
        [switch]$WgpuShared
    )
    $OdinRoot = Get-AlicornOdinRoot -Odin $Odin
    $IsWebGPU = (Get-AlicornRendererName -Arguments $Arguments) -eq 'WebGPU'
    $Collections = [ordered]@{}
    $Defines = [ordered]@{}
    $CheckArguments = @()
    $LinkerFlags = ''
    foreach ($Argument in $Arguments) {
        if ($Argument -match '^-(collection|define):([^=]+)=(.*)$') {
            $CheckArguments += $Argument
            if ($Matches[1] -eq 'collection') { $Collections[$Matches[2]] = $Matches[3] } else { $Defines[$Matches[2]] = $Matches[3] }
        } elseif ($Argument.StartsWith('-extra-linker-flags:')) {
            $LinkerFlags = $Argument.Substring('-extra-linker-flags:'.Length)
        }
    }

    $SDL3 = Assert-AlicornSdlRuntime -Odin $Odin
    $RuntimeFiles = @(New-AlicornRuntimeFile 'SDL3' 'SDL3.dll' $SDL3)
    $WgpuResolution = $null
    $WgpuProvenance = $null
    if ($IsWebGPU) {
        $WgpuResolution = Resolve-AlicornWgpuNative -Odin $Odin
        $WgpuProvenance = Get-AlicornWgpuNativeProvenance -Resolution $WgpuResolution
        if ($WgpuShared) {
            $RuntimeFiles += New-AlicornRuntimeFile 'wgpu-native' 'wgpu_native.dll' $WgpuResolution.BinaryPath
            $VCRuntime = Find-AlicornVCRuntime
            if (-not $VCRuntime) {
                [Console]::Error.WriteLine("warning: the redistributable vcruntime140.dll was not found; install Visual Studio's C++ build tools before you ship the application.")
            }
            $RuntimeFiles += New-AlicornRuntimeFile 'Microsoft Visual C++ runtime' 'vcruntime140.dll' $VCRuntime
        }
    }

    $Roots = @{ alicorn = $AlicornRoot; accesskit = $AccessKit.Root; binding = $AccessKit.BindingRoot; odin = $OdinRoot }
    $Licenses = @()
    foreach ($Line in (Get-Content -LiteralPath (Join-Path $AlicornRoot 'dependencies/notices.tsv'))) {
        if ([string]::IsNullOrWhiteSpace($Line) -or $Line.StartsWith('#')) { continue }
        $When, $Component, $Name, $Root, $Path = $Line.Split("`t")
        if ($When -eq 'webgpu' -and -not $IsWebGPU) { continue }
        if (-not $Roots.ContainsKey($Root)) { throw "Unknown notice root in dependencies/notices.tsv: '$Root'." }
        $Source = [IO.Path]::GetFullPath((Join-Path $Roots[$Root] $Path))
        # A notice this machine does not have is listed with a null source, so
        # that a packaging script fails or decides instead of shipping without it
        # unawares.
        if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
            [Console]::Error.WriteLine("warning: the $Component notice was not found at $Source; find it before you ship the application.")
            $Source = $null
        }
        $Licenses += [ordered]@{ component = $Component; name = $Name; source = $Source }
    }
    if ($WgpuResolution) {
        foreach ($RelativeLicense in @($WgpuResolution.Licenses)) {
            $NoticePath = Join-Path $WgpuResolution.PackageRoot ($RelativeLicense.Replace('/', '\'))
            $NoticeSource = $null
            if (Test-Path -LiteralPath $NoticePath -PathType Leaf) { $NoticeSource = (Resolve-Path -LiteralPath $NoticePath).Path }
            else { [Console]::Error.WriteLine("warning: the wgpu-native notice was not found at $NoticePath; find it before you ship the application.") }
            $Licenses += [ordered]@{
                component = 'wgpu-native'
                name = (Get-AlicornWgpuNoticeName -RelativeLicensePath $RelativeLicense)
                source = $NoticeSource
            }
        }
    }

    $SDLVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($SDL3)
    $Dependencies = @(
        [ordered]@{ name = 'SDL3'; version = ('{0}.{1}.{2}' -f $SDLVersion.ProductMajorPart, $SDLVersion.ProductMinorPart, $SDLVersion.ProductBuildPart); linkage = 'shared' }
        [ordered]@{ name = 'AccessKit'; version = ((Split-Path -Leaf $AccessKit.Root) -replace '^accesskit-c-', ''); linkage = 'static' }
    )
    if ($IsWebGPU) {
        $Dependencies += [ordered]@{
            name = 'wgpu-native'
            version = $AlicornWgpuNativeVersion
            linkage = $(if ($WgpuShared) { 'shared' } else { 'static' })
            supplier = $WgpuResolution.Supplier
            sourceRevision = $WgpuResolution.SourceRevision
        }
    }

    return [ordered]@{
        schemaVersion = 1
        target = 'windows-x86_64'
        renderer = $(if ($IsWebGPU) { 'webgpu' } else { 'sdl_gpu' })
        alicorn = [ordered]@{ root = $AlicornRoot; revision = (Get-AlicornConfigRevision $AlicornRoot) }
        odin = [ordered]@{
            executable = $Odin
            root = $OdinRoot
            version = ((& $Odin version | Out-String).Trim() -replace '^.* version ', '')
            compilerArguments = @($Arguments)
            checkArguments = @($CheckArguments)
            collections = $Collections
            defines = $Defines
            linkerFlags = $LinkerFlags
        }
        runtimeFiles = @($RuntimeFiles)
        licenses = @($Licenses)
        dependencies = @($Dependencies)
        wgpuNative = $WgpuProvenance
    }
}
