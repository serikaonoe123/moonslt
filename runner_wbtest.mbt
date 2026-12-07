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
test "unsupported directives fail before invoking an adapter" {
  let statements = []
  let result = Ok(
    run(
      "statement ok\nCREATE TABLE item(id INT)\n\nhash-threshold 20\n",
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
