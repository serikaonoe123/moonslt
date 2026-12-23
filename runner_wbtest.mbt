///|
test "adapter can report an empty result with column metadata" {
  let result = run(
    "query I\r\nSELECT 1 WHERE 0\r\n----\r\n",
    execute=_ => Err("unexpected statement"),
    query=_ => Ok({ columns: 1, rows: [], }),
  )
  assert_eq(result, 1)
}

///|
test "expected SQL error and valuesort work with an independent adapter" {
  let source = "statement error\ninvalid sql\n\nquery IT valuesort\nSELECT 2, ''\n----\n(empty)\n2\n"
  let result = run(source, execute=_ => Err("SQL error"), query=_ => {
    Ok({ columns: 2, rows: [[Integer(2L), Text("")]], })
  }) catch {
    TestFailure(line, message) => fail("line \{line}: \{message}")
  }
  assert_eq(result, 2)
}

///|
test "statement error checks a literal multiline message and continues" {
  let source = "statement error\r\ninvalid sql\r\n----\r\n[a-z]\r\nnext line\r\n\r\nstatement ok\r\nSELECT 1\r\n"
  let executed = []
  let count = run(
    source,
    execute=sql => {
      executed.push(sql)
      if sql == "invalid sql" {
        Err("Parser Error: [a-z]\nnext line: extra detail")
      } else {
        Ok(())
      }
    },
    query=_ => Err("unexpected query"),
  )
  assert_eq(count, 2)
  assert_eq(executed, ["invalid sql", "SELECT 1"])
}

///|
test "statement error rejects a different error and a successful statement" {
  let source = "# error expectation\nstatement error\nSELECT 1\n----\ninteger overflow\n"
  let cases = [
    (
      Err("no such table: sample"),
      "expected SQL error containing \"integer overflow\", got \"no such table: sample\"",
    ),
    (Ok(()), "expected SQL error"),
  ]
  for entry in cases {
    let (outcome, diagnostic) = entry
    let result = Ok(
      run(source, execute=_ => outcome, query=_ => Err("unexpected query")),
    ) catch {
      error => Err(error)
    }
    guard result is Err(TestFailure(2, message)) else {
      fail("expected a statement failure at line 2")
    }
    assert_true(message.has_prefix(diagnostic + "\n"))
  }
}

///|
test "error regexes match the whole message across newlines" {
  let cases = [
    ("<REGEX>:Catalog|Catalog Error", "Catalog Error", true),
    ("<REGEX>:Catalog.*missing", "Catalog Error\nmissing", true),
    ("<REGEX>:missing", "Catalog Error\nmissing", false),
    ("<!REGEX>:.*missing", "Catalog Error\nmissing", false),
    ("<!REGEX>:.*missing", "syntax error", true),
  ]
  for entry in cases {
    let (pattern, actual, expected) = entry
    let source = "statement error\ninvalid sql\n----\n" + pattern
    let result = Ok(
      run(source, execute=_ => Err(actual), query=_ => Err("unexpected query")),
    ) catch {
      error => Err(error)
    }
    match result {
      Ok(1) => assert_true(expected)
      Err(TestFailure(1, message)) => {
        assert_false(expected)
        assert_true(message.contains("matching regex"))
      }
      _ => fail("unexpected result for \{pattern}")
    }
  }
}

///|
test "an invalid negative error regex fails before SQL runs" {
  let calls = []
  let result = Ok(
    run(
      "statement error\ninvalid sql\n----\n<!REGEX>:[",
      execute=sql => {
        calls.push(sql)
        Err("syntax error")
      },
      query=_ => Err("unexpected query"),
    ),
  ) catch {
    error => Err(error)
  }
  guard result is Err(TestFailure(4, message)) else {
    fail("expected an invalid regex at line 4")
  }
  assert_true(message.has_prefix("invalid error regex"))
  assert_true(calls.is_empty())
}

///|
test "text result mode uses header width and preserves cell text" {
  let source = "query III\nSELECT result\n----\nplan\tNULL\t(empty)\n"
  let query = _ => Ok({ columns: 3, rows: [[Text("plan"), Null, Text("")]], })
  let execute = _ => Err("unexpected statement")
  assert_eq(
    run(source, execute~, query~, tab_separated=true, results_as_text=true),
    1,
  )
  let result = Ok(run(source, execute~, query~, tab_separated=true)) catch {
    error => Err(error)
  }
  guard result is Err(TestFailure(1, message)) else {
    fail("expected typed comparison to fail")
  }
  assert_true(message.contains("expected \"plan\", got \"0\""))
}

