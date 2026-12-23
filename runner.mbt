///|
pub(all) enum Cell {
  Null
  Integer(Int64)
  Real(Double)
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
  StatementOk
  StatementError(ErrorExpectation?)
  Query(Array[Char], SortMode, String?)
  HashThreshold(Int32)
  Halt
}

///|
priv enum ErrorExpectation {
  Literal(String)
  Pattern(RegexExpectation)
}

///|
priv struct RegexExpectation {
  source : String
  regex : @string.Regex
  negated : Bool
}

///|
priv enum Expected {
  Values(Array[String], patterns~ : Map[Int32, RegexExpectation]?)
  Hashed(Int32, String)
}

///|
priv struct Record {
  kind : RecordKind
  line : Int32
  sql : String
  expected : Expected
  hash_threshold : Int32?
  skipped : Bool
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
  tokens : Array[StringView],
  header : StringView,
  line : Int32,
  skipped : Bool,
) -> RecordKind raise TestFailure {
  match tokens {
    ["statement", "ok"] => StatementOk
    ["statement", "error"] => StatementError(None)
    ["hash-threshold", threshold] => HashThreshold(count_token(threshold, line))
    ["halt"] => Halt
    ["query", types, ..] if tokens.length() <= 4 => {
      let columns = []
      for ch in types {
        match ch {
          'I' | 'T' | 'R' => columns.push(ch)
          _ if skipped => columns.push(ch)
          _ => raise TestFailure(line, "unsupported query type: \{ch}")
        }
      }
      let order = match tokens.get(2) {
        None | Some("nosort") => NoSort
        Some("rowsort") => RowSort
        Some("valuesort") => ValueSort
        Some(_) if skipped => NoSort
        Some(other) =>
          raise TestFailure(line, "unsupported sort mode: \{other}")
      }
      Query(columns, order, tokens.get(3).map(label => label.to_owned()))
    }
    _ =>
      raise TestFailure(line, "unsupported or malformed directive: \{header}")
  }
}

///|
fn regex_pattern(text : StringView) -> (StringView, Bool)? {
  match text.strip_prefix("<REGEX>:") {
    Some(pattern) => Some((pattern, false))
    None => text.strip_prefix("<!REGEX>:").map(pattern => (pattern, true))
  }
}

///|
fn compile_regex(
  pattern : StringView,
  negated : Bool,
) -> RegexExpectation raise {
  // Compose the anchors as separate expressions so invalid user patterns
  // cannot change the grouping of the full-string match.
  let regex = @string.Regex("^") + @string.Regex(pattern) + @string.Regex("$")
  { source: pattern.to_owned(), regex, negated, }
}

///|
fn RegexExpectation::accepts(
  self : RegexExpectation,
  observed : String,
) -> Bool {
  (self.regex.execute(observed[:]) is Some(_)) != self.negated
}

///|
fn parse_error_expectation(
  text : String,
  line : Int32,
) -> ErrorExpectation raise TestFailure {
  guard regex_pattern(text[:]) is Some((pattern, negated)) else {
    return Literal(text)
  }
  Pattern(compile_regex(pattern, negated)) catch {
    _ => raise TestFailure(line, "invalid error regex: \{pattern}")
  }
}

