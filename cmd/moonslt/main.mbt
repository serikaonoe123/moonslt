///|
extern "C" fn exit_status(code : Int32) -> Unit = "exit"

///|
async fn main {
  guard @env.args() is [_, path] else {
    @stdio.stderr.write("Usage: moonslt <file.slt>\n")
    exit_status(2)
    return
  }
  let count = @sqlite.run(@fs.read_file(path).text()) catch {
    @slt.TestFailure(line, message) => {
      @stdio.stderr.write("\{path}:\{line}: \{message}\n")
      exit_status(1)
      return
    }
    error => {
      @stdio.stderr.write("\{path}: \{error}\n")
      exit_status(2)
      return
    }
  }
  @stdio.stdout.write("\{path}: \{count} records passed\n")
}
