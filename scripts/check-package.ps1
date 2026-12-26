$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$checkRoot = Join-Path $repo ("_build/package-check-" + [guid]::NewGuid().ToString('N'))
$packageBuild = Join-Path $checkRoot 'package'
$extracted = Join-Path $checkRoot 'source'

& moon -C $repo package --target-dir $packageBuild
if ($LASTEXITCODE -ne 0) { throw 'MoonSLT packaging failed.' }

$archives = @(Get-ChildItem -LiteralPath (Join-Path $packageBuild 'publish') -Filter '*.zip' -File)
if ($archives.Count -ne 1) { throw 'Expected exactly one MoonSLT archive.' }
$archive = $archives[0]
Expand-Archive -LiteralPath $archive.FullName -DestinationPath $extracted

$files = @(Get-ChildItem -LiteralPath $extracted -Recurse -Force -File)
foreach ($file in $files) {
    $relative = [IO.Path]::GetRelativePath($extracted, $file.FullName).Replace('\', '/')
    if ($relative -match '(^scripts/|(^|/)(\.git|\.github|\.mooncakes|_build)/)') {
        throw "Unexpected archive entry $relative"
    }
}
foreach ($file in @('README.md', 'LICENSE', 'CHANGELOG.md', 'examples/moondb/README.md')) {
    if (!(Test-Path -LiteralPath (Join-Path $extracted $file) -PathType Leaf)) {
        throw "Missing archive entry $file"
    }
}

$output = & moon -C $extracted run cmd/moonslt --target native --release --deny-warn -- examples/basic.slt examples/real.slt
$status = $LASTEXITCODE
$output | Write-Host
if ($status -ne 0 -or !($output -match '^Files passed 2, files failed 0, input errors 0$')) {
    throw "Expected two passing examples from the unpacked archive (exit $status)."
}

$output = & moon -C $extracted run cmd/moonslt --target native --release --deny-warn -- --help
if ($LASTEXITCODE -ne 0 -or !($output -match '^Usage: moonslt ')) {
    throw 'Expected --help to succeed with the CLI from the unpacked archive.'
}

Copy-Item -LiteralPath (Join-Path $extracted 'examples/basic.slt') -Destination (Join-Path $extracted '-package-example.slt')
$output = & moon -C $extracted run cmd/moonslt --target native --release --deny-warn -- -- '-package-example.slt'
if ($LASTEXITCODE -ne 0 -or !($output -match '^-package-example\.slt: 5 records passed$')) {
    throw 'Expected the unpacked CLI to accept a leading hyphen after --.'
}

Write-Host "Verified $($archive.Name) with $($files.Count) files and $($archive.Length) bytes."
Get-FileHash -LiteralPath $archive.FullName -Algorithm SHA256 | Format-List