///|
test "query regexes match individual tab-separated cells after sorting" {
  let source = "query IT rowsort\nSELECT plan\n----\n1\t<REGEX>:SCAN.*FILTER\n2\t<!REGEX>:.*FILTER.*\n"
  let query = _ => {
    Ok({
      columns: 2,
      rows: [[Integer(2L), Text("SCAN")], [Integer(1L), Text("SCAN\nFILTER")]],
    })
  }
  let execute = _ => Err("unexpected statement")
  assert_eq(run(source, execute~, query~, tab_separated=true), 1)
  let wrong = source.replace_all(
    old="<REGEX>:SCAN.*FILTER",
    new="<REGEX>:FILTER",
  )
  let result = Ok(run(wrong, execute~, query~, tab_separated=true)) catch {
    error => Err(error)
  }
  guard result is Err(TestFailure(1, message)) else {
    fail("expected a full-match failure")
  }
  assert_true(message.contains("result value 2: expected"))
}

///|
test "skipped result regexes do not seed query labels" {
  let source =
    #|skipif sqlite
    #|query T nosort shared
    #|SELECT 'ignored'
    #|----
    #|<REGEX>:[
    #|
    #|query T nosort shared
    #|SELECT 'plan'
    #|----
    #|<REGEX>:plan.*
    #|
    #|query T nosort shared
    #|SELECT 'plan'
    #|----
    #|plan
  let query = sql => {
    if sql == "SELECT 'plan'" {
      Ok({ columns: 1, rows: [[Text("plan")]], })
    } else {
      Err("unexpected query")
    }
  }
  let execute = _ => Err("unexpected statement")
  assert_eq(run(source, execute~, query~, engine="sqlite"), 2)
  let result = Ok(run(source, execute~, query~, engine="duckdb")) catch {
    error => Err(error)
  }
  guard result is Err(TestFailure(5, message)) else {
    fail("expected invalid result regex")
  }
  assert_true(message.has_prefix("invalid result regex"))
}

///|
test "an empty statement error block accepts any error" {
  let source = "statement error\ninvalid sql\n----"
  assert_eq(
    run(source, execute=_ => Err("SQL error"), query=_ => {
      Err("unexpected query")
    }),
    1,
  )
}

///|
test "a NULL and empty string mismatch points to the query" {
  let result = Ok(
    run(
      "# regression\n\nquery T\nSELECT NULL\n----\n(empty)\n",
      execute=_ => Err("unexpected statement"),
      query=_ => Ok({ columns: 1, rows: [[Null]], }),
    ),
  ) catch {
    error => Err(error)
  }
  guard result is Err(TestFailure(line, message)) else {
    fail("expected a result mismatch")
  }
  assert_eq(line, 3)
  assert_true(message.contains("expected \"(empty)\", got \"NULL\""))
}

///|
test "each query block can use tab-separated rows or one value per line" {
  let source = "query IT nosort same\nSELECT result\n----\n1\talpha\n2\t<REGEX>:b.*\n\nquery IT nosort same\nSELECT result\n----\n1\nalpha\n2\n<REGEX>:b.*\n"
  let execute = _ => Err("unexpected statement")
  let query = _ => {
    Ok({
      columns: 2,
      rows: [[Integer(1L), Text("alpha")], [Integer(2L), Text("beta")]],
    })
  }
  assert_eq(run(source, execute~, query~, tab_separated=true), 2)
  let truncated = "query IT\nSELECT result\n----\n1\nalpha\n2\n"
  let result = Ok(run(truncated, execute~, query~, tab_separated=true)) catch {
    error => Err(error)
  }
  guard result
    is Err(TestFailure(1, "expected result does not match column count")) else {
    fail("expected an incomplete value-wise row to be rejected")
  }
}

///|
test "tab-separated results preserve spaces and reject uneven rows" {
  let query = _ => {
    Ok({ columns: 2, rows: [[Text(" two words "), Integer(1L)]], })
  }
  let execute = _ => Err("unexpected statement")
  assert_eq(
    run(
      "query TI\nSELECT ' two words ', 1\n----\n two words \t1\n",
      execute~,
      query~,
      tab_separated=true,
    ),
    1,
  )
  let result = Ok(
    run(
      "query TI\nSELECT ' two words ', 1\n----\n two words \n1\textra\tvalue\n",
      execute~,
      query~,
      tab_separated=true,
    ),
  ) catch {
    error => Err(error)
  }
  guard result is Err(TestFailure(4, _)) else {
    fail("expected the first incomplete row to be rejected")
  }
}

