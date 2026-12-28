///|
fn is_ascii_ws_u16(u : UInt16) -> Bool {
  u == 0x20 || u == 0x09 || u == 0x0D || u == 0x0A
}

///|
fn is_ascii_digit_u16(u : UInt16) -> Bool {
  u >= 0x30 && u <= 0x39
}

///|
/// Trim ASCII spaces, tabs, CR, and LF from both ends of `s` without allocating intermediate arrays.
fn trim_ascii(s : String) -> String {
  let n = s.length()
  let mut start = 0
  while start < n && is_ascii_ws_u16(s.code_unit_at(start)) {
    start = start + 1
  }
  let mut end = n
  while end > start && is_ascii_ws_u16(s.code_unit_at(end - 1)) {
    end = end - 1
  }
  if start == 0 && end == n {
    s
  } else if start >= end {
    ""
  } else {
    s.unsafe_substring(start~, end~)
  }
}

///|
fn to_lower_ascii(s : String) -> String {
  let n = s.length()
  let mut has_upper = false
  for i in 0..<n {
    let u = s.code_unit_at(i)
    if u >= 0x41 && u <= 0x5A {
      has_upper = true
      break
    }
  }
  if !has_upper {
    return s
  }
  let sb = StringBuilder()
  for c in s {
    if c >= 'A' && c <= 'Z' {
      sb.write_char((c.to_int() + 32).unsafe_to_char())
    } else {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// Split `s` on one or more ASCII whitespace characters without allocating intermediate char arrays.
fn split_ws(s : String) -> Array[String] {
  let out : Array[String] = []
  let n = s.length()
  let mut i = 0
  while i < n {
    while i < n && is_ascii_ws_u16(s.code_unit_at(i)) {
      i = i + 1
    }
    if i >= n {
      break
    }
    let start = i
    while i < n && !is_ascii_ws_u16(s.code_unit_at(i)) {
      i = i + 1
    }
    out.push(s.unsafe_substring(start~, end=i))
  }
  out
}

///|
/// Normalize internal ASCII whitespace to single spaces and lowercase.
fn normalize_keyword(raw : String) -> String {
  let parts = split_ws(raw)
  let sb = StringBuilder()
  for i in 0..<parts.length() {
    if i > 0 {
      sb.write_char(' ')
    }
    sb.write_string(to_lower_ascii(parts[i]))
  }
  sb.to_string()
}

///|
fn ibis_scale_exp10(c : Char) -> Int32? {
  match c {
    'T' => Some(12)
    'G' => Some(9)
    'M' => Some(6)
    'k' => Some(3)
    'm' => Some(-3)
    'u' => Some(-6)
    'n' => Some(-9)
    'p' => Some(-12)
    'f' => Some(-15)
    _ => None
  }
}

///|
/// Return the ANSI/EIA-656 SI multiplier for the 9 standard case-sensitive scale characters,
/// or `None` if `c` is not one of `T`, `G`, `M`, `k`, `m`, `u`, `n`, `p`, `f`.
pub fn ibis_scale_factor(c : Char) -> Double? {
  match c {
    'T' => Some(1.0e12)
    'G' => Some(1.0e9)
    'M' => Some(1.0e6)
    'k' => Some(1.0e3)
    'm' => Some(1.0e-3)
    'u' => Some(1.0e-6)
    'n' => Some(1.0e-9)
    'p' => Some(1.0e-12)
    'f' => Some(1.0e-15)
    _ => None
  }
}

///|
fn unit_matches_dimension(unit : String, dim : UnitDimension) -> Bool {
  if unit == "" {
    return true
  }
  let lu = to_lower_ascii(unit)
  match dim {
    Voltage => lu == "v" || lu == "volt" || lu == "volts"
    Current => lu == "a" || lu == "amp" || lu == "amps"
    Time => lu == "s" || lu == "sec"
    Resistance => lu == "ohm" || lu == "ohms"
    Inductance => lu == "h" || lu == "henry"
    Capacitance => lu == "f" || lu == "farad"
    Temperature => lu == "c" || lu == "degc"
    Dimensionless => false
  }
}

///|
/// Parse a strict ANSI/EIA-656 number with optional scientific exponent (`e`/`E`),
/// optional case-sensitive SI scale prefix (`T, G, M, k, m, u, n, p, f`), and
/// optional physical unit matching `dim`.
///
/// Folds the SI base-10 exponent directly into the decimal exponent prior to IEEE-754
/// conversion so equivalent representations (e.g. `3300mV` vs `3.3V`) produce bit-identical floats.
/// Rejects `NA`, `NaN`, `Inf`, malformed exponents, invalid prefixes (such as uppercase `K`),
/// and mismatched physical units with a 1-based line diagnostic.
pub fn parse_ibis_number(
  token : String,
  dim : UnitDimension,
  line : Int32,
) -> Result[Double, IbisError] {
  let trimmed = trim_ascii(token)
  let n = trimmed.length()
  if n == 0 {
    return Err(InvalidNumber(line, token, "Empty numeric token"))
  }
  let mut i = 0
  let u0 = trimmed.code_unit_at(0)
  if u0 == 0x2B || u0 == 0x2D {
    i = 1
  }
  let mut digit_count = 0
  while i < n && is_ascii_digit_u16(trimmed.code_unit_at(i)) {
    digit_count = digit_count + 1
    i = i + 1
  }
  if i < n && trimmed.code_unit_at(i) == 0x2E {
    i = i + 1
    while i < n && is_ascii_digit_u16(trimmed.code_unit_at(i)) {
      digit_count = digit_count + 1
      i = i + 1
    }
  }
  if digit_count == 0 {
    return Err(InvalidNumber(line, token, "Missing numeric mantissa digits"))
  }
  let mantissa_end = i
  let mut exp_val = 0
  let mut exp_overflow = false
  if i < n &&
    (trimmed.code_unit_at(i) == 0x65 || trimmed.code_unit_at(i) == 0x45) {
    i = i + 1
    let mut exp_sign = 1
    if i < n &&
      (trimmed.code_unit_at(i) == 0x2B || trimmed.code_unit_at(i) == 0x2D) {
      if trimmed.code_unit_at(i) == 0x2D {
        exp_sign = -1
      }
      i = i + 1
    }
    let mut exp_digits = 0
    while i < n && is_ascii_digit_u16(trimmed.code_unit_at(i)) {
      exp_digits = exp_digits + 1
      let d = trimmed.code_unit_at(i).to_int() - 0x30
      if exp_val < 100000 {
        exp_val = exp_val * 10 + d
      } else {
        exp_overflow = true
      }
      i = i + 1
    }
    if exp_digits == 0 {
      return Err(
        InvalidNumber(line, token, "Malformed scientific exponent (no digits)"),
      )
    }
    exp_val = exp_val * exp_sign
  }
  let mut si_exp = 0
  let mut unit_start = i
  if i < n {
    let cu = trimmed.code_unit_at(i).to_int()
    if cu < 0x80 {
      match ibis_scale_exp10(cu.unsafe_to_char()) {
        Some(e10) => {
          si_exp = e10
          unit_start = i + 1
        }
        None => ()
      }
    }
  }
  let unit_str = if unit_start < n {
    trimmed.unsafe_substring(start=unit_start, end=n)
  } else {
    ""
  }
  if !unit_matches_dimension(unit_str, dim) {
    let raw_suffix = trimmed.unsafe_substring(start=i, end=n)
    return Err(
      InvalidNumber(
        line,
        token,
        "Invalid SI scale or unit suffix '" + raw_suffix + "'",
      ),
    )
  }
  if exp_overflow {
    return Err(
      InvalidNumber(line, token, "Scientific exponent out of finite range"),
    )
  }
  let total_exp = exp_val + si_exp
  let folded_str = if si_exp == 0 && unit_start == n {
    trimmed
  } else if total_exp == 0 {
    trimmed.unsafe_substring(start=0, end=mantissa_end)
  } else {
    trimmed.unsafe_substring(start=0, end=mantissa_end) +
    "e" +
    total_exp.to_string()
  }
  let scaled = try @string.parse_double(folded_str) catch {
    _ =>
      return Err(
        InvalidNumber(line, token, "Failed to parse floating-point literal"),
      )
  } noraise {
    v => v
  }
  if scaled.is_nan() || scaled.is_inf() {
    return Err(
      InvalidNumber(line, token, "Numeric overflow after SI scale factor"),
    )
  }
  Ok(scaled)
}

///|
/// Parse an optional IBIS numeric field where case-insensitive `NA` yields `Ok(None)`.
pub fn parse_ibis_optional_number(
  token : String,
  dim : UnitDimension,
  line : Int32,
) -> Result[Double?, IbisError] {
  if to_lower_ascii(trim_ascii(token)) == "na" {
    return Ok(None)
  }
  match parse_ibis_number(token, dim, line) {
    Ok(v) => Ok(Some(v))
    Err(e) => Err(e)
  }
}

///|
/// Parse an IBIS `[Ramp]` ratio token `<dV>/<dt>` or case-insensitive `NA`.
pub fn parse_ramp_ratio(
  token : String,
  line : Int32,
) -> Result[RampRate?, IbisError] {
  let trimmed = trim_ascii(token)
  if to_lower_ascii(trimmed) == "na" {
    return Ok(None)
  }
  let chars = trimmed.to_array()
  let mut slash_idx = -1
  for i in 0..<chars.length() {
    if chars[i] == '/' {
      if slash_idx >= 0 {
        return Err(
          InvalidNumber(line, token, "Multiple '/' in [Ramp] dV/dt ratio"),
        )
      }
      slash_idx = i
    }
  }
  if slash_idx <= 0 || slash_idx >= chars.length() - 1 {
    return Err(
      InvalidNumber(
        line, token, "Expected '<dV>/<dt>' ratio in [Ramp] (e.g. 1.8/0.45n)",
      ),
    )
  }
  let dv_sb = StringBuilder()
  for i in 0..<slash_idx {
    dv_sb.write_char(chars[i])
  }
  let dt_sb = StringBuilder()
  for i in (slash_idx + 1)..<chars.length() {
    dt_sb.write_char(chars[i])
  }
  let dv = match parse_ibis_number(dv_sb.to_string(), Voltage, line) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let dt = match parse_ibis_number(dt_sb.to_string(), Time, line) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if dv <= 0.0 {
    return Err(
      InvalidNumber(
        line, token, "[Ramp] dV magnitude must be strictly positive",
      ),
    )
  }
  if dt <= 0.0 {
    return Err(
      InvalidNumber(line, token, "[Ramp] dt duration must be strictly positive"),
    )
  }
  Ok(Some({ dv, dt, }))
}

///|
/// Format a finite IEEE-754 `Double` canonically for lossless IBIS round-trip output.
pub fn format_ibis_double(v : Double) -> String {
  if v == 0.0 {
    "0.0"
  } else {
    v.to_string()
  }
}

///|
/// Format an optional corner value, emitting `"NA"` for `None`.
pub fn format_ibis_optional(v : Double?) -> String {
  match v {
    Some(x) => format_ibis_double(x)
    None => "NA"
  }
}
