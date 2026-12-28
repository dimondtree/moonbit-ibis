///|
/// PVT simulation corner defined by ANSI/EIA-656 IBIS (`Typ`, `Min`, `Max`).
#derive(Debug, Eq, ToJson)
pub(all) enum Corner {
  Typ
  Min
  Max
}

///|
/// Return all three IBIS corners in canonical order (`Typ`, `Min`, `Max`).
pub fn Corner::all() -> Array[Corner] {
  [Typ, Min, Max]
}

///|
/// Return the canonical label for a PVT corner.
pub fn Corner::label(self : Corner) -> String {
  match self {
    Typ => "typ"
    Min => "min"
    Max => "max"
  }
}

///|
/// Parse a case-insensitive corner name (`"typ"`, `"min"`, `"max"`).
pub fn Corner::parse(s : String) -> Result[Corner, IbisError] {
  match s.trim().to_lower() {
    "typ" | "typical" => Ok(Typ)
    "min" | "minimum" => Ok(Min)
    "max" | "maximum" => Ok(Max)
    _ =>
      Err(
        InvalidParameter(
          "Unknown corner '" + s + "' (expected typ, min, or max)",
        ),
      )
  }
}

///|
/// Active buffer drive state when evaluating combined I-V curves.
#derive(Debug, Eq, ToJson)
pub(all) enum DriveState {
  Low
  High
  HiZ
}

///|
/// Parse a case-insensitive drive state (`"low"`, `"high"`, `"hiz"`).
pub fn DriveState::parse(s : String) -> Result[DriveState, IbisError] {
  match s.trim().to_lower() {
    "low" | "0" | "pulldown" => Ok(Low)
    "high" | "1" | "pullup" => Ok(High)
    "hiz" | "hi-z" | "highz" | "clamp" | "input" => Ok(HiZ)
    _ =>
      Err(
        InvalidParameter(
          "Unknown drive state '" + s + "' (expected low, high, or hiz)",
        ),
      )
  }
}

///|
/// Switching edge direction for V-t waveforms and Bergeron simulations.
#derive(Debug, Eq, ToJson)
pub(all) enum SwitchingEdge {
  Rising
  Falling
}

///|
/// Parse a case-insensitive switching edge (`"rising"` or `"falling"`).
pub fn SwitchingEdge::parse(s : String) -> Result[SwitchingEdge, IbisError] {
  match s.trim().to_lower() {
    "rising" | "rise" | "lh" => Ok(Rising)
    "falling" | "fall" | "hl" => Ok(Falling)
    _ =>
      Err(
        InvalidParameter(
          "Unknown switching edge '" + s + "' (expected rising or falling)",
        ),
      )
  }
}

///|
/// Standard ANSI/EIA-656 v3.2 / v4.2 / v5.1 `Model_type` categories (all 15 behavioral buffer types).
#derive(Debug, Eq, ToJson)
pub(all) enum ModelType {
  Input
  Output
  IO
  ThreeState
  OpenDrain
  OpenSink
  OpenSource
  IOOpenDrain
  IOOpenSink
  IOOpenSource
  InputEcl
  OutputEcl
  IOEcl
  ThreeStateEcl
  Terminator
}

///|
/// Format `ModelType` using the exact ANSI/EIA-656 keyword spelling.
pub fn ModelType::to_ibis_string(self : ModelType) -> String {
  match self {
    Input => "Input"
    Output => "Output"
    IO => "I/O"
    ThreeState => "3-state"
    OpenDrain => "Open_drain"
    OpenSink => "Open_sink"
    OpenSource => "Open_source"
    IOOpenDrain => "I/O_open_drain"
    IOOpenSink => "I/O_open_sink"
    IOOpenSource => "I/O_open_source"
    InputEcl => "Input_ECL"
    OutputEcl => "Output_ECL"
    IOEcl => "I/O_ECL"
    ThreeStateEcl => "3-state_ECL"
    Terminator => "Terminator"
  }
}

