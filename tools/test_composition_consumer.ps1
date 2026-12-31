[CmdletBinding()]
param(
    [string]$Odin
)

# Issue #303 out-of-repository consumer check. Copies tests/fixtures/composition_consumer
# to a directory outside the repository and builds and tests it against Alicorn's
# public collections only. The fixture is a reusable collapsible card written with
# the explicit begin/end composition scopes, then restyled, nested, compacted and
# enlarged by its tests. The script also fails when the fixture imports anything but
# the public packages, reads runtime internals, or uses keyed regions.

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Odin = Resolve-AlicornOdin -Requested $Odin
$Fixture = Join-Path $RepoRoot 'tests\fixtures\composition_consumer'
$Sources = Get-ChildItem -LiteralPath $Fixture -Filter '*.odin'
if ($Sources.Count -eq 0) { throw "No fixture sources in '$Fixture'." }

$Allowed = @('alicorn:runtime', 'alicorn:ui', 'alicorn:testui')
foreach ($source in $Sources) {
    $text = Get-Content -LiteralPath $source.FullName -Raw
    foreach ($match in [regex]::Matches($text, '(?m)^\s*import\s+(?:\w+\s+)?"([^"]+)"')) {
        $path = $match.Groups[1].Value
        if ($path -match '^(core|base|vendor):' ) { continue }
        if ($Allowed -notcontains $path) { throw "$($source.Name) imports '$path'; the consumer fixture may import only $($Allowed -join ', ')." }
    }
    $private = [regex]::Match($text, '\b(?:rt|runtime|ctx\.runtime|handle\.runtime)\.(pending|nodes|stack|identity_stack|order|frame_open|style_environment|viewport|stats|text_engine|display|focused|invalidated)\b')
    if ($private.Success) { throw "$($source.Name) reads private Runtime state '$($private.Value)'." }
    if ($text -match '\b(?:ui|alicorn)\.\w*region\w*') { throw "$($source.Name) uses a keyed region; the consumer fixture must compose with ordinary description only." }
}

$Work = Join-Path ([IO.Path]::GetTempPath()) ("alicorn-composition-consumer-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $Work | Out-Null
try {
    $Copy = Join-Path $Work 'consumer'
    Copy-Item -LiteralPath $Fixture -Destination $Copy -Recurse
    $AccessKit = Get-AlicornAccessKit
    $TestExecutable = Join-Path $Work 'consumer_tests.exe'
    Stage-AlicornSdlRuntime -Odin $Odin -Executable $TestExecutable
    Stage-AlicornWgpuRuntime -Odin $Odin -Executable $TestExecutable
    & $Odin test $Copy "-collection:alicorn=$RepoRoot" "-define:WGPU_SHARED=true" @($AccessKit.CompilerArguments) "-out:$TestExecutable"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
}
