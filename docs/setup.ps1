param(
    [Parameter(Position = 0)]
    [string]$ProjectDir = '.',
    [string]$Version
)

$ErrorActionPreference = 'Stop'

function Invoke-Checked {
    param([string]$Executable, [string[]]$Arguments)
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable exited with code $LASTEXITCODE."
    }
}

function Assert-Checksum {
    param([string]$Path, [string]$Expected)
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ine $Expected) {
        throw "Checksum mismatch for $(Split-Path $Path -Leaf)."
    }
}

if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or $env:PROCESSOR_ARCHITEW6432) {
    throw 'Run this script in a native Windows x64 PowerShell.'
}
$curl = Join-Path $env:SystemRoot 'System32/curl.exe'
$tar = Join-Path $env:SystemRoot 'System32/tar.exe'
$project = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ProjectDir)
$pin = Join-Path $project 'godot-goose.version'
if (!$Version -and (Test-Path -LiteralPath $pin -PathType Leaf)) {
    $Version = [System.IO.File]::ReadAllText($pin).Trim()
    if (!$Version) { throw 'The project version file is empty.' }
}

$releases = $env:GODOT_GOOSE_RELEASES_URL
if (!$releases) { $releases = 'https://github.com/aviorstudio/godot-goose/releases' }
if (!$Version -or $Version -eq 'latest') {
    $selected = & $curl -fsSL --retry 2 --connect-timeout 15 -o NUL -w '%{url_effective}' "$releases/latest"
    if ($LASTEXITCODE -ne 0 -or !$selected.StartsWith("$releases/tag/")) {
        throw 'Could not find the latest published release.'
    }
    $Version = $selected.Substring("$releases/tag/".Length)
}
if ($Version -cnotmatch '^v[0-9]+\.[0-9]+\.[0-9]+$') {
    throw 'Use a release tag such as v0.0.1.'
}

$cache = $env:GODOT_GOOSE_CACHE_DIR
if (!$cache) { $cache = Join-Path $env:LOCALAPPDATA 'godot-goose' }
$scratch = Join-Path $cache "setup.$([Guid]::NewGuid())"
[void][System.IO.Directory]::CreateDirectory($scratch)
try {
    $asset = "godot-goose-$Version.tar.gz"
    $archive = Join-Path $scratch $asset
    $checksums = Join-Path $scratch 'checksums.txt'
    $base = "$releases/download/$Version"
    Invoke-Checked $curl @('-fsSL', '--retry', '2', '--connect-timeout', '15', "$base/checksums.txt", '-o', $checksums)
    $pattern = '^([a-f0-9]{64})  ' + [regex]::Escape($asset) + '$'
    $checksumRows = @(Get-Content -LiteralPath $checksums | Where-Object { $_ -cmatch $pattern })
    if ($checksumRows.Count -ne 1) { throw "Could not find a checksum for $asset." }
    $expected = $checksumRows[0].Split(' ')[0]
    Invoke-Checked $curl @('-fsSL', '--retry', '2', '--connect-timeout', '15', "$base/$asset", '-o', $archive)
    Assert-Checksum $archive $expected

    $bundle = Join-Path $scratch 'bindings'
    [void][System.IO.Directory]::CreateDirectory($bundle)
    Invoke-Checked $tar @('-xzf', $archive, '-C', $bundle)
    $manifest = Join-Path $bundle 'toolchains/windows-x64.txt'
    $cmakeRows = @(Get-Content -LiteralPath $manifest | Where-Object { $_.StartsWith('cmake|') })
    if ($cmakeRows.Count -ne 1) { throw 'The release is missing its Windows CMake record.' }
    $cmakeRecord = $cmakeRows[0].Split('|')
    $cmake = Join-Path (Join-Path $cache $cmakeRecord[1]) $cmakeRecord[3]
    $staging = ''
    if (!(Test-Path -LiteralPath $cmake -PathType Leaf)) {
        Write-Output 'Downloading CMake...'
        $cmakeArchive = Join-Path $scratch 'cmake.zip'
        Invoke-Checked $curl @('-fsSL', '--retry', '2', '--connect-timeout', '15', $cmakeRecord[2], '-o', $cmakeArchive)
        Assert-Checksum $cmakeArchive $cmakeRecord[1]
        $staging = Join-Path $scratch 'cmake'
        [void][System.IO.Directory]::CreateDirectory($staging)
        Invoke-Checked $tar @('-xf', $cmakeArchive, '-C', $staging)
        $cmake = Join-Path $staging $cmakeRecord[3]
    }
    Invoke-Checked $cmake @("-DPROJECT_DIR=$project", "-DGOOSE_VERSION=$Version", "-DGOOSE_CACHE=$cache",
        "-DTOOLCHAIN=$manifest", "-DCMAKE_STAGING=$staging", '-P', (Join-Path $bundle 'tools/bootstrap.cmake'))
}
finally {
    Remove-Item -LiteralPath $scratch -Recurse -Force
}
