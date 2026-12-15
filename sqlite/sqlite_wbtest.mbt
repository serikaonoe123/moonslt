///|
test "a query that overflows reports SQLite's error" {
  let source =
    #|query I
    #|WITH sample(value) AS (VALUES (9223372036854775807), (1))
    #|SELECT SUM(value) FROM sample
    #|----
  let result = Ok(run(source)) catch { error => Err(error) }
  guard result is Err(@slt.TestFailure(1, message)) else {
    fail("expected a query failure at line 1")
  }
  assert_true(message.has_prefix("query failed: integer overflow\n"))
}

///|
test "the selected legacy SUM overflow counts as an empty result" {
  let source =
    #|statement ok
    #|CREATE TABLE sample(value);
    #|INSERT INTO sample VALUES (9223372036854775807), (1);
    #|
    #|query R
    #|SELECT SUM (value) FROM sample;
    #|----
    #|
    #|query I
    #|SELECT COUNT(*) FROM sample
    #|----
    #|2
  assert_eq(run(source, legacy_sum_overflow_line=5), 3)
}

///|
test "legacy overflow handling requires the selected line and an inline empty R expectation" {
  let setup = "statement ok\nCREATE TABLE sample(value);\nINSERT INTO sample VALUES (9223372036854775807), (1);\n\n"
  let sum = "SELECT SUM(value) FROM sample\n----\n"
  let cases = [
    (4, "query R\n" + sum),
    (5, "query I\n" + sum),
    (5, "query R\n" + sum + "0.000\n"),
    (
      5,
      "query R\n" +
      sum +
      "0 values hashing to d41d8cd98f00b204e9800998ecf8427e\n",
    ),
  ]
  for entry in cases {
    let (line, query) = entry
    let result = Ok(run(setup + query, legacy_sum_overflow_line=line)) catch {
      error => Err(error)
    }
    guard result is Err(@slt.TestFailure(5, message)) else {
      fail("expected a query failure at line 5")
    }
    assert_true(message.has_prefix("query failed: integer overflow\n"))
  }
}

///|
test "the legacy line still reports other SQLite errors" {
  let setup = "statement ok\nCREATE TABLE generated(value);\nINSERT INTO generated VALUES (-9223372036854775808);\nALTER TABLE generated ADD COLUMN bad AS (ABS(value)) VIRTUAL;\nCREATE VIEW indirect AS SELECT bad AS value FROM generated;\n\n"
  let cases = [
    ("SELECT ABS(-9223372036854775808)", "integer overflow"),
    ("SELECT SUM(value) FROM missing", "no such table: missing"),
    ("SELECT SUM(value) FROM", "incomplete input"),
    ("SELECT SUM(bad) FROM generated", "integer overflow"),
    ("SELECT SUM(value) FROM indirect", "integer overflow"),
  ]
  for entry in cases {
    let (sql, expected) = entry
    let source = setup + "query R\n\{sql}\n----\n"
    let result = Ok(run(source, legacy_sum_overflow_line=7)) catch {
      error => Err(error)
    }
    guard result is Err(@slt.TestFailure(7, message)) else {
      fail("expected a query failure at line 7 for \{sql}")
    }
    assert_true(message.has_prefix("query failed: \{expected}\n"))
  }
}
