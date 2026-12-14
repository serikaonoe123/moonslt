///|
// Large-value path of SQLite 3.49.1's sqlite3FpDecode and %.3f rendering.
// https://github.com/sqlite/sqlite/blob/version-3.49.1/src/util.c
fn format_large_real(value : Double) -> String {
  let sign = if value < 0.0 { "-" } else { "" }
  let mut scaled = (value.abs(), 0.0)
  let mut exponent = 0
  // SQLite normalizes the leading term to [limit / 10, limit]. The low
  // term carries decimal scaling error into the rounding step.
  let limit = 9.223372036854774784e18
  while scaled.0 > 9.223372036854774784e118 {
    scaled = multiply_double_double(
      scaled, 1.0e-100, -1.99918998026028836196e-117,
    )
    exponent += 100
  }
  while scaled.0 > 9.223372036854774784e28 {
    scaled = multiply_double_double(scaled, 1.0e-10, -3.6432197315497741579e-27)
    exponent += 10
  }
  while scaled.0 > limit {
    scaled = multiply_double_double(scaled, 0.1, -5.5511151231257827021e-18)
    exponent += 1
  }
  while scaled.0 < 9.223372036854774784e17 {
    scaled = multiply_double_double(scaled, 10.0, 0.0)
    exponent -= 1
  }

  let (high, low) = scaled
  // Truncate each term before combining, as SQLite does at this boundary.
  let significand = high.to_uint64() + low.to_int64().reinterpret_as_uint64()
  let (dropped, divisor) = if significand >= 1000000000000000000UL {
    (3, 1000UL)
  } else {
    (2, 100UL)
  }
  let digits = ((significand + divisor / 2UL) / divisor).to_string()
  let decimal_at = digits.length() + exponent + dropped
  if decimal_at >= digits.length() {
    let zeros = "0".repeat(decimal_at - digits.length())
    return "\{sign}\{digits}\{zeros}.000"
  }
  let whole = digits[:decimal_at]
  let fraction = digits[decimal_at:].to_owned().pad_end(3, '0')
  "\{sign}\{whole}.\{fraction}"
}

///|
fn multiply_double_double(
  x : (Double, Double),
  y : Double,
  y_error : Double,
) -> (Double, Double) {
  // Dekker's split, with the low 26 significand bits in the tail.
  let mask = 0xfffffffffc000000UL
  let x_head = (x.0.reinterpret_as_uint64() & mask).reinterpret_as_double()
  let y_head = (y.reinterpret_as_uint64() & mask).reinterpret_as_double()
  let x_tail = x.0 - x_head
  let y_tail = y - y_head
  let product = x_head * y_head
  let cross = x_head * y_tail + x_tail * y_head
  let sum = product + cross
  let tail = product - sum + cross + x_tail * y_tail
  let error = x.0 * y_error + x.1 * y + tail
  let high = sum + error
  (high, sum - high + error)
}
