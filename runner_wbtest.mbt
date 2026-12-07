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
test "unsupported directives fail before invoking an adapter" {
  let statements = []
  let result = Ok(
    run(
      "statement ok\nCREATE TABLE item(id INT)\n\nonlyif sqlite\n",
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
