///|
extern "C" fn exit_status(code : Int32) -> Unit = "exit"

///|
fn convert(value : @db.Value) -> @slt.Cell raise {
  match value {
    Null => Null
    Int(value) => Integer(value.to_int64())
    Int64(value) => Integer(value)
    Double(value) => Real(value)
    Text(value) => Text(value)
    other => fail("unsupported query result type: \{other.kind()}")
  }
}

///|
fn convert_duckdb_result(value : @db.Value) -> @slt.Cell raise {
  match value {
    Bool(value) => Text(value.to_string())
    Double(value) => Text(value.to_string())
    Numeric(value) | Time(value) | Json(value) => Text(value)
    other => convert(other)
  }
}

///|
fn run_database(
  db : &@db.Driver,
  engine : String,
  source : String,
  duckdb_results~ : Bool = false,
) -> Int32 raise {
  defer db.close()
  let convert_cell = if duckdb_results {
    convert_duckdb_result
  } else {
    convert
  }
  @slt.run(
    source,
    tab_separated=true,
    engine~,
    results_as_text=duckdb_results,
    execute=sql => {
      try {
        db.execute(sql, []) |> ignore
        Ok(())
      } catch {
        @db.Server(detail) => Err(detail.message)
        @db.QueryError(message) => Err(message)
        error => Err(error.to_string())
      }
    },
    query=sql => {
      try {
        let rows = db.query(sql, [])
        guard rows.get(0) is Some(first) else {
          return Err(
            "MoonDB Driver.query has no column metadata for an empty result",
          )
        }
        let converted = []
        for row in rows {
          let values = []
          for value in row.values {
            values.push(convert_cell(value))
          }
          converted.push(values)
        }
        Ok({ columns: first.width(), rows: converted, })
      } catch {
        error => Err(error.to_string())
      }
    },
  )
}

///|
async fn main {
  let (engine, path, duckdb_results) = match @env.args() {
    [_, "duckdb", "--duckdb-results", path] => ("duckdb", path, true)
    [_, engine, path] if path != "--duckdb-results" => (engine, path, false)
    _ => {
      @stdio.stderr.write(
        "Usage: moondb-example <sqlite|duckdb> <test-file>\n       moondb-example duckdb --duckdb-results <test-file>\n",
      )
      exit_status(2)
      return
    }
  }
  let result = try {
    let source = @fs.read_file(path).text()
    match engine {
      "sqlite" =>
        run_database(@moonsqlite.SqliteDriver::open(":memory:"), engine, source)
      "duckdb" =>
        run_database(
          @moonduckdb.DuckdbDriver::open(":memory:"),
          engine,
          source,
          duckdb_results~,
        )
      _ => fail("unknown database: \{engine}")
    }
  } catch {
    @slt.TestFailure(line, message) => {
      @stdio.stderr.write("\{engine}: \{path}:\{line}: \{message}\n")
      exit_status(1)
      return
    }
    error => {
      @stdio.stderr.write("\{engine}: \{error}\n")
      exit_status(2)
      return
    }
  }
  @stdio.stdout.write("\{engine}: \{result} records passed\n")
}
