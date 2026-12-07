///|
pub(all) enum Cell {
  Null
  Integer(Int64)
  Text(String)
}

///|
pub(all) struct QueryResult {
  columns : Int32
  rows : Array[Array[Cell]]
}

///|
pub suberror TestFailure {
  TestFailure(Int32, String)
}

///|
priv enum SortMode {
  NoSort
  RowSort
  ValueSort
}

///|
priv enum RecordKind {
  Statement(Bool)
  Query(Array[Char], SortMode)
}

///|
priv struct Record {
  kind : RecordKind
  line : Int32
  sql : String
  expected : Array[String]
}

///|
fn parse_header(
  header : StringView,
  line : Int32,
) -> RecordKind raise TestFailure {
  let tokens = header
    .replace_all(old="\t", new=" ")
    .split(" ")
    .filter(token => !token.is_empty())
    .collect()
  match tokens {
    ["statement", "ok"] => Statement(true)
    ["statement", "error"] => Statement(false)
    ["query", types, ..] if tokens.length() <= 3 => {
      let columns = []
      for ch in types {
        match ch {
          'I' | 'T' => columns.push(ch)
          _ => raise TestFailure(line, "unsupported query type: \{ch}")
        }
      }
      let order = match tokens.get(2) {
        None | Some("nosort") => NoSort
        Some("rowsort") => RowSort
        Some("valuesort") => ValueSort
        Some(other) =>
          raise TestFailure(line, "unsupported sort mode: \{other}")
      }
      Query(columns, order)
    }
    _ =>
      raise TestFailure(line, "unsupported or malformed directive: \{header}")
  }
}

///|
fn parse(
  source : String,
  tab_separated : Bool,
) -> Array[Record] raise TestFailure {
  let lines = source[:]
    .split("\n")
    .map(line => line.trim_end(chars="\r"))
    .collect()
  let records = []
  let mut i = 0
  while i < lines.length() {
    let header = lines[i].trim()
    i += 1
    if header.is_empty() || header.has_prefix("#") {
      continue
    }
    let line = i
    let kind = parse_header(header, line)
    let sql = []
    while i < lines.length() &&
          !lines[i].trim().is_empty() &&
          lines[i].trim() != "----" {
      sql.push(lines[i].to_owned())
      i += 1
    }
    guard !sql.is_empty() else { raise TestFailure(line, "missing SQL") }
    let expected = []
    if kind is Query(columns, _) {
      guard i < lines.length() && lines[i].trim() == "----" else {
        raise TestFailure(line, "missing query result separator")
      }
      i += 1
      while i < lines.length() && !lines[i].is_empty() {
        let value = lines[i]
        if value.split_once(" values hashing to ") is Some((count, hash)) &&
          !count.is_empty() &&
          count.iter().all(ch => ch >= '0' && ch <= '9') &&
          hash.length() == 32 &&
          hash
          .iter()
          .all(ch => (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f')) {
          raise TestFailure(i + 1, "hashed results are unsupported")
        }
        if tab_separated {
          let fields = value.split("\t").collect()
          guard fields.length() == columns.length() else {
            raise TestFailure(
              i + 1,
              "expected \{columns.length()} tab-separated values",
            )
          }
          for field in fields {
            expected.push(field.to_owned())
          }
        } else {
          expected.push(value.to_owned())
        }
        i += 1
      }
      guard expected.length() % columns.length() == 0 else {
        raise TestFailure(line, "expected result does not match column count")
      }
    }
    records.push({ kind, line, sql: sql.join("\n"), expected, })
  }
  if records.is_empty() {
    raise TestFailure(1, "no test records")
  }
  records
}

///|
fn render(cell : Cell, column : Char, line : Int32) -> String raise TestFailure {
  match (cell, column) {
    (Null, _) => "NULL"
    (Integer(value), 'I') => value.to_string()
    (Text(""), 'T') => "(empty)"
    (Text(value), 'T') => value
    _ => raise TestFailure(line, "query value has an unexpected type")
  }
}

///|
fn compare_values(left : String, right : String) -> Int32 {
  // Unicode code-point order matches lexicographic UTF-8 byte order.
  for pair in left.iter().zip(right.iter()) {
    let (a, b) = pair
    if a != b {
      return a.compare(b)
    }
  }
  left.length().compare(right.length())
}

///|
fn compare_rows(left : Array[String], right : Array[String]) -> Int32 {
  for index in 0..<left.length() {
    let order = compare_values(left[index], right[index])
    if order != 0 {
      return order
    }
  }
  0
}

///|
fn compare_query(
  record : Record,
  types : Array[Char],
  order : SortMode,
  result : QueryResult,
) -> Unit raise TestFailure {
  let n = types.length()
  guard result.columns == n else {
    raise TestFailure(
      record.line,
      "expected \{n} columns, got \{result.columns}",
    )
  }
  let rows = []
  for row in result.rows {
    guard row.length() == n else {
      raise TestFailure(record.line, "adapter returned an invalid row width")
    }
    let values = []
    for i in 0..<n {
      values.push(render(row[i], types[i], record.line))
    }
    rows.push(values)
  }
  if order is RowSort {
    rows.sort_by(compare_rows)
  }
  let actual = []
  for row in rows {
    for value in row {
      actual.push(value)
    }
  }
  if order is ValueSort {
    actual.sort_by(compare_values)
  }
  for i in 0..<record.expected.length().max(actual.length()) {
    let expected = record.expected.get(i)
    let observed = actual.get(i)
    if expected != observed {
      let a = expected
        .map(value => value.escape(quote=true))
        .unwrap_or("<end of result>")
      let b = observed
        .map(value => value.escape(quote=true))
        .unwrap_or("<end of result>")
      raise TestFailure(
        record.line,
        "result value \{i + 1}: expected \{a}, got \{b}\nSQL: \{record.sql}",
      )
    }
  }
}

///|
/// Run a file's records in order using a single caller-provided database session.
/// Expected values follow the specified sort order in the file.
pub fn run(
  source : String,
  execute~ : (String) -> Result[Unit, String],
  query~ : (String) -> Result[QueryResult, String],
  tab_separated~ : Bool = false,
) -> Int32 raise TestFailure {
  let records = parse(source, tab_separated)
  for record in records {
    match record.kind {
      Statement(ok) =>
        match execute(record.sql) {
          Ok(_) if !ok =>
            raise TestFailure(
              record.line,
              "expected SQL error\nSQL: \{record.sql}",
            )
          Err(error) if ok =>
            raise TestFailure(
              record.line,
              "unexpected SQL error: \{error}\nSQL: \{record.sql}",
            )
          _ => ()
        }
      Query(columns, order) =>
        match query(record.sql) {
          Ok(result) => compare_query(record, columns, order, result)
          Err(error) =>
            raise TestFailure(
              record.line,
              "query failed: \{error}\nSQL: \{record.sql}",
            )
        }
    }
  }
  records.length()
}