///|
test "hashing uses sorted result values and one LF per value" {
  let source =
    #|hash-threshold 2
    #|
    #|query IT valuesort
    #|SELECT id, text
    #|----
    #|4 values hashing to c6a098860206f603f5ffa321427dd3ae
    #|
    #|query I
    #|SELECT 1
    #|----
    #|1
  let query = sql => {
    if sql == "SELECT 1" {
      Ok({ columns: 1, rows: [[Integer(1L)]], })
    } else {
      Ok({ columns: 2, rows: [[Integer(2L), Null], [Integer(1L), Text("")]], })
    }
  }
  assert_eq(run(source, execute=_ => Err("unexpected statement"), query~), 2)
}

///|
test "wrong hash reports the actual digest at the query line" {
  let result = Ok(
    run(
      "# different value\nquery T\nSELECT 'a'\n----\n1 values hashing to d41d8cd98f00b204e9800998ecf8427e\n",
      execute=_ => Err("unexpected statement"),
      query=_ => Ok({ columns: 1, rows: [[Text("a")]], }),
    ),
  ) catch {
    error => Err(error)
  }
  guard result is Err(TestFailure(2, message)) else {
    fail("expected a hash mismatch on line 2")
  }
  assert_true(message.contains("got 60b725f10c9c85c70d97880dfe8191b3"))
}

///|
test "hash count and an explicit zero threshold are checked" {
  let query = _ => Ok({ columns: 1, rows: [[Text("a")]], })
  let execute = _ => Err("unexpected statement")
  let record = "query T\nSELECT 'a'\n----\n2 values hashing to 60b725f10c9c85c70d97880dfe8191b3\n"
  let count = Ok(run(record, execute~, query~)) catch { error => Err(error) }
  guard count is Err(TestFailure(1, message)) else {
    fail("expected a hash count mismatch")
  }
  assert_true(message.contains("expected 2 hashed values, got 1"))
  let threshold = Ok(run("hash-threshold 0\n\n" + record, execute~, query~)) catch {
    error => Err(error)
  }
  guard threshold is Err(TestFailure(3, message)) else {
    fail("expected a hash threshold mismatch")
  }
  assert_true(message.contains("result format disagrees with hash-threshold 0"))
}

///|
test "conditions stack and halt stops reading subsequent records" {
  let source =
    #|onlyif mssql # A conditional halt may be skipped.
    #|halt # Stop only on SQL Server.
    #|
    #|onlyif SQLite
    #|skipif postgres # PostgreSQL uses different syntax.
    #|statement ok
    #|run this # with literal SQL text
    #|
    #|onlyif duckdb
    #|statement ok
    #|skip this
    #|
    #|onlyif sqlite
    #|halt
    #|
    #|this is outside the active test
  let calls = []
  let result = run(
    source,
    engine="sqlite",
    execute=sql => {
      calls.push(sql)
      Ok(())
    },
    query=_ => Err("unexpected query"),
  )
  assert_eq(result, 1)
  assert_eq(calls, ["run this # with literal SQL text"])
}

///|
test "header comments leave SQL and expected result text intact" {
  let source = "hash-threshold 0 # inline values\n\nonlyif sqlite\t# comment\nquery T nosort label # labeled value\nSELECT '# text'\n----\n# text\n"
  let count = run(
    source,
    engine="sqlite",
    execute=_ => Err("unexpected statement"),
    query=sql => {
      guard sql == "SELECT '# text'" else {
        return Err("unexpected SQL: \{sql}")
      }
      Ok({ columns: 1, rows: [[Text("# text")]], })
    },
  )
  assert_eq(count, 1)
}

///|
test "I coerces real results towards zero and preserves 64-bit integers" {
  let source =
    #|query I
    #|SELECT result
    #|----
    #|0
    #|1
    #|-1
    #|9223372036854775807
    #|-9223372036854775808
    #|9007199254740993
    #|NULL
  let rows = [
    [Real(0.5)],
    [Real(1.75)],
    [Real(-1.75)],
    [Real(1.0e30)],
    [Real(-1.0e30)],
    [Integer(9007199254740993L)],
    [Null],
  ]
  let count = run(source, execute=_ => Err("unexpected statement"), query=_ => {
    Ok({ columns: 1, rows, })
  })
  assert_eq(count, 1)
}