///|
/// Parse a case-insensitive ANSI/EIA-656 `Model_type` string.
pub fn ModelType::from_ibis_string(
  s : String,
  line : Int32,
) -> Result[ModelType, IbisError] {
  match s.trim().to_lower() {
    "input" => Ok(Input)
    "output" => Ok(Output)
    "i/o" => Ok(IO)
    "3-state" => Ok(ThreeState)
    "open_drain" => Ok(OpenDrain)
    "open_sink" => Ok(OpenSink)
    "open_source" => Ok(OpenSource)
    "i/o_open_drain" => Ok(IOOpenDrain)
    "i/o_open_sink" => Ok(IOOpenSink)
    "i/o_open_source" => Ok(IOOpenSource)
    "input_ecl" => Ok(InputEcl)
    "output_ecl" => Ok(OutputEcl)
    "i/o_ecl" => Ok(IOEcl)
    "3-state_ecl" => Ok(ThreeStateEcl)
    "terminator" => Ok(Terminator)
    _ => Err(SyntaxError(line, "Unsupported or invalid Model_type '" + s + "'"))
  }
}

///|
/// Whether this model type has active driving capability.
pub fn ModelType::is_driver(self : ModelType) -> Bool {
  match self {
    Input | InputEcl | Terminator => false
    Output
    | IO
    | ThreeState
    | OpenDrain
    | OpenSink
    | OpenSource
    | IOOpenDrain
    | IOOpenSink
    | IOOpenSource
    | OutputEcl
    | IOEcl
    | ThreeStateEcl => true
  }
}

///|
/// Whether this model type normally includes a `[Pulldown]` I-V table.
pub fn ModelType::has_pulldown(self : ModelType) -> Bool {
  match self {
    Output
    | IO
    | ThreeState
    | OpenDrain
    | OpenSink
    | IOOpenDrain
    | IOOpenSink
    | OutputEcl
    | IOEcl
    | ThreeStateEcl => true
    Input | InputEcl | OpenSource | IOOpenSource | Terminator => false
  }
}

///|
/// Whether this model type normally includes a `[Pullup]` I-V table.
pub fn ModelType::has_pullup(self : ModelType) -> Bool {
  match self {
    Output
    | IO
    | ThreeState
    | OpenSource
    | IOOpenSource
    | OutputEcl
    | IOEcl
    | ThreeStateEcl => true
    Input
    | InputEcl
    | OpenDrain
    | OpenSink
    | IOOpenDrain
    | IOOpenSink
    | Terminator => false
  }
}

///|
/// Whether this model type is an open-drain / open-sink driver requiring external pull-up termination.
pub fn ModelType::is_open_drain(self : ModelType) -> Bool {
  match self {
    OpenDrain | OpenSink | IOOpenDrain | IOOpenSink => true
    _ => false
  }
}

///|
/// Whether this model type is an open-source driver requiring external pull-down termination.
pub fn ModelType::is_open_source(self : ModelType) -> Bool {
  match self {
    OpenSource | IOOpenSource => true
    _ => false
  }
}

///|
/// Whether this model type includes receiver input threshold semantics.
pub fn ModelType::is_receiver(self : ModelType) -> Bool {
  match self {
    Input | IO | IOOpenDrain | IOOpenSink | IOOpenSource | InputEcl | IOEcl =>
      true
    Output
    | ThreeState
    | OpenDrain
    | OpenSink
    | OpenSource
    | OutputEcl
    | ThreeStateEcl
    | Terminator => false
  }
}

///|
/// Signal polarity (`Non-Inverting` or `Inverting`).
#derive(Debug, Eq, ToJson)
pub(all) enum Polarity {
  NonInverting
  Inverting
}

///|
/// Format polarity for IBIS output.
pub fn Polarity::to_ibis_string(self : Polarity) -> String {
  match self {
    NonInverting => "Non-Inverting"
    Inverting => "Inverting"
  }
}

///|
/// Output enable polarity (`Active-High` or `Active-Low`).
#derive(Debug, Eq, ToJson)
pub(all) enum EnableMode {
  ActiveHigh
  ActiveLow
}

///|
/// Format enable mode for IBIS output.
pub fn EnableMode::to_ibis_string(self : EnableMode) -> String {
  match self {
    ActiveHigh => "Active-High"
    ActiveLow => "Active-Low"
  }
}

///|
/// Physical dimension enforced by the strict ANSI/EIA-656 SI suffix parser.
#derive(Debug, Eq, ToJson)
pub(all) enum UnitDimension {
  Voltage
  Current
  Time
  Resistance
  Inductance
  Capacitance
  Temperature
  Dimensionless
}

