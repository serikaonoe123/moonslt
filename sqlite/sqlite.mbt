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
fn query(
  db : @sqlite3.Connection,
  source : String,
  allow_sum_overflow~ : Bool = false,
) -> @slt.QueryResult raise {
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
  while step(statement, allow_sum_overflow && rows.is_empty()) {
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
fn step(
  statement : @sqlite3.Statement,
  allow_sum_overflow : Bool,
) -> Bool raise @sqlite3.SqliteError {
  statement.step() catch {
    @sqlite3.SqliteError(code=Error, extended=None, msg="integer overflow") if allow_sum_overflow => {
      // Finalizing the failed statement can report the same step error again.
      statement.finalize() catch {
        @sqlite3.SqliteError(code=Error, extended=None, msg="integer overflow") =>
          ()
        error => raise error
      }
      false
    }
    error => raise error
  }
}

///|
fn sql_words(text : StringView) -> Array[StringView] {
  text.split(" ").filter(word => !word.is_empty()).collect()
}

///|
fn is_identifier(text : StringView) -> Bool {
  guard text is [first, .. rest] &&
    (first.is_ascii_alphabetic() || first == '_') else {
    return false
  }
  rest
  .iter()
  .all(ch => ch.is_ascii_alphabetic() || ch.is_ascii_digit() || ch == '_')
}

///|
fn is_plain_sum(
  db : @sqlite3.Connection,
  source : String,
) -> Bool raise @sqlite3.SqliteError {
  let normalized = String::from_iter(
    source.iter().map(ch => if ch.is_ascii_whitespace() { ' ' } else { ch }),
  ).to_lower()
  let sql = normalized[:].trim()
  let body = sql.strip_suffix(";").unwrap_or(sql)
  guard body.split_once("(") is Some((head, rest)) &&
    sql_words(head) is ["select", "sum"] &&
    rest.split_once(")") is Some((column, tail)) &&
    sql_words(tail) is ["from", table] else {
    return false
  }
  let column = column.trim()
  guard is_identifier(column) && is_identifier(table) else { return false }

  // A view or generated column could raise the same overflow before SUM runs.
  let metadata = db.prepare(
    (
      #|SELECT t.type = 'table' AND coalesce(c.hidden = 0, 0)
      #|FROM pragma_table_list() AS t
      #|LEFT JOIN pragma_table_xinfo(t.name, t.schema) AS c ON c.name = ?2 COLLATE NOCASE
      #|WHERE t.name = ?1 COLLATE NOCASE
    ),
  )
  defer metadata.finalize()
  metadata.bind(index=1, table.to_owned())
  metadata.bind(index=2, column.to_owned())
  guard metadata.step() else { return false }
  let ordinary_column : Int64 = metadata.column(index=0)
  ordinary_column == 1L && !metadata.step()
}

///|
fn describe_error(error : Error) -> String {
  match error {
    @sqlite3.SqliteError(msg~, ..) => msg
    _ => error.to_string()
  }
}

///|
/// Optionally accept the legacy empty result for a plain `SUM(column)` overflow
/// at the specified `query R` header line.
pub fn run(source : String, legacy_sum_overflow_line? : Int32) -> Int32 raise {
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
    query_expect_empty=(sql, line, columns) => {
      try {
        let allow_sum_overflow = legacy_sum_overflow_line == Some(line) &&
          columns is ['R'] &&
          is_plain_sum(db, sql)
        Ok(query(db, sql, allow_sum_overflow~))
      } catch {
        error => Err(describe_error(error))
      }
    },
  )
}
