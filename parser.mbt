///|
priv enum IvTableKind {
  IvPulldown
  IvPullup
  IvGndClamp
  IvPowerClamp
}

///|
priv enum TripletTarget {
  TrTemperature
  TrVoltage
  TrPullupRef
  TrPulldownRef
  TrPowerClampRef
  TrGndClampRef
}

///|
priv enum ParserSection {
  SecHeader
  SecFileName
  SecFileRev
  SecDate
  SecSource
  SecNotes
  SecDisclaimer
  SecCopyright
  SecComponent
  SecManufacturer
  SecPackage
  SecPin
  SecDiffPin
  SecModelSelector
  SecModel
  SecModelSpec
  SecModelTriplet(TripletTarget)
  SecIvTable(IvTableKind)
  SecRamp
  SecWaveform
  SecEnd
}

///|
priv struct ModelSelectorBuilder {
  name : String
  start_line : Int32
  entries : Array[ModelSelectorEntry]
}

///|
priv struct ComponentBuilder {
  name : String
  mut manufacturer : String
  mut r_pkg : Triplet?
  mut l_pkg : Triplet?
  mut c_pkg : Triplet?
  pins : Array[PinEntry]
  diff_pins : Array[DiffPinEntry]
}

///|
priv struct WaveformBuilder {
  edge : SwitchingEdge
  start_line : Int32
  mut r_fixture : Double?
  mut v_fixture : Double?
  mut v_fixture_min : Double?
  mut v_fixture_max : Double?
  mut c_fixture : Double?
  mut l_fixture : Double?
  mut r_dut : Double?
  mut l_dut : Double?
  mut c_dut : Double?
  points : Array[VtPoint]
}

///|
priv struct ModelBuilder {
  name : String
  start_line : Int32
  mut model_type : ModelType?
  mut polarity : Polarity?
  mut enable : EnableMode?
  mut vinl : Double?
  mut vinh : Double?
  mut vmeas : Double?
  mut cref : Double?
  mut rref : Double?
  mut vref : Double?
  mut c_comp : Triplet?
  mut c_comp_pullup : Triplet?
  mut c_comp_pulldown : Triplet?
  mut c_comp_power_clamp : Triplet?
  mut c_comp_gnd_clamp : Triplet?
  mut model_spec : ModelSpec?
  mut temperature_range : Triplet?
  mut voltage_range : Triplet?
  mut pullup_reference : Triplet?
  mut pulldown_reference : Triplet?
  mut power_clamp_reference : Triplet?
  mut gnd_clamp_reference : Triplet?
  pulldown : Array[IvPoint]
  pullup : Array[IvPoint]
  gnd_clamp : Array[IvPoint]
  power_clamp : Array[IvPoint]
  mut has_pulldown : Bool
  mut has_pullup : Bool
  mut has_gnd_clamp : Bool
  mut has_power_clamp : Bool
  mut ramp_r : RampTriplet?
  mut ramp_f : RampTriplet?
  mut ramp_r_load : Double?
  mut has_ramp : Bool
  rising_waveforms : Array[WaveformTable]
  falling_waveforms : Array[WaveformTable]
}

///|
fn is_valid_comment_char(c : Char) -> Bool {
  match c {
    '!'
    | '"'
    | '#'
    | '$'
    | '%'
    | '&'
    | '\''
    | '('
    | ')'
    | '*'
    | ','
    | ':'
    | ';'
    | '<'
    | '>'
    | '?'
    | '@'
    | '\\'
    | '^'
    | '`'
    | '{'
    | '|'
    | '}'
    | '~' => true
    _ => false
  }
}

///|
fn is_supported_ibis_ver(v : String) -> Bool {
  match v {
    "3.2" | "4.0" | "4.1" | "4.2" | "5.0" | "5.1" => true
    _ => false
  }
}

///|
/// Whether `model_name` is one of the ANSI/EIA-656 reserved pin keywords (`POWER`, `GND`, `NC`).
pub fn is_reserved_pin_model(model_name : String) -> Bool {
  model_name == "POWER" || model_name == "GND" || model_name == "NC"
}

///|
/// Strictly decode UTF-8 (with optional UTF-8 BOM) or UTF-16 LE/BE (with BOM) bytes to `String`.
/// Rejects malformed UTF-8 sequences, overlong encodings, and unpaired UTF-16 surrogates
/// without inserting `U+FFFD` replacement characters.
pub fn decode_ibis_bytes(data : Bytes) -> Result[String, IbisError] {
  let n = data.length()
  if n == 0 {
    return Err(InvalidEncoding(0, "Empty IBIS input"))
  }
  // Check UTF-16 LE BOM (FF FE) or UTF-16 BE BOM (FE FF)
  if n >= 2 && data[0] == b'\xFF' && data[1] == b'\xFE' {
    return decode_utf16(data, 2, true)
  }
  if n >= 2 && data[0] == b'\xFE' && data[1] == b'\xFF' {
    return decode_utf16(data, 2, false)
  }
  let mut i = 0
  if n >= 3 && data[0] == b'\xEF' && data[1] == b'\xBB' && data[2] == b'\xBF' {
    i = 3
  }
  let sb = StringBuilder()
  while i < n {
    let b0 = data[i].to_int()
    if b0 < 0x80 {
      sb.write_char(b0.unsafe_to_char())
      i = i + 1
    } else if b0 >= 0xC2 && b0 <= 0xDF {
      if i + 1 >= n {
        return Err(InvalidEncoding(i, "Truncated 2-byte UTF-8 sequence"))
      }
      let b1 = data[i + 1].to_int()
      if (b1 & 0xC0) != 0x80 {
        return Err(InvalidEncoding(i + 1, "Invalid UTF-8 continuation byte"))
      }
      let cp = ((b0 & 0x1F) << 6) | (b1 & 0x3F)
      sb.write_char(cp.unsafe_to_char())
      i = i + 2
    } else if b0 >= 0xE0 && b0 <= 0xEF {
      if i + 2 >= n {
        return Err(InvalidEncoding(i, "Truncated 3-byte UTF-8 sequence"))
      }
      let b1 = data[i + 1].to_int()
      let b2 = data[i + 2].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 {
        return Err(InvalidEncoding(i, "Invalid UTF-8 continuation byte"))
      }
      let cp = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
      if cp < 0x800 {
        return Err(InvalidEncoding(i, "Overlong 3-byte UTF-8 encoding"))
      }
      if cp >= 0xD800 && cp <= 0xDFFF {
        return Err(InvalidEncoding(i, "Surrogate code point in UTF-8"))
      }
      sb.write_char(cp.unsafe_to_char())
      i = i + 3
    } else if b0 >= 0xF0 && b0 <= 0xF4 {
      if i + 3 >= n {
        return Err(InvalidEncoding(i, "Truncated 4-byte UTF-8 sequence"))
      }
      let b1 = data[i + 1].to_int()
      let b2 = data[i + 2].to_int()
      let b3 = data[i + 3].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 {
        return Err(InvalidEncoding(i, "Invalid UTF-8 continuation byte"))
      }
      let cp = ((b0 & 0x07) << 18) |
        ((b1 & 0x3F) << 12) |
        ((b2 & 0x3F) << 6) |
        (b3 & 0x3F)
      if cp < 0x10000 || cp > 0x10FFFF {
        return Err(InvalidEncoding(i, "Out-of-range 4-byte UTF-8 code point"))
      }
      sb.write_char(cp.unsafe_to_char())
      i = i + 4
    } else {
      return Err(
        InvalidEncoding(i, "Invalid UTF-8 leading byte 0x" + b0.to_string()),
      )
    }
  }
  Ok(sb.to_string())
}