///|
/// Structured fail-closed diagnostics returned by the IBIS parser, solver, and simulator.
#derive(Debug, Eq, ToJson)
pub(all) enum IbisError {
  /// Syntax error at a 1-based line number. Fields: `(line, detail)`.
  SyntaxError(Int32, String)
  /// Invalid number or SI scale/unit suffix at a 1-based line number. Fields: `(line, token, detail)`.
  InvalidNumber(Int32, String, String)
  /// Unrecognized or unsupported bracketed IBIS keyword. Fields: `(line, keyword)`.
  UnsupportedKeyword(Int32, String)
  /// Mandatory IBIS section or header field missing.
  MissingRequiredSection(String)
  /// Referential integrity error (missing model or component name). Fields: `(context, detail)`.
  InvalidModelReference(String, String)
  /// Non-monotonic voltage/time axis or negative time sample. Fields: `(line, detail)`.
  NonMonotonicAxis(Int32, String)
  /// Strict UTF-8 / UTF-16 byte decoding failure. Fields: `(byte_offset, detail)`.
  InvalidEncoding(Int32, String)
  /// Numerical solver convergence or bracket error.
  SolverFailure(String)
  /// Invalid API argument.
  InvalidParameter(String)
}

///|
/// Three-corner (`Typ`, `Min`, `Max`) IBIS numerical triplet where `Min`/`Max` may be `NA` (`None`).
#derive(Debug, Eq, ToJson)
pub(all) struct Triplet {
  typ : Double
  min : Double?
  max : Double?
}

///|
/// Construct a uniform triplet where all three corners equal `v`.
pub fn Triplet::uniform(v : Double) -> Triplet {
  { typ: v, min: Some(v), max: Some(v), }
}

///|
/// Evaluate a `Triplet` at `corner`, falling back to `typ` when `min`/`max` is `NA` (`None`).
pub fn Triplet::at(self : Triplet, corner : Corner) -> Double {
  match corner {
    Typ => self.typ
    Min =>
      match self.min {
        Some(v) => v
        None => self.typ
      }
    Max =>
      match self.max {
        Some(v) => v
        None => self.typ
      }
  }
}

///|
/// A single `[Ramp]` `dV/dt` ratio (volts / seconds).
#derive(Debug, Eq, ToJson)
pub(all) struct RampRate {
  dv : Double
  dt : Double
}

///|
/// Compute the slew rate in V/s (`dv / dt`).
pub fn RampRate::slew_rate_v_per_s(self : RampRate) -> Double {
  self.dv / self.dt
}

///|
/// Three-corner `[Ramp]` ratio triplet (`Typ` required; `Min`/`Max` optional `NA`).
#derive(Debug, Eq, ToJson)
pub(all) struct RampTriplet {
  typ : RampRate
  min : RampRate?
  max : RampRate?
}

///|
/// Evaluate a `RampTriplet` at `corner`, falling back to `typ` when `min`/`max` is `NA`.
pub fn RampTriplet::at(self : RampTriplet, corner : Corner) -> RampRate {
  match corner {
    Typ => self.typ
    Min =>
      match self.min {
        Some(r) => r
        None => self.typ
      }
    Max =>
      match self.max {
        Some(r) => r
        None => self.typ
      }
  }
}

///|
/// `[Ramp]` section containing 20%-80% rising/falling slew rates and test load resistance.
#derive(Debug, Eq, ToJson)
pub(all) struct RampSpec {
  dv_dt_r : RampTriplet?
  dv_dt_f : RampTriplet?
  r_load : Double?
}

///|
/// A single row of an IBIS I-V table (`[Pulldown]`, `[Pullup]`, `[GND Clamp]`, `[POWER Clamp]`).
///
/// Voltage is stored in the table's ANSI/EIA-656 coordinate system:
/// - `[Pulldown]` / `[GND Clamp]`: `V_table = V_out - V_ref`
/// - `[Pullup]` / `[POWER Clamp]`: `V_table = V_ref - V_out` (VCC-relative!)
#derive(Debug, Eq, ToJson)
pub(all) struct IvPoint {
  voltage : Double
  i_typ : Double
  i_min : Double?
  i_max : Double?
}

