param(
    [string]$Odin = 'odin',
    [string]$AlicornRoot = '',
    [string]$ConsumerRoot = '',
    [switch]$SkipSmoke
)

$ErrorActionPreference = 'Stop'
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$FixtureRoot = Join-Path $RepoRoot 'tests\external_consumer'

if (-not $AlicornRoot) { $AlicornRoot = Split-Path -Parent $RepoRoot }
$AlicornRoot = (Resolve-Path -LiteralPath $AlicornRoot).Path
. (Join-Path $AlicornRoot 'tools\app_tools.ps1')
if (-not $ConsumerRoot) {
    $ConsumerRoot = Join-Path ([IO.Path]::GetTempPath()) "alicorn-kit-external-consumer-$PID"
} elseif (-not [IO.Path]::IsPathRooted($ConsumerRoot)) {
    $ConsumerRoot = Join-Path (Get-Location).Path $ConsumerRoot
}
$ConsumerRoot = [IO.Path]::GetFullPath($ConsumerRoot)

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
$RegistryValidator = Join-Path $RepoRoot 'tools\validate_registry.py'
& $PythonCommand.Source @PythonArguments $RegistryValidator --root $AlicornRoot
if ($LASTEXITCODE -ne 0) { throw 'Kit registry and dependency-layer validation failed.' }

$OdinPath = Resolve-AlicornOdin -Requested $Odin
$OdinRoot = Split-Path -Parent $OdinPath
$SDL3 = Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll'
if (-not (Test-Path -LiteralPath $SDL3 -PathType Leaf) -or (Get-Item -LiteralPath $SDL3).Length -lt 100000) {
    throw "A valid SDL3.dll was not found under '$OdinRoot\vendor\sdl3'."
}

$AccessKit = Get-AlicornAccessKit
$CompilerArguments = @($AccessKit.CompilerArguments) + @('-define:WGPU_SHARED=true')
$AlicornCollection = "-collection:alicorn=$AlicornRoot"

function Read-Text([string]$Path) {
    return [IO.File]::ReadAllText($Path)
}

function Write-Text([string]$Path, [string]$Text) {
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($Path, $Text, $utf8)
}

function Get-SourceImports([string]$Path) {
    $imports = @()
    foreach ($line in (Read-Text $Path) -split "`r?`n") {
        if ($line -match '^import\s+(?:[A-Za-z_][A-Za-z0-9_]*\s+)?"([^"]+)"') {
            $imports += $Matches[1]
        }
    }
    return $imports
}

