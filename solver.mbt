///|
fn abs_f(x : Double) -> Double {
  if x < 0.0 {
    -x
  } else {
    x
  }
}

///|
fn max_f(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn min_f(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// Return the `[Pullup Reference]` voltage at `corner`, falling back to `[Voltage Range]` per ANSI/EIA-656.
pub fn model_pullup_ref(model : IbisModel, corner : Corner) -> Double {
  match model.pullup_reference {
    Some(tr) => tr.at(corner)
    None =>
      match model.voltage_range {
        Some(tr) => tr.at(corner)
        None => 0.0
      }
  }
}

///|
/// Return the `[Pulldown Reference]` voltage at `corner`, defaulting to `0.0` V per ANSI/EIA-656.
pub fn model_pulldown_ref(model : IbisModel, corner : Corner) -> Double {
  match model.pulldown_reference {
    Some(tr) => tr.at(corner)
    None => 0.0
  }
}

///|
/// Return the `[POWER Clamp Reference]` voltage at `corner`, falling back to `[Voltage Range]` / `[Pullup Reference]`.
pub fn model_power_clamp_ref(model : IbisModel, corner : Corner) -> Double {
  match model.power_clamp_reference {
    Some(tr) => tr.at(corner)
    None =>
      match model.voltage_range {
        Some(tr) => tr.at(corner)
        None => model_pullup_ref(model, corner)
      }
  }
}

///|
/// Return the `[GND Clamp Reference]` voltage at `corner`, defaulting to `0.0` V per ANSI/EIA-656.
pub fn model_gnd_clamp_ref(model : IbisModel, corner : Corner) -> Double {
  match model.gnd_clamp_reference {
    Some(tr) => tr.at(corner)
    None => 0.0
  }
}

///|
/// Return effective receiver `Vinh` at `corner`, preferring `[Model Spec]` over `[Model]` scalar `Vinh`.
pub fn model_vinh_at(model : IbisModel, corner : Corner) -> Double? {
  match model.model_spec {
    Some(ms) =>
      match ms.vinh {
        Some(tr) => Some(tr.at(corner))
        None => model.vinh
      }
    None => model.vinh
  }
}

///|
/// Return effective receiver `Vinl` at `corner`, preferring `[Model Spec]` over `[Model]` scalar `Vinl`.
pub fn model_vinl_at(model : IbisModel, corner : Corner) -> Double? {
  match model.model_spec {
    Some(ms) =>
      match ms.vinl {
        Some(tr) => Some(tr.at(corner))
        None => model.vinl
      }
    None => model.vinl
  }
}

///|
/// Return the nominal supply voltage `Vcc` for `model` at `corner`.
pub fn model_supply_voltage(model : IbisModel, corner : Corner) -> Double {
  match model.voltage_range {
    Some(tr) => tr.at(corner)
    None => {
      let span = model_pullup_ref(model, corner) -
        model_pulldown_ref(model, corner)
      if span > 0.0 {
        span
      } else {
        3.3
      }
    }
  }
}

///|
/// Piecewise-linear interpolation and endpoint linear extrapolation on an IBIS I-V table
/// in its native table voltage coordinate `v_table` (handles both ascending and descending tables).
pub fn eval_iv_table(
  points : Array[IvPoint],
  v_table : Double,
  corner : Corner,
) -> Double {
  let n = points.length()
  if n == 0 {
    return 0.0
  }
  if n == 1 {
    return points[0].current_at(corner)
  }
  let asc = points[n - 1].voltage > points[0].voltage
  if asc {
    if v_table <= points[0].voltage {
      let v0 = points[0].voltage
      let v1 = points[1].voltage
      let i0 = points[0].current_at(corner)
      let i1 = points[1].current_at(corner)
      if v1 == v0 {
        return i0
      }
      return i0 + (v_table - v0) * (i1 - i0) / (v1 - v0)
    }
    if v_table >= points[n - 1].voltage {
      let v0 = points[n - 2].voltage
      let v1 = points[n - 1].voltage
      let i0 = points[n - 2].current_at(corner)
      let i1 = points[n - 1].current_at(corner)
      if v1 == v0 {
        return i1
      }
      return i1 + (v_table - v1) * (i1 - i0) / (v1 - v0)
    }
    let mut lo = 0
    let mut hi = n - 1
    while hi - lo > 1 {
      let mid = (lo + hi) / 2
      if points[mid].voltage <= v_table {
        lo = mid
      } else {
        hi = mid
      }
    }
    let v0 = points[lo].voltage
    let v1 = points[hi].voltage
    let i0 = points[lo].current_at(corner)
    let i1 = points[hi].current_at(corner)
    if v1 == v0 {
      return i0
    }
    i0 + (v_table - v0) * (i1 - i0) / (v1 - v0)
  } else {
    // Strictly descending voltage table
    if v_table >= points[0].voltage {
      let v0 = points[0].voltage
      let v1 = points[1].voltage
      let i0 = points[0].current_at(corner)
      let i1 = points[1].current_at(corner)
      if v1 == v0 {
        return i0
      }
      return i0 + (v_table - v0) * (i1 - i0) / (v1 - v0)
    }
    if v_table <= points[n - 1].voltage {
      let v0 = points[n - 2].voltage
      let v1 = points[n - 1].voltage
      let i0 = points[n - 2].current_at(corner)
      let i1 = points[n - 1].current_at(corner)
      if v1 == v0 {
        return i1
      }
      return i1 + (v_table - v1) * (i1 - i0) / (v1 - v0)
    }
    let mut lo = 0
    let mut hi = n - 1
    while hi - lo > 1 {
      let mid = (lo + hi) / 2
      if points[mid].voltage >= v_table {
        lo = mid
      } else {
        hi = mid
      }
    }
    let v0 = points[lo].voltage
    let v1 = points[hi].voltage
    let i0 = points[lo].current_at(corner)
    let i1 = points[hi].current_at(corner)
    if v1 == v0 {
      return i0
    }
    i0 + (v_table - v0) * (i1 - i0) / (v1 - v0)
  }
}

///|
/// Piecewise-linear evaluation of a V-t waveform table at time `t_s`, clamped at table endpoints.
pub fn eval_vt_waveform(
  wf : WaveformTable,
  t_s : Double,
  corner : Corner,
) -> Double {
  let pts = wf.points
  let n = pts.length()
  if n == 0 {
    return 0.0
  }
  if t_s <= pts[0].time {
    return pts[0].voltage_at(corner)
  }
  if t_s >= pts[n - 1].time {
    return pts[n - 1].voltage_at(corner)
  }
  let mut lo = 0
  let mut hi = n - 1
  while hi - lo > 1 {
    let mid = (lo + hi) / 2
    if pts[mid].time <= t_s {
      lo = mid
    } else {
      hi = mid
    }
  }
  let t0 = pts[lo].time
  let t1 = pts[hi].time
  let v0 = pts[lo].voltage_at(corner)
  let v1 = pts[hi].voltage_at(corner)
  if t1 == t0 {
    return v0
  }
  v0 + (t_s - t0) * (v1 - v0) / (t1 - t0)
}

///|
/// Evaluate `[Pulldown]` current flowing INTO the pin at pin voltage `v_out` (`V_table = V_out - V_pd_ref`).
pub fn eval_pulldown_current(
  model : IbisModel,
  v_out : Double,
  corner : Corner,
) -> Double {
  if model.pulldown.length() == 0 {
    return 0.0
  }
  let v_table = v_out - model_pulldown_ref(model, corner)
  eval_iv_table(model.pulldown, v_table, corner)
}

///|
/// Evaluate `[Pullup]` current flowing INTO the pin at pin voltage `v_out`
/// using the exact ANSI/EIA-656 VCC-relative sign convention: `V_table = V_pu_ref - V_out`.
pub fn eval_pullup_current(
  model : IbisModel,
  v_out : Double,
  corner : Corner,
) -> Double {
  if model.pullup.length() == 0 {
    return 0.0
  }
  let v_table = model_pullup_ref(model, corner) - v_out
  eval_iv_table(model.pullup, v_table, corner)
}

///|
/// Evaluate `[GND Clamp]` current flowing INTO the pin at pin voltage `v_out` (`V_table = V_out - V_gc_ref`).
pub fn eval_gnd_clamp_current(
  model : IbisModel,
  v_out : Double,
  corner : Corner,
) -> Double {
  if model.gnd_clamp.length() == 0 {
    return 0.0
  }
  let v_table = v_out - model_gnd_clamp_ref(model, corner)
  eval_iv_table(model.gnd_clamp, v_table, corner)
}

///|
/// Evaluate `[POWER Clamp]` current flowing INTO the pin at pin voltage `v_out`
/// using the exact ANSI/EIA-656 VCC-relative sign convention: `V_table = V_pc_ref - V_out`.
pub fn eval_power_clamp_current(
  model : IbisModel,
  v_out : Double,
  corner : Corner,
) -> Double {
  if model.power_clamp.length() == 0 {
    return 0.0
  }
  let v_table = model_power_clamp_ref(model, corner) - v_out
  eval_iv_table(model.power_clamp, v_table, corner)
}

///|
/// Evaluate combined ESD clamp diode current (`[GND Clamp]` + `[POWER Clamp]`) flowing INTO the pin.
pub fn eval_clamp_current(
  model : IbisModel,
  v_out : Double,
  corner : Corner,
) -> Double {
  eval_gnd_clamp_current(model, v_out, corner) +
  eval_power_clamp_current(model, v_out, corner)
}

///|
/// Evaluate total buffer pin current flowing INTO the pin at pin voltage `v_out` in `state` and `corner`.
pub fn eval_buffer_current(
  model : IbisModel,
  v_out : Double,
  state : DriveState,
  corner : Corner,
) -> Double {
  let clamps = eval_clamp_current(model, v_out, corner)
  match state {
    HiZ => clamps
    Low => eval_pulldown_current(model, v_out, corner) + clamps
    High => eval_pullup_current(model, v_out, corner) + clamps
  }
}

///|
/// Bracketed Brent's root-finding algorithm (R. P. Brent 1973) with automatic bracket expansion.
/// Solves `f(x) = 0` to within `1e-13` voltage tolerance and returns `(root, residual, iterations)`.
fn brent_solve(
  f : (Double) -> Double,
  init_lo : Double,
  init_hi : Double,
) -> Result[(Double, Double, Int32), IbisError] {
  let mut a = init_lo
  let mut b = init_hi
  if a >= b {
    b = a + 1.0
  }
  let mut fa = f(a)
  let mut fb = f(b)
  if fa.is_nan() || fb.is_nan() {
    return Err(
      SolverFailure("NaN encountered while bracketing DC operating point"),
    )
  }
  if abs_f(fa) <= 1.0e-15 {
    return Ok((a, fa, 0))
  }
  if abs_f(fb) <= 1.0e-15 {
    return Ok((b, fb, 0))
  }
  // Automatically expand bracket up to 32 times if root lies outside initial window
  let mut expand = 0
  while (fa > 0.0 && fb > 0.0) || (fa < 0.0 && fb < 0.0) {
    if expand >= 32 {
      return Err(
        SolverFailure(
          "Could not bracket root after 32 expansions (f(" +
          a.to_string() +
          ")=" +
          fa.to_string() +
          ", f(" +
          b.to_string() +
          ")=" +
          fb.to_string() +
          ")",
        ),
      )
    }
    let span = b - a
    a = a - span
    b = b + span
    fa = f(a)
    fb = f(b)
    if fa.is_nan() || fb.is_nan() || fa.is_inf() || fb.is_inf() {
      return Err(
        SolverFailure(
          "Non-finite residual encountered while expanding DC bracket",
        ),
      )
    }
    expand = expand + 1
  }

  let mut c = a
  let mut fc = fa
  let mut d = b - a
  let mut e = d
  let eps = 2.220446049250313e-16
  let xtol = 1.0e-13

  for iter in 1..<=200 {
    if (fb > 0.0 && fc > 0.0) || (fb < 0.0 && fc < 0.0) {
      c = a
      fc = fa
      d = b - a
      e = d
    }
    if abs_f(fc) < abs_f(fb) {
      a = b
      b = c
      c = a
      fa = fb
      fb = fc
      fc = fa
    }
    let tol1 = 2.0 * eps * abs_f(b) + 0.5 * xtol
    let xm = 0.5 * (c - b)
    if abs_f(xm) <= tol1 || abs_f(fb) <= 1.0e-15 {
      return Ok((b, fb, iter))
    }
    if abs_f(e) >= tol1 && abs_f(fa) > abs_f(fb) {
      let s = fb / fa
      let mut p = 0.0
      let mut q = 0.0
      if a == c {
        p = 2.0 * xm * s
        q = 1.0 - s
      } else {
        q = fa / fc
        let r = fb / fc
        p = s * (2.0 * xm * q * (q - r) - (b - a) * (r - 1.0))
        q = (q - 1.0) * (r - 1.0) * (s - 1.0)
      }
      if p > 0.0 {
        q = -q
      }
      p = abs_f(p)
      let cond1 = 2.0 * p < min_f(3.0 * xm * q - abs_f(tol1 * q), abs_f(e * q))
      if cond1 {
        e = d
        d = p / q
      } else {
        d = xm
        e = d
      }
    } else {
      d = xm
      e = d
    }
    a = b
    fa = fb
    if abs_f(d) > tol1 {
      b = b + d
    } else {
      b = b + (if xm >= 0.0 { tol1 } else { -tol1 })
    }
    fb = f(b)
  }
  Err(
    SolverFailure(
      "Brent solver failed to converge within 200 iterations (best V=" +
      b.to_string() +
      ", residual=" +
      fb.to_string() +
      ")",
    ),
  )
}

///|
/// Solve the exact nonlinear DC load-line operating point for `model` driving a resistive load
/// `(r_load_ohm, v_term_v)` in `state` and `corner`:
///
/// `I_buf(V_pin) + (V_pin - V_term) / R_load = 0`.
pub fn solve_dc_operating_point(
  model : IbisModel,
  state : DriveState,
  corner : Corner,
  r_load_ohm : Double,
  v_term_v : Double,
) -> Result[DcOperatingPoint, IbisError] {
  if r_load_ohm <= 0.0 || r_load_ohm.is_nan() || r_load_ohm.is_inf() {
    return Err(
      InvalidParameter("DC load resistance r_load_ohm must be finite and > 0"),
    )
  }
  if v_term_v.is_nan() || v_term_v.is_inf() {
    return Err(InvalidParameter("Termination voltage v_term_v must be finite"))
  }
  let vcc = max_f(abs_f(model_supply_voltage(model, corner)), 1.0)
  let init_lo = min_f(-2.0 * vcc, v_term_v) - 5.0
  let init_hi = max_f(3.0 * vcc, v_term_v) + 5.0
  let f = fn(v : Double) -> Double {
    eval_buffer_current(model, v, state, corner) + (v - v_term_v) / r_load_ohm
  }
  match brent_solve(f, init_lo, init_hi) {
    Err(e) => Err(e)
    Ok((v_pin, residual, iterations)) => {
      let i_pin = eval_buffer_current(model, v_pin, state, corner)
      Ok({
        model_name: model.name,
        corner,
        drive_state: state,
        r_load_ohm,
        v_term_v,
        v_pin_v: v_pin,
        i_pin_a: i_pin,
        kcl_residual_a: residual,
        iterations,
      })
    }
  }
}

///|
/// Solve the steady-state DC voltage seen at the measurement node of an IBIS V-t waveform fixture
/// `(r_fixture, v_fixture)` with optional series `r_dut` (when `r_dut > 0`, total DC resistance is
/// `r_fixture + r_dut` and the fixture-side measurement node is `v_fixture - I_buf * r_fixture`).
pub fn solve_waveform_dc_endpoint(
  model : IbisModel,
  state : DriveState,
  corner : Corner,
  r_fixture : Double,
  v_fixture : Double,
  r_dut~ : Double = 0.0,
) -> Result[Double, IbisError] {
  if r_dut.is_nan() || r_dut.is_inf() || r_dut < 0.0 {
    return Err(InvalidParameter("r_dut must be finite and >= 0"))
  }
  let total_r = r_fixture + r_dut
  match solve_dc_operating_point(model, state, corner, total_r, v_fixture) {
    Err(e) => Err(e)
    Ok(pt) =>
      if r_dut == 0.0 {
        Ok(pt.v_pin_v)
      } else {
        // I_buf flows INTO pin; current from fixture to pin is +I_buf,
        // so voltage at pin/fixture junction is V_fixture - I_buf * R_fixture.
        Ok(v_fixture - pt.i_pin_a * r_fixture)
      }
  }
}

///|
/// Solve the combined DC steady-state voltage and line current `(V_dc, I_line)` of a lossless
/// link connecting `driver` (in `drv_state`) to `receiver` (in `HiZ` clamp mode) with optional
/// parallel receiver termination `(rx_r_term_ohm, rx_v_term_v)`.
pub fn solve_driver_receiver_dc(
  driver : IbisModel,
  drv_state : DriveState,
  receiver : IbisModel,
  corner : Corner,
  rx_r_term_ohm~ : Double? = None,
  rx_v_term_v~ : Double? = None,
) -> Result[(Double, Double), IbisError] {
  let has_term = match (rx_r_term_ohm, rx_v_term_v) {
    (Some(r), Some(vt)) => {
      if r <= 0.0 || r.is_nan() || r.is_inf() {
        return Err(InvalidParameter("rx_r_term_ohm must be finite and > 0"))
      }
      if vt.is_nan() || vt.is_inf() {
        return Err(InvalidParameter("rx_v_term_v must be finite"))
      }
      Some((r, vt))
    }
    (None, None) => None
    _ =>
      return Err(
        InvalidParameter(
          "rx_r_term_ohm and rx_v_term_v must both be provided or both omitted",
        ),
      )
  }
  let vcc = max_f(
    max_f(
      abs_f(model_supply_voltage(driver, corner)),
      abs_f(model_supply_voltage(receiver, corner)),
    ),
    1.0,
  )
  let init_lo = -2.0 * vcc - 5.0
  let init_hi = 3.0 * vcc + 5.0
  let f = fn(v : Double) -> Double {
    let i_drv = eval_buffer_current(driver, v, drv_state, corner)
    let i_rx = eval_buffer_current(receiver, v, HiZ, corner)
    let i_term = match has_term {
      Some((r, vt)) => (v - vt) / r
      None => 0.0
    }
    i_drv + i_rx + i_term
  }
  match brent_solve(f, init_lo, init_hi) {
    Err(e) => Err(e)
    Ok((v_dc, _, _)) => {
      let i_line = -eval_buffer_current(driver, v_dc, drv_state, corner)
      Ok((v_dc, i_line))
    }
  }
}