///|
/// Evaluate current at `corner`, falling back to `i_typ` when `Min`/`Max` is `NA`.
pub fn IvPoint::current_at(self : IvPoint, corner : Corner) -> Double {
  match corner {
    Typ => self.i_typ
    Min =>
      match self.i_min {
        Some(v) => v
        None => self.i_typ
      }
    Max =>
      match self.i_max {
        Some(v) => v
        None => self.i_typ
      }
  }
}

///|
/// A single row of an IBIS `[Rising Waveform]` or `[Falling Waveform]` V-t table.
#derive(Debug, Eq, ToJson)
pub(all) struct VtPoint {
  time : Double
  v_typ : Double
  v_min : Double?
  v_max : Double?
}

///|
/// Evaluate waveform voltage at `corner`, falling back to `v_typ` when `Min`/`Max` is `NA`.
pub fn VtPoint::voltage_at(self : VtPoint, corner : Corner) -> Double {
  match corner {
    Typ => self.v_typ
    Min =>
      match self.v_min {
        Some(v) => v
        None => self.v_typ
      }
    Max =>
      match self.v_max {
        Some(v) => v
        None => self.v_typ
      }
  }
}

///|
/// A complete `[Rising Waveform]` or `[Falling Waveform]` V-t fixture and waveform table.
#derive(Debug, Eq, ToJson)
pub(all) struct WaveformTable {
  edge : SwitchingEdge
  r_fixture : Double
  v_fixture : Double
  v_fixture_min : Double?
  v_fixture_max : Double?
  c_fixture : Double?
  l_fixture : Double?
  r_dut : Double?
  l_dut : Double?
  c_dut : Double?
  points : Array[VtPoint]
}

///|
/// Return the effective fixture termination voltage `V_fixture` for `corner`.
pub fn WaveformTable::v_fixture_at(
  self : WaveformTable,
  corner : Corner,
) -> Double {
  match corner {
    Typ => self.v_fixture
    Min =>
      match self.v_fixture_min {
        Some(v) => v
        None => self.v_fixture
      }
    Max =>
      match self.v_fixture_max {
        Some(v) => v
        None => self.v_fixture
      }
  }
}

///|
/// Component `[Package]` lump-element parasitics (`R_pkg`, `L_pkg`, `C_pkg`).
#derive(Debug, Eq, ToJson)
pub(all) struct PackageSpec {
  r_pkg : Triplet
  l_pkg : Triplet
  c_pkg : Triplet
}

///|
/// Component `[Pin]` mapping row.
#derive(Debug, Eq, ToJson)
pub(all) struct PinEntry {
  pin_name : String
  signal_name : String
  model_name : String
  r_pin : Double?
  l_pin : Double?
  c_pin : Double?
}

///|
/// Component `[Diff Pin]` differential pin-pair row (`vdiff` and `tdelay_typ` may be `NA` for outputs).
#derive(Debug, Eq, ToJson)
pub(all) struct DiffPinEntry {
  pin_name : String
  inv_pin : String
  vdiff : Double?
  tdelay_typ : Double?
  tdelay_min : Double?
  tdelay_max : Double?
}

///|
/// Single programmable buffer option inside a `[Model Selector]` block.
#derive(Debug, Eq, ToJson)
pub(all) struct ModelSelectorEntry {
  model_name : String
  description : String
}

///|
/// ANSI/EIA-656 `[Model Selector]` block allowing a pin to choose among multiple `[Model]` buffers.
#derive(Debug, Eq, ToJson)
pub(all) struct ModelSelector {
  name : String
  entries : Array[ModelSelectorEntry]
}

///|
/// ANSI/EIA-656 `[Model Spec]` three-corner receiver threshold and overshoot/undershoot specification limits.
#derive(Debug, Eq, ToJson)
pub(all) struct ModelSpec {
  vinl : Triplet?
  vinh : Triplet?
  vmeas : Triplet?
  vref : Triplet?
  cref : Triplet?
  rref : Triplet?
  s_overshoot_high : Triplet?
  s_overshoot_low : Triplet?
  d_overshoot_high : Triplet?
  d_overshoot_low : Triplet?
  d_overshoot_time : Triplet?
  pulse_high : Triplet?
  pulse_low : Triplet?
  pulse_time : Triplet?
}

