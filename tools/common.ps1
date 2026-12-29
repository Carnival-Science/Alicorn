function Initialize-AlicornMsvcEnvironment {
    if ($env:INCLUDE -and $env:LIB -and $env:VSCMD_VER) { return }

    $VsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $VsWhere -PathType Leaf)) {
        if ($env:INCLUDE -and $env:LIB) { return }
        throw 'MSVC environment is not initialized and vswhere.exe was not found. Install the Visual C++ build tools or run from a Visual Studio Developer PowerShell.'
    }

    $Install = & $VsWhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $Install) {
        throw 'MSVC environment is not initialized and vswhere could not find Visual Studio with the x64 C++ toolchain.'
    }
    $VsDevCmd = Join-Path $Install 'Common7\Tools\VsDevCmd.bat'
    if (-not (Test-Path -LiteralPath $VsDevCmd -PathType Leaf)) {
        throw "MSVC environment setup script was not found: '$VsDevCmd'. Repair the Visual Studio C++ build tools installation."
    }

    $CommandShell = if ($env:ComSpec) { $env:ComSpec } else { 'cmd.exe' }
    $StartInfo = New-Object System.Diagnostics.ProcessStartInfo
    $StartInfo.FileName = $CommandShell
    $StartInfo.Arguments = "/d /c call `"$VsDevCmd`" -arch=x64 -host_arch=x64 >nul && set"
    $StartInfo.UseShellExecute = $false
    $StartInfo.CreateNoWindow = $true
    $StartInfo.RedirectStandardOutput = $true
    $StartInfo.RedirectStandardError = $true
    $Process = New-Object System.Diagnostics.Process
    $Process.StartInfo = $StartInfo
    try {
        if (-not $Process.Start()) { throw 'cmd.exe did not start.' }
        $OutputTask = $Process.StandardOutput.ReadToEndAsync()
        $ErrorTask = $Process.StandardError.ReadToEndAsync()
        $Process.WaitForExit()
        $EnvironmentOutput = $OutputTask.GetAwaiter().GetResult()
        $ErrorOutput = $ErrorTask.GetAwaiter().GetResult()
        if ($Process.ExitCode -ne 0) {
            throw "VsDevCmd.bat failed to initialize the x64 C++ environment (exit code $($Process.ExitCode)): $ErrorOutput"
        }
    }
    finally {
        $Process.Dispose()
    }
    $EnvironmentLines = $EnvironmentOutput -split "`r?`n"
    foreach ($Line in $EnvironmentLines) {
        $Separator = $Line.IndexOf('=')
        if ($Separator -le 0) { continue }
        $Name = $Line.Substring(0, $Separator)
        $Value = $Line.Substring($Separator + 1)
        [System.Environment]::SetEnvironmentVariable($Name, $Value, 'Process')
    }
    if (-not ($env:INCLUDE -and $env:LIB -and $env:VSCMD_VER)) {
        throw 'VsDevCmd.bat completed without exporting the expected INCLUDE, LIB, and VSCMD_VER variables.'
    }
}

# A compiler copied without its libraries, or a stale ODIN_ROOT, otherwise
# surfaces as an internal compiler error.
function Assert-AlicornOdinRoot {
    param([Parameter(Mandatory)][string]$Executable)

    $root = ''
    try { $root = (& $Executable root 2>&1 | Out-String).Trim() } catch { return }
    $problem = $null
    if ($root -and (Test-Path -LiteralPath $root -PathType Container)) {
        foreach ($directory in 'base', 'core', 'vendor') {
            if (-not (Test-Path -LiteralPath (Join-Path $root $directory) -PathType Container)) {
                $problem = "it has no $directory directory: $root"
                break
            }
        }
    } elseif ($root -like '*ODIN_ROOT*') {
        $problem = $root
    }
    if ($problem) {
        throw @"
The Odin installation for $Executable is incomplete;
$problem

Keep odin together with its base, core and vendor directories. If ODIN_ROOT is
set, unset it or point it at that installation.
"@
    }
}

function Resolve-AlicornOdin {
    param(
        [AllowNull()]
        [string]$Requested
    )

    $candidate = $Requested
    $source = '-Odin'
    if ([string]::IsNullOrWhiteSpace($candidate)) {
        $candidate = $env:ALICORN_ODIN
        $source = 'ALICORN_ODIN'
    }

    if ([string]::IsNullOrWhiteSpace($candidate)) {
        $candidate = 'odin'
        $source = 'PATH'
    }

    $hasPathSeparator = $candidate.Contains([IO.Path]::DirectorySeparatorChar) -or
        $candidate.Contains([IO.Path]::AltDirectorySeparatorChar)
    if ([IO.Path]::IsPathRooted($candidate) -or $hasPathSeparator) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            throw "Odin executable not found at '$candidate' (from $source)."
        }

        $executable = (Resolve-Path -LiteralPath $candidate).Path
        Assert-AlicornOdinRoot -Executable $executable
        return $executable
    }

    $command = Get-Command -Name $candidate -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($command) {
        Assert-AlicornOdinRoot -Executable $command.Source
        return $command.Source
    }

    if ($source -eq 'PATH') {
        throw @"
Odin was not found.

Install Odin: https://odin-lang.org/docs/install/
Then add the Odin directory to PATH, or set ALICORN_ODIN to the compiler executable.
"@
    }

    throw "Odin executable '$candidate' was not found (from $source)."
}

# The Control Gallery is the only Alicorn package that imports AliKit. Its
# lock file is the one authoritative record of the AliKit revision; the
# bootstrap scripts and CI read it, and the default checkout is verified
# against it. The core runtime never needs AliKit.
function Get-AliKitLock {
    param([Parameter(Mandatory=$true)] [string]$RepoRoot)
    $LockPath = Join-Path $RepoRoot 'examples\08_control_gallery\dependencies.lock.json'
    $Lock = (Get-Content -LiteralPath $LockPath -Raw | ConvertFrom-Json).alicorn_kit
    if ($null -eq $Lock -or [string]::IsNullOrWhiteSpace($Lock.revision) -or [string]::IsNullOrWhiteSpace($Lock.repository)) {
        throw "AliKit lock '$LockPath' must name a repository and a revision."
    }
    return $Lock
}

function Get-AliKitDefaultRoot {
    param([Parameter(Mandatory=$true)] [string]$RepoRoot)
    return (Join-Path $RepoRoot '.deps\alicorn-kit')
}

# Returns the checked-out commit of a git working tree, or $null when the path
# is not a git checkout (or git is unavailable).
function Get-GitHeadRevision {
    param([Parameter(Mandatory=$true)] [string]$Path)
    if (-not (Test-Path -LiteralPath (Join-Path $Path '.git'))) { return $null }
    if ($null -eq (Get-Command git -ErrorAction SilentlyContinue)) { return $null }
    $Revision = & git -C $Path rev-parse --verify HEAD
    if ($LASTEXITCODE -ne 0) { return $null }
    return ([string]$Revision).Trim()
}

# Returns the paths a git working tree has modified, staged, or added without
# tracking (ignored files excluded), or an empty array when it is clean. Returns
# $null when the path is not a git checkout (or git is unavailable).
function Get-GitWorkingTreeChanges {
    param([Parameter(Mandatory=$true)] [string]$Path)
    if (-not (Test-Path -LiteralPath (Join-Path $Path '.git'))) { return $null }
    if ($null -eq (Get-Command git -ErrorAction SilentlyContinue)) { return $null }
    $Status = @(& git -C $Path status --porcelain=v1 --untracked-files=all)
    if ($LASTEXITCODE -ne 0) { return $null }
    return ,@($Status | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Substring(3) })
}

function Format-AliKitChanges {
    param([string[]]$Changes)
    $Shown = @($Changes | Select-Object -First 5)
    $Text = ($Shown | ForEach-Object { "    $_" }) -join [Environment]::NewLine
    if ($Changes.Count -gt $Shown.Count) { $Text += [Environment]::NewLine + "    ... and $($Changes.Count - $Shown.Count) more" }
    return $Text
}

function Test-AliKitSource {
    param([Parameter(Mandatory=$true)] [string]$Path)
    return (Test-Path -LiteralPath (Join-Path $Path 'progress\progress.odin') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $Path 'dialog\dialog.odin') -PathType Leaf)
}

# Resolve-AliKitRoot returns the AliKit source the gallery builds against.
#   * An explicit override (-AliKitRoot, or ALIKIT_ROOT) is used as given, for
#     developers changing both libraries. A revision that differs from the lock
#     is reported, not rejected.
#   * Otherwise the default checkout at .deps\alicorn-kit must exist and be at
#     the locked revision; tools\bootstrap_alikit.ps1 creates or updates it.
function Resolve-AliKitRoot {
    param(
        [AllowNull()]
        [string]$Requested,
        [Parameter(Mandatory=$true)]
        [string]$RepoRoot
    )

    $Lock = Get-AliKitLock -RepoRoot $RepoRoot
    $Override = $Requested
    $OverrideSource = '-AliKitRoot'
    if ([string]::IsNullOrWhiteSpace($Override) -and -not [string]::IsNullOrWhiteSpace($env:ALIKIT_ROOT)) {
        $Override = $env:ALIKIT_ROOT
        $OverrideSource = 'ALIKIT_ROOT'
    }
    if (-not [string]::IsNullOrWhiteSpace($Override)) {
        $OverridePath = $Override
        if (-not [IO.Path]::IsPathRooted($OverridePath)) { $OverridePath = Join-Path $RepoRoot $OverridePath }
        if (-not (Test-AliKitSource -Path $OverridePath)) {
            throw "AliKit source was not found at '$Override' (from $OverrideSource). It must contain the progress and dialog packages."
        }
        $OverridePath = (Resolve-Path -LiteralPath $OverridePath).Path
        $Revision = Get-GitHeadRevision -Path $OverridePath
        if ($Revision -ne $Lock.revision) {
            $Shown = if ($Revision) { $Revision } else { 'unknown (not a git checkout)' }
            Write-Warning "Using AliKit override $OverridePath (from $OverrideSource) at revision $Shown; the gallery lock pins $($Lock.revision)."
        }
        $Changes = Get-GitWorkingTreeChanges -Path $OverridePath
        if ($null -ne $Changes -and $Changes.Count -gt 0) {
            Write-Warning "AliKit override $OverridePath has $($Changes.Count) uncommitted change(s); building with them."
        }
        return $OverridePath
    }

    $Default = Get-AliKitDefaultRoot -RepoRoot $RepoRoot
    if (-not (Test-AliKitSource -Path $Default)) {
        throw @"
AliKit source was not found. The Control Gallery imports AliKit's progress,
segmented, radio_group, notices, and dialog packages. Check out the locked
revision with:

    .\tools\bootstrap_alikit.ps1

or, to build against your own AliKit checkout, pass -AliKitRoot PATH or set
ALIKIT_ROOT.
"@
    }
    $Revision = Get-GitHeadRevision -Path $Default
    if ($Revision -ne $Lock.revision) {
        $Shown = if ($Revision) { $Revision } else { 'unknown (not a git checkout)' }
        throw @"
The AliKit checkout at .deps\alicorn-kit is at revision $Shown, but
examples\08_control_gallery\dependencies.lock.json pins $($Lock.revision).
Run .\tools\bootstrap_alikit.ps1 to move it to the locked revision, or pass
-AliKitRoot PATH / set ALIKIT_ROOT to build against a different checkout.
"@
    }
    $Changes = Get-GitWorkingTreeChanges -Path $Default
    if ($null -ne $Changes -and $Changes.Count -gt 0) {
        $List = Format-AliKitChanges -Changes $Changes
        throw @"
The AliKit checkout at .deps\alicorn-kit is at the locked revision but has
uncommitted changes, so it is not the locked source:
$List
Discard them (git -C .deps\alicorn-kit checkout -- . and git -C .deps\alicorn-kit
clean -fd), or to build with them, pass -AliKitRoot .deps\alicorn-kit or set
ALIKIT_ROOT.
"@
    }
    return (Resolve-Path -LiteralPath $Default).Path
}

# Where downloaded dependencies live. The default is this checkout's .deps. Set
# ALICORN_CACHE_DIR to an absolute directory to share one verified copy between
# checkouts. Its entries are named by version or commit, so different Alicorn
# revisions can use it at once and none of them upgrades another.
function Get-AlicornCacheRoot {
    if ([string]::IsNullOrWhiteSpace($env:ALICORN_CACHE_DIR)) {
        return (Join-Path (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path '.deps')
    }
    if (-not [IO.Path]::IsPathRooted($env:ALICORN_CACHE_DIR)) {
        throw "ALICORN_CACHE_DIR must be an absolute path: '$($env:ALICORN_CACHE_DIR)'."
    }
    return [IO.Path]::GetFullPath($env:ALICORN_CACHE_DIR).TrimEnd('\', '/')
}

function Get-AlicornAccessKitBinding {
    $ErrorActionPreference = 'Stop'
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    $pin = Get-Content -LiteralPath (Join-Path $repoRoot 'dependencies\odin-accesskit.json') -Raw | ConvertFrom-Json
    if ($pin.commit -cnotmatch '^[0-9a-f]{40}$') {
        throw 'dependencies/odin-accesskit.json must pin a full standalone commit SHA; PENDING_STANDALONE_SHA cannot be built.'
    }
    if ([string]::IsNullOrWhiteSpace($pin.repository)) { throw 'Missing odin-accesskit repository in dependency pin.' }
    $checkout = Join-Path (Get-AlicornCacheRoot) 'odin-accesskit'
    if (-not [string]::IsNullOrWhiteSpace($env:ALICORN_CACHE_DIR)) { $checkout = Join-Path $checkout $pin.commit }
    New-Item -ItemType Directory -Path (Split-Path -Parent $checkout) -Force | Out-Null
    $lockPath = "$checkout.checkout.lock"
    $lock = $null
    $deadline = [DateTime]::UtcNow.AddMinutes(10)
    while (-not $lock) {
        try { $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) }
        catch [IO.IOException] {
            if ([DateTime]::UtcNow -ge $deadline) { throw "Timed out waiting for the binding checkout lock: '$lockPath'." }
            Start-Sleep -Milliseconds 250
        }
    }
    try {
        if (-not (Test-Path -LiteralPath (Join-Path $checkout '.git') -PathType Container)) {
            if ((Test-Path -LiteralPath $checkout) -and @(Get-ChildItem -LiteralPath $checkout -Force).Count) {
                throw "Refusing to initialize a nonempty binding checkout: '$checkout'."
            }
            & git init --quiet $checkout
            if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the standalone binding checkout.' }
            & git -C $checkout remote add origin $pin.repository
            if ($LASTEXITCODE -ne 0) { throw 'Could not set the standalone binding remote.' }
        }
        $remote = & git -C $checkout remote get-url origin
        if ($LASTEXITCODE -ne 0 -or $remote -cne $pin.repository) { throw "Binding checkout origin does not match the pin: '$checkout'." }
        $changes = & git -C $checkout status --porcelain --untracked-files=normal
        if ($LASTEXITCODE -ne 0 -or $changes) { throw "Binding checkout must be clean: '$checkout'." }
        $head = & git -C $checkout rev-parse --verify --quiet HEAD
        if ($LASTEXITCODE -ne 0 -or $head -cne $pin.commit) {
            & git -C $checkout fetch --quiet --depth 1 origin $pin.commit
            if ($LASTEXITCODE -ne 0) { throw "Could not fetch pinned odin-accesskit commit '$($pin.commit)'." }
            & git -C $checkout -c advice.detachedHead=false checkout --quiet --detach $pin.commit
            if ($LASTEXITCODE -ne 0) { throw 'Could not check out the pinned standalone binding.' }
        }
        $head = & git -C $checkout rev-parse --verify HEAD
        if ($LASTEXITCODE -ne 0 -or $head -cne $pin.commit) { throw 'Standalone binding HEAD does not match the pin.' }
        return [pscustomobject]@{ Root = $checkout; Repository = $pin.repository; Commit = $pin.commit }
    } finally { $lock.Dispose() }
}

# Static (the default) links AccessKit into the executable. Shared links the
# DLL import library; RuntimeLibrary is the accesskit.dll to ship beside the
# executable, and CompilerArguments carry -define:ACCESSKIT_SHARED=true.
function Get-AlicornAccessKit {
    param([ValidateSet('Static', 'Shared')][string]$Linkage = 'Static')
    $ErrorActionPreference = 'Stop'
    $binding = Get-AlicornAccessKitBinding
    $native = & (Join-Path $binding.Root 'tools\bootstrap.ps1') -CacheRoot (Join-Path (Get-AlicornCacheRoot) 'accesskit') -Linkage $Linkage
    if (-not $native -or -not $native.Root -or -not $native.Archive -or -not $native.Library -or
        -not $native.LibraryDirectory -or -not $native.CompilerArguments) {
        throw 'Standalone AccessKit bootstrap must return Root, Archive, Library, LibraryDirectory, LinkerFlags, and CompilerArguments.'
    }
    if ($Linkage -eq 'Shared' -and ($native.Linkage -ne 'Shared' -or -not $native.RuntimeLibrary)) {
        throw 'Standalone AccessKit bootstrap did not return a shared RuntimeLibrary; update dependencies/odin-accesskit.json.'
    }
    $native | Add-Member -NotePropertyName BindingRoot -NotePropertyValue $binding.Root
    $native | Add-Member -NotePropertyName BindingRepository -NotePropertyValue $binding.Repository
    $native | Add-Member -NotePropertyName BindingCommit -NotePropertyValue $binding.Commit
    $native.CompilerArguments = @("-collection:accesskit=$($binding.Root)") + @($native.CompilerArguments)
    return $native
}

# Native ui.run and testui/capture default to the shared SDL3/WebGPU host.
# -define:ALICORN_RENDERER=sdl_gpu (or -Renderer SDL_GPU in the build helpers)
# selects the reference SDL_GPU host explicitly.
function Get-AlicornRendererName {
    param(
        [string[]]$Arguments = @(),
        [string]$Renderer = ''
    )
    $Value = $Renderer
    if ([string]::IsNullOrWhiteSpace($Value)) {
        $Definitions = @($Arguments | Where-Object { $_ -match '(?i)^-define:ALICORN_RENDERER=' })
        if ($Definitions.Count -gt 0) {
            $Value = ($Definitions[-1] -replace '^(?i)-define:ALICORN_RENDERER=', '').Trim().Trim('"')
        }
    }
    if ([string]::IsNullOrWhiteSpace($Value)) { $Value = 'webgpu' }
    if ($Value -match '(?i)^(webgpu|web-gpu|gpu)$') { return 'WebGPU' }
    if ($Value -match '(?i)^(sdl[_-]?gpu|sdlgpu|native)$') { return 'SDL_GPU' }
    throw "Unknown Alicorn renderer '$Value'. Use WebGPU (default) or SDL_GPU (explicit development override)."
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
        [switch]$WebGPU,
        [string]$Renderer = ''
    )
    $Definitions = @($Arguments | Where-Object { $_ -match '(?i)^-define:WGPU_SHARED=(true|false)$' })
    if ($Definitions.Count -gt 0) { return $Definitions[-1] -match '(?i)=true$' }
    if ($WebGPU) { return $true }
    $Selected = Get-AlicornRendererName -Arguments $Arguments -Renderer $Renderer
    return $Selected -eq 'WebGPU'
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
        [switch]$WebGPU,
        [string]$Renderer = ''
    )
    $Result = @($Arguments)
    if (-not [string]::IsNullOrWhiteSpace($Renderer)) {
        $HasRendererDefine = @($Result | Where-Object { $_ -match '(?i)^-define:ALICORN_RENDERER=' }).Count -gt 0
        if (-not $HasRendererDefine) {
            $Selected = Get-AlicornRendererName -Renderer $Renderer
            if ($Selected -eq 'SDL_GPU') {
                $Result += '-define:ALICORN_RENDERER=sdl_gpu'
            }
        }
    }
    $IsWasmTarget = @($Result | Where-Object { $_ -match '^-target:(js_wasm|wasm)' }).Count -gt 0
    $EffectiveRenderer = if ($WebGPU) { 'WebGPU' } else { Get-AlicornRendererName -Arguments $Result }
    $HasWgpuShared = @($Result | Where-Object { $_ -ilike '-define:WGPU_SHARED=*' }).Count -gt 0
    if ($EffectiveRenderer -eq 'WebGPU' -and -not $HasWgpuShared -and -not $IsWasmTarget) {
        # AccessKit's Rust static library and Odin's static wgpu-native both
        # define rust_eh_personality. The default WebGPU build uses the shared
        # wgpu-native runtime on every desktop platform.
        $Result += '-define:WGPU_SHARED=true'
    }
    return ,$Result
}