///|
fn parse(
  source : String,
  tab_separated : Bool,
  engine : String?,
) -> Array[Record] raise TestFailure {
  let lines = source[:]
    .split("\n")
    .map(line => line.trim_end(chars="\r"))
    .collect()
  let records = []
  let mut i = 0
  let mut hash_threshold = None
  let mut condition_line = None
  let mut skipped = false
  let mut halted = false
  while i < lines.length() {
    let header = lines[i].trim()
    i += 1
    if header.is_empty() || header.has_prefix("#") {
      if condition_line is Some(line) {
        raise TestFailure(line, "condition must immediately precede a record")
      }
      continue
    }
    let tokens = header
      .replace_all(old="\t", new=" ")
      .split(" ")
      .filter(token => !token.is_empty())
      .take_while(token => !token.has_prefix("#"))
      .collect()
    if tokens is ["skipif" | "onlyif" as modifier, target] {
      guard engine is Some(name) && !name.is_empty() else {
        raise TestFailure(i, "conditional record requires an engine name")
      }
      let matches = target.compare_ignore_ascii_case(name[:]) == 0
      skipped = skipped ||
        (if modifier == "skipif" { matches } else { !matches })
      condition_line = Some(i)
      continue
    }
    condition_line = None
    let line = i
    let mut kind = parse_header(tokens, header, line, skipped)
    let skip_record = skipped
    skipped = false
    match kind {
      HashThreshold(threshold) => {
        if !skip_record {
          hash_threshold = Some(threshold)
        }
        continue
      }
      Halt => {
        if !skip_record {
          halted = true
          break
        }
        continue
      }
      _ => ()
    }
    let sql = []
    while i < lines.length() &&
          !lines[i].trim().is_empty() &&
          lines[i].trim() != "----" {
      sql.push(lines[i].to_owned())
      i += 1
    }
    guard !sql.is_empty() else { raise TestFailure(line, "missing SQL") }
    let mut expected = Values([], patterns=None)
    if kind is Query(columns, _, _) {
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
        let mut patterns = None
        let result_start = i
        while i < lines.length() && !lines[i].is_empty() {
          i += 1
        }
        let has_tabs = tab_separated &&
          lines[result_start:i].iter().any(value => value.contains("\t"))
        for result_line in result_start..<i {
          let value = lines[result_line]
          let fields = if has_tabs {
            let fields = value.split("\t").collect()
            guard fields.length() == columns.length() else {
              raise TestFailure(
                result_line + 1,
                "expected \{columns.length()} tab-separated values",
              )
            }
            fields.iter()
          } else {
            Iter::singleton(value)
          }
          for field in fields {
            if regex_pattern(field) is Some((pattern, negated)) {
              let found = patterns.unwrap_or_else(() => Map([]))
              if !skip_record {
                found[values.length()] = compile_regex(pattern, negated) catch {
                  _ =>
                    raise TestFailure(
                      result_line + 1,
                      "invalid result regex: \{pattern}",
                    )
                }
              }
              patterns = Some(found)
            }
            values.push(field.to_owned())
          }
        }
        guard values.length() % columns.length() == 0 else {
          raise TestFailure(line, "expected result does not match column count")
        }
        expected = Values(values, patterns~)
      }
    } else if i < lines.length() && lines[i].trim() == "----" {
      guard kind is StatementError(_) else {
        raise TestFailure(i + 1, "only statement error can have an error block")
      }
      i += 1
      let message_line = i + 1
      let message = []
      while i < lines.length() && !lines[i].is_empty() {
        message.push(lines[i].to_owned())
        i += 1
      }
      if !skip_record && !message.is_empty() {
        kind = StatementError(
          Some(parse_error_expectation(message.join("\n"), message_line)),
        )
      }
    }
    records.push({
      kind,
      line,
      sql: sql.join("\n"),
      expected,
      hash_threshold,
      skipped: skip_record,
    })
  }
  if condition_line is Some(line) {
    raise TestFailure(line, "condition must immediately precede a record")
  }
  if records.is_empty() && !halted {
    raise TestFailure(1, "no test records")
  }
  records
}

///|
fn render(cell : Cell, column : Char, line : Int32) -> String raise TestFailure {
  match (cell, column) {
    (Null, _) => "NULL"
    (Integer(value), 'I' | 'T') => value.to_string()
    (Real(value), 'I') => {
      guard !value.is_nan() else {
        raise TestFailure(line, "cannot compare a NaN as an I result")
      }
      value.to_int64().to_string()
    }
    (Text(value), 'I') => integer_from_text(value[:]).to_string()
    (Integer(value), 'R') => format_real(value.to_double(), line)
    (Real(value), 'R') => format_real(value, line)
    (Text(""), 'T') => "(empty)"
    (Text(value), 'T') => value
    _ => raise TestFailure(line, "query value has an unexpected type")
  }
}

///|
fn integer_from_text(value : StringView) -> Int64 {
  // Like SQLite's integer accessor, read only the signed decimal prefix.
  let value = value.trim_start(chars=" \t\n\r\u000b\u000c")
  let sign_width = if value.has_prefix("+") || value.has_prefix("-") {
    1
  } else {
    0
  }
  let digits = value[sign_width:]
    .iter()
    .take_while(ch => ch >= '0' && ch <= '9')
    .count()
  guard digits > 0 else { return 0L }
  @string.parse_int64(value[:sign_width + digits], radix=10) catch {
    _ =>
      if value.has_prefix("-") {
        -9223372036854775808L
      } else {
        9223372036854775807L
      }
  }
}

