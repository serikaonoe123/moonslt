///|
extern "C" fn exit_status(code : Int32) -> Unit = "exit"

///|
priv struct Summary {
  mut passed : Int32
  mut failed : Int32
  mut input_errors : Int32
  mut batch : Bool
  entries : Array[Json]?
}

///|
async fn Summary::input_error(
  self : Summary,
  path : String,
  message : String,
) -> Unit {
  self.input_errors += 1
  if self.entries is Some(entries) {
    entries.push({
      "path": Json(path),
      "status": "input_error",
      "message": Json(message),
    })
  } else {
    @stdio.stderr.write("\{path}: \{message}\n")
  }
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
      if self.entries is Some(entries) {
        entries.push({
          "path": Json(path),
          "status": "failed",
          "line": Json(line),
          "message": Json(message),
        })
      } else {
        @stdio.stderr.write("\{path}:\{line}: \{message}\n")
      }
      return
    }
    error => {
      self.input_error(path, error.to_string())
      return
    }
  }
  self.passed += 1
  if self.entries is Some(entries) {
    entries.push({
      "path": Json(path),
      "status": "passed",
      "records_passed": Json(count),
    })
  } else {
    @stdio.stdout.write("\{path}: \{count} records passed\n")
  }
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
  #|Usage: moonslt [--format json] [--] <file-or-directory>...
  #|       moonslt [--format json] --legacy-sum-overflow-line <line> [--] <file>
  #|       moonslt -h | --help
  #|
  #|Directories are searched recursively for .slt and .test files.
  #|Use --format json to print a single JSON report with file results and totals.
  #|Exit status is 0 for success, 1 for a failed test, or 2 for a command or input error.
  #|

///|
async fn main {
  let (arguments, json_output) = match @env.args() {
    [_, "--format", "json", .. arguments] => (arguments, true)
    [_, .. arguments] => (arguments, false)
    args => (args[:], false)
  }
  let (paths, legacy_sum_overflow_line) = match arguments {
    ["-h" | "--help"] => {
      @stdio.stdout.write(usage)
      return
    }
    ["--", .. paths] if !paths.is_empty() => (paths.to_owned(), None)
    ["--legacy-sum-overflow-line", line, path]
    | ["--legacy-sum-overflow-line", line, "--", path] => {
      let number = @string.parse_int(line[:], radix=10) catch { _ => 0 }
      if number <= 0 {
        @stdio.stderr.write("Expected a positive query line number\n")
        exit_status(2)
        return
      }
      ([path], Some(number))
    }
    paths if !paths.is_empty() &&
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
    entries: if json_output {
      Some([])
    } else {
      None
    },
  }
  for path in paths {
    summary.run_path(path, legacy_sum_overflow_line?)
  }
  if summary.entries is Some(entries) {
    let report : Json = {
      "schema_version": 1,
      "files": Json::array(entries),
      "summary": {
        "passed": Json(summary.passed),
        "failed": Json(summary.failed),
        "input_errors": Json(summary.input_errors),
      },
    }
    @stdio.stdout.write(report.stringify() + "\n")
  } else if summary.batch {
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
