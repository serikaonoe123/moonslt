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