///|
fn format_real(value : Double, line : Int32) -> String raise TestFailure {
  if value.is_nan() {
    raise TestFailure(line, "cannot compare a NaN as an R result")
  }
  if value.is_inf() {
    return if value < 0.0 { "-Inf" } else { "Inf" }
  }
  if value == 0.0 {
    return "0.000"
  }
  if value.abs() >= 1.0e13 {
    return format_large_real(value)
  }
  // At three places, the only exact binary64 halfway points are odd
  // multiples of 1/16. The SQLite reference rounds them away from zero.
  let sixteenths = value.abs() * 16.0
  if sixteenths < 9007199254740992.0 && sixteenths == sixteenths.floor() {
    let numerator = sixteenths.to_int64()
    if numerator % 2L == 1L {
      let rounded = (numerator * 125L + 1L) / 2L
      let fraction = (rounded % 1000L).to_string().pad_start(3, '0')
      let sign = if value < 0.0 { "-" } else { "" }
      return "\{sign}\{rounded / 1000L}.\{fraction}"
    }
  }
  @ryu.d2fixed(value, precision=3) catch {
    _ => raise TestFailure(line, "could not format R result")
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
  label : String?,
  labels : Map[String, (Int32, String)],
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
  let digest = match (label, record.expected) {
    (None, Values(_, ..)) => ""
    _ => hash_values(actual)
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
  let (expected_values, patterns) = match record.expected {
    Values(values, patterns~) => (values, patterns)
    Hashed(expected_count, expected_hash) => {
      guard actual.length() == expected_count else {
        raise TestFailure(
          record.line,
          "expected \{expected_count} hashed values, got \{actual.length()}\nSQL: \{record.sql}",
        )
      }
      if digest != expected_hash {
        raise TestFailure(
          record.line,
          "result hash: expected \{expected_hash}, got \{digest} (\{expected_count} values)\nSQL: \{record.sql}",
        )
      }
      check_label(labels, label, record.line, digest)
      return
    }
  }
  for i in 0..<expected_values.length().max(actual.length()) {
    let expected = expected_values.get(i)
    let observed = actual.get(i)
    let matches = match (patterns, observed) {
      (Some(patterns), Some(value)) if patterns.get(i) is Some(regex) =>
        regex.accepts(value)
      _ => expected == observed
    }
    if !matches {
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
  check_label(labels, label, record.line, digest)
}

///|
fn hash_values(values : Array[String]) -> String {
  let digest = @md5.Digest::new()
  for value in values {
    for byte in @utf8.encode(value) {
      digest.write(byte)
    }
    digest.write(b'\n')
  }
  digest.check_sum()
}

///|
fn check_label(
  labels : Map[String, (Int32, String)],
  label : String?,
  line : Int32,
  digest : String,
) -> Unit raise TestFailure {
  guard label is Some(name) else { return }
  match labels.get(name) {
    Some((earlier, previous)) if previous != digest =>
      raise TestFailure(
        line,
        "query label \{name.escape(quote=true)} disagrees with line \{earlier}",
      )
    Some(_) => ()
    None => labels[name] = (line, digest)
  }
}

///|
fn check_error(
  record : Record,
  expectation : ErrorExpectation,
  actual : String,
) -> Unit raise TestFailure {
  let expected = match expectation {
    Literal(text) => {
      if actual.contains(text) {
        return
      }
      "containing \{text.escape(quote=true)}"
    }
    Pattern(pattern) => {
      if pattern.accepts(actual) {
        return
      }
      let comparison = if pattern.negated { "not matching" } else { "matching" }
      "\{comparison} regex \{pattern.source.escape(quote=true)}"
    }
  }
  raise TestFailure(
    record.line,
    "expected SQL error \{expected}, got \{actual.escape(quote=true)}\nSQL: \{record.sql}",
  )
}

///|
/// Run a file's records in order using a single caller-provided database session.
/// Expected values follow the specified sort order in the file.
/// With `tab_separated`, a result block containing a tab uses one tab-separated
/// row per line. Other blocks use one value per line in row order.
/// An engine name is required when the file uses skipif or onlyif.
/// The optional empty-result callback replaces `query` only for inline empty expectations.
/// It receives SQL, the one-based header line, and the expected column types.
/// With `results_as_text`, the header gives the result width and cells use `T`
/// rendering. Adapters can supply engine-specific formatting in `Cell::Text`.
/// Returns the number of executed SQL records.
pub fn run(
  source : String,
  execute~ : (String) -> Result[Unit, String],
  query~ : (String) -> Result[QueryResult, String],
  tab_separated~ : Bool = false,
  engine? : String,
  results_as_text~ : Bool = false,
  query_expect_empty? : (String, Int32, ArrayView[Char]) -> Result[
    QueryResult,
    String,
  ],
) -> Int32 raise TestFailure {
  let records = parse(source, tab_separated, engine)
  let labels = Map([])
  let mut executed = 0
  for record in records {
    if record.skipped {
      if record.kind is Query(_, _, Some(_) as label) {
        match record.expected {
          Hashed(_, digest) => check_label(labels, label, record.line, digest)
          Values(values, patterns=None) if !values.is_empty() =>
            check_label(labels, label, record.line, hash_values(values))
          Values(_, ..) => ()
        }
      }
      continue
    }
    match record.kind {
      HashThreshold(_) | Halt => ()
      StatementOk | StatementError(_) =>
        match (record.kind, execute(record.sql)) {
          (StatementError(_), Ok(_)) =>
            raise TestFailure(
              record.line,
              "expected SQL error\nSQL: \{record.sql}",
            )
          (StatementOk, Err(error)) =>
            raise TestFailure(
              record.line,
              "unexpected SQL error: \{error}\nSQL: \{record.sql}",
            )
          (StatementError(Some(expected)), Err(actual)) =>
            check_error(record, expected, actual)
          _ => ()
        }
      Query(columns, order, label) => {
        let result = match (record.expected, query_expect_empty) {
          (Values([], ..), Some(callback)) =>
            callback(record.sql, record.line, columns[:])
          _ => query(record.sql)
        }
        match result {
          Ok(result) => {
            let types = if results_as_text {
              columns.map(_ => 'T')
            } else {
              columns
            }
            compare_query(record, types, order, label, labels, result)
          }
          Err(error) =>
            raise TestFailure(
              record.line,
              "query failed: \{error}\nSQL: \{record.sql}",
            )
        }
      }
    }
    executed += 1
  }
  executed
}