///|
/// Construct an empty `ModelSpec` with all optional limits set to `None`.
pub fn ModelSpec::empty() -> ModelSpec {
  {
    vinl: None,
    vinh: None,
    vmeas: None,
    vref: None,
    cref: None,
    rref: None,
    s_overshoot_high: None,
    s_overshoot_low: None,
    d_overshoot_high: None,
    d_overshoot_low: None,
    d_overshoot_time: None,
    pulse_high: None,
    pulse_low: None,
    pulse_time: None,
  }
}

///|
/// Complete `[Component]` block including `[Package]`, `[Pin]`, and optional `[Diff Pin]`.
#derive(Debug, Eq, ToJson)
pub(all) struct IbisComponent {
  name : String
  manufacturer : String
  package_spec : PackageSpec
  pins : Array[PinEntry]
  diff_pins : Array[DiffPinEntry]
}

///|
/// Complete `[Model]` behavioral buffer definition.
#derive(Debug, Eq, ToJson)
pub(all) struct IbisModel {
  name : String
  model_type : ModelType
  polarity : Polarity?
  enable : EnableMode?
  vinl : Double?
  vinh : Double?
  vmeas : Double?
  cref : Double?
  rref : Double?
  vref : Double?
  c_comp : Triplet
  c_comp_pullup : Triplet?
  c_comp_pulldown : Triplet?
  c_comp_power_clamp : Triplet?
  c_comp_gnd_clamp : Triplet?
  model_spec : ModelSpec?
  temperature_range : Triplet?
  voltage_range : Triplet?
  pullup_reference : Triplet?
  pulldown_reference : Triplet?
  power_clamp_reference : Triplet?
  gnd_clamp_reference : Triplet?
  pulldown : Array[IvPoint]
  pullup : Array[IvPoint]
  gnd_clamp : Array[IvPoint]
  power_clamp : Array[IvPoint]
  ramp : RampSpec?
  rising_waveforms : Array[WaveformTable]
  falling_waveforms : Array[WaveformTable]
}

///|
/// Top-level IBIS file header metadata.
#derive(Debug, Eq, ToJson)
pub(all) struct IbisHeader {
  ibis_ver : String
  comment_char : Char
  file_name : String
  file_rev : String
  date : String?
  source : String?
  notes : Array[String]
  disclaimer : Array[String]
  copyright : String?
}

///|
/// Complete parsed ANSI/EIA-656 IBIS file AST.
#derive(Debug, Eq, ToJson)
pub(all) struct IbisFile {
  header : IbisHeader
  components : Array[IbisComponent]
  model_selectors : Array[ModelSelector]
  models : Array[IbisModel]
}

///|
/// Look up a `[Model]` by exact name (case-sensitive match per IBIS spec).
pub fn IbisFile::find_model(self : IbisFile, name : String) -> IbisModel? {
  for m in self.models {
    if m.name == name {
      return Some(m)
    }
  }
  None
}

///|
/// Look up a `[Model Selector]` by exact name.
pub fn IbisFile::find_model_selector(
  self : IbisFile,
  name : String,
) -> ModelSelector? {
  for ms in self.model_selectors {
    if ms.name == name {
      return Some(ms)
    }
  }
  None
}

///|
/// Look up a `[Component]` by name.
pub fn IbisFile::find_component(
  self : IbisFile,
  name : String,
) -> IbisComponent? {
  for c in self.components {
    if c.name == name {
      return Some(c)
    }
  }
  None
}

///|
/// Compact structural summary of an `IbisFile`.
#derive(Debug, Eq, ToJson)
pub(all) struct IbisFileSummary {
  ibis_ver : String
  file_name : String
  file_rev : String
  comment_char : String
  component_count : Int32
  total_pins : Int32
  total_diff_pins : Int32
  model_selector_count : Int32
  model_selector_names : Array[String]
  model_count : Int32
  model_names : Array[String]
  total_iv_points : Int32
  total_waveforms : Int32
  total_vt_points : Int32
}

