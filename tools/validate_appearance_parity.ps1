param(
    [string]$Odin = 'C:\odin\odin.exe',
    [string]$Executable,
    [ValidateSet('contrast', 'motion')][string]$Preference = 'contrast'
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Odin = Resolve-AlicornOdin -Requested $Odin
if ([string]::IsNullOrWhiteSpace($Executable)) {
    $Executable = Join-Path $RepoRoot 'out\examples\16_native_webgpu_ui.exe'
}
$Executable = (Resolve-Path -LiteralPath $Executable).Path
$WorkingDir = Split-Path -Parent $Executable

if (-not ('AlicornAppearanceNative' -as [type])) {
    Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class AlicornAppearanceNative {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct HIGHCONTRAST {
        public uint cbSize;
        public uint dwFlags;
        public IntPtr lpszDefaultScheme;
    }
    public const uint SPI_GETHIGHCONTRAST = 0x0042;
    public const uint SPI_SETHIGHCONTRAST = 0x0043;
    public const uint HCF_HIGHCONTRASTON = 0x00000001;
    public const uint SPIF_UPDATEINIFILE = 0x0001;
    public const uint SPIF_SENDCHANGE = 0x0002;
    public const uint SPI_GETCLIENTAREAANIMATION = 0x1042;
    public const uint SPI_SETCLIENTAREAANIMATION = 0x1043;

    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool SystemParametersInfo(uint action, uint param, ref HIGHCONTRAST data, uint flags);
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SystemParametersInfo(uint action, uint param, ref int data, uint flags);

    public static bool GetHighContrast() {
        HIGHCONTRAST data = new HIGHCONTRAST();
        data.cbSize = (uint)Marshal.SizeOf(typeof(HIGHCONTRAST));
        if (!SystemParametersInfo(SPI_GETHIGHCONTRAST, data.cbSize, ref data, 0)) {
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        }
        return (data.dwFlags & HCF_HIGHCONTRASTON) != 0;
    }
    public static void SetHighContrast(bool enabled) {
        HIGHCONTRAST data = new HIGHCONTRAST();
        data.cbSize = (uint)Marshal.SizeOf(typeof(HIGHCONTRAST));
        if (!SystemParametersInfo(SPI_GETHIGHCONTRAST, data.cbSize, ref data, 0)) {
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        }
        if (enabled) { data.dwFlags |= HCF_HIGHCONTRASTON; }
        else { data.dwFlags &= ~HCF_HIGHCONTRASTON; }
        if (!SystemParametersInfo(SPI_SETHIGHCONTRAST, data.cbSize, ref data, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE)) {
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        }
    }
    public static bool GetAnimationsEnabled() {
        int value = 1;
        if (!SystemParametersInfo(SPI_GETCLIENTAREAANIMATION, 0, ref value, 0)) {
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        }
        return value != 0;
    }
    public static void SetAnimationsEnabled(bool enabled) {
        int value = enabled ? 1 : 0;
        if (!SystemParametersInfo(SPI_SETCLIENTAREAANIMATION, 0, ref value, SPIF_SENDCHANGE)) {
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        }
    }
}
'@
}

function Get-PreferenceState {
    if ($Preference -eq 'contrast') { return [AlicornAppearanceNative]::GetHighContrast() }
    return -not [AlicornAppearanceNative]::GetAnimationsEnabled()
}

function Set-PreferenceState([bool]$value) {
    if ($Preference -eq 'contrast') {
        [AlicornAppearanceNative]::SetHighContrast($value)
    } else {
        [AlicornAppearanceNative]::SetAnimationsEnabled(-not $value)
    }
}

function Invoke-Renderer([string]$Name, [string[]]$RendererArguments) {
    $stdout = Join-Path $RepoRoot ("out\appearance_parity_{0}.out.txt" -f $Name)
    $stderr = Join-Path $RepoRoot ("out\appearance_parity_{0}.err.txt" -f $Name)
    Remove-Item -LiteralPath $stdout, $stderr -ErrorAction SilentlyContinue
    $arguments = @($RendererArguments) + @('--appearance-smoke')
    $process = Start-Process -FilePath $Executable -ArgumentList $arguments `
        -WorkingDirectory $WorkingDir -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
    $null = $process.Handle
    # Wait for the initial state line so the external preference change happens
    # after both the hosted runtime and the window loop are live.
    $deadline = [DateTime]::UtcNow.AddSeconds(8)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ($process.HasExited) { break }
        if (Test-Path -LiteralPath $stdout) {
            $text = Get-Content -LiteralPath $stdout -Raw -ErrorAction SilentlyContinue
            if ($text -and $text.Contains('appearance_smoke_state')) { break }
        }
        Start-Sleep -Milliseconds 100
    }
    $baseline = Get-PreferenceState
    Set-PreferenceState (-not $baseline)
    if (-not $process.WaitForExit(30000)) {
        try { $process.Kill() } catch {}
        throw "$Name did not exit after the appearance preference changed."
    }
    $process.WaitForExit()
    $exitCode = $process.ExitCode
    $text = if (Test-Path -LiteralPath $stdout) { Get-Content -LiteralPath $stdout -Raw } else { '' }
    $errorText = if (Test-Path -LiteralPath $stderr) { Get-Content -LiteralPath $stderr -Raw } else { '' }
    $stateLines = @($text -split "`r?`n" | Where-Object { $_ -match '^appearance_smoke_state ' })
    $summary = @($text -split "`r?`n" | Where-Object { $_ -match '^appearance_smoke (PASS|FAIL)' })
    return [pscustomobject]@{
        Name = $Name
        ExitCode = $exitCode
        States = $stateLines
        Summary = $summary
        Error = $errorText
    }
}

$original = Get-PreferenceState
try {
    $webgpu = Invoke-Renderer 'webgpu' @()
    Set-PreferenceState $original
    $sdlgpu = Invoke-Renderer 'sdl_gpu' @('--backend=sdl-gpu')
} finally {
    Set-PreferenceState $original
}

$ok = $true
foreach ($result in @($webgpu, $sdlgpu)) {
    Write-Host ("{0}: exit={1} states={2}" -f $result.Name, $result.ExitCode, @($result.States).Count)
    foreach ($line in $result.States) { Write-Host ("  {0}" -f $line) }
    foreach ($line in $result.Summary) { Write-Host ("  {0}" -f $line) }
    $passed = @($result.Summary | Where-Object { $_ -match '^appearance_smoke PASS ' }).Count -gt 0
    if ($result.ExitCode -ne 0 -or @($result.States).Count -lt 2 -or -not $passed) {
        $ok = $false
        if ($result.Error) { Write-Host ("  stderr: {0}" -f $result.Error) }
    }
}
if (@($webgpu.States).Count -ne @($sdlgpu.States).Count) {
    $ok = $false
    Write-Host 'WebGPU and SDL_GPU reported a different number of appearance states.'
} else {
    for ($i = 0; $i -lt @($webgpu.States).Count; $i++) {
        if ($webgpu.States[$i] -cne $sdlgpu.States[$i]) {
            $ok = $false
            Write-Host ("state {0} differs: webgpu='{1}' sdl_gpu='{2}'" -f $i, $webgpu.States[$i], $sdlgpu.States[$i])
        }
    }
}
if ($ok) {
    Write-Host ("appearance_parity PASS preference={0} initial={1}" -f $Preference, $original)
    exit 0
}
Write-Host ("appearance_parity FAIL preference={0} initial={1}" -f $Preference, $original)
exit 1
