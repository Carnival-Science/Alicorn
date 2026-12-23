param(
    [string]$Odin = 'C:\odin\odin.exe',
    [string]$OutputDirectory = 'out\issue-292\binary-size',
    [switch]$SkipBuild,
    [switch]$SkipPackages,
    [switch]$IncludeStaticWgpu,
    [switch]$SkipStaticSdl
)

# Issue #292 M1 binary-size and dependency harness.
# Builds the SDL_GPU reference and hosted WebGPU configurations, records PE
# imports/sections/PDB metadata, link-map attribution, package zip sizes, and
# writes a machine-readable summary under -OutputDirectory. Builds are staged
# under out/ (ignored); this script does not modify tracked files.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$OutputDirectory = [IO.Path]::GetFullPath((Join-Path $RepoRoot $OutputDirectory))
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$OdinRoot = Split-Path -Parent $Odin
$AccessKitStatic = Get-AlicornAccessKit -Linkage Static
$AccessKitShared = Get-AlicornAccessKit -Linkage Shared

$Apps = @(
    [pscustomobject]@{
        Name = '01_hello'
        Label = '01_hello_sdl_gpu'
        Package = 'examples\01_hello'
        PackageMetadata = 'examples\01_hello\package.json'
        WebGPU = $false
        BuildDefines = @()
    },
    [pscustomobject]@{
        Name = '09_retained_motion'
        Label = '09_retained_motion_sdl_gpu'
        Package = 'examples\09_retained_motion'
        PackageMetadata = $null
        WebGPU = $false
        BuildDefines = @()
    },
    [pscustomobject]@{
        Name = '16_native_webgpu_ui'
        Label = '16_native_webgpu_ui_webgpu'
        Package = 'examples\16_native_webgpu_ui'
        PackageMetadata = 'examples\16_native_webgpu_ui\package.json'
        WebGPU = $true
        BuildDefines = @('-define:WGPU_SHARED=true')
    }
)

$Configs = @(
    [pscustomobject]@{ Name = 'debug';     Args = @('-debug');     Pdb = $true  },
    [pscustomobject]@{ Name = 'minimal';   Args = @('-o:minimal'); Pdb = $false },
    [pscustomobject]@{ Name = 'size';      Args = @('-o:size');    Pdb = $false },
    [pscustomobject]@{ Name = 'speed';     Args = @('-o:speed');   Pdb = $false }
)

