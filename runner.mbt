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
  HashThreshold(Int32)
}

///|
priv enum Expected {
  Values(Array[String])
  Hashed(Int32, String)
}

///|
priv struct Record {
  kind : RecordKind
  line : Int32
  sql : String
  expected : Expected
  hash_threshold : Int32?
}

///|
fn count_token(token : StringView, line : Int32) -> Int32 raise TestFailure {
  guard !token.is_empty() && token.iter().all(ch => ch >= '0' && ch <= '9') else {
    raise TestFailure(line, "expected a non-negative decimal count")
  }
  @string.parse_int(token) catch {
    _ => raise TestFailure(line, "decimal count is out of range")
  }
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
    ["hash-threshold", threshold] => HashThreshold(count_token(threshold, line))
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
  let mut hash_threshold = None
  while i < lines.length() {
    let header = lines[i].trim()
    i += 1
    if header.is_empty() || header.has_prefix("#") {
      continue
    }
    let line = i
    let kind = parse_header(header, line)
    if kind is HashThreshold(threshold) {
      hash_threshold = Some(threshold)
      continue
    }
    let sql = []
    while i < lines.length() &&
          !lines[i].trim().is_empty() &&
          lines[i].trim() != "----" {
      sql.push(lines[i].to_owned())
      i += 1
    }
    guard !sql.is_empty() else { raise TestFailure(line, "missing SQL") }
    let mut expected = Values([])
    if kind is Query(columns, _) {
      guard i < lines.length() && lines[i].trim() == "----" else {
        raise TestFailure(line, "missing query result separator")
      }
      i += 1
      if lines.get(i) is Some(value) &&
        value.split_once(" values hashing to ") is Some((count, hash)) &&
        !count.is_empty() &&
        count.iter().all(ch => ch >= '0' && ch <= '9') &&
        hash.length() == 32 &&
        hash
        .iter()
        .all(ch => (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f')) {
        let count = count_token(count, i + 1)
        guard count % columns.length() == 0 else {
          raise TestFailure(
            i + 1,
            "hashed value count does not match column count",
          )
        }
        expected = Hashed(count, hash.to_owned())
        i += 1
        guard i == lines.length() || lines[i].is_empty() else {
          raise TestFailure(
            i + 1,
            "hashed result must occupy the whole result block",
          )
        }
      } else {
        let values = []
        while i < lines.length() && !lines[i].is_empty() {
          let value = lines[i]
          if tab_separated {
            let fields = value.split("\t").collect()
            guard fields.length() == columns.length() else {
              raise TestFailure(
                i + 1,
                "expected \{columns.length()} tab-separated values",
              )
            }
            for field in fields {
              values.push(field.to_owned())
            }
          } else {
            values.push(value.to_owned())
          }
          i += 1
        }
        guard values.length() % columns.length() == 0 else {
          raise TestFailure(line, "expected result does not match column count")
        }
        expected = Values(values)
      }
    }
    records.push({ kind, line, sql: sql.join("\n"), expected, hash_threshold, })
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
  if record.hash_threshold is Some(threshold) {
    let hash_required = threshold > 0 && actual.length() > threshold
    if hash_required != (record.expected is Hashed(_, _)) {
      raise TestFailure(
        record.line,
        "result format disagrees with hash-threshold \{threshold} for \{actual.length()} values",
      )
    }
  }
  let expected_values = match record.expected {
    Values(values) => values
    Hashed(expected_count, expected_hash) => {
      guard actual.length() == expected_count else {
        raise TestFailure(
          record.line,
          "expected \{expected_count} hashed values, got \{actual.length()}\nSQL: \{record.sql}",
        )
      }
      let digest = @md5.Digest::new()
      for value in actual {
        for byte in @utf8.encode(value) {
          digest.write(byte)
        }
        digest.write(b'\n')
      }
      let observed = digest.check_sum()
      if observed != expected_hash {
        raise TestFailure(
          record.line,
          "result hash: expected \{expected_hash}, got \{observed} (\{expected_count} values)\nSQL: \{record.sql}",
        )
      }
      return
    }
  }
  for i in 0..<expected_values.length().max(actual.length()) {
    let expected = expected_values.get(i)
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
      HashThreshold(_) => ()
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