///|
/// Compute a structural inspection summary for `IbisFile`.
pub fn IbisFile::summary(self : IbisFile) -> IbisFileSummary {
  let mut total_pins = 0
  let mut total_diff_pins = 0
  for c in self.components {
    total_pins = total_pins + c.pins.length()
    total_diff_pins = total_diff_pins + c.diff_pins.length()
  }
  let model_selector_names : Array[String] = []
  for ms in self.model_selectors {
    model_selector_names.push(ms.name)
  }
  let model_names : Array[String] = []
  let mut total_iv = 0
  let mut total_wf = 0
  let mut total_vt = 0
  for m in self.models {
    model_names.push(m.name)
    total_iv = total_iv +
      m.pulldown.length() +
      m.pullup.length() +
      m.gnd_clamp.length() +
      m.power_clamp.length()
    total_wf = total_wf +
      m.rising_waveforms.length() +
      m.falling_waveforms.length()
    for w in m.rising_waveforms {
      total_vt = total_vt + w.points.length()
    }
    for w in m.falling_waveforms {
      total_vt = total_vt + w.points.length()
    }
  }
  {
    ibis_ver: self.header.ibis_ver,
    file_name: self.header.file_name,
    file_rev: self.header.file_rev,
    comment_char: self.header.comment_char.to_string(),
    component_count: self.components.length(),
    total_pins,
    total_diff_pins,
    model_selector_count: self.model_selectors.length(),
    model_selector_names,
    model_count: self.models.length(),
    model_names,
    total_iv_points: total_iv,
    total_waveforms: total_wf,
    total_vt_points: total_vt,
  }
}

///|
/// Exact nonlinear DC load-line operating point solution.
#derive(Debug, Eq, ToJson)
pub(all) struct DcOperatingPoint {
  model_name : String
  corner : Corner
  drive_state : DriveState
  r_load_ohm : Double
  v_term_v : Double
  v_pin_v : Double
  i_pin_a : Double
  kcl_residual_a : Double
  iterations : Int32
}

///|
/// Configuration parameters for a lossless Bergeron transmission-line reflection simulation.
#derive(Debug, Eq, ToJson)
pub(all) struct BergeronConfig {
  z0_ohm : Double
  td_s : Double
  bounces : Int32
  edge : SwitchingEdge
  corner : Corner
  rx_r_term_ohm : Double?
  rx_v_term_v : Double?
  settle_band_v : Double
}

///|
/// Construct a default Bergeron configuration for a 50-ohm, 1 ns trace over 12 bounces.
pub fn BergeronConfig::default(
  edge~ : SwitchingEdge = Rising,
  corner~ : Corner = Typ,
) -> BergeronConfig {
  {
    z0_ohm: 50.0,
    td_s: 1.0e-9,
    bounces: 12,
    edge,
    corner,
    rx_r_term_ohm: None,
    rx_v_term_v: None,
    settle_band_v: 0.05,
  }
}

///|
/// A single discrete bounce step in the Bergeron reflection lattice.
#derive(Debug, Eq, ToJson)
pub(all) struct BergeronBounce {
  step_index : Int32
  time_s : Double
  node : String
  v_driver_v : Double
  v_receiver_v : Double
  i_line_a : Double
  v_forward_v : Double
  v_backward_v : Double
  i_rx_clamp_a : Double
}

///|
/// Complete Bergeron transmission-line reflection simulation result and SI metrics.
#derive(Debug, Eq, ToJson)
pub(all) struct BergeronResult {
  driver_model : String
  receiver_model : String
  config : BergeronConfig
  v_initial_v : Double
  v_steady_final_v : Double
  v_rx_max_v : Double
  v_rx_min_v : Double
  v_drv_max_v : Double
  v_drv_min_v : Double
  overshoot_v : Double
  undershoot_v : Double
  max_rx_clamp_current_a : Double
  first_crossing_time_s : Double?
  ringback_violation : Bool
  ringback_margin_v : Double?
  settling_time_s : Double?
  final_residual_v : Double
  vinl_v : Double?
  vinh_v : Double?
  spec_overshoot_high_limit_v : Double?
  spec_overshoot_low_limit_v : Double?
  spec_overshoot_high_violation : Bool
  spec_overshoot_low_violation : Bool
  bounces : Array[BergeronBounce]
}

///|
/// Severity classification for IBISCHK-style physical compliance findings.
#derive(Debug, Eq, ToJson)
pub(all) enum AuditSeverity {
  Error
  Warning
  Info
}

