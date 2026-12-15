///|
fn execute(db : @sqlite3.Connection, source : String) -> Unit raise {
  for tail = source[:] {
    match db.prepare_next(tail) {
      None => break
      Some((statement, rest)) => {
        defer statement.finalize()
        while statement.step() {

        }
        continue rest
      }
    }
  }
}

///|
fn query(db : @sqlite3.Connection, source : String) -> @slt.QueryResult raise {
  guard db.prepare_next(source[:]) is Some((statement, rest)) else {
    fail("query contains no SQL statement")
  }
  defer statement.finalize()
  if db.prepare_next(rest) is Some((extra, _)) {
    extra.finalize()
    fail("query contains more than one SQL statement")
  }
  let columns = statement.column_count()
  let rows = []
  while statement.step() {
    let row : Array[@slt.Cell] = []
    for index in 0..<columns {
      let cell : @sqlite3.Value = statement.column(index~)
      match cell {
        Null => row.push(Null)
        Integer(value) => row.push(Integer(value))
        Text(value) => row.push(Text(value))
        Real(value) => row.push(Real(value))
        Blob(_) => fail("SQLite query returned an unsupported value type")
      }
    }
    rows.push(row)
  }
  { columns, rows, }
}

///|
fn describe_error(error : Error) -> String {
  match error {
    @sqlite3.SqliteError(msg~, ..) => msg
    _ => error.to_string()
  }
}

///|
pub fn run(source : String) -> Int32 raise {
  let db = @sqlite3.Connection::open(":memory:")
  defer db.close()
  @slt.run(
    source,
    engine="sqlite",
    execute=sql => {
      Ok(execute(db, sql)) catch {
        error => Err(describe_error(error))
      }
    },
    query=sql => {
      Ok(query(db, sql)) catch {
        error => Err(describe_error(error))
      }
    },
  )
}