function Invoke-Odin {
    param([string[]]$Arguments, [string]$LogPath)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $output = & $Odin @Arguments 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $previous
    $text = ($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    $parent = Split-Path -Parent $LogPath
    if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    [IO.File]::WriteAllText($LogPath, $text, [Text.UTF8Encoding]::new($false))
    if ($code -ne 0) { throw "odin build failed (exit $code): $($Arguments -join ' ')`n$text" }
}

function Get-CommonBuildArguments {
    param([object]$App, [object]$AccessKit, [switch]$WithMap, [string]$MapPath)
    $arguments = @('build', (Join-Path $RepoRoot $App.Package), "-collection:alicorn=$RepoRoot")
    foreach ($define in $App.BuildDefines) { $arguments += $define }
    $akArgs = @($AccessKit.CompilerArguments)
    if ($WithMap) {
        $extra = ($akArgs | Where-Object { $_ -like '-extra-linker-flags:*' } | Select-Object -First 1)
        $baseExtra = if ($extra) { $extra.Substring('-extra-linker-flags:'.Length) } else { '' }
        $akArgs = @($akArgs | Where-Object { $_ -notlike '-extra-linker-flags:*' })
        $mapFlag = "/MAP:`"$MapPath`""
        $combined = ($baseExtra + ' ' + $mapFlag).Trim()
        $arguments += $akArgs
        $arguments += "-extra-linker-flags:$combined"
    } else {
        $arguments += $akArgs
    }
    return $arguments
}

$assetArgs = [Collections.Generic.List[string]]::new()
$assetRoots = @(
    @{ Prefix = 'font_ui'; Path = 'assets\fonts\AtkinsonHyperlegibleNext-Variable.ttf' },
    @{ Prefix = 'font_ui_italic'; Path = 'assets\fonts\AtkinsonHyperlegibleNext-Italic-Variable.ttf' },
    @{ Prefix = 'font_mono'; Path = 'assets\fonts\AtkinsonHyperlegibleMono-Variable.ttf' },
    @{ Prefix = 'font_mono_italic'; Path = 'assets\fonts\AtkinsonHyperlegibleMono-Italic-Variable.ttf' },
    @{ Prefix = 'atlas_0'; Path = 'assets\icons\generated\atlas_0.r8' },
    @{ Prefix = 'atlas_1'; Path = 'assets\icons\generated\atlas_1.r8' }
)
foreach ($root in $assetRoots) {
    $assetArgs.Add(("{0}={1}" -f $root.Prefix, (Join-Path $RepoRoot $root.Path)))
}
foreach ($shader in Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'renderer\webgpu\shaders') -Filter '*.wgsl' -File -ErrorAction SilentlyContinue) {
    $assetArgs.Add(("wgsl:{0}={1}" -f $shader.Name, $shader.FullName))
}
foreach ($shader in Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'native\sdl_gpu') -Recurse -File -Include '*.dxil','*.spv','*.metal' -ErrorAction SilentlyContinue) {
    $relative = $shader.FullName.Substring((Join-Path $RepoRoot 'native\sdl_gpu').Length + 1) -replace '\\', '/'
    $assetArgs.Add(("sdl:{0}={1}" -f $relative, $shader.FullName))
}

$results = [Collections.Generic.List[object]]::new()
$buildsRoot = Join-Path $OutputDirectory 'builds'
$auditRoot = Join-Path $OutputDirectory 'audit'
$mapRoot = Join-Path $OutputDirectory 'maps'
New-Item -ItemType Directory -Force -Path $buildsRoot, $auditRoot, $mapRoot | Out-Null

foreach ($app in $Apps) {
    foreach ($config in $Configs) {
        $configDir = Join-Path $buildsRoot ("{0}\{1}" -f $app.Label, $config.Name)
        New-Item -ItemType Directory -Force -Path $configDir | Out-Null
        $exePath = Join-Path $configDir ($app.Name + '.exe')
        $pdbPath = Join-Path $configDir ($app.Name + '.pdb')
        $logPath = Join-Path $configDir 'build.log'
        $withMap = ($config.Name -eq 'speed') -and (-not $app.WebGPU -or $true)
        $mapPath = Join-Path $mapRoot ("{0}.map" -f $app.Label)
        if (-not $SkipBuild) {
            if (Test-Path -LiteralPath $exePath) { Remove-Item -LiteralPath $exePath -Force }
            if (Test-Path -LiteralPath $pdbPath) { Remove-Item -LiteralPath $pdbPath -Force }
            $buildArgs = Get-CommonBuildArguments -App $app -AccessKit $AccessKitStatic -WithMap:$withMap -MapPath:$mapPath
            $buildArgs += @($config.Args)
            $buildArgs += "-out:$exePath"
            Invoke-Odin -Arguments $buildArgs -LogPath $logPath
        }
        if (-not (Test-Path -LiteralPath $exePath)) { continue }
        if ($app.WebGPU) {
            Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll') -Destination (Join-Path $configDir 'SDL3.dll') -Force
            Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll') -Destination (Join-Path $configDir 'wgpu_native.dll') -Force
        } else {
            Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll') -Destination (Join-Path $configDir 'SDL3.dll') -Force
            Remove-Item -LiteralPath (Join-Path $configDir 'wgpu_native.dll') -ErrorAction SilentlyContinue
        }
        $auditFiles = @($exePath)
        foreach ($dll in Get-ChildItem -LiteralPath $configDir -Filter '*.dll' -File) { $auditFiles += $dll.FullName }
        $auditJson = Join-Path $auditRoot ("{0}-{1}.json" -f $app.Label, $config.Name)
        python (Join-Path $RepoRoot 'tools\audit_pe_imports.py') @auditFiles --json $auditJson | Out-Null
        $mapReport = $null
        if ($withMap -and (Test-Path -LiteralPath $mapPath)) {
            $mapJson = Join-Path $mapRoot ("{0}-speed.json" -f $app.Label)
            $mapArguments = @(
                (Join-Path $RepoRoot 'tools\analyze_link_map.py'), $mapPath,
                '--image', $exePath, '--large-gap', '4096', '--json', $mapJson
            )
            foreach ($asset in $assetArgs) { $mapArguments += @('--asset', $asset) }
            python @mapArguments | Out-Null
            if (Test-Path -LiteralPath $mapJson) { $mapReport = Get-Content -LiteralPath $mapJson -Raw | ConvertFrom-Json }
        }
        $pdbBytes = if (Test-Path -LiteralPath $pdbPath) { (Get-Item -LiteralPath $pdbPath).Length } else { 0 }
        $dllFacts = @()
        foreach ($dll in Get-ChildItem -LiteralPath $configDir -Filter '*.dll' -File | Sort-Object Name) {
            $dllFacts += [pscustomobject]@{
                name = $dll.Name
                bytes = $dll.Length
                sha256 = (Get-FileHash -LiteralPath $dll.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            }
        }
        $audit = Get-Content -LiteralPath $auditJson -Raw | ConvertFrom-Json
        $exeAudit = @($audit | Where-Object { $_.path -ieq $exePath })[0]
        $results.Add([pscustomobject]@{
            app = $app.Label
            config = $config.Name
            odin_args = @($config.Args)
            accesskit_linkage = 'static'
            executable = [pscustomobject]@{
                path = $exePath
                bytes = (Get-Item -LiteralPath $exePath).Length
                sha256 = (Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash.ToLowerInvariant()
                pdb_bytes = $pdbBytes
                pdb_present = ($pdbBytes -gt 0)
                coff_symbol_count = $exeAudit.coff_symbol_count
                pdb_path = $exeAudit.pdb_path
                sections = $exeAudit.sections
                import_dll_count = @($exeAudit.import_dlls).Count
                import_function_count = $exeAudit.import_function_count
                import_dlls = @($exeAudit.import_dlls)
            }
            dlls = $dllFacts
            map = if ($null -ne $mapReport) {
                [pscustomobject]@{
                    section_bytes = $mapReport.section_bytes
                    attributed_bytes = $mapReport.attributed_bytes
                    libraries = $mapReport.libraries
                    groups = @($mapReport.groups | Select-Object -First 30)
                    top_symbols = @($mapReport.top_symbols | Select-Object -First 30)
                    embedded_assets = $mapReport.embedded_assets
                    missing_assets = $mapReport.missing_assets
                }
            } else { $null }
        })
    }
    # AccessKit shared-linkage comparison for the speed configuration.
    if (-not $SkipBuild) {
        $configDir = Join-Path $buildsRoot ("{0}\speed-akshared" -f $app.Label)
        New-Item -ItemType Directory -Force -Path $configDir | Out-Null
        $exePath = Join-Path $configDir ($app.Name + '.exe')
        $buildArgs = @('build', (Join-Path $RepoRoot $app.Package), "-collection:alicorn=$RepoRoot") + $app.BuildDefines +
            @('-o:speed') + @($AccessKitShared.CompilerArguments) + @("-out:$exePath")
        Invoke-Odin -Arguments $buildArgs -LogPath (Join-Path $configDir 'build.log')
        Copy-Item -LiteralPath $AccessKitShared.RuntimeLibrary -Destination (Join-Path $configDir 'accesskit.dll') -Force
        if ($app.WebGPU) {
            Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll') -Destination (Join-Path $configDir 'SDL3.dll') -Force
            Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll') -Destination (Join-Path $configDir 'wgpu_native.dll') -Force
        } else {
            Copy-Item -LiteralPath (Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll') -Destination (Join-Path $configDir 'SDL3.dll') -Force
        }
        $auditJson = Join-Path $auditRoot ("{0}-speed-akshared.json" -f $app.Label)
        $auditFiles = @($exePath) + @(Get-ChildItem -LiteralPath $configDir -Filter '*.dll' -File | ForEach-Object { $_.FullName })
        python (Join-Path $RepoRoot 'tools\audit_pe_imports.py') @auditFiles --json $auditJson | Out-Null
        $audit = Get-Content -LiteralPath $auditJson -Raw | ConvertFrom-Json
        $exeAudit = @($audit | Where-Object { $_.path -ieq $exePath })[0]
        $dllFacts = @()
        foreach ($dll in Get-ChildItem -LiteralPath $configDir -Filter '*.dll' -File | Sort-Object Name) {
            $dllFacts += [pscustomobject]@{ name = $dll.Name; bytes = $dll.Length }
        }
        $results.Add([pscustomobject]@{
            app = $app.Label
            config = 'speed-akshared'
            odin_args = @('-o:speed', '-define:ACCESSKIT_SHARED=true')
            accesskit_linkage = 'shared'
            executable = [pscustomobject]@{
                path = $exePath
                bytes = (Get-Item -LiteralPath $exePath).Length
                sha256 = (Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash.ToLowerInvariant()
                pdb_bytes = 0
                pdb_present = $false
                coff_symbol_count = $exeAudit.coff_symbol_count
                pdb_path = $exeAudit.pdb_path
                sections = $exeAudit.sections
                import_dll_count = @($exeAudit.import_dlls).Count
                import_function_count = $exeAudit.import_function_count
                import_dlls = @($exeAudit.import_dlls)
            }
            dlls = $dllFacts
            map = $null
        })
    }
}

# Packaged release distributions (build_native_release.ps1 -> package_app.ps1).
$packages = [Collections.Generic.List[object]]::new()
$packageSpecs = @(
    [pscustomobject]@{
        Label = '01_hello_shared_sdl'
        Metadata = 'examples\01_hello\package.json'
        OutputDirectory = 'out\issue-292\binary-size\packages\01_hello-shared-sdl'
        SDLLinkage = 'Shared'
        WebGPU = $false
        Extra = @()
    },
    [pscustomobject]@{
        Label = '16_native_webgpu_ui_shared_sdl_shared_wgpu'
        Metadata = 'examples\16_native_webgpu_ui\package.json'
        OutputDirectory = 'out\issue-292\binary-size\packages\16_webgpu-shared-sdl-shared-wgpu'
        SDLLinkage = 'Shared'
        WebGPU = $true
        Extra = @()
    }
)
if ($IncludeStaticWgpu) {
    $packageSpecs += [pscustomobject]@{
        Label = '16_native_webgpu_ui_shared_sdl_static_wgpu'
        Metadata = 'examples\16_native_webgpu_ui\package.json'
        OutputDirectory = 'out\issue-292\binary-size\packages\16_webgpu-shared-sdl-static-wgpu'
        SDLLinkage = 'Shared'
        WebGPU = $true
        Extra = @('-WgpuLinkage', 'Static', '-AccessKitLinkage', 'Shared')
    }
}
if (-not $SkipStaticSdl) {
    $packageSpecs += [pscustomobject]@{
        Label = '01_hello_static_sdl'
        Metadata = 'examples\01_hello\package.json'
        OutputDirectory = 'out\issue-292\binary-size\packages\01_hello-static-sdl'
        SDLLinkage = 'Static'
        WebGPU = $false
        Extra = @()
    }
}
if (-not $SkipPackages) {
    foreach ($spec in $packageSpecs) {
        $packageRoot = Join-Path $RepoRoot $spec.OutputDirectory
        if (Test-Path -LiteralPath $packageRoot) { Remove-Item -LiteralPath $packageRoot -Recurse -Force }
        $arguments = @{
            Odin = $Odin
            Metadata = $spec.Metadata
            SDLLinkage = $spec.SDLLinkage
            OutputDirectory = $spec.OutputDirectory
            SkipSmokeTest = $true
        }
        if ($spec.WebGPU) { $arguments['WebGPU'] = $true }
        if ($spec.Extra.Count -gt 0) {
            if ($spec.Extra -contains '-WgpuLinkage') {
                $index = [Array]::IndexOf($spec.Extra, '-WgpuLinkage')
                $arguments['WgpuLinkage'] = $spec.Extra[$index + 1]
            }
            if ($spec.Extra -contains '-AccessKitLinkage') {
                $index = [Array]::IndexOf($spec.Extra, '-AccessKitLinkage')
                $arguments['AccessKitLinkage'] = $spec.Extra[$index + 1]
            }
        }
        $packageLog = Join-Path $OutputDirectory ("package-{0}.log" -f $spec.Label)
        # Run the packager in a child PowerShell: Odin emits a compiler warning
        # on stderr, which PowerShell 5 promotes to a NativeCommandError when the
        # call is piped. The package manifest is the authoritative success check.
        $argList = @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
            (Join-Path $RepoRoot 'tools\build_native_release.ps1'),
            '-Odin', $Odin,
            '-Metadata', $spec.Metadata,
            '-SDLLinkage', $spec.SDLLinkage,
            '-OutputDirectory', $spec.OutputDirectory,
            '-SkipSmokeTest'
        )
        if ($spec.WebGPU) { $argList += '-WebGPU' }
        if ($spec.Extra.Count -gt 0) { $argList += @($spec.Extra) }
        $errorLog = $packageLog + '.stderr'
        $packageProcess = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Wait -PassThru -NoNewWindow `
            -RedirectStandardOutput $packageLog -RedirectStandardError $errorLog
        if (-not (Test-Path -LiteralPath (Join-Path $packageRoot 'alicorn-package.json') -PathType Leaf)) {
            Write-Warning "package '$($spec.Label)' failed (exit $($packageProcess.ExitCode)); see $packageLog and $errorLog"
            continue
        }
        $files = @(Get-ChildItem -LiteralPath $packageRoot -Recurse -File | Sort-Object FullName)
        $zipPath = Join-Path $OutputDirectory ("{0}.zip" -f $spec.Label)
        if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::CreateFromDirectory($packageRoot, $zipPath, [IO.Compression.CompressionLevel]::Optimal, $false)
        $auditFiles = @($files | Where-Object { $_.Extension -in '.exe', '.dll' } | ForEach-Object { $_.FullName })
        $packageAuditJson = Join-Path $auditRoot ("{0}-package.json" -f $spec.Label)
        python (Join-Path $RepoRoot 'tools\audit_pe_imports.py') @auditFiles --json $packageAuditJson | Out-Null
        $packages.Add([pscustomobject]@{
            label = $spec.Label
            root = $packageRoot
            zip_path = $zipPath
            directory_bytes = ($files | Measure-Object Length -Sum).Sum
            zip_bytes = (Get-Item -LiteralPath $zipPath).Length
            files = @($files | ForEach-Object {
                [pscustomobject]@{
                    name = $_.FullName.Substring($packageRoot.Length + 1) -replace '\\', '/'
                    bytes = $_.Length
                }
            })
            audit_json = $packageAuditJson
        })
    }
}

$manifest = Get-Content -LiteralPath (Join-Path $RepoRoot 'examples\16_native_webgpu_ui\package.json') -Raw | ConvertFrom-Json
$odinVersion = (& $Odin version | Out-String).Trim()
$report = [pscustomobject]@{
    schema = 1
    generated_at = (Get-Date).ToUniversalTime().ToString('o')
    repo_commit = (& git -C $RepoRoot rev-parse HEAD | Out-String).Trim()
    odin = [pscustomobject]@{ path = $Odin; version = $odinVersion }
    environment = [pscustomobject]@{
        os = [Environment]::OSVersion.VersionString
        sdl3_dll = [pscustomobject]@{
            path = (Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll')
            bytes = (Get-Item -LiteralPath (Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll')).Length
            version = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll')).ProductVersion
        }
        wgpu_native_dll = [pscustomobject]@{
            path = (Join-Path $OdinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll')
            bytes = (Get-Item -LiteralPath (Join-Path $OdinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll')).Length
        }
        accesskit_static_lib_bytes = (Get-Item -LiteralPath $AccessKitStatic.Library).Length
        accesskit_shared_dll_bytes = (Get-Item -LiteralPath $AccessKitShared.RuntimeLibrary).Length
    }
    configs = $Configs | ForEach-Object { [pscustomobject]@{ name = $_.Name; args = @($_.Args) } }
    builds = $results
    packages = $packages
}
$summaryPath = Join-Path $OutputDirectory 'summary.json'
$report | ConvertTo-Json -Depth 14 | Set-Content -LiteralPath $summaryPath -Encoding UTF8
$results | ForEach-Object {
    [pscustomobject]@{
        app = $_.app
        config = $_.config
        exe_bytes = $_.executable.bytes
        pdb_bytes = $_.executable.pdb_bytes
        dlls_bytes = (($_.dlls | Measure-Object bytes -Sum).Sum)
        total_bytes = $_.executable.bytes + $_.executable.pdb_bytes + (($_.dlls | Measure-Object bytes -Sum).Sum)
    }
} | Export-Csv -LiteralPath (Join-Path $OutputDirectory 'sizes.csv') -NoTypeInformation -Encoding UTF8
Write-Output "summary: $summaryPath"
