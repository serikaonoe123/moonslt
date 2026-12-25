# Run an upstream SQL fixture on SQLite and DuckDB

[简体中文](README.md)

This example connects MoonSLT to MoonDB's existing `Driver` interface once. MoonDB supplies the SQLite and DuckDB drivers. The pinned DuckDB fixture covers table creation, insertion and a two-column `UNION ALL` query with aliases. Both drivers ran the original fixture on Windows. [MoonDB](https://github.com/moonbitstack/moondb) · [Upstream fixture](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/setops/test_union_subquery.test) · [Upstream MIT license](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/LICENSE)

Run these commands from the repository root in PowerShell with MoonBit `1.0.0-rc1+3c0520448` and a C compiler. Set `MOONDUCKDB_LIBRARY` to the path of the official DuckDB v1.5.4 `duckdb.dll` from the x64 Windows archive. [DuckDB v1.5.4 binaries](https://github.com/duckdb/duckdb/releases/tag/v1.5.4)

```powershell
curl.exe --fail --location --output upstream-union-subquery.test https://raw.githubusercontent.com/duckdb/duckdb/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/setops/test_union_subquery.test
Get-FileHash -Algorithm SHA256 -LiteralPath upstream-union-subquery.test
$fixture = (Resolve-Path -LiteralPath upstream-union-subquery.test).Path
moon update
moon -C examples/moondb run . --target native -- sqlite $fixture
moon -C examples/moondb run . --target native -- duckdb $fixture
```

The SHA-256 is `b0fb534e15034e89eadf47077bc79f3490ff6940ef694753e6b8cff34ebbd3e8`. Each command should report three passing records. For a negative control, copy the fixture and change the second column of the last expected row from `2` to `3`. Use the copy as the input. Each command exits with status `1` and points to the SQL record and differing value.

MoonDB's CI already builds its native SQLite driver and fetches the DuckDB shared library for the native DuckDB job. A trial integration can run this fixture alongside its existing driver contract tests. [MoonDB CI](https://github.com/moonbitstack/moondb/blob/master/.github/workflows/ci.yml)

This example exercises nonempty integer and text results. MoonDB's `Driver.query` returns its column names on each row. An empty result therefore has no column metadata, so this adapter reports an explicit error if it encounters one. The main repository's SQLite CLI reads column metadata from the prepared statement and supports empty results.

## Verify DuckDB error messages

The original table-creation fixture uses `statement error` with both empty blocks and literal error messages. All four records pass on DuckDB v1.5.4. [Upstream fixture](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/catalog/test_incorrect_table_creation.test)

```powershell
New-Item -ItemType Directory -Path _build -Force | Out-Null
curl.exe --fail --location --output _build/upstream-duckdb-incorrect-table-creation.test https://raw.githubusercontent.com/duckdb/duckdb/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/catalog/test_incorrect_table_creation.test
Get-FileHash -Algorithm SHA256 -LiteralPath _build/upstream-duckdb-incorrect-table-creation.test
$fixture = (Resolve-Path -LiteralPath _build/upstream-duckdb-incorrect-table-creation.test).Path
moon -C examples/moondb run . --target native -- duckdb $fixture
```

The fixture SHA-256 is `a32cde6683a61d0e19cdc3605c1e15108000231907e3e6865716b53efa4e349d`.

The catalog fixture from the same revision exercises both literal and regex error blocks. All 20 records pass on DuckDB v1.5.4. To repeat the validation, use the same commands with `test/sql/catalog/test_catalog_errors.test`. Its SHA-256 is `6665ffdd5fb9bf558895a8c50bbf974eaeb027e607b24682d2d29006a6ca270d`. [Upstream catalog fixture](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/catalog/test_catalog_errors.test)

## Verify DuckDB query plans

With `--duckdb-results`, the query header supplies the column count. The adapter renders scalar values as text for comparison, including the two text columns in DuckDB's `EXPLAIN` output. Floating-point values use MoonBit's decimal string conversion. The unmodified upstream filter-pullup fixture passes all 22 records on DuckDB v1.5.4. [DuckDB result verification](https://duckdb.org/docs/lts/dev/sqllogictest/result_verification) · [Upstream filter-pullup fixture](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/optimizer/pullup_filters.test)

```powershell
New-Item -ItemType Directory -Path _build -Force | Out-Null
curl.exe --fail --location --output _build/upstream-duckdb-pullup-filters.test https://raw.githubusercontent.com/duckdb/duckdb/08e34c447bae34eaee3723cac61f2878b6bdf787/test/optimizer/pullup_filters.test
Get-FileHash -Algorithm SHA256 -LiteralPath _build/upstream-duckdb-pullup-filters.test
$fixture = (Resolve-Path -LiteralPath _build/upstream-duckdb-pullup-filters.test).Path
moon -C examples/moondb run . --target native -- duckdb --duckdb-results $fixture
```

The fixture SHA-256 is `267e92c59df7051f4813564d7f54efe7fe024a00d0b70622a6845170bc16bbce`.

## Empty-result compatibility experiment

A local MoonDB patch adds `Driver.query_result`. The SQLite and DuckDB drivers preserve column names from the same execution that produces the rows. MoonSLT uses the length of that column list to check the query header.

The published MoonDB `0.5.0`, moonsqlite `0.5.0`, and moonduckdb `0.2.0` packages still expose column names through result rows in `query` and `query_stream`. A zero-row result supplies no column count for the adapter to check. [MoonDB API](https://mooncakes.io/docs/moonbitstack/moondb)

On Windows, both patched drivers passed the unmodified DuckDB empty-table fixture. Changing its `query I` header to `query II` made both report that line 8 expected two columns and got one. The earlier UNION fixture still passed. This experiment uses the local MoonDB revision `3d8599e`. The published-driver example above uses its existing dependency versions. [Empty-table test fixture](https://github.com/duckdb/duckdb/blob/08e34c447bae34eaee3723cac61f2878b6bdf787/test/sql/select/test_select_empty_table.test)