///|
fn decode_utf16(
  data : Bytes,
  start : Int32,
  little_endian : Bool,
) -> Result[String, IbisError] {
  let n = data.length()
  if (n - start) % 2 != 0 {
    return Err(InvalidEncoding(n - 1, "Odd byte length in UTF-16 stream"))
  }
  let sb = StringBuilder()
  let mut i = start
  while i < n {
    let u = if little_endian {
      data[i].to_int() | (data[i + 1].to_int() << 8)
    } else {
      (data[i].to_int() << 8) | data[i + 1].to_int()
    }
    if u >= 0xD800 && u <= 0xDBFF {
      if i + 3 >= n {
        return Err(InvalidEncoding(i, "Truncated UTF-16 high surrogate"))
      }
      let u2 = if little_endian {
        data[i + 2].to_int() | (data[i + 3].to_int() << 8)
      } else {
        (data[i + 2].to_int() << 8) | data[i + 3].to_int()
      }
      if u2 < 0xDC00 || u2 > 0xDFFF {
        return Err(InvalidEncoding(i + 2, "Unpaired UTF-16 high surrogate"))
      }
      let cp = 0x10000 + (((u - 0xD800) << 10) | (u2 - 0xDC00))
      sb.write_char(cp.unsafe_to_char())
      i = i + 4
    } else if u >= 0xDC00 && u <= 0xDFFF {
      return Err(InvalidEncoding(i, "Unpaired UTF-16 low surrogate"))
    } else {
      sb.write_char(u.unsafe_to_char())
      i = i + 2
    }
  }
  Ok(sb.to_string())
}

///|
/// Split text into lines preserving exact 1-based line numbers across CRLF, LF, and CR.
fn split_lines_exact(text : String) -> Array[String] {
  let n = text.length()
  let lines : Array[String] = []
  let mut i = 0
  if n > 0 && text.code_unit_at(0) == 0xFEFF {
    i = 1
  }
  let mut start = i
  while i < n {
    let u = text.code_unit_at(i)
    if u == 0x0D {
      lines.push(text.unsafe_substring(start~, end=i))
      if i + 1 < n && text.code_unit_at(i + 1) == 0x0A {
        i = i + 2
      } else {
        i = i + 1
      }
      start = i
    } else if u == 0x0A {
      lines.push(text.unsafe_substring(start~, end=i))
      i = i + 1
      start = i
    } else {
      i = i + 1
    }
  }
  lines.push(text.unsafe_substring(start~, end=n))
  lines
}

///|
fn strip_comment(line : String, comment_char : Char) -> String {
  let cc = comment_char.to_int().to_uint16()
  let n = line.length()
  let mut end = n
  for i in 0..<n {
    if line.code_unit_at(i) == cc {
      end = i
      break
    }
  }
  let sliced = if end == n {
    line
  } else {
    line.unsafe_substring(start=0, end~)
  }
  trim_ascii(sliced)
}

///|
fn extract_bracket_keyword(
  line : String,
  line_no : Int32,
) -> Result[(String, String)?, IbisError] {
  let trimmed = trim_ascii(line)
  let n = trimmed.length()
  if n == 0 || trimmed.code_unit_at(0) != 0x5B {
    return Ok(None)
  }
  let mut close_idx = -1
  for i in 1..<n {
    if trimmed.code_unit_at(i) == 0x5D {
      close_idx = i
      break
    }
  }
  if close_idx < 0 {
    return Err(
      SyntaxError(line_no, "Unclosed '[' keyword bracket in '" + trimmed + "'"),
    )
  }
  let raw_kw = trim_ascii(trimmed.unsafe_substring(start=1, end=close_idx))
  if raw_kw == "" {
    return Err(SyntaxError(line_no, "Empty bracketed keyword '[]'"))
  }
  let rest = if close_idx + 1 < n {
    trim_ascii(trimmed.unsafe_substring(start=close_idx + 1, end=n))
  } else {
    ""
  }
  Ok(Some((raw_kw, rest)))
}

///|
fn parse_triplet_tokens(
  tokens : Array[String],
  start : Int32,
  dim : UnitDimension,
  line_no : Int32,
  label : String,
) -> Result[Triplet, IbisError] {
  if tokens.length() - start != 3 {
    return Err(
      SyntaxError(
        line_no,
        label +
        " expects exactly 3 columns (typ min max), got " +
        (tokens.length() - start).to_string(),
      ),
    )
  }
  let typ = match parse_ibis_number(tokens[start], dim, line_no) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let min = match parse_ibis_optional_number(tokens[start + 1], dim, line_no) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let max = match parse_ibis_optional_number(tokens[start + 2], dim, line_no) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  Ok({ typ, min, max, })
}

///|
fn parse_key_value_assign(line : String) -> (String, String)? {
  let n = line.length()
  let mut eq_idx = -1
  for i in 0..<n {
    if line.code_unit_at(i) == 0x3D {
      eq_idx = i
      break
    }
  }
  if eq_idx < 0 {
    return None
  }
  let k = trim_ascii(line.unsafe_substring(start=0, end=eq_idx))
  let v = if eq_idx + 1 < n {
    trim_ascii(line.unsafe_substring(start=eq_idx + 1, end=n))
  } else {
    ""
  }
  Some((k, v))
}

///|
fn validate_iv_monotonic_axis(
  pts : Array[IvPoint],
  table_name : String,
  start_line : Int32,
) -> Result[Unit, IbisError] {
  if pts.length() < 2 {
    return Err(
      SyntaxError(
        start_line,
        table_name + " table must contain at least 2 (V, I) data rows",
      ),
    )
  }
  let mut dir = 0
  for i in 1..<pts.length() {
    let dv = pts[i].voltage - pts[i - 1].voltage
    if dv == 0.0 {
      return Err(
        NonMonotonicAxis(
          start_line + i,
          table_name +
          " contains duplicate voltage sample V=" +
          pts[i].voltage.to_string(),
        ),
      )
    }
    let step_dir = if dv > 0.0 { 1 } else { -1 }
    if dir == 0 {
      dir = step_dir
    } else if step_dir != dir {
      return Err(
        NonMonotonicAxis(
          start_line + i,
          table_name +
          " voltage axis reverses direction at V=" +
          pts[i].voltage.to_string(),
        ),
      )
    }
  }
  Ok(())
}

///|
fn finalize_waveform(wb : WaveformBuilder) -> Result[WaveformTable, IbisError] {
  let r_fixture = match wb.r_fixture {
    Some(r) =>
      if r <= 0.0 {
        return Err(
          SyntaxError(
            wb.start_line,
            "Waveform R_fixture must be strictly positive",
          ),
        )
      } else {
        r
      }
    None =>
      return Err(
        MissingRequiredSection(
          "R_fixture in waveform starting at line " + wb.start_line.to_string(),
        ),
      )
  }
  let v_fixture = match wb.v_fixture {
    Some(v) => v
    None =>
      return Err(
        MissingRequiredSection(
          "V_fixture in waveform starting at line " + wb.start_line.to_string(),
        ),
      )
  }
  if wb.points.length() < 2 {
    return Err(
      SyntaxError(
        wb.start_line,
        "Waveform table must contain at least 2 V-t data rows",
      ),
    )
  }
  Ok({
    edge: wb.edge,
    r_fixture,
    v_fixture,
    v_fixture_min: wb.v_fixture_min,
    v_fixture_max: wb.v_fixture_max,
    c_fixture: wb.c_fixture,
    l_fixture: wb.l_fixture,
    r_dut: wb.r_dut,
    l_dut: wb.l_dut,
    c_dut: wb.c_dut,
    points: wb.points,
  })
}

///|
fn finalize_component(
  cb : ComponentBuilder,
) -> Result[IbisComponent, IbisError] {
  if cb.manufacturer == "" {
    return Err(
      MissingRequiredSection("[Manufacturer] in component '" + cb.name + "'"),
    )
  }
  let r_pkg = match cb.r_pkg {
    Some(v) => v
    None =>
      return Err(
        MissingRequiredSection("R_pkg in [Package] for '" + cb.name + "'"),
      )
  }
  let l_pkg = match cb.l_pkg {
    Some(v) => v
    None =>
      return Err(
        MissingRequiredSection("L_pkg in [Package] for '" + cb.name + "'"),
      )
  }
  let c_pkg = match cb.c_pkg {
    Some(v) => v
    None =>
      return Err(
        MissingRequiredSection("C_pkg in [Package] for '" + cb.name + "'"),
      )
  }
  if cb.pins.length() == 0 {
    return Err(
      MissingRequiredSection("[Pin] entries in component '" + cb.name + "'"),
    )
  }
  Ok({
    name: cb.name,
    manufacturer: cb.manufacturer,
    package_spec: { r_pkg, l_pkg, c_pkg, },
    pins: cb.pins,
    diff_pins: cb.diff_pins,
  })
}

