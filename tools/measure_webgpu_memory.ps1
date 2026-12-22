param(
    [Parameter(Mandatory = $true)][string]$Executable,
    [string[]]$Arguments = @(),
    [int]$SampleCount = 3,
    [int]$SampleDelayMs = 200,
    [int]$HoldMs = 4000,
    [int]$TimeoutMs = 15000
)

# Issue #292 memory probe sampler. Starts a fixture that renders a fixed frame
# budget and then holds until --hold-ms expires, waits for its ready file, reads
# process private bytes and GPU process counters, and returns the median of the
# samples. GPU counters are summed across every adapter instance for the PID.
$ErrorActionPreference = 'Stop'
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) 'alicorn-webgpu-memory'
New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
$stamp = [Guid]::NewGuid().ToString('N')
$ready = Join-Path $tempRoot ("ready-$stamp.txt")
$stdout = Join-Path $tempRoot ("stdout-$stamp.log")
$stderr = Join-Path $tempRoot ("stderr-$stamp.log")
Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue
$runArguments = @($Arguments) + @('--ready-file=' + $ready, '--hold-ms=' + $HoldMs)
$process = Start-Process -FilePath $Executable -ArgumentList $runArguments -PassThru `
    -RedirectStandardOutput $stdout -RedirectStandardError $stderr
try {
    $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
    while (-not (Test-Path -LiteralPath $ready) -and [DateTime]::UtcNow -lt $deadline) {
        if ($process.HasExited) { break }
        Start-Sleep -Milliseconds 50
    }
    if (-not (Test-Path -LiteralPath $ready)) {
        $log = if (Test-Path -LiteralPath $stdout) { Get-Content -LiteralPath $stdout -Raw } else { '' }
        throw "Probe did not signal readiness. pid=$($process.Id) exited=$($process.HasExited) log=$log"
    }
    $privateValues = [Collections.Generic.List[double]]::new()
    $gpuDedicatedValues = [Collections.Generic.List[double]]::new()
    $gpuSharedValues = [Collections.Generic.List[double]]::new()
    $gpuCommittedValues = [Collections.Generic.List[double]]::new()
    $current = $process
    for ($i = 0; $i -lt $SampleCount; $i++) {
        Start-Sleep -Milliseconds $SampleDelayMs
        $current.Refresh()
        $privateValues.Add([double]$current.PrivateMemorySize64)
        $dedicated = 0.0
        $shared = 0.0
        $committed = 0.0
        $counterSamples = @()
        try {
            $counterSamples = @((Get-Counter '\GPU Process Memory(*)\*' -ErrorAction SilentlyContinue).CounterSamples)
        } catch { $counterSamples = @() }
        foreach ($sample in $counterSamples) {
            if ($sample.InstanceName -notlike "pid_$($process.Id)_*") { continue }
            $path = $sample.Path.ToLowerInvariant()
            if ($path.EndsWith('dedicated usage')) { $dedicated += [double]$sample.CookedValue }
            elseif ($path.EndsWith('shared usage')) { $shared += [double]$sample.CookedValue }
            elseif ($path.EndsWith('total committed')) { $committed += [double]$sample.CookedValue }
        }
        $gpuDedicatedValues.Add($dedicated)
        $gpuSharedValues.Add($shared)
        $gpuCommittedValues.Add($committed)
    }
    function Median([Collections.Generic.List[double]]$values) {
        $sorted = @($values | Sort-Object)
        if ($sorted.Count -eq 0) { return 0 }
        $middle = [int][Math]::Floor($sorted.Count / 2)
        if ($sorted.Count % 2 -eq 1) { return $sorted[$middle] }
        return ($sorted[$middle - 1] + $sorted[$middle]) / 2
    }
    if (-not $process.HasExited) {
        if (-not $process.WaitForExit($HoldMs + 5000)) {
            $process.Kill()
        }
    }
    $logText = if (Test-Path -LiteralPath $stdout) { Get-Content -LiteralPath $stdout -Raw } else { '' }
    $adapter = ''
    $backend = ''
    $power = ''
    if ($logText -match '\[alicorn-webgpu\] adapter backend=(\S+) type=(\S+)') {
        $backend = $Matches[1]
    }
    if ($logText -match 'device=([^\r\n]+)') { $adapter = $Matches[1].Trim() }
    [pscustomobject]@{
        ExitCode = $process.ExitCode
        Backend = $backend
        Adapter = $adapter
        PrivateMiB = [Math]::Round((Median $privateValues) / 1MB, 1)
        GpuDedicatedMiB = [Math]::Round((Median $gpuDedicatedValues) / 1MB, 1)
        GpuSharedMiB = [Math]::Round((Median $gpuSharedValues) / 1MB, 1)
        GpuCommittedMiB = [Math]::Round((Median $gpuCommittedValues) / 1MB, 1)
    }
} finally {
    if (-not $process.HasExited) { try { $process.Kill() } catch {} }
    Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue
}

