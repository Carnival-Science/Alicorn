param(
    [string]$Dxc = '.deps/icon-tools/dxc/bin/x64/dxc.exe',
    [string]$Glslang = '.deps/icon-tools/glslang/bin/glslang.exe',
    [switch]$Verify
)

$ErrorActionPreference = 'Stop'
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
Push-Location $RepoRoot
try {
    function Invoke-Compiler {
        param([string]$Executable, [string[]]$Arguments, [string]$Failure)

        # Windows PowerShell 5.1 turns native stderr into a terminating
        # ErrorRecord under Stop. Route both pinned tools through cmd so their
        # diagnostics remain ordinary compiler output.
        $QuotedArguments = @($Arguments | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' }) -join ' '
        $Command = '"{0}" {1} 2>&1' -f $Executable, $QuotedArguments
        $Output = & cmd /c $Command
        if ($LASTEXITCODE -ne 0) {
            throw "$Failure`n$($Output | Out-String)"
        }
    }

    function Get-Normalized-Source-Hash {
        param([string]$Path)
        $Content = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Path).Path).Replace("`r`n", "`n")
        $Hasher = [Security.Cryptography.SHA256]::Create()
        try {
            return [BitConverter]::ToString(
                $Hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($Content))
            ).Replace('-', '').ToLowerInvariant()
        } finally { $Hasher.Dispose() }
    }

    function Get-Artifact-Hash {
        param([string]$Path)
        return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    }

    function Assert-Shader-Artifact {
        param([string]$Path)
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            throw "Shader compiler did not create an artifact: $Path"
        }
        $Bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).Path)
        if ($Bytes.Length -lt 4) { throw "Shader artifact is too short: $Path" }
        $Magic = [Text.Encoding]::ASCII.GetString($Bytes, 0, 4)
        switch ([IO.Path]::GetExtension($Path)) {
            '.dxil' { if ($Magic -ne 'DXBC') { throw "Invalid DXIL container magic in ${Path}: $Magic" } }
            '.spv' {
                if ($Bytes[0] -ne 0x03 -or $Bytes[1] -ne 0x02 -or $Bytes[2] -ne 0x23 -or $Bytes[3] -ne 0x07) {
                    throw "Invalid SPIR-V magic in $Path."
                }
            }
        }
    }

    if (-not (Test-Path -LiteralPath $Dxc -PathType Leaf)) { throw "DXC is missing: $Dxc" }
    if (-not (Test-Path -LiteralPath $Glslang -PathType Leaf)) { throw "glslang is missing: $Glslang" }

    $GradientDir = 'native/sdl_gpu/gradient_shaders'
    $ShadowDir = 'native/sdl_gpu/shadow_shaders'
    $GradientManifestPath = Join-Path $GradientDir 'manifest.json'
    $ShadowManifestPath = Join-Path $ShadowDir 'manifest.json'
    $GradientManifest = Get-Content -LiteralPath $GradientManifestPath -Raw | ConvertFrom-Json
    $ShadowManifest = Get-Content -LiteralPath $ShadowManifestPath -Raw | ConvertFrom-Json

    $DxcVersion = (& cmd /c ('"{0}" --version 2>&1' -f $Dxc) | Out-String)
    if ($LASTEXITCODE -ne 0 -or -not $DxcVersion.Contains([string]$GradientManifest.dxc)) {
        throw 'Issue #248 shader generation requires the DXC version pinned in the manifest.'
    }
    $GlslangVersion = (& cmd /c ('"{0}" --version 2>&1' -f $Glslang) | Out-String)
    if ($LASTEXITCODE -ne 0 -or -not $GlslangVersion.Contains([string]$GradientManifest.glslang)) {
        throw 'Issue #248 shader generation requires the glslang version pinned in the manifest.'
    }

    $Stage = 'out/issue248-shader-generation'
    if (Test-Path -LiteralPath $Stage) { Remove-Item -LiteralPath $Stage -Recurse -Force }
    New-Item -ItemType Directory -Force $Stage | Out-Null

    $Compiles = @(
        @{ Source = "$GradientDir/issue248_gradient.vert.hlsl"; Stage = 'vs_6_0'; Entry = 'VSMain'; Name = 'issue248_gradient.vert'; Type = 'vert'; Kind = 'gradient' },
        @{ Source = "$GradientDir/issue248_gradient.frag.hlsl"; Stage = 'ps_6_0'; Entry = 'PSMain'; Name = 'issue248_gradient.frag'; Type = 'frag'; Kind = 'gradient' },
        @{ Source = "$ShadowDir/issue248_shadow.frag.hlsl"; Stage = 'ps_6_0'; Entry = 'PSMain'; Name = 'issue248_shadow.frag'; Type = 'frag'; Kind = 'shadow' }
    )
    foreach ($Compile in $Compiles) {
        $DxcOutput = Join-Path $Stage ($Compile.Name + '.dxil')
        Invoke-Compiler $Dxc @(
            '-T', $Compile.Stage, '-E', $Compile.Entry, '-Zpc',
            '-Qstrip_debug', '-Qstrip_reflect', '-Fo', $DxcOutput,
            $Compile.Source
        ) "DXIL compilation failed for $($Compile.Source)."
        Assert-Shader-Artifact $DxcOutput

        $GlslangSource = $Compile.Source.Replace('.hlsl', '.glsl')
        $SpirvOutput = Join-Path $Stage ($Compile.Name + '.spv')
        Invoke-Compiler $Glslang @(
            '-V', '--target-env', 'vulkan1.0', '-S', $Compile.Type,
            '-o', $SpirvOutput, $GlslangSource
        ) "SPIR-V compilation failed for $GlslangSource."
        Assert-Shader-Artifact $SpirvOutput
    }

    foreach ($Compile in $Compiles) {
        $TargetDir = $GradientDir
        if ($Compile.Kind -eq 'shadow') { $TargetDir = $ShadowDir }
        foreach ($Extension in @('dxil', 'spv')) {
            $Name = $Compile.Name + '.' + $Extension
            $Generated = Join-Path $Stage $Name
            $Target = Join-Path $TargetDir $Name
            if ($Verify) {
                if (-not (Test-Path -LiteralPath $Target -PathType Leaf) -or
                    (Get-Artifact-Hash $Generated) -ne (Get-Artifact-Hash $Target)) {
                    throw "Generated shader artifact differs or is missing: $Target"
                }
            } else {
                Copy-Item -LiteralPath $Generated -Destination $Target -Force
            }
        }
    }

    foreach ($Pair in @(
        @{ Dir = $GradientDir; Manifest = $GradientManifestPath },
        @{ Dir = $ShadowDir; Manifest = $ShadowManifestPath }
    )) {
        $Manifest = Get-Content -LiteralPath $Pair.Manifest -Raw | ConvertFrom-Json
        $Files = Get-ChildItem -LiteralPath $Pair.Dir -File | Where-Object {
            $_.Name -match '^issue248_(gradient|shadow)\.(vert|frag)\.(hlsl|glsl|metal|dxil|spv)$'
        }
        foreach ($File in $Files) {
            $Hash = if ($File.Extension -in @('.hlsl', '.glsl', '.metal')) {
                Get-Normalized-Source-Hash (Join-Path $Pair.Dir $File.Name)
            } else {
                Get-Artifact-Hash (Join-Path $Pair.Dir $File.Name)
            }
            if ($Verify) {
                $ManifestEntry = $Manifest.sha256.PSObject.Properties[$File.Name]
                if ($ManifestEntry -eq $null -or $ManifestEntry.Value -ne $Hash) {
                    throw "Shader manifest differs for $($File.Name)."
                }
            } else {
                $Manifest.sha256 | Add-Member -Force -NotePropertyName $File.Name -NotePropertyValue $Hash
            }
        }
        if (-not $Verify) {
            $Json = $Manifest | ConvertTo-Json -Depth 8
            [IO.File]::WriteAllText($Pair.Manifest, $Json + "`n", [Text.UTF8Encoding]::new($false))
        }
    }
} finally { Pop-Location }
