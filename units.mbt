///|
/// Trim ASCII spaces, tabs, CR, and LF from both ends of `s`.
fn trim_ascii(s : String) -> String {
  let chars = s.to_array()
  let n = chars.length()
  let mut start = 0
  while start < n && is_ascii_ws(chars[start]) {
    start = start + 1
  }
  let mut end = n
  while end > start && is_ascii_ws(chars[end - 1]) {
    end = end - 1
  }
  let sb = StringBuilder()
  for i in start..<end {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

///|
fn is_ascii_ws(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn is_ascii_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn to_lower_ascii(s : String) -> String {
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
/// Split `s` on one or more ASCII whitespace characters.
fn split_ws(s : String) -> Array[String] {
  let out : Array[String] = []
  let chars = s.to_array()
  let n = chars.length()
  let mut i = 0
  while i < n {
    while i < n && is_ascii_ws(chars[i]) {
      i = i + 1
    }
    if i >= n {
      break
    }
    let sb = StringBuilder()
    while i < n && !is_ascii_ws(chars[i]) {
      sb.write_char(chars[i])
      i = i + 1
    }
    out.push(sb.to_string())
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
  match dim {
    Voltage => unit == "V"
    Current => unit == "A"
    Time => unit == "s" || unit == "S"
    Resistance => {
      let lu = to_lower_ascii(unit)
      lu == "ohm" || lu == "ohms"
    }
    Inductance => unit == "H"
    Capacitance => unit == "F"
    Temperature => unit == "C"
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
  let chars = trimmed.to_array()
  let n = chars.length()
  if n == 0 {
    return Err(InvalidNumber(line, token, "Empty numeric token"))
  }
  let mut i = 0
  if chars[i] == '+' || chars[i] == '-' {
    i = i + 1
  }
  let mut digit_count = 0
  while i < n && is_ascii_digit(chars[i]) {
    digit_count = digit_count + 1
    i = i + 1
  }
  if i < n && chars[i] == '.' {
    i = i + 1
    while i < n && is_ascii_digit(chars[i]) {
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
  if i < n && (chars[i] == 'e' || chars[i] == 'E') {
    i = i + 1
    let mut exp_sign = 1
    if i < n && (chars[i] == '+' || chars[i] == '-') {
      if chars[i] == '-' {
        exp_sign = -1
      }
      i = i + 1
    }
    let mut exp_digits = 0
    while i < n && is_ascii_digit(chars[i]) {
      exp_digits = exp_digits + 1
      let d = chars[i].to_int() - '0'.to_int()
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
    match ibis_scale_exp10(chars[i]) {
      Some(e10) => {
        si_exp = e10
        unit_start = i + 1
      }
      None => ()
    }
  }
  let unit_sb = StringBuilder()
  for j in unit_start..<n {
    unit_sb.write_char(chars[j])
  }
  let unit_str = unit_sb.to_string()
  if !unit_matches_dimension(unit_str, dim) {
    let raw_sb = StringBuilder()
    for j in i..<n {
      raw_sb.write_char(chars[j])
    }
    return Err(
      InvalidNumber(
        line,
        token,
        "Invalid SI scale or unit suffix '" + raw_sb.to_string() + "'",
      ),
    )
  }
  if exp_overflow {
    return Err(
      InvalidNumber(line, token, "Scientific exponent out of finite range"),
    )
  }
  let total_exp = exp_val + si_exp
  let folded_sb = StringBuilder()
  for j in 0..<mantissa_end {
    folded_sb.write_char(chars[j])
  }
  if total_exp != 0 {
    folded_sb.write_char('e')
    folded_sb.write_string(total_exp.to_string())
  }
  let scaled = try @string.parse_double(folded_sb.to_string()) catch {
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