///|
/// Configurable tolerances for IBISCHK-style compliance auditing.
#derive(Debug, Eq, ToJson)
pub(all) struct AuditConfig {
  /// Maximum allowed V-t vs DC load-line endpoint discrepancy (% of swing, default `2.0`).
  vt_endpoint_error_pct : Double
  /// Absolute voltage floor tolerance (V) below which tiny swings are accepted (default `0.005` V = 5 mV).
  vt_endpoint_abs_tol_v : Double
  /// Maximum tolerated non-monotonic current dip (A) for numerical quantization noise (default `1.0e-5` A = 10 uA).
  monotonicity_tol_a : Double
  /// Maximum tolerated clamp zero-crossing offset current (A) at V_table = 0 (default `1.0e-3` A = 1 mA).
  clamp_zero_tol_a : Double
  /// Whether insufficient I-V sweep coverage `[-Vcc, 2*Vcc]` is an `Error` (`true`) or `Warning` (`false`).
  strict_sweep_coverage : Bool
  /// Maximum allowed relative discrepancy between `[Ramp]` slew rate and V-t 20%-80% slew rate (default `0.35`).
  ramp_rel_tol : Double
}

///|
/// Default strict IBISCHK-style audit configuration (`2%` V-t endpoint tolerance, strict coverage).
pub fn AuditConfig::default() -> AuditConfig {
  {
    vt_endpoint_error_pct: 2.0,
    vt_endpoint_abs_tol_v: 0.005,
    monotonicity_tol_a: 1.0e-5,
    clamp_zero_tol_a: 1.0e-3,
    strict_sweep_coverage: true,
    ramp_rel_tol: 0.35,
  }
}

///|
/// Single IBISCHK-style compliance check finding.
#derive(Debug, Eq, ToJson)
pub(all) struct AuditFinding {
  severity : AuditSeverity
  code : String
  model_name : String
  corner : String
  message : String
}

///|
/// Measured V-t start/end DC load-line endpoint discrepancy for one waveform & corner.
#derive(Debug, Eq, ToJson)
pub(all) struct VtEndpointResidual {
  model_name : String
  edge : SwitchingEdge
  waveform_index : Int32
  corner : Corner
  r_fixture_ohm : Double
  v_fixture_v : Double
  vt_start_v : Double
  dc_start_v : Double
  start_err_v : Double
  start_err_pct : Double
  vt_end_v : Double
  dc_end_v : Double
  end_err_v : Double
  end_err_pct : Double
  passed : Bool
}

///|
/// Per-model audit summary included inside `IbisAuditCertificate`.
#derive(Debug, Eq, ToJson)
pub(all) struct ModelAuditSummary {
  model_name : String
  model_type : ModelType
  iv_tables_checked : Int32
  waveforms_checked : Int32
  monotonic_all_corners : Bool
  sweep_coverage_ok : Bool
  max_vt_endpoint_err_v : Double
  max_vt_endpoint_err_pct : Double
  error_count : Int32
  warning_count : Int32
}

///|
/// Complete IBISCHK-style physical compliance audit certificate.
#derive(Debug, Eq, ToJson)
pub(all) struct IbisAuditCertificate {
  file_name : String
  ibis_ver : String
  certified : Bool
  error_count : Int32
  warning_count : Int32
  models_audited : Int32
  pins_checked : Int32
  iv_curves_checked : Int32
  vt_endpoints_checked : Int32
  max_vt_endpoint_err_v : Double
  max_vt_endpoint_err_pct : Double
  vt_residuals : Array[VtEndpointResidual]
  model_summaries : Array[ModelAuditSummary]
  findings : Array[AuditFinding]
}

///|
/// Per-model comparison metrics returned by `diff_ibis`.
#derive(Debug, Eq, ToJson)
pub(all) struct ModelDiffEntry {
  model_name : String
  max_iv_delta_a : Double
  max_dc_point_delta_v : Double
  max_vt_delta_v : Double
  bergeron_overshoot_delta_v : Double
  bergeron_undershoot_delta_v : Double
  within_tolerance : Bool
}

///|
/// Snapshot regression diff report comparing baseline vs candidate `.ibs` files.
#derive(Debug, Eq, ToJson)
pub(all) struct IbisDiffReport {
  baseline_file : String
  candidate_file : String
  passed : Bool
  v_tol_v : Double
  i_tol_a : Double
  missing_models : Array[String]
  added_models : Array[String]
  max_iv_delta_a : Double
  max_dc_point_delta_v : Double
  max_vt_delta_v : Double
  max_bergeron_delta_v : Double
  model_diffs : Array[ModelDiffEntry]
  notes : Array[String]
}
