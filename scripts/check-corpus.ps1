param(
    [string]$CorpusDirectory = (Join-Path $PSScriptRoot '../_build')
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$corpus = (New-Item -ItemType Directory -Force -Path $CorpusDirectory).FullName
$sqliteSource = 'https://raw.githubusercontent.com/gregrahn/sqllogictest/c93ac416f05635ff5cc490009add936d9753d01d/test'
$duckdbSource = 'https://raw.githubusercontent.com/duckdb/duckdb/08e34c447bae34eaee3723cac61f2878b6bdf787/test'
$previousDuckdbLibrary = $env:MOONDUCKDB_LIBRARY

function Get-PinnedFile($Url, $Name, $Sha256) {
    $destination = Join-Path $corpus $Name
    $download = !(Test-Path -LiteralPath $destination -PathType Leaf)
    $candidate = $destination
    if ($download) {
        $candidate = "$destination.download"
        Invoke-WebRequest -Uri $Url -OutFile $candidate -TimeoutSec 90 -MaximumRetryCount 2 -RetryIntervalSec 2
    }
    if ((Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash -ne $Sha256) {
        throw "SHA-256 mismatch for $candidate"
    }
    if ($download) { Move-Item -LiteralPath $candidate -Destination $destination }
    return $destination
}

function Invoke-CorpusCase([string[]]$MoonArguments, [int]$ExpectedCount) {
    $output = & moon @MoonArguments
    $status = $LASTEXITCODE
    $output | Write-Host
    if ($status -ne 0 -or !($output -match ": $ExpectedCount records passed$")) {
        throw "Expected $ExpectedCount passing records from moon $($MoonArguments -join ' ') (exit $status)"
    }
}

function Test-CliArguments([string]$Cli) {
    foreach ($flag in @('-h', '--help')) {
        $output = & $Cli $flag
        if ($LASTEXITCODE -ne 0 -or !($output -match '^Usage: moonslt ')) {
            throw "Expected usage on stdout and exit status 0 for $flag."
        }
    }

    $output = & $Cli '--unknown-option' 2>&1
    if ($LASTEXITCODE -ne 2 -or !($output -match '^Usage: moonslt ')) {
        throw 'Expected a usage error for an unknown option.'
    }

    Set-Content -LiteralPath (Join-Path $corpus '-literal.slt') -Value @('query I', 'SELECT 1', '----', '1')
    Push-Location $corpus
    try {
        $output = & $Cli '--' '-literal.slt'
        if ($LASTEXITCODE -ne 0 -or !($output -match '^-literal\.slt: 1 records passed$')) {
            throw 'Expected the file after -- to run even with a leading dash.'
        }
    } finally {
        Pop-Location
    }
}

function Test-CliBatch([string]$Cli) {
    $directory = Join-Path $corpus 'cli-batch'
    $nested = Join-Path $directory 'nested'
    New-Item -ItemType Directory -Force -Path $nested | Out-Null
    Set-Content -LiteralPath (Join-Path $directory '01-wrong.slt') -Value @('query I', 'SELECT 1', '----', '2')
    Set-Content -LiteralPath (Join-Path $directory 'ignored.txt') -Value 'not a test'
    Set-Content -LiteralPath (Join-Path $nested '02-passing.test') -Value @('query I', 'SELECT 1', '----', '1')
    $output = & $cli $directory 'examples/basic.slt' 2>&1
    $status = $LASTEXITCODE
    $output | Write-Host
    if ($status -ne 1 -or !($output -match '01-wrong\.slt:1: result value 1:') -or
        !($output -match 'Files passed 2, files failed 1, input errors 0')) {
        throw 'Unexpected batch result for a failed expectation.'
    }

    $missing = Join-Path $directory 'missing.slt'
    $output = & $cli $missing $directory 2>&1
    $status = $LASTEXITCODE
    $output | Write-Host
    if ($status -ne 2 -or !($output -match 'missing\.slt:') -or
        !($output -match 'Files passed 1, files failed 1, input errors 1')) {
        throw 'Unexpected batch result for a missing input.'
    }

    $output = & $cli '--format' 'json' 'examples/basic.slt' 2>&1
    $status = $LASTEXITCODE
    $report = ($output -join "`n") | ConvertFrom-Json
    if ($status -ne 0 -or $report.schema_version -ne 1 -or $report.files.Count -ne 1 -or
        $report.files[0].path -ne 'examples/basic.slt' -or $report.files[0].status -ne 'passed' -or
        $report.files[0].records_passed -ne 5 -or $report.summary.passed -ne 1 -or
        $report.summary.failed -ne 0 -or $report.summary.input_errors -ne 0) {
        throw 'Unexpected JSON report for one passing test file.'
    }

    $output = & $cli '--format' 'json' $missing $directory 2>&1
    $status = $LASTEXITCODE
    $report = ($output -join "`n") | ConvertFrom-Json
    $inputError = $report.files | Where-Object status -eq 'input_error'
    $failed = $report.files | Where-Object status -eq 'failed'
    $passed = $report.files | Where-Object status -eq 'passed'
    if ($status -ne 2 -or $report.files.Count -ne 3 -or $report.summary.passed -ne 1 -or
        $report.summary.failed -ne 1 -or $report.summary.input_errors -ne 1 -or
        $inputError.status -ne 'input_error' -or $inputError.path -ne $missing -or !$inputError.message -or
        $failed.status -ne 'failed' -or [IO.Path]::GetFileName($failed.path) -ne '01-wrong.slt' -or
        $failed.line -ne 1 -or $failed.message -notmatch 'expected "2", got "1"' -or
        $passed.status -ne 'passed' -or [IO.Path]::GetFileName($passed.path) -ne '02-passing.test' -or
        $passed.records_passed -ne 1) {
        throw 'Unexpected JSON report for a batch with a test failure and an input error.'
    }
}

Push-Location $repo
try {
    $selects = @(
        @('e93b83d64d06f78aee0e690455b6c604e86ad9a339f77d927a782cefb6b0e1d5', 1031),
        @('a8ecc3d206c4d4b2cd6a154c18999e558ec97168cd7e327a4369e23aaf31be64', 1031),
        @('d5c321683bfe903c9be95ebe80a8d23da4d8f4a39193b2087dbc34cb4e137623', 3351),
        @('155ff6bb9bbf7c2dcf1e5659bb1688dec5dab58126f8dc66d23dcae6df43f59e', 3857),
        @('049a5d0bf90999c56db2d5880ef28febdc88906526f87069cc96af9f84c99869', 1436)
    )
    $sqlite = @('run', 'cmd/moonslt', '--target', 'native', '--release', '--')
    for ($i = 0; $i -lt $selects.Length; $i++) {
        $name = "select$($i + 1).test"
        $fixture = Get-PinnedFile "$sqliteSource/$name" "original-$name" $selects[$i][0]
        Invoke-CorpusCase ($sqlite + $fixture) $selects[$i][1]
    }
    $additionalSqliteCases = @(
        @('evidence/in2.test', '2002fcdee665882916dea3de6172ba0ae9b5aae704d661d8f7daa810e1222383', 53),
        @('index/random/1000/slt_good_4.test', '33edf5431dfb42df5f8133e89a795592f3bbe6f5ca0c6c09b8fa1bce61b26c3d', 1032),
        @('random/groupby/slt_good_13.test', '3947e40e43d77a7fa87789d2f0ba625ad7f9334a71689063577b0a3a6d76cc02', 3182),
        @('random/aggregates/slt_good_129.test', '8edbe93c61baab1aace825b966983e45a558e330c8666dcd32c342fbeef647cf', 802),
        @('evidence/slt_lang_replace.test', '4c385d89f22e3e168a3f2e173d2fcd69faf13ca51942e9687e0d0207d0052ed9', 14),
        @('evidence/slt_lang_dropview.test', 'b57fde4c9d87bda2aa71c52c0fc45c0484e6fea68aae112dafc213feaecdf087', 13)
    )
    foreach ($case in $additionalSqliteCases) {
        $relativePath, $sha256, $expectedCount = $case
        $name = [IO.Path]::GetFileName($relativePath)
        $fixture = Get-PinnedFile "$sqliteSource/$relativePath" "original-$name" $sha256
        Invoke-CorpusCase ($sqlite + $fixture) $expectedCount
    }
    $fixture = Get-PinnedFile "$sqliteSource/evidence/slt_lang_aggfunc.test" 'original-slt_lang_aggfunc.test' '2a9d602e33c76766cba21d2f9a0e6ffda286f76445950ab187b544276c37abc9'
    Invoke-CorpusCase ($sqlite + @('--legacy-sum-overflow-line', '480', $fixture)) 80
    Invoke-CorpusCase ($sqlite + 'examples/basic.slt') 5
    Invoke-CorpusCase ($sqlite + 'examples/real.slt') 3
    $cli = (Resolve-Path -LiteralPath '_build/native/release/build/cmd/moonslt/moonslt.exe').Path
    Test-CliArguments $cli
    Test-CliBatch $cli

    if ($IsWindows) {
        $asset = 'libduckdb-windows-amd64.zip'
        $assetSha = '74e73afd3b010c6f310e14a961fff679f876952bc196f82584b0e2e76d11a91f'
        $libraryName = 'duckdb.dll'
    } elseif ($IsLinux) {
        $asset = 'libduckdb-linux-amd64.zip'
        $assetSha = '838d98a85e697bab9935010c88a8c67d3312ccedcab4cb4a0ba01da65113bb70'
        $libraryName = 'libduckdb.so'
    } else {
        throw 'This corpus check uses the Windows and Linux x64 DuckDB releases.'
    }
    $archive = Get-PinnedFile "https://github.com/duckdb/duckdb/releases/download/v1.5.4/$asset" "duckdb-official-v1.5.4-$asset" $assetSha
    $libraryDirectory = (New-Item -ItemType Directory -Force -Path (Join-Path $corpus 'ci-duckdb-v1.5.4')).FullName
    $library = Join-Path $libraryDirectory $libraryName
    $zip = [System.IO.Compression.ZipFile]::OpenRead($archive)
    try {
        $entry = $zip.GetEntry($libraryName)
        if ($null -eq $entry) { throw "Missing $libraryName in $archive" }
        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $library, $true)
    } finally {
        $zip.Dispose()
    }
    $env:MOONDUCKDB_LIBRARY = $library
    $moondb = @('-C', 'examples/moondb', 'run', '.', '--target', 'native', '--')
    $fixture = Get-PinnedFile "$duckdbSource/sql/setops/test_union_subquery.test" 'upstream-union-subquery.test' 'b0fb534e15034e89eadf47077bc79f3490ff6940ef694753e6b8cff34ebbd3e8'
    foreach ($engine in @('sqlite', 'duckdb')) {
        Invoke-CorpusCase ($moondb + @($engine, $fixture)) 3
    }
    $duckdb = $moondb + @('duckdb', '--duckdb-results')
    $fixture = Get-PinnedFile "$duckdbSource/sql/catalog/test_catalog_errors.test" 'upstream-duckdb-catalog-errors.test' '6665ffdd5fb9bf558895a8c50bbf974eaeb027e607b24682d2d29006a6ca270d'
    Invoke-CorpusCase ($duckdb + $fixture) 20
    $fixture = Get-PinnedFile "$duckdbSource/optimizer/pullup_filters.test" 'upstream-duckdb-pullup-filters.test' '267e92c59df7051f4813564d7f54efe7fe024a00d0b70622a6845170bc16bbce'
    Invoke-CorpusCase ($duckdb + $fixture) 22
} finally {
    $env:MOONDUCKDB_LIBRARY = $previousDuckdbLibrary
    Pop-Location
}
