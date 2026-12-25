///|
extern "C" fn exit_status(code : Int32) -> Unit = "exit"

///|
priv struct Summary {
  mut passed : Int32
  mut failed : Int32
  mut input_errors : Int32
  mut batch : Bool
}

///|
async fn Summary::input_error(
  self : Summary,
  path : String,
  message : String,
) -> Unit {
  self.input_errors += 1
  @stdio.stderr.write("\{path}: \{message}\n")
}

///|
async fn Summary::run_file(
  self : Summary,
  path : String,
  legacy_sum_overflow_line? : Int32,
) -> Unit {
  let count = @sqlite.run(@fs.read_file(path).text(), legacy_sum_overflow_line?) catch {
    @slt.TestFailure(line, message) => {
      self.failed += 1
      @stdio.stderr.write("\{path}:\{line}: \{message}\n")
      return
    }
    error => {
      self.input_error(path, error.to_string())
      return
    }
  }
  self.passed += 1
  @stdio.stdout.write("\{path}: \{count} records passed\n")
}

///|
async fn Summary::run_path(
  self : Summary,
  path : String,
  legacy_sum_overflow_line? : Int32,
  discovered~ : Bool = false,
) -> Unit {
  let kind = @fs.kind(path, follow_symlink=!discovered) catch {
    error => {
      self.input_error(path, error.to_string())
      return
    }
  }
  match kind {
    Regular => {
      let extension = @path.Path(path).extname()
      if !discovered || extension is (".slt" | ".test") {
        self.run_file(path, legacy_sum_overflow_line?)
      }
    }
    Directory => {
      if legacy_sum_overflow_line is Some(_) {
        self.input_error(path, "--legacy-sum-overflow-line requires a file")
        return
      }
      self.batch = true
      let entries = @fs.readdir(path, sort=true) catch {
        error => {
          self.input_error(path, error.to_string())
          return
        }
      }
      let before = self.passed + self.failed + self.input_errors
      for name in entries {
        let child = @path.Path(path).join(@path.Path(name)).to_string()
        self.run_path(child, discovered=true)
      }
      if !discovered && self.passed + self.failed + self.input_errors == before {
        self.input_error(path, "no .slt or .test files found")
      }
    }
    _ if discovered => ()
    _ => self.input_error(path, "expected a regular file or directory")
  }
}

///|
let usage : String =
  #|Usage: moonslt [--] <file-or-directory>...
  #|       moonslt --legacy-sum-overflow-line <line> [--] <file>
  #|       moonslt -h | --help
  #|
  #|Directories are searched recursively for .slt and .test files.
  #|Exit status is 0 for success, 1 for a failed test, or 2 for a command or input error.
  #|

///|
async fn main {
  let (paths, legacy_sum_overflow_line) = match @env.args() {
    [_, "-h" | "--help"] => {
      @stdio.stdout.write(usage)
      return
    }
    [_, "--", .. paths] if !paths.is_empty() => (paths.to_owned(), None)
    [_, "--legacy-sum-overflow-line", line, path]
    | [_, "--legacy-sum-overflow-line", line, "--", path] => {
      let number = @string.parse_int(line[:], radix=10) catch { _ => 0 }
      if number <= 0 {
        @stdio.stderr.write("Expected a positive query line number\n")
        exit_status(2)
        return
      }
      ([path], Some(number))
    }
    [_, .. paths] if !paths.is_empty() &&
      !paths.iter().any(path => path.has_prefix("-")) =>
      (paths.to_owned(), None)
    _ => {
      @stdio.stderr.write(usage)
      exit_status(2)
      return
    }
  }
  let summary = {
    passed: 0,
    failed: 0,
    input_errors: 0,
    batch: paths.length() > 1,
  }
  for path in paths {
    summary.run_path(path, legacy_sum_overflow_line?)
  }
  if summary.batch {
    @stdio.stdout.write(
      "Files passed \{summary.passed}, files failed \{summary.failed}, input errors \{summary.input_errors}\n",
    )
  }
  if summary.input_errors > 0 {
    exit_status(2)
  } else if summary.failed > 0 {
    exit_status(1)
  }
}
