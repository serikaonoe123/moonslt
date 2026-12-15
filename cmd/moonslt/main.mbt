///|
extern "C" fn exit_status(code : Int32) -> Unit = "exit"

///|
async fn main {
  let (path, line) = match @env.args() {
    [_, "--legacy-sum-overflow-line", line, path] => (path, Some(line))
    [_, path] if path != "--legacy-sum-overflow-line" => (path, None)
    _ => {
      @stdio.stderr.write(
        "Usage: moonslt [--legacy-sum-overflow-line <line>] <file.slt>\n",
      )
      exit_status(2)
      return
    }
  }
  let legacy_sum_overflow_line = match line {
    Some(line) => {
      let number = @string.parse_int(line[:], radix=10) catch { _ => 0 }
      if number <= 0 {
        @stdio.stderr.write("Expected a positive query line number\n")
        exit_status(2)
        return
      }
      Some(number)
    }
    None => None
  }
  let count = @sqlite.run(@fs.read_file(path).text(), legacy_sum_overflow_line?) catch {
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
