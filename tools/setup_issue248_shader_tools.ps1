param(
	[string]$InstallRoot = '.deps/icon-tools'
)

$ErrorActionPreference = 'Stop'
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
Push-Location $RepoRoot
try {
	# These URLs and SHA-256 digests pin the Windows release assets. DXC's
	# v1.9.2609 release is immutable; glslang's asset digest is checked because
	# GitHub does not mark that release immutable.
	$Tools = @(
		@{
			Name = 'DXC'
			Version = '1.9.2609'
			Url = 'https://github.com/microsoft/DirectXShaderCompiler/releases/download/v1.9.2609/dxc_2026_09_29.zip'
			Sha256 = 'ad31b1fc8443175d204f77a611fdb3ef2ec42759bdc2f1167368de24a4a7e7f1'
			InstallPath = (Join-Path $InstallRoot 'dxc/bin/x64')
			ExecutableRelativePath = 'dxc/bin/x64/dxc.exe'
			ExecutableName = 'dxc.exe'
			VersionArguments = '--version'
			VersionNeedle = '1.9.2609'
			ArchiveBinSuffix = 'bin/x64'
		},
		@{
			Name = 'glslang'
			Version = '16.6.0'
			Url = 'https://github.com/KhronosGroup/glslang/releases/download/16.6.0/glslang-16.6.0-windows-x86_64-release.zip'
			Sha256 = '82bf434e69b9bb4829de7e2b4bc2c5e7a7861e53d66cf75e5cc70f5f694a8d9b'
			InstallPath = (Join-Path $InstallRoot 'glslang/bin')
			ExecutableRelativePath = 'glslang/bin/glslang.exe'
			ExecutableName = 'glslang.exe'
			VersionArguments = '--version'
			VersionNeedle = '16.6.0'
			ArchiveBinSuffix = 'bin'
		}
	)

	function Get-Compiler-Version {
		param([string]$Executable, [string]$Arguments)
		$Command = '"{0}" {1} 2>&1' -f $Executable, $Arguments
		$Output = & cmd /c $Command | Out-String
		if ($LASTEXITCODE -ne 0) { return '' }
		return $Output
	}

	$InstallRoot = [IO.Path]::GetFullPath($InstallRoot)
	$TempRoot = Join-Path ([IO.Path]::GetTempPath()) ('alicorn-issue248-shader-tools-' + [Guid]::NewGuid().ToString('N'))
	New-Item -ItemType Directory -Force $TempRoot | Out-Null
	try {
		foreach ($Tool in $Tools) {
			$Destination = Join-Path $InstallRoot $Tool.ExecutableRelativePath
			$ExistingVersion = if (Test-Path -LiteralPath $Destination -PathType Leaf) {
				Get-Compiler-Version $Destination $Tool.VersionArguments
			} else { '' }
			if ($ExistingVersion.Contains($Tool.VersionNeedle)) {
				Write-Output "$($Tool.Name) $($Tool.Version) already installed."
				continue
			}

			$Archive = Join-Path $TempRoot ($Tool.Name + '.zip')
			$Extracted = Join-Path $TempRoot ($Tool.Name + '-extracted')
			Write-Output "Downloading pinned $($Tool.Name) $($Tool.Version) release asset."
			Invoke-WebRequest -UseBasicParsing -Uri $Tool.Url -OutFile $Archive
			$ActualHash = (Get-FileHash -LiteralPath $Archive -Algorithm SHA256).Hash.ToLowerInvariant()
			if ($ActualHash -ne $Tool.Sha256) {
				throw "$($Tool.Name) archive SHA-256 mismatch: expected $($Tool.Sha256), got $ActualHash."
			}

			Expand-Archive -LiteralPath $Archive -DestinationPath $Extracted
			$Executable = Get-ChildItem -LiteralPath $Extracted -Filter $Tool.ExecutableName -File -Recurse |
				Where-Object { $_.FullName.Replace('\', '/').EndsWith('/' + $Tool.ArchiveBinSuffix + '/' + $Tool.ExecutableName) } |
				Select-Object -First 1
			if ($Executable -eq $null) {
				throw "Pinned $($Tool.Name) archive did not contain the expected $($Tool.ArchiveBinSuffix)/$($Tool.ExecutableName)."
			}

			$SourceBin = Split-Path -Parent $Executable.FullName
			if (Test-Path -LiteralPath $Tool.InstallPath) {
				Remove-Item -LiteralPath $Tool.InstallPath -Recurse -Force
			}
			New-Item -ItemType Directory -Force $Tool.InstallPath | Out-Null
			Copy-Item -Path (Join-Path $SourceBin '*') -Destination $Tool.InstallPath -Recurse -Force

			$InstalledVersion = Get-Compiler-Version $Destination $Tool.VersionArguments
			if (-not $InstalledVersion.Contains($Tool.VersionNeedle)) {
				throw "Installed $($Tool.Name) does not report pinned version $($Tool.Version). Output: $InstalledVersion"
			}
			Write-Output "Installed $($Tool.Name) $($Tool.Version)."
		}
	} finally {
		Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
	}
} finally { Pop-Location }