///|
test "I reports NaN at the query line" {
  let outcome = Ok(
    run(
      "# comment\nquery I\nSELECT result\n----\n0\n",
      execute=_ => Err("unexpected statement"),
      query=_ => Ok({ columns: 1, rows: [[Real(0.0 / 0.0)]], }),
    ),
  ) catch {
    error => Err(error)
  }
  guard outcome is Err(TestFailure(2, "cannot compare a NaN as an I result")) else {
    fail("expected a NaN error at the query header")
  }
}

///|
test "I reads the signed decimal prefix of text results" {
  let cases : Array[(String, String)] = [
    (" \t\r\n\u000b\u000c+00081.25", "81"),
    ("-123e4", "-123"),
    ("0xff", "0"),
    ("1_000", "1"),
    ("true", "0"),
    ("", "0"),
    ("- 2", "0"),
    ("9223372036854775806", "9223372036854775806"),
    ("-9223372036854775808", "-9223372036854775808"),
    ("9223372036854775808", "9223372036854775807"),
    ("-9223372036854775809", "-9223372036854775808"),
  ]
  for entry in cases {
    let (value, expected) = entry
    assert_eq(render(Text(value), 'I', 1), expected)
  }
}

///|
test "R uses three decimal places and SQLite halfway rounding" {
  let source = "query R\nSELECT real_values\n----\n0.063\n-0.063\n1.234\n2.000\n-0.000\n0.000\n42.000\nNULL\n"
  let actual = [
    [Real(0.0625)],
    [Real(-0.0625)],
    [Real(1.2345)],
    [Real(1.9996)],
    [Real(-0.0001)],
    [Real(-0.0)],
    [Integer(42L)],
    [Null],
  ]
  let count = run(source, execute=_ => Err("unexpected statement"), query=_ => {
    Ok({ columns: 1, rows: actual, })
  })
  assert_eq(count, 1)
}

///|
test "R matches SQLite for large numbers" {
  let cases : Array[(Cell, String)] = [
    (Real(9_999_999_999_999.998), "9999999999999.998"),
    (Real(12_345_678_901_234.625), "12345678901234.630"),
    (Real(-1_234_567_890_123_456.75), "-1234567890123457.000"),
    (Real(2.7437704211054805e19), "27437704211054810000.000"),
    (Integer(9223372036854775807L), "9223372036854776000.000"),
    (
      Real(0x7fefffffffffffffUL.reinterpret_as_double()),
      "1797693134862316" + "0".repeat(293) + ".000",
    ),
  ]
  for case in cases {
    let (value, expected) = case
    assert_eq(render(value, 'R', 1), expected)
  }
}

///|
test "T accepts integer values rendered as decimal text" {
  let result = run(
    "query T\nSELECT 42\n----\n42\n",
    execute=_ => Err("unexpected statement"),
    query=_ => Ok({ columns: 1, rows: [[Integer(42L)]], }),
  )
  assert_eq(result, 1)
}

///|
test "condition cannot apply across record boundaries" {
  let attempt = Ok(
    run(
      "skipif sqlite\n\nstatement ok\nSELECT 1\n",
      engine="sqlite",
      execute=_ => Ok(()),
      query=_ => Err("unexpected query"),
    ),
  ) catch {
    error => Err(error)
  }
  guard attempt is Err(TestFailure(1, _)) else {
    fail("expected a dangling condition diagnostic")
  }
}

///|
test "query labels compare executed and skipped expectations" {
  let source =
    #|onlyif duckdb
    #|query I nosort expected
    #|SELECT 1
    #|----
    #|1
    #|
    #|query I nosort expected
    #|SELECT 2
    #|----
    #|2
  let calls = []
  let attempt = Ok(
    run(source, engine="sqlite", execute=_ => Err("unexpected statement"), query=sql => {
      calls.push(sql)
      Ok({ columns: 1, rows: [[Integer(2L)]], })
    }),
  ) catch {
    error => Err(error)
  }
  guard attempt is Err(TestFailure(7, message)) else {
    fail("expected label mismatch independently of each query's own values")
  }
  assert_true(message.contains("disagrees with line 2"))
  assert_eq(calls, ["SELECT 2"])
}

///|
test "unsupported directives fail before invoking an adapter" {
  let statements = []
  let result = Ok(
    run(
      "statement ok\nCREATE TABLE item(id INT)\n\nrequire unsupported-extension\n",
      execute=sql => {
        statements.push(sql)
        Ok(())
      },
      query=_ => Err("unexpected query"),
    ),
  ) catch {
    error => Err(error)
  }
  guard result is Err(TestFailure(line, _)) else {
    fail("expected an unsupported directive error")
  }
  assert_eq(line, 4)
  assert_eq(statements.length(), 0)
}
