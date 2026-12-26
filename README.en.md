# MoonSLT

[简体中文](README.md)

MoonSLT runs SQLLogicTest files using a caller-provided database adapter. The first adapter uses an in-memory SQLite database for each file. The parser and result comparison live in the root MoonBit package.

## Run the SQLite example

Use MoonBit `1.0.0-rc1+3c0520448` and a C compiler.

### Install from Mooncakes

Download `basic.slt` into the current directory, then install and run the CLI. [Example file](https://raw.githubusercontent.com/serikaonoe123/moonslt/a3f91bed9a7222c355a5cd47a486afe07d5360bc/examples/basic.slt) · [Mooncakes package](https://mooncakes.io/docs/serikaonoe123/moonslt)

```sh
moon install serikaonoe123/moonslt/cmd/moonslt --bin ./bin
./bin/moonslt basic.slt
```

In Windows PowerShell, run `.\bin\moonslt.exe basic.slt`. The example prints `basic.slt: 5 records passed` on success.

### Run from source

Clone the repository and run the example from its root directory.

```sh
git clone https://github.com/serikaonoe123/moonslt.git
cd moonslt
moon run cmd/moonslt --target native -- examples/basic.slt
```

The example runs five records and checks that SQL `NULL` and an empty string produce distinct results. Changing the expected count on the last line to `2` makes the command report the file, the query line and the unequal values. Exit status `0` indicates success, `1` indicates an invalid test or failed expectation, and `2` indicates a command or input error.

Pass multiple paths to run a batch. Directory inputs recursively collect `.slt` and `.test` files. Each file uses its own SQLite database.

```sh
moon run cmd/moonslt --target native -- examples/basic.slt examples/real.slt
moon run cmd/moonslt --target native -- examples/
```

The CLI continues through the batch and prints the number of passing files, failing files and input errors. If any input fails to open, the batch exits with status `2`. A batch with test failures and readable inputs exits with status `1`. The `--legacy-sum-overflow-line` option selects a line in one explicit test file.

When running from source, use `moon run cmd/moonslt --target native -- --help` to print the usage. Place `--` before the file list and quote filenames beginning with a hyphen, as in `moon run cmd/moonslt --target native -- -- '-case.slt'`.

### JSON reports

When running from source, put `--format json` before the file list or other options to write a single JSON report to stdout. The CLI uses the same exit codes as text mode.

```sh
moon run cmd/moonslt --target native -- --format json examples/basic.slt
```

The report sets `schema_version` to `1` and gives the `passed`, `failed`, and `input_errors` counts under `summary`. Each item in `files` has a `path` and `status`. A `passed` item includes `records_passed`, a `failed` item includes `line` and `message`, and an `input_error` item includes `message`. The CLI writes diagnostics for invalid command arguments to stderr.

The MoonDB example uses one adapter to run an upstream DuckDB test file on SQLite and DuckDB. [Cross-engine example](examples/moondb/README.en.md)

## Use MoonSLT in a MoonBit project

Run `moon add serikaonoe123/moonslt` in your project and add `"serikaonoe123/moonslt" @slt` to the importing package's `moon.pkg`. Call `@slt.run` with an `execute` callback for statements and a `query` callback that returns the column count and rows. Supply the actual column count even when a query returns zero rows.

The minimal example in the repository depends on the published `0.1.1` release. Its query callback handles `SELECT 42` and shows how to return a typed result. It prints `Adapter verified 1 record`. [Example source](examples/registry-adapter/main.mbt)

```sh
moon -C examples/registry-adapter run . --target native
```

## Supported records

- `statement ok` and `statement error`. An optional `----` block under `statement error` checks that the database error contains the supplied literal text, including line breaks. An omitted or empty block accepts any SQL error. [DuckDB error verification](https://www.duckdb.org/docs/1.4/dev/sqllogictest/result_verification#error-verification)
- In an error block, `<REGEX>:` and `<!REGEX>:` require or forbid a match against the entire error message. A dot matches newlines. Patterns use MoonBit's regex syntax, which uses forms such as `[[:digit:]]` for digit classes. [MoonBit regex syntax](https://mooncakes.io/docs/moonbitlang/core/string)
- The same markers can be used for an individual expected query value, including a field within a tab-separated row. Matching uses the rendered cell after any requested sorting. Query labels compare the actual results of those queries. [DuckDB result verification](https://duckdb.org/docs/2.0/dev/sqllogictest/result_verification#regex)
- `query` with integer (`I`), text (`T`) and real (`R`) column types. A row's values occupy consecutive lines after `----`.
- An `I` column renders signed 64-bit integers. Real results such as `AVG()` truncate toward zero, and text results use the signed decimal prefix after leading ASCII whitespace. Text without a decimal prefix renders as `0`. Both conversions clamp to the signed 64-bit range. `NaN` raises a comparison error.
- A `T` column can render an integer result as decimal text, as in the original SQLite suite.
- An `R` column converts integers to binary64 and renders numbers with three decimal places. Exact halfway values round away from zero. At magnitudes of `1e13` and above, MoonSLT uses SQLite 3.49.1's 16-significant-digit rounding and preserves the full fixed-point output. [Real-value example](examples/real.slt) · [SQLite printf](https://www.sqlite.org/printf.html)
- With `tab_separated=true`, each result block supports either one value per line in row order or one tab-separated row per line. A tab anywhere in the block selects the tab-separated layout for that block. [DuckDB result layouts](https://duckdb.org/docs/lts/dev/sqllogictest/result_verification#row-wise-vs-value-wise-result-ordering)
- `nosort`, `rowsort` and `valuesort`. Write expected values in their final comparison order.
- `NULL` and `(empty)` represent SQL NULL and an empty text value.
- A result block can contain `N values hashing to <md5>`. MoonSLT counts the rendered values and hashes the sorted result with one UTF-8 line per value. An explicit `hash-threshold N` applies to subsequent queries and selects the hash format when the value count exceeds `N`. A threshold of zero selects inline results. Files without a threshold use the format declared in each result block.

Each record is separated by a blank line. Put `skipif <engine>` or `onlyif <engine>` immediately before the record. Multiple conditions must all allow the record to run. Engine names are case-insensitive. The SQLite CLI supplies `sqlite`. Library callers supply the optional `engine` argument for files with conditions.

Directive lines accept trailing `#` comments after whitespace, as used by the original test corpus. SQL and expected result lines retain their literal `#` characters.

Append a label after a query's sort mode to require matching result digests within the file. A skipped labeled query can establish the digest from its declared expectation. An active `halt` ends the file. The CLI count covers executed statements and queries. [Original SQLLogicTest implementation](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/src/sqllogictest.c) · [SQLite adapter dependency](https://mooncakes.io/docs/moonbit-community/sqlite3)

## Run the unit tests

```sh
moon test --target native --deny-warn
```

The root package also runs its unit tests on JS. MIT license.

GitHub Actions checks formatting and runs the Native, JS, Wasm and Wasm-GC suites on Windows and Linux x64. It also unpacks the Mooncakes candidate archive, builds the native CLI from the extracted source, and runs both SQLite examples. From a Git checkout, repeat the archive check with `pwsh -File scripts/check-package.ps1` using PowerShell 7 and the pinned MoonBit toolchain. [CI runs](https://github.com/serikaonoe123/moonslt/actions/workflows/ci.yml)

CI also installs the published `0.1.1` package from Mooncakes, checks the command-line options, and runs both SQLite examples and the standalone library example. From the repository root, repeat this check with `pwsh -File scripts/check-registry.ps1`.

The corpus check verifies the SHA-256 of each fixture and the DuckDB release archive before use. From the checkout, build the release CLI with `moon build cmd/moonslt --target native --release` and run `pwsh -File scripts/check-corpus.ps1` to repeat the check.

## Verify the original SQLite test corpus

The original `select1.test` fixture passed with 1,031 records, including 909 MD5 assertions. The download below uses a fixed revision. [Source fixture](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/test/select1.test) · [Fixture license](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/COPYRIGHT.md) · [MoonBit MD5 dependency](https://mooncakes.io/docs/gmlewis/md5)

```powershell
New-Item -ItemType Directory -Path _build -Force | Out-Null
curl.exe --fail --location --output _build/original-select1.test https://raw.githubusercontent.com/gregrahn/sqllogictest/c93ac416f05635ff5cc490009add936d9753d01d/test/select1.test
Get-FileHash -Algorithm SHA256 -LiteralPath _build/original-select1.test
moon run cmd/moonslt --target native -- _build/original-select1.test
```

The fixture SHA-256 is `e93b83d64d06f78aee0e690455b6c604e86ad9a339f77d927a782cefb6b0e1d5`.

The same SQLite command passed 10,706 records across `select1.test` through `select5.test`, including 3,320 labeled queries in `select3.test`. It also passed the `REPLACE` and `DROP VIEW` evidence files, which cover conditional `halt` and shared labels in small files. [SELECT fixtures](https://github.com/gregrahn/sqllogictest/tree/c93ac416f05635ff5cc490009add936d9753d01d/test) · [Evidence fixtures](https://github.com/gregrahn/sqllogictest/tree/c93ac416f05635ff5cc490009add936d9753d01d/test/evidence)

CI runs 5,069 records from `in2.test`, `slt_good_4.test`, `slt_good_13.test`, and `slt_good_129.test` at the same revision to check trailing directive comments on Windows and Linux. The same check also runs the `REPLACE` and `DROP VIEW` fixtures. [Original corpus](https://github.com/gregrahn/sqllogictest/tree/c93ac416f05635ff5cc490009add936d9753d01d/test)

The original aggregation evidence file declares an empty result for an overflowing `SUM()` on line 480. The original SQLite runner stopped collecting rows when `sqlite3_step()` returned the error. MoonSLT reports `integer overflow` by default. [Aggregation evidence](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/test/evidence/slt_lang_aggfunc.test) · [Original SQLite runner](https://github.com/gregrahn/sqllogictest/blob/c93ac416f05635ff5cc490009add936d9753d01d/src/slt_sqlite.c)

To verify all 80 records in the unmodified fixture with its legacy expectation, select the affected `query R` header line explicitly.

```powershell
New-Item -ItemType Directory -Path _build -Force | Out-Null
curl.exe --fail --location --output _build/original-slt_lang_aggfunc.test https://raw.githubusercontent.com/gregrahn/sqllogictest/c93ac416f05635ff5cc490009add936d9753d01d/test/evidence/slt_lang_aggfunc.test
Get-FileHash -Algorithm SHA256 -LiteralPath _build/original-slt_lang_aggfunc.test
moon run cmd/moonslt --target native -- --legacy-sum-overflow-line 480 _build/original-slt_lang_aggfunc.test
```

The fixture SHA-256 is `2a9d602e33c76766cba21d2f9a0e6ffda286f76445950ab187b544276c37abc9`. The option applies only to an inline empty `R` result for `SELECT SUM(column) FROM table` using an ordinary table column, when SQLite reports `integer overflow` before returning any rows. Other query errors still fail the test.
