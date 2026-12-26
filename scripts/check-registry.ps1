$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$checkRoot = Join-Path $repo ("_build/registry-check-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $checkRoot | Out-Null
$bin = Join-Path $checkRoot 'bin'

Push-Location $checkRoot
try {
    & moon install 'serikaonoe123/moonslt/cmd/moonslt@0.1.1' --bin $bin
    if ($LASTEXITCODE -ne 0) { throw 'Could not install MoonSLT 0.1.1 from Mooncakes.' }

    $executable = if ($IsWindows) { 'moonslt.exe' } else { 'moonslt' }
    $cli = Join-Path $bin $executable
    $helpOutput = & $cli '--help'
    if ($LASTEXITCODE -ne 0 -or !($helpOutput -match '^Usage: moonslt ')) {
        throw 'Expected the installed CLI to print help and exit successfully.'
    }
    $invalidOutput = & $cli '--unknown-option' 2>&1
    if ($LASTEXITCODE -ne 2 -or !($invalidOutput -match '^Usage: moonslt ')) {
        throw 'Expected the installed CLI to report a usage error for an unknown option.'
    }

    $basic = Join-Path $repo 'examples/basic.slt'
    $real = Join-Path $repo 'examples/real.slt'
    $output = & $cli $basic $real
    $status = $LASTEXITCODE
    $output | Write-Host
    if ($status -ne 0 -or !($output -match '^Files passed 2, files failed 0, input errors 0$')) {
        throw "Expected two passing examples from the installed CLI (exit $status)."
    }

    Copy-Item -LiteralPath $basic -Destination (Join-Path $checkRoot '-registry.slt')
    $output = & $cli '--' '-registry.slt'
    if ($LASTEXITCODE -ne 0 -or !($output -match '^-registry\.slt: 5 records passed$')) {
        throw 'Expected the installed CLI to accept a leading hyphen after --.'
    }
    $output | Write-Host

    $adapter = Join-Path $repo 'examples/registry-adapter'
    $output = & moon -C $adapter run . --target native --deny-warn
    $status = $LASTEXITCODE
    $output | Write-Host
    if ($status -ne 0 -or !($output -match '^Adapter verified 1 record$')) {
        throw "Expected one passing record from the adapter example (exit $status)."
    }
} finally {
    Pop-Location
}