function Assert-Manifest {
    $manifestPath = Join-Path $RepoRoot 'components.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $errors = New-Object System.Collections.Generic.List[string]
    $warnings = New-Object System.Collections.Generic.List[string]

    $validation = $manifest.validation
    foreach ($command in @($validation.registry, $validation.native, $validation.captures, $validation.externalConsumer)) {
        if ($command -match '(?:^|\s)\./([^\s]+)') {
            $script = Join-Path $RepoRoot ($Matches[1] -replace '/', '\')
            if (-not (Test-Path -LiteralPath $script -PathType Leaf)) {
                $errors.Add("validation command references missing script: $($Matches[1])")
            }
        }
    }

    $entries = @($manifest.components) + @($manifest.supportingPackages)
    $componentIds = @($manifest.components | ForEach-Object { $_.id })
    $coveredPackages = @()
    foreach ($entry in $entries) {
        $files = @()
        $files += @($entry.source)
        $files += @($entry.tests)
        if ($entry.example) { $files += $entry.example }
        if ($entry.capture) { $files += $entry.capture }
        if ($entry.partExamples) { $files += @($entry.partExamples) }
        foreach ($relative in $files) {
            if (-not $relative) { continue }
            if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $relative) -PathType Leaf)) {
                $errors.Add("$($entry.id): declared file is missing: $relative")
            }
        }

        $declared = @()
        if ($entry.PSObject.Properties.Name -contains 'dependencies') { $declared = @($entry.dependencies) }
        $actual = @()
        foreach ($relative in @($entry.source)) {
            foreach ($import in (Get-SourceImports (Join-Path $RepoRoot $relative))) {
                if ($import -match '^alicorn:') { $actual += $import }
            }
        }
        $actual = $actual | Sort-Object -Unique
        foreach ($import in $actual) {
            if ($import -notin $declared) {
                $errors.Add("$($entry.id): source imports '$import' but dependencies does not declare it")
            }
        }
        foreach ($import in $declared) {
            if ($import -notin $actual) {
                $warnings.Add("$($entry.id): declares '$import' but no declared source imports it")
            }
        }

        if ($entry.package -match '^alicorn:kit/([^/]+)$') {
            $coveredPackages += $Matches[1]
            if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $Matches[1]) -PathType Container)) {
                $errors.Add("$($entry.id): package directory is missing: $($Matches[1])")
            }
        }

        $needsCopy = $entry.id -in $componentIds
        if ($entry.PSObject.Properties.Name -contains 'copy') {
            foreach ($relative in @($entry.copy.sources)) {
                if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $relative) -PathType Leaf)) {
                    $errors.Add("$($entry.id): copy source is missing: $relative")
                }
            }
            $copySourceTexts = @($entry.copy.sources | ForEach-Object {
                Read-Text (Join-Path $RepoRoot $_)
            })
            $copySourceText = $copySourceTexts -join "`n"
            foreach ($rewrite in $entry.copy.importRewrites.PSObject.Properties) {
                if ($copySourceText -notmatch [regex]::Escape("`"$($rewrite.Name)`"")) {
                    $errors.Add("$($entry.id): copy sources do not use the declared import rewrite '$($rewrite.Name)'")
                }
            }
        } elseif ($needsCopy) {
            $errors.Add("$($entry.id): components.json must declare a copy recipe (sources and import rewrites)")
        }
    }

    foreach ($directory in Get-ChildItem -LiteralPath $RepoRoot -Directory) {
        if ($directory.Name -in @('.git', '.github', 'alicorn', 'docs', 'examples', 'out', 'tests', 'tools', 'website')) { continue }
        if (-not (Get-ChildItem -LiteralPath $directory.FullName -Filter '*.odin' -File)) { continue }
        if ($directory.Name -notin $coveredPackages) {
            $warnings.Add("package '$($directory.Name)' has Odin source but no components.json entry")
        }
    }

    # The copy fixture audits every current component source-copy recipe.
    return [pscustomobject]@{ Errors = $errors; Warnings = $warnings; Manifest = $manifest }
}

function New-Consumer([object]$Manifest) {
    if (Test-Path -LiteralPath $ConsumerRoot) {
        throw "Consumer output directory already exists; choose a new path: $ConsumerRoot"
    }
    New-Item -ItemType Directory -Force -Path $ConsumerRoot, (Join-Path $ConsumerRoot 'bin') | Out-Null

    $Path1 = Join-Path $ConsumerRoot 'path1_packages'
    $Path2 = Join-Path $ConsumerRoot 'path2_copy'
    Copy-Item -LiteralPath (Join-Path $FixtureRoot 'path1_packages') -Destination $Path1 -Recurse
    Copy-Item -LiteralPath (Join-Path $FixtureRoot 'path2_copy') -Destination $Path2 -Recurse

    # The copied-source fixture exercises every declared component recipe.
    # Shared dependencies are copied once and each package's rewrites are
    # applied to the full source closure.
    $copyEntries = @($Manifest.components | Where-Object { $_.copy })
    if ($copyEntries.Count -ne $Manifest.components.Count) {
        throw 'Every catalog component must declare a source-copy recipe.'
    }
    $copySources = @{}
    $rewriteMap = @{}
    foreach ($entry in $copyEntries) {
        if (-not $entry.copy) { throw "$($entry.id) has no copy recipe in components.json." }
        foreach ($relative in @($entry.copy.sources)) { $copySources[$relative] = $true }
        foreach ($rewrite in $entry.copy.importRewrites.PSObject.Properties) {
            if ($rewriteMap.ContainsKey($rewrite.Name) -and $rewriteMap[$rewrite.Name] -cne $rewrite.Value) {
                throw "Conflicting copy rewrites for '$($rewrite.Name)'."
            }
            $rewriteMap[$rewrite.Name] = $rewrite.Value
        }
    }
    $Vendor = Join-Path $Path2 'vendor'
    $copiedFiles = @()
    foreach ($relative in $copySources.Keys) {
        $package = Split-Path -Leaf (Split-Path -Parent $relative)
        $fileName = Split-Path -Leaf $relative
        $destinationDirectory = Join-Path $Vendor $package
        New-Item -ItemType Directory -Force -Path $destinationDirectory | Out-Null
        $destination = Join-Path $destinationDirectory $fileName
        Copy-Item -LiteralPath (Join-Path $RepoRoot $relative) -Destination $destination
        $copiedFiles += $destination
    }

    # A copy is application code: the intra-AliKit imports become local package
    # imports, so no `alikit` collection is needed.
    $applied = @{}
    foreach ($name in $rewriteMap.Keys) {
        $applied[$name] = $false
    }
    foreach ($file in $copiedFiles) {
        $text = Read-Text $file
        foreach ($name in $rewriteMap.Keys) {
            $from = "`"$name`""
            $to = "`"$($rewriteMap[$name])`""
            if ($text.Contains($from)) {
                $text = $text.Replace($from, $to)
                $applied[$name] = $true
            }
        }
        Write-Text $file $text
        foreach ($import in (Get-SourceImports $file)) {
            if ($import -match '^alicorn:kit/') {
                throw "Copied $file still imports '$import'; the copied source must use its local sibling package."
            }
        }
    }
    foreach ($name in $applied.Keys) {
        if (-not $applied[$name]) {
            throw "components.json declares a copy rewrite for '$name' but no copied source contains it."
        }
    }

    Copy-Item -LiteralPath $SDL3 -Destination (Join-Path $ConsumerRoot 'bin\SDL3.dll') -Force
    $Wgpu = Assert-AlicornWgpuRuntime -Odin $OdinPath
    Copy-Item -LiteralPath $Wgpu -Destination (Join-Path $ConsumerRoot 'bin\wgpu_native.dll') -Force

    $notes = @"
# Generated external consumer

Generated by `tools/validate_external_consumer.ps1` at $(Get-Date -Format o).
This directory is outside the Alicorn checkout; it is recreated on every run.

## Path 1: import packages (collection)

    odin build path1_packages -collection:alicorn=$AlicornRoot -out:bin/external_consumer_path1.exe
    bin/external_consumer_path1.exe --smoke

Imports `alicorn:kit/dialog`, `alicorn:kit/menu`, `alicorn:kit/radio_group`, `alicorn:kit/progress`,
`alicorn:kit/notices`, and `alicorn:kit/selection`. One `alicorn` collection
provides both Alicorn and Kit. The repository's AccessKit compiler arguments
are added by the harness exactly as `kit/tools/test.ps1` does.

## Path 2: copy source

    odin build path2_copy -collection:alicorn=$AlicornRoot -out:bin/external_consumer_path2.exe
    bin/external_consumer_path2.exe --smoke

`vendor/` contains the declared source closures for all 14 catalog components,
including shared dependencies such as `selection`, `theme_contract`,
`palette_model`, `palette_parts`, `tree_model`, and `table_core`. Every copied
component imports its local sibling packages. The app uses only the Alicorn
collection for the UI and runtime. Keep the vendor directory together.

## Gotchas recorded by this run

- A collection import is the supported package path; source-copy consumers must
  copy the declared dependency files too and rewrite the intra-Kit imports.
- SDL3.dll and wgpu_native.dll must sit beside the executable (the harness
  copies both to bin/ for the default WebGPU host).
- The AccessKit static SDK collection and linker flags, plus the shared
  wgpu-native runtime, are required by Alicorn's native host at this revision.
"@
    Write-Text (Join-Path $ConsumerRoot 'BUILD_NOTES.md') $notes
    return [pscustomobject]@{ Path1 = $Path1; Path2 = $Path2; Notes = (Join-Path $ConsumerRoot 'BUILD_NOTES.md') }
}

function Build([string]$Name, [string]$Source, [string]$Output, [string[]]$Collections) {
    $arguments = @('build', $Source) + $Collections + @("-out:$Output") + $CompilerArguments
    Write-Host "build $Name"
    Write-Host ("  odin " + ($arguments -join ' '))
    & $OdinPath @arguments
    if ($LASTEXITCODE -ne 0) { throw "Build failed for $Name." }
}

function Invoke-Smoke([string]$Name, [string]$Executable) {
    $stdout = Join-Path $ConsumerRoot "$Name.smoke.stdout.log"
    $stderr = Join-Path $ConsumerRoot "$Name.smoke.stderr.log"
    if (Test-Path -LiteralPath $stdout) { Remove-Item -LiteralPath $stdout -Force }
    if (Test-Path -LiteralPath $stderr) { Remove-Item -LiteralPath $stderr -Force }
    $process = Start-Process -FilePath $Executable -ArgumentList '--smoke' `
        -WorkingDirectory $ConsumerRoot -Wait -PassThru -NoNewWindow `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    $output = if (Test-Path -LiteralPath $stdout) { Read-Text $stdout } else { '' }
    $errorOutput = if (Test-Path -LiteralPath $stderr) { Read-Text $stderr } else { '' }
    if ($process.ExitCode -ne 0) {
        throw "$Name smoke exited $($process.ExitCode).`nSTDOUT:`n$output`nSTDERR:`n$errorOutput"
    }
    if ($output -notmatch 'SDL application PASS' -and $output -notmatch '\[alicorn-webgpu\]') {
        throw "$Name smoke did not report the native host PASS.`nSTDOUT:`n$output`nSTDERR:`n$errorOutput"
    }
    if ($output -notmatch 'idle true') {
        throw "$Name smoke did not report the application idle line.`nSTDOUT:`n$output`nSTDERR:`n$errorOutput"
    }
    if ($output -match 'application_stabilization_limit_hits (\d+)' -and [int]$Matches[1] -ne 0) {
        throw "$Name smoke hit the stabilization limit; the description never settled.`nSTDOUT:`n$output"
    }
    if ($output -match 'application_build_samples (\d+)' -and [int]$Matches[1] -gt 3) {
        throw "$Name smoke rebuilt the application $($Matches[1]) times; expected a settled description."
    }
    # A first-frame runtime notice (the toast) may need one stabilization
    # rebuild. More than that means the description kept invalidating itself.
    if ($output -match 'application_stabilization_rebuilds (\d+)' -and [int]$Matches[1] -gt 1) {
        throw "$Name smoke kept rebuilding after the first description.`nSTDOUT:`n$output"
    }
    if ($output -match 'idle_after_last_submit_ns (\d+)' -and [int64]$Matches[1] -le 0) {
        throw "$Name smoke did not reach an idle interval."
    }
    $appLine = ($output -split "`r?`n" | Where-Object { $_ -match "${Name}_smoke" } | Select-Object -First 1)
    Write-Host "  $appLine"
    Write-Host "  native application PASS, idle true"
    return $appLine
}

$manifestAudit = Assert-Manifest
foreach ($warning in $manifestAudit.Warnings) { Write-Warning "manifest: $warning" }
if ($manifestAudit.Errors.Count -gt 0) {
    throw ("components.json audit failed:`n - " + ($manifestAudit.Errors -join "`n - "))
}

$consumer = New-Consumer $manifestAudit.Manifest
$path1Exe = Join-Path $ConsumerRoot 'bin\external_consumer_path1.exe'
$path2Exe = Join-Path $ConsumerRoot 'bin\external_consumer_path2.exe'

Push-Location $ConsumerRoot
try {
    Build 'path1 packages' $consumer.Path1 $path1Exe @($AlicornCollection)
    Build 'path2 copied source' $consumer.Path2 $path2Exe @($AlicornCollection)

    if (-not $SkipSmoke) {
        Write-Host 'smoke path1'
        Invoke-Smoke 'external_consumer_path1' $path1Exe | Out-Null
        Write-Host 'smoke path2'
        Invoke-Smoke 'external_consumer_path2' $path2Exe | Out-Null
    }
} finally {
    Pop-Location
}

Write-Host ''
Write-Host "External consumer validation passed."
Write-Host "  consumer: $ConsumerRoot"
Write-Host "  notes:    $($consumer.Notes)"
Write-Host "  path 1:   -collection:alicorn=$AlicornRoot"
Write-Host "  path 2:   -collection:alicorn=$AlicornRoot (copied component sources)"