///|
fn finalize_model(mb : ModelBuilder) -> Result[IbisModel, IbisError] {
  let model_type = match mb.model_type {
    Some(mt) => mt
    None =>
      return Err(
        MissingRequiredSection("Model_type in [Model] '" + mb.name + "'"),
      )
  }
  let c_comp = match mb.c_comp {
    Some(cc) => cc
    None =>
      return Err(MissingRequiredSection("C_comp in [Model] '" + mb.name + "'"))
  }
  if mb.voltage_range is None &&
    mb.pullup_reference is None &&
    mb.pulldown_reference is None &&
    mb.power_clamp_reference is None &&
    mb.gnd_clamp_reference is None {
    return Err(
      MissingRequiredSection(
        "[Voltage Range] (or voltage reference) in [Model] '" + mb.name + "'",
      ),
    )
  }
  if mb.has_pulldown {
    match validate_iv_monotonic_axis(mb.pulldown, "[Pulldown]", mb.start_line) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  if mb.has_pullup {
    match validate_iv_monotonic_axis(mb.pullup, "[Pullup]", mb.start_line) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  if mb.has_gnd_clamp {
    match
      validate_iv_monotonic_axis(mb.gnd_clamp, "[GND Clamp]", mb.start_line) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  if mb.has_power_clamp {
    match
      validate_iv_monotonic_axis(mb.power_clamp, "[POWER Clamp]", mb.start_line) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  let ramp : RampSpec? = if mb.has_ramp {
    if mb.ramp_r is None && mb.ramp_f is None {
      return Err(
        SyntaxError(
          mb.start_line,
          "[Ramp] section in '" + mb.name + "' missing dV/dt_r and dV/dt_f",
        ),
      )
    }
    Some({ dv_dt_r: mb.ramp_r, dv_dt_f: mb.ramp_f, r_load: mb.ramp_r_load, })
  } else {
    None
  }
  Ok({
    name: mb.name,
    model_type,
    polarity: mb.polarity,
    enable: mb.enable,
    vinl: mb.vinl,
    vinh: mb.vinh,
    vmeas: mb.vmeas,
    cref: mb.cref,
    rref: mb.rref,
    vref: mb.vref,
    c_comp,
    c_comp_pullup: mb.c_comp_pullup,
    c_comp_pulldown: mb.c_comp_pulldown,
    c_comp_power_clamp: mb.c_comp_power_clamp,
    c_comp_gnd_clamp: mb.c_comp_gnd_clamp,
    model_spec: mb.model_spec,
    temperature_range: mb.temperature_range,
    voltage_range: mb.voltage_range,
    pullup_reference: mb.pullup_reference,
    pulldown_reference: mb.pulldown_reference,
    power_clamp_reference: mb.power_clamp_reference,
    gnd_clamp_reference: mb.gnd_clamp_reference,
    pulldown: mb.pulldown,
    pullup: mb.pullup,
    gnd_clamp: mb.gnd_clamp,
    power_clamp: mb.power_clamp,
    ramp,
    rising_waveforms: mb.rising_waveforms,
    falling_waveforms: mb.falling_waveforms,
  })
}

///|
fn assign_model_triplet(
  mb : ModelBuilder,
  target : TripletTarget,
  tr : Triplet,
) -> Unit {
  match target {
    TrTemperature => mb.temperature_range = Some(tr)
    TrVoltage => mb.voltage_range = Some(tr)
    TrPullupRef => mb.pullup_reference = Some(tr)
    TrPulldownRef => mb.pulldown_reference = Some(tr)
    TrPowerClampRef => mb.power_clamp_reference = Some(tr)
    TrGndClampRef => mb.gnd_clamp_reference = Some(tr)
  }
}

///|
fn triplet_dimension(target : TripletTarget) -> UnitDimension {
  match target {
    TrTemperature => Temperature
    TrVoltage | TrPullupRef | TrPulldownRef | TrPowerClampRef | TrGndClampRef =>
      Voltage
  }
}

///|
fn triplet_label(target : TripletTarget) -> String {
  match target {
    TrTemperature => "[Temperature Range]"
    TrVoltage => "[Voltage Range]"
    TrPullupRef => "[Pullup Reference]"
    TrPulldownRef => "[Pulldown Reference]"
    TrPowerClampRef => "[POWER Clamp Reference]"
    TrGndClampRef => "[GND Clamp Reference]"
  }
}

///|
/// Parse an ANSI/EIA-656 IBIS (`.ibs`) document from raw UTF-8 or UTF-16 BOM bytes.
///
/// When `check_pin_refs` is `true` (default), unreferenced `[Pin]` model names and
/// invalid `[Diff Pin]` pin names fail immediately with `InvalidModelReference`.
pub fn parse_ibis_bytes(
  data : Bytes,
  check_pin_refs~ : Bool = true,
) -> Result[IbisFile, IbisError] {
  let text = match decode_ibis_bytes(data) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  parse_ibis(text, check_pin_refs~)
}

///|
/// Parse an ANSI/EIA-656 IBIS (`.ibs`) text document (versions 3.2 / 4.2 / 5.1) with fail-closed validation.
///
/// Set `check_pin_refs=false` only when parsing a potentially defective file solely to inspect
/// referential-integrity findings through `audit_ibis`.
pub fn parse_ibis(
  text : String,
  check_pin_refs~ : Bool = true,
) -> Result[IbisFile, IbisError] {
  let lines = split_lines_exact(text)
  let mut comment_char : Char = '|'
  let mut ibis_ver : String? = None
  let mut file_name : String? = None
  let mut file_rev : String? = None
  let mut date : String? = None
  let mut source : String? = None
  let notes : Array[String] = []
  let disclaimer : Array[String] = []
  let mut copyright : String? = None
  let mut saw_end = false

  let components : Array[IbisComponent] = []
  let model_selectors : Array[ModelSelector] = []
  let models : Array[IbisModel] = []
  let mut cur_comp : ComponentBuilder? = None
  let mut cur_selector : ModelSelectorBuilder? = None
  let mut cur_model : ModelBuilder? = None
  let mut cur_wf : WaveformBuilder? = None
  let mut section : ParserSection = SecHeader

  let flush_model_selector = fn() -> Result[Unit, IbisError] {
    match cur_selector {
      Some(sb) => {
        if sb.entries.length() == 0 {
          return Err(
            SyntaxError(
              sb.start_line,
              "[Model Selector] '" +
              sb.name +
              "' must declare at least 1 model entry",
            ),
          )
        }
        for existing in model_selectors {
          if existing.name == sb.name {
            return Err(
              SyntaxError(
                sb.start_line,
                "Duplicate [Model Selector] name '" + sb.name + "'",
              ),
            )
          }
        }
        model_selectors.push({ name: sb.name, entries: sb.entries, })
        cur_selector = None
        Ok(())
      }
      None => Ok(())
    }
  }

  let flush_waveform = fn() -> Result[Unit, IbisError] {
    match cur_wf {
      Some(wb) => {
        let wf = match finalize_waveform(wb) {
          Ok(w) => w
          Err(e) => return Err(e)
        }
        match cur_model {
          Some(mb) =>
            match wf.edge {
              Rising => mb.rising_waveforms.push(wf)
              Falling => mb.falling_waveforms.push(wf)
            }
          None =>
            return Err(
              SyntaxError(wb.start_line, "Waveform outside of [Model] section"),
            )
        }
        cur_wf = None
        Ok(())
      }
      None => Ok(())
    }
  }

  let flush_component = fn() -> Result[Unit, IbisError] {
    match cur_comp {
      Some(cb) => {
        let c = match finalize_component(cb) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        for existing in components {
          if existing.name == c.name {
            return Err(
              SyntaxError(1, "Duplicate [Component] name '" + c.name + "'"),
            )
          }
        }
        components.push(c)
        cur_comp = None
        Ok(())
      }
      None => Ok(())
    }
  }

  let flush_model = fn() -> Result[Unit, IbisError] {
    match flush_waveform() {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    match cur_model {
      Some(mb) => {
        let m = match finalize_model(mb) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        for existing in models {
          if existing.name == m.name {
            return Err(
              SyntaxError(
                mb.start_line,
                "Duplicate [Model] name '" + m.name + "'",
              ),
            )
          }
        }
        models.push(m)
        cur_model = None
        Ok(())
      }
      None => Ok(())
    }
  }

  for idx in 0..<lines.length() {
    let line_no = idx + 1
    let raw_line = lines[idx]
    let trimmed_raw = trim_ascii(raw_line)
    if trimmed_raw == "" {
      continue
    }

    // Handle [Comment Char] BEFORE stripping comments so switching from/to the active comment char works.
    let mut handled_comment_char = false
    if trimmed_raw.code_unit_at(0) == 0x5B {
      match extract_bracket_keyword(trimmed_raw, line_no) {
        Err(e) => return Err(e)
        Ok(Some((raw_kw, raw_rest))) =>
          if normalize_keyword(raw_kw) == "comment char" {
            let parts = split_ws(raw_rest)
            if parts.length() == 0 {
              return Err(
                SyntaxError(
                  line_no, "[Comment Char] requires '<c>_char' argument",
                ),
              )
            }
            let arg = parts[0]
            let ach = arg.to_array()
            if ach.length() != 6 ||
              ach[1] != '_' ||
              ach[2] != 'c' ||
              ach[3] != 'h' ||
              ach[4] != 'a' ||
              ach[5] != 'r' {
              return Err(
                SyntaxError(
                  line_no,
                  "Invalid [Comment Char] directive '" +
                  arg +
                  "' (expected '<c>_char')",
                ),
              )
            }
            if !is_valid_comment_char(ach[0]) {
              return Err(
                SyntaxError(
                  line_no,
                  "Disallowed [Comment Char] character '" +
                  ach[0].to_string() +
                  "'",
                ),
              )
            }
            comment_char = ach[0]
            handled_comment_char = true
          }
        Ok(None) => ()
      }
    }
    if handled_comment_char {
      continue
    }

    let cleaned = strip_comment(raw_line, comment_char)
    if cleaned == "" {
      continue
    }

    // Check if this line introduces a bracketed keyword
    match extract_bracket_keyword(cleaned, line_no) {
      Err(e) => return Err(e)
      Ok(Some((raw_kw, rest))) => {
        let kw = normalize_keyword(raw_kw)
        match flush_waveform() {
          Err(e) => return Err(e)
          Ok(_) => ()
        }
        match kw {
          "ibis ver" => {
            let ver = trim_ascii(rest)
            if !is_supported_ibis_ver(ver) {
              return Err(
                SyntaxError(
                  line_no,
                  "Unsupported or malformed [IBIS Ver] '" +
                  ver +
                  "' (supported: 3.2, 4.0, 4.1, 4.2, 5.0, 5.1)",
                ),
              )
            }
            ibis_ver = Some(ver)
            section = SecHeader
          }
          "file name" => {
            let v = trim_ascii(rest)
            if v != "" {
              file_name = Some(v)
              section = SecHeader
            } else {
              section = SecFileName
            }
          }
          "file rev" => {
            let v = trim_ascii(rest)
            if v != "" {
              file_rev = Some(v)
              section = SecHeader
            } else {
              section = SecFileRev
            }
          }
          "date" => {
            if rest != "" {
              date = Some(rest)
            }
            section = SecDate
          }
          "source" => {
            if rest != "" {
              source = Some(rest)
            }
            section = SecSource
          }
          "notes" => {
            if rest != "" {
              notes.push(rest)
            }
            section = SecNotes
          }
          "disclaimer" => {
            if rest != "" {
              disclaimer.push(rest)
            }
            section = SecDisclaimer
          }
          "copyright" => {
            if rest != "" {
              copyright = Some(rest)
            }
            section = SecCopyright
          }
          "component" => {
            match flush_model_selector() {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            match flush_model() {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            match flush_component() {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            if rest == "" {
              return Err(
                SyntaxError(line_no, "[Component] requires a component name"),
              )
            }
            cur_comp = Some({
              name: rest,
              manufacturer: "",
              r_pkg: None,
              l_pkg: None,
              c_pkg: None,
              pins: [],
              diff_pins: [],
            })
            section = SecComponent
          }
          "manufacturer" =>
            match cur_comp {
              Some(cb) =>
                if rest != "" {
                  cb.manufacturer = rest
                  section = SecComponent
                } else {
                  section = SecManufacturer
                }
              None =>
                return Err(
                  SyntaxError(
                    line_no, "[Manufacturer] appeared before any [Component]",
                  ),
                )
            }
          "model selector" => {
            match flush_component() {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            match flush_model() {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            match flush_model_selector() {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            let sel_name = trim_ascii(rest)
            if sel_name == "" {
              return Err(
                SyntaxError(
                  line_no, "[Model Selector] requires a selector name",
                ),
              )
            }
            cur_selector = Some({
              name: sel_name,
              start_line: line_no,
              entries: [],
            })
            section = SecModelSelector
          }
          "package" =>
            match cur_comp {
              Some(_) => section = SecPackage
              None =>
                return Err(
                  SyntaxError(
                    line_no, "[Package] appeared before any [Component]",
                  ),
                )
            }
          "pin" =>
            match cur_comp {
              Some(_) => section = SecPin
              None =>
                return Err(
                  SyntaxError(line_no, "[Pin] appeared before any [Component]"),
                )
            }
          "diff pin" =>
            match cur_comp {
              Some(_) => section = SecDiffPin
              None =>
                return Err(
                  SyntaxError(
                    line_no, "[Diff Pin] appeared before any [Component]",
                  ),
                )
            }
          "model" => {
            match flush_component() {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            match flush_model_selector() {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            match flush_model() {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            let model_name = trim_ascii(rest)
            if model_name == "" {
              return Err(SyntaxError(line_no, "[Model] requires a model name"))
            }
            cur_model = Some({
              name: model_name,
              start_line: line_no,
              model_type: None,
              polarity: None,
              enable: None,
              vinl: None,
              vinh: None,
              vmeas: None,
              cref: None,
              rref: None,
              vref: None,
              c_comp: None,
              c_comp_pullup: None,
              c_comp_pulldown: None,
              c_comp_power_clamp: None,
              c_comp_gnd_clamp: None,
              model_spec: None,
              temperature_range: None,
              voltage_range: None,
              pullup_reference: None,
              pulldown_reference: None,
              power_clamp_reference: None,
              gnd_clamp_reference: None,
              pulldown: [],
              pullup: [],
              gnd_clamp: [],
              power_clamp: [],
              has_pulldown: false,
              has_pullup: false,
              has_gnd_clamp: false,
              has_power_clamp: false,
              ramp_r: None,
              ramp_f: None,
              ramp_r_load: None,
              has_ramp: false,
              rising_waveforms: [],
              falling_waveforms: [],
            })
            section = SecModel
          }
          "model spec" =>
            match cur_model {
              Some(mb) => {
                if mb.model_spec is None {
                  mb.model_spec = Some(ModelSpec::empty())
                }
                section = SecModelSpec
              }
              None =>
                return Err(
                  SyntaxError(
                    line_no, "[Model Spec] appeared outside any [Model]",
                  ),
                )
            }
          "temperature range"
          | "voltage range"
          | "pullup reference"
          | "pulldown reference"
          | "power clamp reference"
          | "gnd clamp reference" => {
            let target = match kw {
              "temperature range" => TrTemperature
              "voltage range" => TrVoltage
              "pullup reference" => TrPullupRef
              "pulldown reference" => TrPulldownRef
              "power clamp reference" => TrPowerClampRef
              _ => TrGndClampRef
            }
            match cur_model {
              Some(mb) =>
                if rest != "" {
                  let toks = split_ws(rest)
                  let tr = match
                    parse_triplet_tokens(
                      toks,
                      0,
                      triplet_dimension(target),
                      line_no,
                      triplet_label(target),
                    ) {
                    Ok(v) => v
                    Err(e) => return Err(e)
                  }
                  assign_model_triplet(mb, target, tr)
                  section = SecModel
                } else {
                  section = SecModelTriplet(target)
                }
              None =>
                return Err(
                  SyntaxError(
                    line_no,
                    "[" + raw_kw + "] appeared outside any [Model]",
                  ),
                )
            }
          }
          "pulldown" =>
            match cur_model {
              Some(mb) => {
                mb.has_pulldown = true
                section = SecIvTable(IvPulldown)
              }
              None =>
                return Err(
                  SyntaxError(line_no, "[Pulldown] outside any [Model]"),
                )
            }
          "pullup" =>
            match cur_model {
              Some(mb) => {
                mb.has_pullup = true
                section = SecIvTable(IvPullup)
              }
              None =>
                return Err(SyntaxError(line_no, "[Pullup] outside any [Model]"))
            }
          "gnd clamp" =>
            match cur_model {
              Some(mb) => {
                mb.has_gnd_clamp = true
                section = SecIvTable(IvGndClamp)
              }
              None =>
                return Err(
                  SyntaxError(line_no, "[GND Clamp] outside any [Model]"),
                )
            }
          "power clamp" =>
            match cur_model {
              Some(mb) => {
                mb.has_power_clamp = true
                section = SecIvTable(IvPowerClamp)
              }
              None =>
                return Err(
                  SyntaxError(line_no, "[POWER Clamp] outside any [Model]"),
                )
            }
          "ramp" =>
            match cur_model {
              Some(mb) => {
                mb.has_ramp = true
                section = SecRamp
              }
              None =>
                return Err(SyntaxError(line_no, "[Ramp] outside any [Model]"))
            }
          "rising waveform" =>
            match cur_model {
              Some(_) => {
                cur_wf = Some({
                  edge: Rising,
                  start_line: line_no,
                  r_fixture: None,
                  v_fixture: None,
                  v_fixture_min: None,
                  v_fixture_max: None,
                  c_fixture: None,
                  l_fixture: None,
                  r_dut: None,
                  l_dut: None,
                  c_dut: None,
                  points: [],
                })
                section = SecWaveform
              }
              None =>
                return Err(
                  SyntaxError(line_no, "[Rising Waveform] outside any [Model]"),
                )
            }
          "falling waveform" =>
            match cur_model {
              Some(_) => {
                cur_wf = Some({
                  edge: Falling,
                  start_line: line_no,
                  r_fixture: None,
                  v_fixture: None,
                  v_fixture_min: None,
                  v_fixture_max: None,
                  c_fixture: None,
                  l_fixture: None,
                  r_dut: None,
                  l_dut: None,
                  c_dut: None,
                  points: [],
                })
                section = SecWaveform
              }
              None =>
                return Err(
                  SyntaxError(line_no, "[Falling Waveform] outside any [Model]"),
                )
            }
          "end" => {
            saw_end = true
            section = SecEnd
            break
          }
          _ => return Err(UnsupportedKeyword(line_no, "[" + raw_kw + "]"))
        }
        continue
      }
      Ok(None) => ()
    }

    // Parse data / sub-parameter line according to active section
    match section {
      SecHeader =>
        return Err(
          SyntaxError(
            line_no,
            "Unexpected text outside any IBIS section: '" + cleaned + "'",
          ),
        )
      SecFileName => {
        file_name = Some(cleaned)
        section = SecHeader
      }
      SecFileRev => {
        file_rev = Some(cleaned)
        section = SecHeader
      }
      SecDate =>
        date = match date {
          Some(prev) => Some(prev + " " + cleaned)
          None => Some(cleaned)
        }
      SecSource =>
        source = match source {
          Some(prev) => Some(prev + " " + cleaned)
          None => Some(cleaned)
        }
      SecNotes => notes.push(cleaned)
      SecDisclaimer => disclaimer.push(cleaned)
      SecCopyright =>
        copyright = match copyright {
          Some(prev) => Some(prev + " " + cleaned)
          None => Some(cleaned)
        }
      SecComponent =>
        return Err(
          SyntaxError(
            line_no,
            "Unexpected line inside [Component] before sub-keyword: '" +
            cleaned +
            "'",
          ),
        )
      SecManufacturer =>
        match cur_comp {
          Some(cb) => {
            cb.manufacturer = cleaned
            section = SecComponent
          }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing component"),
            )
        }
      SecPackage =>
        match cur_comp {
          Some(cb) => {
            let toks = split_ws(cleaned)
            if toks.length() == 0 {
              continue
            }
            let head = to_lower_ascii(toks[0])
            if head == "variable" {
              continue
            }
            match head {
              "r_pkg" => {
                let tr = match
                  parse_triplet_tokens(toks, 1, Resistance, line_no, "R_pkg") {
                  Ok(v) => v
                  Err(e) => return Err(e)
                }
                cb.r_pkg = Some(tr)
              }
              "l_pkg" => {
                let tr = match
                  parse_triplet_tokens(toks, 1, Inductance, line_no, "L_pkg") {
                  Ok(v) => v
                  Err(e) => return Err(e)
                }
                cb.l_pkg = Some(tr)
              }
              "c_pkg" => {
                let tr = match
                  parse_triplet_tokens(toks, 1, Capacitance, line_no, "C_pkg") {
                  Ok(v) => v
                  Err(e) => return Err(e)
                }
                cb.c_pkg = Some(tr)
              }
              _ =>
                return Err(
                  SyntaxError(
                    line_no,
                    "Unknown [Package] variable '" + toks[0] + "'",
                  ),
                )
            }
          }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing component"),
            )
        }
      SecPin =>
        match cur_comp {
          Some(cb) => {
            let toks = split_ws(cleaned)
            if toks.length() != 3 && toks.length() != 6 {
              return Err(
                SyntaxError(
                  line_no,
                  "[Pin] row expects 3 or 6 columns, got " +
                  toks.length().to_string(),
                ),
              )
            }
            let r_pin = if toks.length() == 6 {
              match parse_ibis_optional_number(toks[3], Resistance, line_no) {
                Ok(v) => v
                Err(e) => return Err(e)
              }
            } else {
              None
            }
            let l_pin = if toks.length() == 6 {
              match parse_ibis_optional_number(toks[4], Inductance, line_no) {
                Ok(v) => v
                Err(e) => return Err(e)
              }
            } else {
              None
            }
            let c_pin = if toks.length() == 6 {
              match parse_ibis_optional_number(toks[5], Capacitance, line_no) {
                Ok(v) => v
                Err(e) => return Err(e)
              }
            } else {
              None
            }
            cb.pins.push({
              pin_name: toks[0],
              signal_name: toks[1],
              model_name: toks[2],
              r_pin,
              l_pin,
              c_pin,
            })
          }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing component"),
            )
        }
      SecDiffPin =>
        match cur_comp {
          Some(cb) => {
            let toks = split_ws(cleaned)
            if toks.length() != 4 && toks.length() != 6 {
              return Err(
                SyntaxError(
                  line_no,
                  "[Diff Pin] row expects 4 or 6 columns, got " +
                  toks.length().to_string(),
                ),
              )
            }
            let vdiff = match
              parse_ibis_optional_number(toks[2], Voltage, line_no) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            let tdelay_typ = match
              parse_ibis_optional_number(toks[3], Time, line_no) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            let tdelay_min = if toks.length() == 6 {
              match parse_ibis_optional_number(toks[4], Time, line_no) {
                Ok(v) => v
                Err(e) => return Err(e)
              }
            } else {
              None
            }
            let tdelay_max = if toks.length() == 6 {
              match parse_ibis_optional_number(toks[5], Time, line_no) {
                Ok(v) => v
                Err(e) => return Err(e)
              }
            } else {
              None
            }
            cb.diff_pins.push({
              pin_name: toks[0],
              inv_pin: toks[1],
              vdiff,
              tdelay_typ,
              tdelay_min,
              tdelay_max,
            })
          }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing component"),
            )
        }
      SecModelSelector =>
        match cur_selector {
          Some(sb) => {
            let toks = split_ws(cleaned)
            if toks.length() == 0 {
              continue
            }
            let mname = toks[0]
            let desc_sb = StringBuilder()
            for ti in 1..<toks.length() {
              if ti > 1 {
                desc_sb.write_char(' ')
              }
              desc_sb.write_string(toks[ti])
            }
            sb.entries.push({
              model_name: mname,
              description: desc_sb.to_string(),
            })
          }
          None =>
            return Err(
              SyntaxError(
                line_no, "Internal parser error: missing model selector",
              ),
            )
        }
      SecModel =>
        match cur_model {
          Some(mb) =>
            match parse_key_value_assign(cleaned) {
              Some((raw_k, raw_v)) => {
                let k = to_lower_ascii(raw_k)
                match k {
                  "model_type" => {
                    let mt = match ModelType::from_ibis_string(raw_v, line_no) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    mb.model_type = Some(mt)
                  }
                  "polarity" =>
                    match to_lower_ascii(raw_v) {
                      "non-inverting" => mb.polarity = Some(NonInverting)
                      "inverting" => mb.polarity = Some(Inverting)
                      _ =>
                        return Err(
                          SyntaxError(
                            line_no,
                            "Invalid Polarity '" + raw_v + "'",
                          ),
                        )
                    }
                  "enable" =>
                    match to_lower_ascii(raw_v) {
                      "active-high" => mb.enable = Some(ActiveHigh)
                      "active-low" => mb.enable = Some(ActiveLow)
                      _ =>
                        return Err(
                          SyntaxError(line_no, "Invalid Enable '" + raw_v + "'"),
                        )
                    }
                  "vinl" => {
                    let v = match parse_ibis_number(raw_v, Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.vinl = Some(v)
                  }
                  "vinh" => {
                    let v = match parse_ibis_number(raw_v, Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.vinh = Some(v)
                  }
                  "vmeas" => {
                    let v = match parse_ibis_number(raw_v, Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.vmeas = Some(v)
                  }
                  "cref" => {
                    let v = match
                      parse_ibis_number(raw_v, Capacitance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.cref = Some(v)
                  }
                  "rref" => {
                    let v = match
                      parse_ibis_number(raw_v, Resistance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.rref = Some(v)
                  }
                  "vref" => {
                    let v = match parse_ibis_number(raw_v, Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.vref = Some(v)
                  }
                  _ =>
                    return Err(
                      SyntaxError(
                        line_no,
                        "Unknown [Model] parameter '" + raw_k + "'",
                      ),
                    )
                }
              }
              None => {
                let toks = split_ws(cleaned)
                if toks.length() < 2 {
                  return Err(
                    SyntaxError(
                      line_no,
                      "Malformed [Model] sub-parameter line: '" + cleaned + "'",
                    ),
                  )
                }
                match to_lower_ascii(toks[0]) {
                  "model_type" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(
                          line_no, "Model_type expects a single value",
                        ),
                      )
                    }
                    let mt = match
                      ModelType::from_ibis_string(toks[1], line_no) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    mb.model_type = Some(mt)
                  }
                  "polarity" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(line_no, "Polarity expects a single value"),
                      )
                    }
                    match to_lower_ascii(toks[1]) {
                      "non-inverting" => mb.polarity = Some(NonInverting)
                      "inverting" => mb.polarity = Some(Inverting)
                      _ =>
                        return Err(
                          SyntaxError(
                            line_no,
                            "Invalid Polarity '" + toks[1] + "'",
                          ),
                        )
                    }
                  }
                  "enable" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(line_no, "Enable expects a single value"),
                      )
                    }
                    match to_lower_ascii(toks[1]) {
                      "active-high" => mb.enable = Some(ActiveHigh)
                      "active-low" => mb.enable = Some(ActiveLow)
                      _ =>
                        return Err(
                          SyntaxError(
                            line_no,
                            "Invalid Enable '" + toks[1] + "'",
                          ),
                        )
                    }
                  }
                  "vinl" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(
                          line_no, "Vinl expects a single voltage value",
                        ),
                      )
                    }
                    let v = match parse_ibis_number(toks[1], Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.vinl = Some(v)
                  }
                  "vinh" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(
                          line_no, "Vinh expects a single voltage value",
                        ),
                      )
                    }
                    let v = match parse_ibis_number(toks[1], Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.vinh = Some(v)
                  }
                  "vmeas" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(
                          line_no, "Vmeas expects a single voltage value",
                        ),
                      )
                    }
                    let v = match parse_ibis_number(toks[1], Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.vmeas = Some(v)
                  }
                  "cref" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(
                          line_no, "Cref expects a single capacitance value",
                        ),
                      )
                    }
                    let v = match
                      parse_ibis_number(toks[1], Capacitance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.cref = Some(v)
                  }
                  "rref" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(
                          line_no, "Rref expects a single resistance value",
                        ),
                      )
                    }
                    let v = match
                      parse_ibis_number(toks[1], Resistance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.rref = Some(v)
                  }
                  "vref" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(
                          line_no, "Vref expects a single voltage value",
                        ),
                      )
                    }
                    let v = match parse_ibis_number(toks[1], Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    mb.vref = Some(v)
                  }
                  "c_comp" => {
                    let tr = match
                      parse_triplet_tokens(
                        toks,
                        1,
                        Capacitance,
                        line_no,
                        "C_comp",
                      ) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    mb.c_comp = Some(tr)
                  }
                  "c_comp_pullup" => {
                    let tr = match
                      parse_triplet_tokens(
                        toks,
                        1,
                        Capacitance,
                        line_no,
                        "C_comp_pullup",
                      ) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    mb.c_comp_pullup = Some(tr)
                  }
                  "c_comp_pulldown" => {
                    let tr = match
                      parse_triplet_tokens(
                        toks,
                        1,
                        Capacitance,
                        line_no,
                        "C_comp_pulldown",
                      ) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    mb.c_comp_pulldown = Some(tr)
                  }
                  "c_comp_power_clamp" => {
                    let tr = match
                      parse_triplet_tokens(
                        toks,
                        1,
                        Capacitance,
                        line_no,
                        "C_comp_power_clamp",
                      ) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    mb.c_comp_power_clamp = Some(tr)
                  }
                  "c_comp_gnd_clamp" => {
                    let tr = match
                      parse_triplet_tokens(
                        toks,
                        1,
                        Capacitance,
                        line_no,
                        "C_comp_gnd_clamp",
                      ) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    mb.c_comp_gnd_clamp = Some(tr)
                  }
                  _ =>
                    return Err(
                      SyntaxError(
                        line_no,
                        "Unknown [Model] sub-parameter '" + toks[0] + "'",
                      ),
                    )
                }
              }
            }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing model"),
            )
        }
      SecModelSpec =>
        match cur_model {
          Some(mb) => {
            let ms = match mb.model_spec {
              Some(existing) => existing
              None => ModelSpec::empty()
            }
            let (raw_k, val_toks) = match parse_key_value_assign(cleaned) {
              Some((rk, rv)) => (rk, split_ws(rv))
              None => {
                let ts = split_ws(cleaned)
                if ts.length() < 2 {
                  return Err(
                    SyntaxError(
                      line_no,
                      "Malformed [Model Spec] sub-parameter line: '" +
                      cleaned +
                      "'",
                    ),
                  )
                }
                let rest_toks : Array[String] = []
                for ti in 1..<ts.length() {
                  rest_toks.push(ts[ti])
                }
                (ts[0], rest_toks)
              }
            }
            let parse_spec_triplet = fn(
              dim : UnitDimension,
              lbl : String,
            ) -> Result[Triplet, IbisError] {
              if val_toks.length() == 1 {
                match parse_ibis_number(val_toks[0], dim, line_no) {
                  Ok(v) => Ok({ typ: v, min: None, max: None, })
                  Err(e) => Err(e)
                }
              } else {
                parse_triplet_tokens(val_toks, 0, dim, line_no, lbl)
              }
            }
            let k = to_lower_ascii(raw_k)
            let updated : ModelSpec = match k {
              "vinl" =>
                match parse_spec_triplet(Voltage, "[Model Spec] Vinl") {
                  Ok(tr) => { ..ms, vinl: Some(tr), }
                  Err(e) => return Err(e)
                }
              "vinh" =>
                match parse_spec_triplet(Voltage, "[Model Spec] Vinh") {
                  Ok(tr) => { ..ms, vinh: Some(tr), }
                  Err(e) => return Err(e)
                }
              "vmeas" =>
                match parse_spec_triplet(Voltage, "[Model Spec] Vmeas") {
                  Ok(tr) => { ..ms, vmeas: Some(tr), }
                  Err(e) => return Err(e)
                }
              "vref" =>
                match parse_spec_triplet(Voltage, "[Model Spec] Vref") {
                  Ok(tr) => { ..ms, vref: Some(tr), }
                  Err(e) => return Err(e)
                }
              "cref" =>
                match parse_spec_triplet(Capacitance, "[Model Spec] Cref") {
                  Ok(tr) => { ..ms, cref: Some(tr), }
                  Err(e) => return Err(e)
                }
              "rref" =>
                match parse_spec_triplet(Resistance, "[Model Spec] Rref") {
                  Ok(tr) => { ..ms, rref: Some(tr), }
                  Err(e) => return Err(e)
                }
              "s_overshoot_high" =>
                match
                  parse_spec_triplet(Voltage, "[Model Spec] S_overshoot_high") {
                  Ok(tr) => { ..ms, s_overshoot_high: Some(tr), }
                  Err(e) => return Err(e)
                }
              "s_overshoot_low" =>
                match
                  parse_spec_triplet(Voltage, "[Model Spec] S_overshoot_low") {
                  Ok(tr) => { ..ms, s_overshoot_low: Some(tr), }
                  Err(e) => return Err(e)
                }
              "d_overshoot_high" =>
                match
                  parse_spec_triplet(Voltage, "[Model Spec] D_overshoot_high") {
                  Ok(tr) => { ..ms, d_overshoot_high: Some(tr), }
                  Err(e) => return Err(e)
                }
              "d_overshoot_low" =>
                match
                  parse_spec_triplet(Voltage, "[Model Spec] D_overshoot_low") {
                  Ok(tr) => { ..ms, d_overshoot_low: Some(tr), }
                  Err(e) => return Err(e)
                }
              "d_overshoot_time" =>
                match
                  parse_spec_triplet(Time, "[Model Spec] D_overshoot_time") {
                  Ok(tr) => { ..ms, d_overshoot_time: Some(tr), }
                  Err(e) => return Err(e)
                }
              "pulse_high" =>
                match parse_spec_triplet(Voltage, "[Model Spec] Pulse_high") {
                  Ok(tr) => { ..ms, pulse_high: Some(tr), }
                  Err(e) => return Err(e)
                }
              "pulse_low" =>
                match parse_spec_triplet(Voltage, "[Model Spec] Pulse_low") {
                  Ok(tr) => { ..ms, pulse_low: Some(tr), }
                  Err(e) => return Err(e)
                }
              "pulse_time" =>
                match parse_spec_triplet(Time, "[Model Spec] Pulse_time") {
                  Ok(tr) => { ..ms, pulse_time: Some(tr), }
                  Err(e) => return Err(e)
                }
              _ =>
                return Err(
                  SyntaxError(
                    line_no,
                    "Unknown [Model Spec] sub-parameter '" + raw_k + "'",
                  ),
                )
            }
            mb.model_spec = Some(updated)
          }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing model"),
            )
        }
      SecModelTriplet(target) =>
        match cur_model {
          Some(mb) => {
            let toks = split_ws(cleaned)
            let tr = match
              parse_triplet_tokens(
                toks,
                0,
                triplet_dimension(target),
                line_no,
                triplet_label(target),
              ) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            assign_model_triplet(mb, target, tr)
            section = SecModel
          }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing model"),
            )
        }
      SecIvTable(kind) =>
        match cur_model {
          Some(mb) => {
            let toks = split_ws(cleaned)
            let cur_len = match kind {
              IvPulldown => mb.pulldown.length()
              IvPullup => mb.pullup.length()
              IvGndClamp => mb.gnd_clamp.length()
              IvPowerClamp => mb.power_clamp.length()
            }
            if cur_len == 0 &&
              toks.length() > 0 &&
              to_lower_ascii(toks[0]) == "voltage" {
              continue
            }
            if toks.length() != 4 {
              return Err(
                SyntaxError(
                  line_no,
                  "I-V table row expects 4 columns (V I_typ I_min I_max), got " +
                  toks.length().to_string(),
                ),
              )
            }
            let voltage = match parse_ibis_number(toks[0], Voltage, line_no) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            let i_typ = match parse_ibis_number(toks[1], Current, line_no) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            let i_min = match
              parse_ibis_optional_number(toks[2], Current, line_no) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            let i_max = match
              parse_ibis_optional_number(toks[3], Current, line_no) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            let pt : IvPoint = { voltage, i_typ, i_min, i_max, }
            match kind {
              IvPulldown => mb.pulldown.push(pt)
              IvPullup => mb.pullup.push(pt)
              IvGndClamp => mb.gnd_clamp.push(pt)
              IvPowerClamp => mb.power_clamp.push(pt)
            }
          }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing model"),
            )
        }
      SecRamp =>
        match cur_model {
          Some(mb) =>
            match parse_key_value_assign(cleaned) {
              Some((raw_k, raw_v)) =>
                if to_lower_ascii(raw_k) == "r_load" {
                  let r = match parse_ibis_number(raw_v, Resistance, line_no) {
                    Ok(v) => v
                    Err(e) => return Err(e)
                  }
                  if r <= 0.0 {
                    return Err(
                      InvalidNumber(
                        line_no, raw_v, "[Ramp] R_load must be strictly positive",
                      ),
                    )
                  }
                  mb.ramp_r_load = Some(r)
                } else {
                  return Err(
                    SyntaxError(
                      line_no,
                      "Unknown [Ramp] assignment '" + raw_k + "'",
                    ),
                  )
                }
              None => {
                let toks = split_ws(cleaned)
                if toks.length() == 0 {
                  continue
                }
                let head = to_lower_ascii(toks[0])
                if head == "variable" {
                  continue
                }
                match head {
                  "dv/dt_r" | "dv/dt_f" => {
                    if toks.length() != 4 {
                      return Err(
                        SyntaxError(
                          line_no,
                          toks[0] +
                          " expects 3 ratio columns (typ min max), got " +
                          (toks.length() - 1).to_string(),
                        ),
                      )
                    }
                    let typ_opt = match parse_ramp_ratio(toks[1], line_no) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    let typ = match typ_opt {
                      Some(r) => r
                      None =>
                        return Err(
                          InvalidNumber(
                            line_no,
                            toks[1],
                            "[Ramp] typ column cannot be NA",
                          ),
                        )
                    }
                    let min = match parse_ramp_ratio(toks[2], line_no) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    let max = match parse_ramp_ratio(toks[3], line_no) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    let rt : RampTriplet = { typ, min, max, }
                    if head == "dv/dt_r" {
                      mb.ramp_r = Some(rt)
                    } else {
                      mb.ramp_f = Some(rt)
                    }
                  }
                  "r_load" => {
                    if toks.length() != 2 {
                      return Err(
                        SyntaxError(
                          line_no, "[Ramp] R_load expects a single resistance value",
                        ),
                      )
                    }
                    let r = match
                      parse_ibis_number(toks[1], Resistance, line_no) {
                      Ok(v) => v
                      Err(e) => return Err(e)
                    }
                    if r <= 0.0 {
                      return Err(
                        InvalidNumber(
                          line_no,
                          toks[1],
                          "[Ramp] R_load must be strictly positive",
                        ),
                      )
                    }
                    mb.ramp_r_load = Some(r)
                  }
                  _ =>
                    return Err(
                      SyntaxError(
                        line_no,
                        "Unknown [Ramp] entry '" + toks[0] + "'",
                      ),
                    )
                }
              }
            }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing model"),
            )
        }
      SecWaveform =>
        match cur_wf {
          Some(wb) => {
            let mut cached_toks : Array[String]? = None
            let kv_opt : (String, String)? = match
              parse_key_value_assign(cleaned) {
              Some(p) => Some(p)
              None => {
                let ts = split_ws(cleaned)
                cached_toks = Some(ts)
                if ts.length() == 2 {
                  match to_lower_ascii(ts[0]) {
                    "r_fixture"
                    | "v_fixture"
                    | "v_fixture_min"
                    | "v_fixture_max"
                    | "c_fixture"
                    | "l_fixture"
                    | "r_dut"
                    | "l_dut"
                    | "c_dut" => Some((ts[0], ts[1]))
                    _ => None
                  }
                } else {
                  None
                }
              }
            }
            match kv_opt {
              Some((raw_k, raw_v)) => {
                if wb.points.length() > 0 {
                  return Err(
                    SyntaxError(
                      line_no,
                      "Waveform fixture parameter '" +
                      raw_k +
                      "' appeared after V-t data rows",
                    ),
                  )
                }
                match to_lower_ascii(raw_k) {
                  "r_fixture" => {
                    let v = match
                      parse_ibis_number(raw_v, Resistance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    wb.r_fixture = Some(v)
                  }
                  "v_fixture" => {
                    let v = match parse_ibis_number(raw_v, Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    wb.v_fixture = Some(v)
                  }
                  "v_fixture_min" => {
                    let v = match parse_ibis_number(raw_v, Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    wb.v_fixture_min = Some(v)
                  }
                  "v_fixture_max" => {
                    let v = match parse_ibis_number(raw_v, Voltage, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    wb.v_fixture_max = Some(v)
                  }
                  "c_fixture" => {
                    let v = match
                      parse_ibis_number(raw_v, Capacitance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    wb.c_fixture = Some(v)
                  }
                  "l_fixture" => {
                    let v = match
                      parse_ibis_number(raw_v, Inductance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    wb.l_fixture = Some(v)
                  }
                  "r_dut" => {
                    let v = match
                      parse_ibis_number(raw_v, Resistance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    wb.r_dut = Some(v)
                  }
                  "l_dut" => {
                    let v = match
                      parse_ibis_number(raw_v, Inductance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    wb.l_dut = Some(v)
                  }
                  "c_dut" => {
                    let v = match
                      parse_ibis_number(raw_v, Capacitance, line_no) {
                      Ok(x) => x
                      Err(e) => return Err(e)
                    }
                    wb.c_dut = Some(v)
                  }
                  _ =>
                    return Err(
                      SyntaxError(
                        line_no,
                        "Unknown waveform fixture parameter '" + raw_k + "'",
                      ),
                    )
                }
              }
              None => {
                let toks = match cached_toks {
                  Some(ts) => ts
                  None => split_ws(cleaned)
                }
                if wb.points.length() == 0 &&
                  toks.length() > 0 &&
                  to_lower_ascii(toks[0]) == "time" {
                  continue
                }
                if toks.length() != 4 {
                  return Err(
                    SyntaxError(
                      line_no,
                      "V-t waveform row expects 4 columns (time V_typ V_min V_max), got " +
                      toks.length().to_string(),
                    ),
                  )
                }
                let time = match parse_ibis_number(toks[0], Time, line_no) {
                  Ok(v) => v
                  Err(e) => return Err(e)
                }
                if time < 0.0 {
                  return Err(
                    NonMonotonicAxis(
                      line_no,
                      "Negative time value in V-t waveform: " + toks[0],
                    ),
                  )
                }
                if wb.points.length() > 0 {
                  let prev_t = wb.points[wb.points.length() - 1].time
                  if time <= prev_t {
                    return Err(
                      NonMonotonicAxis(
                        line_no,
                        "V-t time axis must be strictly increasing (" +
                        time.to_string() +
                        " <= " +
                        prev_t.to_string() +
                        ")",
                      ),
                    )
                  }
                }
                let v_typ = match parse_ibis_number(toks[1], Voltage, line_no) {
                  Ok(v) => v
                  Err(e) => return Err(e)
                }
                let v_min = match
                  parse_ibis_optional_number(toks[2], Voltage, line_no) {
                  Ok(v) => v
                  Err(e) => return Err(e)
                }
                let v_max = match
                  parse_ibis_optional_number(toks[3], Voltage, line_no) {
                  Ok(v) => v
                  Err(e) => return Err(e)
                }
                wb.points.push({ time, v_typ, v_min, v_max, })
              }
            }
          }
          None =>
            return Err(
              SyntaxError(line_no, "Internal parser error: missing waveform"),
            )
        }
      SecEnd => break
    }
  }

  if !saw_end {
    return Err(MissingRequiredSection("[End]"))
  }
  match flush_component() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match flush_model_selector() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match flush_model() {
    Err(e) => return Err(e)
    Ok(_) => ()
  }

  let ver = match ibis_ver {
    Some(v) => v
    None => return Err(MissingRequiredSection("[IBIS Ver]"))
  }
  let fname = match file_name {
    Some(v) => v
    None => return Err(MissingRequiredSection("[File Name]"))
  }
  let frev = match file_rev {
    Some(v) => v
    None => return Err(MissingRequiredSection("[File Rev]"))
  }
  if components.length() == 0 {
    return Err(MissingRequiredSection("[Component]"))
  }
  if models.length() == 0 {
    return Err(MissingRequiredSection("[Model]"))
  }

  let file : IbisFile = {
    header: {
      ibis_ver: ver,
      comment_char,
      file_name: fname,
      file_rev: frev,
      date,
      source,
      notes,
      disclaimer,
      copyright,
    },
    components,
    model_selectors,
    models,
  }

  if check_pin_refs {
    for ms in file.model_selectors {
      if file.find_model(ms.name) is Some(_) {
        return Err(
          InvalidModelReference(
            ms.name,
            "[Model Selector] name '" +
            ms.name +
            "' collides with a [Model] of the same name",
          ),
        )
      }
      for ent in ms.entries {
        if file.find_model(ent.model_name) is None {
          return Err(
            InvalidModelReference(
              ms.name + "." + ent.model_name,
              "[Model Selector] '" +
              ms.name +
              "' references undefined [Model] '" +
              ent.model_name +
              "'",
            ),
          )
        }
      }
    }
    for comp in file.components {
      for pin in comp.pins {
        if !is_reserved_pin_model(pin.model_name) &&
          file.find_model(pin.model_name) is None &&
          file.find_model_selector(pin.model_name) is None {
          return Err(
            InvalidModelReference(
              comp.name + "." + pin.pin_name,
              "Pin '" +
              pin.pin_name +
              "' (" +
              pin.signal_name +
              ") references undefined [Model] or [Model Selector] '" +
              pin.model_name +
              "'",
            ),
          )
        }
      }
      for dp in comp.diff_pins {
        let mut has_pos = false
        let mut has_neg = false
        for pin in comp.pins {
          if pin.pin_name == dp.pin_name {
            has_pos = true
          }
          if pin.pin_name == dp.inv_pin {
            has_neg = true
          }
        }
        if !has_pos || !has_neg {
          return Err(
            InvalidModelReference(
              comp.name + "." + dp.pin_name + "/" + dp.inv_pin,
              "[Diff Pin] references pin(s) not declared in [Pin] table",
            ),
          )
        }
      }
    }
  }

  Ok(file)
}
