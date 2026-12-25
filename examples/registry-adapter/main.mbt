///|
fn main {
  let source =
    #|query I
    #|SELECT 42
    #|----
    #|42
  let count = @slt.run(
    source,
    execute=_ => Err("the demo does not accept statements"),
    query=sql => {
      if sql == "SELECT 42" {
        Ok({ columns: 1, rows: [[@slt.Integer(42L)]], })
      } else {
        Err("the demo only handles SELECT 42")
      }
    },
  ) catch {
    @slt.TestFailure(line, message) => fail("line \{line}: \{message}")
  }
  println("Adapter verified \{count} record")
}
