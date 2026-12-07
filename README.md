# MoonSLT

MoonSLT runs SQLLogicTest files using a caller-provided database adapter. The first adapter uses an in-memory SQLite database for each file. The parser and result comparison live in the root MoonBit package.

## Run the SQLite example

Use MoonBit `1.0.0-rc1+3c0520448` and a C compiler.

```sh
moon run cmd/moonslt --target native -- examples/basic.slt
```

The example runs five records and checks that SQL `NULL` and an empty string produce distinct results. Changing the expected count on the last line to `2` makes the command report the file, the query line and the unequal values. Exit status `0` indicates success, `1` indicates an invalid test or failed expectation, and `2` indicates a command or input error.

The MoonDB example uses one adapter to run an upstream DuckDB test file on SQLite and DuckDB. [Cross-engine example](examples/moondb/README.md)

## Supported records

- `statement ok` and `statement error`.
- `query` with integer (`I`) and text (`T`) column types. A row's values occupy consecutive lines after `----`.
- Library callers may set `tab_separated=true` to read one expected row per line with tab-separated columns.
- `nosort`, `rowsort` and `valuesort`. Write expected values in their final comparison order.
- `NULL` and `(empty)` represent SQL NULL and an empty text value.

Each record is separated by a blank line. The current implementation reports unsupported directives such as `hash-threshold`, conditional records and labeled queries as errors. [SQLLogicTest format overview](https://duckdb.org/dev/sqllogictest/intro) · [SQLite adapter dependency](https://mooncakes.io/docs/moonbit-community/sqlite3)

## Run the unit tests

```sh
moon test --target native --deny-warn
```

The root package also runs its unit tests on JS. MIT license.
