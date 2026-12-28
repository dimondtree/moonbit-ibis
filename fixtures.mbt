///|
/// List all built-in original IBIS fixture names.
pub fn available_fixtures() -> Array[String] {
  [
    "cmos33_io", "cmos33_io_si_twin", "sstl18_fast", "i2c_opendrain", "ddr3_selector",
    "defect_vt_mismatch", "defect_nonmonotonic",
  ]
}

///|
fn round_to(v : Double, decimals : Int32) -> Double {
  let mut scale = 1.0
  for _ in 0..<decimals {
    scale = scale * 10.0
  }
  let r = @math.round(v * scale) / scale
  if r == 0.0 {
    0.0
  } else {
    r
  }
}

///|
fn mos_current(
  v : Double,
  i_sat : Double,
  v_knee : Double,
  g_ds : Double,
) -> Double {
  i_sat * @math.tanh(v / v_knee) + g_ds * v
}

///|
fn clamp_diode_mag(
  v_table : Double,
  v_on : Double,
  k1 : Double,
  k2 : Double,
) -> Double {
  if v_table >= -v_on {
    0.0
  } else {
    let over = -v_on - v_table
    k1 * over + k2 * over * over
  }
}

///|
fn make_iv_points(
  vs : Array[Double],
  f_typ : (Double) -> Double,
  f_min : (Double) -> Double,
  f_max : (Double) -> Double,
) -> Array[IvPoint] {
  let out : Array[IvPoint] = []
  for v in vs {
    out.push({
      voltage: round_to(v, 4),
      i_typ: round_to(f_typ(v), 6),
      i_min: Some(round_to(f_min(v), 6)),
      i_max: Some(round_to(f_max(v), 6)),
    })
  }
  out
}

///|
fn smooth_step(u : Double) -> Double {
  if u <= 0.0 {
    return 0.0
  }
  if u >= 1.0 {
    return 1.0
  }
  let s0 = @math.tanh(-3.5)
  let s1 = @math.tanh(3.5)
  let raw = @math.tanh(7.0 * u - 3.5)
  (raw - s0) / (s1 - s0)
}

///|
fn build_ramp_triplet(
  wf : WaveformTable,
  label : String,
) -> Result[RampTriplet, IbisError] {
  let (dv_t, dt_t) = match measure_vt_20_80(wf, Typ) {
    Some(pair) => pair
    None =>
      return Err(
        SolverFailure("Failed to measure 20%-80% Typ ramp for " + label),
      )
  }
  let (dv_n, dt_n) = match measure_vt_20_80(wf, Min) {
    Some(pair) => pair
    None =>
      return Err(
        SolverFailure("Failed to measure 20%-80% Min ramp for " + label),
      )
  }
  let (dv_x, dt_x) = match measure_vt_20_80(wf, Max) {
    Some(pair) => pair
    None =>
      return Err(
        SolverFailure("Failed to measure 20%-80% Max ramp for " + label),
      )
  }
  Ok({
    typ: { dv: round_to(dv_t, 6), dt: round_to(dt_t, 12), },
    min: Some({ dv: round_to(dv_n, 6), dt: round_to(dt_n, 12), }),
    max: Some({ dv: round_to(dv_x, 6), dt: round_to(dt_x, 12), }),
  })
}

///|
fn synthesize_waveform(
  model : IbisModel,
  edge : SwitchingEdge,
  r_fixture : Double,
  v_fix_typ : Double,
  v_fix_min : Double,
  v_fix_max : Double,
  t_total : Double,
  t_mid_typ : Double,
  t_mid_min : Double,
  t_mid_max : Double,
  t_width_typ : Double,
  t_width_min : Double,
  t_width_max : Double,
  end_offset_v~ : Double = 0.0,
) -> Result[WaveformTable, IbisError] {
  let (st_start, st_end) = match edge {
    Rising => (Low, High)
    Falling => (High, Low)
  }
  let dc_s_typ = match
    solve_waveform_dc_endpoint(model, st_start, Typ, r_fixture, v_fix_typ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let dc_e_typ = match
    solve_waveform_dc_endpoint(model, st_end, Typ, r_fixture, v_fix_typ) {
    Ok(v) => v + end_offset_v
    Err(e) => return Err(e)
  }
  let dc_s_min = match
    solve_waveform_dc_endpoint(model, st_start, Min, r_fixture, v_fix_min) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let dc_e_min = match
    solve_waveform_dc_endpoint(model, st_end, Min, r_fixture, v_fix_min) {
    Ok(v) => v + end_offset_v
    Err(e) => return Err(e)
  }
  let dc_s_max = match
    solve_waveform_dc_endpoint(model, st_start, Max, r_fixture, v_fix_max) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let dc_e_max = match
    solve_waveform_dc_endpoint(model, st_end, Max, r_fixture, v_fix_max) {
    Ok(v) => v + end_offset_v
    Err(e) => return Err(e)
  }

  let steps = 24
  let points : Array[VtPoint] = []
  for k in 0..<=steps {
    let t = round_to(t_total * k.to_double() / steps.to_double(), 12)
    let u_typ = if k == 0 {
      0.0
    } else if k == steps {
      1.0
    } else {
      smooth_step((t - (t_mid_typ - 0.5 * t_width_typ)) / t_width_typ)
    }
    let u_min = if k == 0 {
      0.0
    } else if k == steps {
      1.0
    } else {
      smooth_step((t - (t_mid_min - 0.5 * t_width_min)) / t_width_min)
    }
    let u_max = if k == 0 {
      0.0
    } else if k == steps {
      1.0
    } else {
      smooth_step((t - (t_mid_max - 0.5 * t_width_max)) / t_width_max)
    }
    points.push({
      time: t,
      v_typ: round_to(dc_s_typ + (dc_e_typ - dc_s_typ) * u_typ, 6),
      v_min: Some(round_to(dc_s_min + (dc_e_min - dc_s_min) * u_min, 6)),
      v_max: Some(round_to(dc_s_max + (dc_e_max - dc_s_max) * u_max, 6)),
    })
  }
  Ok({
    edge,
    r_fixture,
    v_fixture: v_fix_typ,
    v_fixture_min: Some(v_fix_min),
    v_fixture_max: Some(v_fix_max),
    c_fixture: None,
    l_fixture: None,
    r_dut: None,
    l_dut: None,
    c_dut: None,
    points,
  })
}

///|
fn build_cmos33_file(
  file_name : String,
  vt_end_offset_v : Double,
  inject_nonmonotonic : Bool,
) -> Result[IbisFile, IbisError] {
  let pd_vs : Array[Double] = [
    -3.3, -2.5, -1.5, -0.8, -0.4, 0.0, 0.3, 0.6, 1.0, 1.5, 2.0, 2.6, 3.3, 4.0, 5.0,
    6.0, 6.6,
  ]
  let pd_pts = make_iv_points(
    if inject_nonmonotonic {
      [-3.3, -2.0, -1.0, 0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.3, 3.6]
    } else {
      pd_vs
    },
    fn(v) {
      let base = mos_current(v, 0.068, 2.0, 0.004)
      if inject_nonmonotonic && abs_f(v - 2.0) < 0.01 {
        base - 0.025
      } else {
        base
      }
    },
    fn(v) {
      let base = mos_current(v, 0.048, 2.1, 0.003)
      if inject_nonmonotonic && abs_f(v - 2.0) < 0.01 {
        base - 0.018
      } else {
        base
      }
    },
    fn(v) {
      let base = mos_current(v, 0.095, 1.9, 0.005)
      if inject_nonmonotonic && abs_f(v - 2.0) < 0.01 {
        base - 0.032
      } else {
        base
      }
    },
  )
  let pu_pts = make_iv_points(
    pd_vs,
    fn(v) { -mos_current(v, 0.064, 2.0, 0.004) },
    fn(v) { -mos_current(v, 0.045, 2.1, 0.003) },
    fn(v) { -mos_current(v, 0.090, 1.9, 0.005) },
  )
  let gc_vs : Array[Double] = [
    -3.3, -2.5, -1.8, -1.2, -0.9, -0.7, -0.55, -0.3, 0.0, 1.5, 3.3,
  ]
  let gc_pts = make_iv_points(
    gc_vs,
    fn(v) { -clamp_diode_mag(v, 0.55, 0.06, 0.025) },
    fn(v) { -clamp_diode_mag(v, 0.58, 0.045, 0.020) },
    fn(v) { -clamp_diode_mag(v, 0.52, 0.080, 0.032) },
  )
  let pc_vs : Array[Double] = [
    -3.3, -2.5, -1.8, -1.2, -0.9, -0.7, -0.55, -0.3, 0.0,
  ]
  let pc_pts = make_iv_points(
    pc_vs,
    fn(v) { clamp_diode_mag(v, 0.55, 0.06, 0.025) },
    fn(v) { clamp_diode_mag(v, 0.58, 0.045, 0.020) },
    fn(v) { clamp_diode_mag(v, 0.52, 0.080, 0.032) },
  )

  let base_io : IbisModel = {
    name: "CMOS33_IO",
    model_type: IO,
    polarity: Some(NonInverting),
    enable: Some(ActiveHigh),
    vinl: Some(0.8),
    vinh: Some(2.0),
    vmeas: Some(1.65),
    cref: Some(5.0e-12),
    rref: Some(50.0),
    vref: Some(0.0),
    c_comp: { typ: 3.2e-12, min: Some(2.4e-12), max: Some(4.2e-12), },
    c_comp_pullup: None,
    c_comp_pulldown: None,
    c_comp_power_clamp: None,
    c_comp_gnd_clamp: None,
    model_spec: None,
    temperature_range: Some({ typ: 25.0, min: Some(125.0), max: Some(0.0), }),
    voltage_range: Some({ typ: 3.3, min: Some(3.0), max: Some(3.6), }),
    pullup_reference: None,
    pulldown_reference: None,
    power_clamp_reference: None,
    gnd_clamp_reference: None,
    pulldown: pd_pts,
    pullup: pu_pts,
    gnd_clamp: gc_pts,
    power_clamp: pc_pts,
    ramp: None,
    rising_waveforms: [],
    falling_waveforms: [],
  }

  let rw0 = match
    synthesize_waveform(
      base_io,
      Rising,
      50.0,
      0.0,
      0.0,
      0.0,
      2.4e-9,
      0.85e-9,
      1.10e-9,
      0.65e-9,
      0.70e-9,
      0.95e-9,
      0.50e-9,
      end_offset_v=vt_end_offset_v,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let rw1 = match
    synthesize_waveform(
      base_io,
      Rising,
      50.0,
      3.3,
      3.0,
      3.6,
      2.4e-9,
      0.85e-9,
      1.10e-9,
      0.65e-9,
      0.70e-9,
      0.95e-9,
      0.50e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let fw0 = match
    synthesize_waveform(
      base_io,
      Falling,
      50.0,
      3.3,
      3.0,
      3.6,
      2.4e-9,
      0.82e-9,
      1.08e-9,
      0.62e-9,
      0.68e-9,
      0.92e-9,
      0.48e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let fw1 = match
    synthesize_waveform(
      base_io,
      Falling,
      50.0,
      0.0,
      0.0,
      0.0,
      2.4e-9,
      0.82e-9,
      1.08e-9,
      0.62e-9,
      0.68e-9,
      0.92e-9,
      0.48e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }

  let ramp_r = match build_ramp_triplet(rw0, "CMOS33_IO rising") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }
  let ramp_f = match build_ramp_triplet(fw0, "CMOS33_IO falling") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }

  let ramp : RampSpec = {
    dv_dt_r: Some(ramp_r),
    dv_dt_f: Some(ramp_f),
    r_load: Some(50.0),
  }

  let cmos_io : IbisModel = {
    ..base_io,
    ramp: Some(ramp),
    rising_waveforms: [rw0, rw1],
    falling_waveforms: [fw0, fw1],
  }

  let cmos_in : IbisModel = {
    name: "CMOS33_IN",
    model_type: Input,
    polarity: Some(NonInverting),
    enable: None,
    vinl: Some(0.8),
    vinh: Some(2.0),
    vmeas: None,
    cref: None,
    rref: None,
    vref: None,
    c_comp: { typ: 2.1e-12, min: Some(1.6e-12), max: Some(2.8e-12), },
    c_comp_pullup: None,
    c_comp_pulldown: None,
    c_comp_power_clamp: None,
    c_comp_gnd_clamp: None,
    model_spec: None,
    temperature_range: Some({ typ: 25.0, min: Some(125.0), max: Some(0.0), }),
    voltage_range: Some({ typ: 3.3, min: Some(3.0), max: Some(3.6), }),
    pullup_reference: None,
    pulldown_reference: None,
    power_clamp_reference: None,
    gnd_clamp_reference: None,
    pulldown: [],
    pullup: [],
    gnd_clamp: gc_pts,
    power_clamp: pc_pts,
    ramp: None,
    rising_waveforms: [],
    falling_waveforms: [],
  }

  Ok({
    header: {
      ibis_ver: "5.1",
      comment_char: '|',
      file_name,
      file_rev: "1.0",
      date: Some("2026-12-25"),
      source: Some("MoonBit IBIS Clean-Room Synthetic Semiconductor Model"),
      notes: [
        "Original synthetic 3.3V CMOS transceiver model (Apache-2.0).", "All V-t endpoints match exact nonlinear I-V DC load-line intersections.",
      ],
      disclaimer: [
        "Synthetic model for Signal Integrity verification and CI gating.",
      ],
      copyright: Some("Copyright 2026 MoonBit IBIS Contributors"),
    },
    components: [
      {
        name: "MP33_TRANSCEIVER",
        manufacturer: "MoonBit Semiconductor (Synthetic)",
        package_spec: {
          r_pkg: { typ: 0.145, min: Some(0.095), max: Some(0.220), },
          l_pkg: { typ: 2.4e-9, min: Some(1.6e-9), max: Some(3.8e-9), },
          c_pkg: { typ: 0.75e-12, min: Some(0.50e-12), max: Some(1.15e-12), },
        },
        pins: [
          {
            pin_name: "A1",
            signal_name: "DQ0",
            model_name: "CMOS33_IO",
            r_pin: Some(0.12),
            l_pin: Some(2.1e-9),
            c_pin: Some(0.68e-12),
          },
          {
            pin_name: "A2",
            signal_name: "DQ1",
            model_name: "CMOS33_IO",
            r_pin: Some(0.13),
            l_pin: Some(2.2e-9),
            c_pin: Some(0.70e-12),
          },
          {
            pin_name: "B1",
            signal_name: "CLK_P",
            model_name: "CMOS33_IN",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "B2",
            signal_name: "CLK_N",
            model_name: "CMOS33_IN",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "C1",
            signal_name: "VDD33",
            model_name: "POWER",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "C2",
            signal_name: "VSS",
            model_name: "GND",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "D1",
            signal_name: "NC_PAD",
            model_name: "NC",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
        ],
        diff_pins: [
          {
            pin_name: "B1",
            inv_pin: "B2",
            vdiff: Some(0.2),
            tdelay_typ: Some(15.0e-12),
            tdelay_min: Some(10.0e-12),
            tdelay_max: Some(25.0e-12),
          },
        ],
      },
    ],
    model_selectors: [],
    models: [cmos_io, cmos_in],
  })
}

///|
fn build_sstl18_file() -> Result[IbisFile, IbisError] {
  let vs : Array[Double] = [
    -1.8, -1.2, -0.6, -0.2, 0.0, 0.25, 0.5, 0.9, 1.35, 1.8, 2.4, 3.0, 3.6,
  ]
  // Low-impedance fast SSTL 1.8V driver (~14 ohm Typ, ~9.5 ohm Max)
  let pd_pts = make_iv_points(
    vs,
    fn(v) { mos_current(v, 0.088, 1.4, 0.008) },
    fn(v) { mos_current(v, 0.066, 1.5, 0.006) },
    fn(v) { mos_current(v, 0.125, 1.3, 0.011) },
  )
  let pu_pts = make_iv_points(
    vs,
    fn(v) { -mos_current(v, 0.086, 1.4, 0.008) },
    fn(v) { -mos_current(v, 0.064, 1.5, 0.006) },
    fn(v) { -mos_current(v, 0.122, 1.3, 0.011) },
  )
  let gc_vs : Array[Double] = [
    -1.8, -1.4, -1.0, -0.75, -0.55, -0.3, 0.0, 0.9, 1.8,
  ]
  let gc_pts = make_iv_points(
    gc_vs,
    fn(v) { -clamp_diode_mag(v, 0.50, 0.075, 0.04) },
    fn(v) { -clamp_diode_mag(v, 0.54, 0.055, 0.03) },
    fn(v) { -clamp_diode_mag(v, 0.46, 0.095, 0.05) },
  )
  let pc_vs : Array[Double] = [-1.8, -1.4, -1.0, -0.75, -0.55, -0.3, 0.0]
  let pc_pts = make_iv_points(
    pc_vs,
    fn(v) { clamp_diode_mag(v, 0.50, 0.075, 0.04) },
    fn(v) { clamp_diode_mag(v, 0.54, 0.055, 0.03) },
    fn(v) { clamp_diode_mag(v, 0.46, 0.095, 0.05) },
  )

  let base_drv : IbisModel = {
    name: "SSTL18_FAST",
    model_type: Output,
    polarity: Some(NonInverting),
    enable: None,
    vinl: None,
    vinh: None,
    vmeas: Some(0.9),
    cref: Some(3.0e-12),
    rref: Some(50.0),
    vref: Some(0.9),
    c_comp: { typ: 1.8e-12, min: Some(1.3e-12), max: Some(2.4e-12), },
    c_comp_pullup: None,
    c_comp_pulldown: None,
    c_comp_power_clamp: None,
    c_comp_gnd_clamp: None,
    model_spec: None,
    temperature_range: Some({ typ: 25.0, min: Some(105.0), max: Some(0.0), }),
    voltage_range: Some({ typ: 1.8, min: Some(1.7), max: Some(1.9), }),
    pullup_reference: None,
    pulldown_reference: None,
    power_clamp_reference: None,
    gnd_clamp_reference: None,
    pulldown: pd_pts,
    pullup: pu_pts,
    gnd_clamp: gc_pts,
    power_clamp: pc_pts,
    ramp: None,
    rising_waveforms: [],
    falling_waveforms: [],
  }

  let rw = match
    synthesize_waveform(
      base_drv,
      Rising,
      50.0,
      0.0,
      0.0,
      0.0,
      1.2e-9,
      0.42e-9,
      0.54e-9,
      0.32e-9,
      0.34e-9,
      0.46e-9,
      0.24e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let fw = match
    synthesize_waveform(
      base_drv,
      Falling,
      50.0,
      1.8,
      1.7,
      1.9,
      1.2e-9,
      0.40e-9,
      0.52e-9,
      0.30e-9,
      0.32e-9,
      0.44e-9,
      0.22e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let ramp_r = match build_ramp_triplet(rw, "SSTL18_FAST rising") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }
  let ramp_f = match build_ramp_triplet(fw, "SSTL18_FAST falling") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }

  let drv : IbisModel = {
    ..base_drv,
    ramp: Some({
      dv_dt_r: Some(ramp_r),
      dv_dt_f: Some(ramp_f),
      r_load: Some(50.0),
    }),
    rising_waveforms: [rw],
    falling_waveforms: [fw],
  }

  let rx : IbisModel = {
    name: "SSTL18_RX",
    model_type: Input,
    polarity: Some(NonInverting),
    enable: None,
    vinl: Some(0.65),
    vinh: Some(1.15),
    vmeas: None,
    cref: None,
    rref: None,
    vref: None,
    c_comp: { typ: 1.5e-12, min: Some(1.1e-12), max: Some(2.0e-12), },
    c_comp_pullup: None,
    c_comp_pulldown: None,
    c_comp_power_clamp: None,
    c_comp_gnd_clamp: None,
    model_spec: None,
    temperature_range: Some({ typ: 25.0, min: Some(105.0), max: Some(0.0), }),
    voltage_range: Some({ typ: 1.8, min: Some(1.7), max: Some(1.9), }),
    pullup_reference: None,
    pulldown_reference: None,
    power_clamp_reference: None,
    gnd_clamp_reference: None,
    pulldown: [],
    pullup: [],
    gnd_clamp: gc_pts,
    power_clamp: pc_pts,
    ramp: None,
    rising_waveforms: [],
    falling_waveforms: [],
  }

  Ok({
    header: {
      ibis_ver: "4.2",
      comment_char: '|',
      file_name: "sstl18_fast.ibs",
      file_rev: "1.0",
      date: Some("2026-12-25"),
      source: Some("MoonBit IBIS Clean-Room Synthetic 1.8V SSTL Model"),
      notes: [
        "Fast low-impedance 1.8V driver designed to exercise overshoot, clamp conduction, and ringback.",
      ],
      disclaimer: ["Synthetic model for Signal Integrity verification."],
      copyright: Some("Copyright 2026 MoonBit IBIS Contributors"),
    },
    components: [
      {
        name: "MP18_DDR_PHY",
        manufacturer: "MoonBit Semiconductor (Synthetic)",
        package_spec: {
          r_pkg: { typ: 0.085, min: Some(0.055), max: Some(0.125), },
          l_pkg: { typ: 1.35e-9, min: Some(0.95e-9), max: Some(1.95e-9), },
          c_pkg: { typ: 0.45e-12, min: Some(0.30e-12), max: Some(0.68e-12), },
        },
        pins: [
          {
            pin_name: "1",
            signal_name: "DQS0",
            model_name: "SSTL18_FAST",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "2",
            signal_name: "RX_IN",
            model_name: "SSTL18_RX",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "3",
            signal_name: "VDDQ",
            model_name: "POWER",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "4",
            signal_name: "VSSQ",
            model_name: "GND",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
        ],
        diff_pins: [],
      },
    ],
    model_selectors: [],
    models: [drv, rx],
  })
}

///|
fn build_i2c_opendrain_file() -> Result[IbisFile, IbisError] {
  let vs : Array[Double] = [
    -3.3, -2.0, -1.0, 0.0, 0.2, 0.4, 0.8, 1.5, 2.5, 3.3, 5.0, 6.6,
  ]
  let pd_pts = make_iv_points(
    vs,
    fn(v) { mos_current(v, 0.024, 1.6, 0.0015) },
    fn(v) { mos_current(v, 0.018, 1.7, 0.0011) },
    fn(v) { mos_current(v, 0.032, 1.5, 0.0020) },
  )
  let gc_vs : Array[Double] = [-3.3, -2.0, -1.2, -0.75, -0.55, 0.0, 1.5, 3.3]
  let gc_pts = make_iv_points(
    gc_vs,
    fn(v) { -clamp_diode_mag(v, 0.55, 0.05, 0.02) },
    fn(v) { -clamp_diode_mag(v, 0.58, 0.04, 0.015) },
    fn(v) { -clamp_diode_mag(v, 0.52, 0.065, 0.025) },
  )

  let base_od : IbisModel = {
    name: "I2C_OD",
    model_type: OpenDrain,
    polarity: Some(NonInverting),
    enable: None,
    vinl: Some(0.99),
    vinh: Some(2.31),
    vmeas: Some(1.65),
    cref: Some(10.0e-12),
    rref: Some(1000.0),
    vref: Some(3.3),
    c_comp: { typ: 4.5e-12, min: Some(3.2e-12), max: Some(6.0e-12), },
    c_comp_pullup: None,
    c_comp_pulldown: None,
    c_comp_power_clamp: None,
    c_comp_gnd_clamp: None,
    model_spec: None,
    temperature_range: Some({ typ: 25.0, min: Some(85.0), max: Some(-40.0), }),
    voltage_range: Some({ typ: 3.3, min: Some(3.0), max: Some(3.6), }),
    pullup_reference: None,
    pulldown_reference: None,
    power_clamp_reference: None,
    gnd_clamp_reference: None,
    pulldown: pd_pts,
    pullup: [],
    gnd_clamp: gc_pts,
    power_clamp: [],
    ramp: None,
    rising_waveforms: [],
    falling_waveforms: [],
  }

  let rw = match
    synthesize_waveform(
      base_od,
      Rising,
      1000.0,
      3.3,
      3.0,
      3.6,
      24.0e-9,
      9.5e-9,
      12.5e-9,
      7.2e-9,
      8.0e-9,
      11.0e-9,
      5.8e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let fw = match
    synthesize_waveform(
      base_od,
      Falling,
      1000.0,
      3.3,
      3.0,
      3.6,
      12.0e-9,
      4.5e-9,
      6.0e-9,
      3.2e-9,
      3.6e-9,
      5.0e-9,
      2.4e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let ramp_r = match build_ramp_triplet(rw, "I2C_OD rising") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }
  let ramp_f = match build_ramp_triplet(fw, "I2C_OD falling") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }

  let od : IbisModel = {
    ..base_od,
    ramp: Some({
      dv_dt_r: Some(ramp_r),
      dv_dt_f: Some(ramp_f),
      r_load: Some(1000.0),
    }),
    rising_waveforms: [rw],
    falling_waveforms: [fw],
  }

  Ok({
    header: {
      ibis_ver: "3.2",
      comment_char: '|',
      file_name: "i2c_opendrain.ibs",
      file_rev: "1.0",
      date: Some("2026-12-25"),
      source: Some("MoonBit IBIS Clean-Room Synthetic Open-Drain I2C Model"),
      notes: [
        "Open_drain 3.3V I2C buffer with 1 kohm external pull-up fixture.",
      ],
      disclaimer: ["Synthetic model for Signal Integrity verification."],
      copyright: Some("Copyright 2026 MoonBit IBIS Contributors"),
    },
    components: [
      {
        name: "MP33_I2C_CTRL",
        manufacturer: "MoonBit Semiconductor (Synthetic)",
        package_spec: {
          r_pkg: { typ: 0.18, min: Some(0.12), max: Some(0.28), },
          l_pkg: { typ: 3.1e-9, min: Some(2.0e-9), max: Some(4.5e-9), },
          c_pkg: { typ: 0.95e-12, min: Some(0.60e-12), max: Some(1.40e-12), },
        },
        pins: [
          {
            pin_name: "1",
            signal_name: "SDA",
            model_name: "I2C_OD",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "2",
            signal_name: "SCL",
            model_name: "I2C_OD",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "3",
            signal_name: "VCC",
            model_name: "POWER",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "4",
            signal_name: "GND",
            model_name: "GND",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
        ],
        diff_pins: [],
      },
    ],
    model_selectors: [],
    models: [od],
  })
}

///|
fn build_ddr3_selector_file() -> Result[IbisFile, IbisError] {
  let vs : Array[Double] = [
    -1.5, -1.0, -0.5, -0.2, 0.0, 0.2, 0.4, 0.75, 1.1, 1.5, 2.25, 3.0,
  ]
  let pd40 = make_iv_points(
    vs,
    fn(v) { mos_current(v, 0.028, 0.90, 0.004) },
    fn(v) { mos_current(v, 0.022, 0.95, 0.003) },
    fn(v) { mos_current(v, 0.036, 0.85, 0.005) },
  )
  let pu40 = make_iv_points(
    vs,
    fn(v) { -mos_current(v, 0.028, 0.90, 0.004) },
    fn(v) { -mos_current(v, 0.022, 0.95, 0.003) },
    fn(v) { -mos_current(v, 0.036, 0.85, 0.005) },
  )
  let pd60 = make_iv_points(
    vs,
    fn(v) { mos_current(v, 0.019, 0.92, 0.0028) },
    fn(v) { mos_current(v, 0.015, 0.96, 0.0022) },
    fn(v) { mos_current(v, 0.024, 0.88, 0.0035) },
  )
  let pu60 = make_iv_points(
    vs,
    fn(v) { -mos_current(v, 0.019, 0.92, 0.0028) },
    fn(v) { -mos_current(v, 0.015, 0.96, 0.0022) },
    fn(v) { -mos_current(v, 0.024, 0.88, 0.0035) },
  )
  let gc_vs : Array[Double] = [-1.5, -1.1, -0.8, -0.55, -0.4, 0.0, 0.75, 1.5]
  let gc_pts = make_iv_points(
    gc_vs,
    fn(v) { -clamp_diode_mag(v, 0.48, 0.070, 0.035) },
    fn(v) { -clamp_diode_mag(v, 0.52, 0.055, 0.025) },
    fn(v) { -clamp_diode_mag(v, 0.44, 0.090, 0.045) },
  )
  let pc_vs : Array[Double] = [-1.5, -1.1, -0.8, -0.55, -0.4, -0.2, 0.0]
  let pc_pts = make_iv_points(
    pc_vs,
    fn(v) { clamp_diode_mag(v, 0.48, 0.070, 0.035) },
    fn(v) { clamp_diode_mag(v, 0.52, 0.055, 0.025) },
    fn(v) { clamp_diode_mag(v, 0.44, 0.090, 0.045) },
  )

  let spec_ddr3 : ModelSpec = {
    vinl: Some({ typ: 0.65, min: Some(0.61), max: Some(0.69), }),
    vinh: Some({ typ: 0.85, min: Some(0.81), max: Some(0.89), }),
    vmeas: Some({ typ: 0.75, min: Some(0.7125), max: Some(0.7875), }),
    vref: Some({ typ: 0.75, min: Some(0.7125), max: Some(0.7875), }),
    cref: Some({ typ: 2.5e-12, min: Some(2.0e-12), max: Some(3.0e-12), }),
    rref: Some({ typ: 50.0, min: Some(45.0), max: Some(55.0), }),
    s_overshoot_high: Some({ typ: 1.90, min: Some(1.825), max: Some(1.975), }),
    s_overshoot_low: Some({ typ: -0.40, min: Some(-0.40), max: Some(-0.40), }),
    d_overshoot_high: Some({ typ: 2.30, min: Some(2.20), max: Some(2.40), }),
    d_overshoot_low: Some({ typ: -0.80, min: Some(-0.80), max: Some(-0.80), }),
    d_overshoot_time: Some({
      typ: 0.5e-9,
      min: Some(0.4e-9),
      max: Some(0.6e-9),
    }),
    pulse_high: None,
    pulse_low: None,
    pulse_time: None,
  }

  let base40 : IbisModel = {
    name: "DDR3_DQ_40OHM",
    model_type: IO,
    polarity: Some(NonInverting),
    enable: Some(ActiveHigh),
    vinl: Some(0.65),
    vinh: Some(0.85),
    vmeas: Some(0.75),
    cref: Some(2.5e-12),
    rref: Some(50.0),
    vref: Some(0.75),
    c_comp: { typ: 1.6e-12, min: Some(1.2e-12), max: Some(2.1e-12), },
    c_comp_pullup: Some({
      typ: 0.5e-12,
      min: Some(0.38e-12),
      max: Some(0.65e-12),
    }),
    c_comp_pulldown: Some({
      typ: 0.5e-12,
      min: Some(0.38e-12),
      max: Some(0.65e-12),
    }),
    c_comp_power_clamp: Some({
      typ: 0.3e-12,
      min: Some(0.22e-12),
      max: Some(0.40e-12),
    }),
    c_comp_gnd_clamp: Some({
      typ: 0.3e-12,
      min: Some(0.22e-12),
      max: Some(0.40e-12),
    }),
    model_spec: Some(spec_ddr3),
    temperature_range: Some({ typ: 25.0, min: Some(95.0), max: Some(0.0), }),
    voltage_range: Some({ typ: 1.5, min: Some(1.425), max: Some(1.575), }),
    pullup_reference: None,
    pulldown_reference: None,
    power_clamp_reference: None,
    gnd_clamp_reference: None,
    pulldown: pd40,
    pullup: pu40,
    gnd_clamp: gc_pts,
    power_clamp: pc_pts,
    ramp: None,
    rising_waveforms: [],
    falling_waveforms: [],
  }
  let rw40 = match
    synthesize_waveform(
      base40,
      Rising,
      50.0,
      0.75,
      0.7125,
      0.7875,
      1.2e-9,
      0.42e-9,
      0.54e-9,
      0.32e-9,
      0.34e-9,
      0.46e-9,
      0.24e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let fw40 = match
    synthesize_waveform(
      base40,
      Falling,
      50.0,
      0.75,
      0.7125,
      0.7875,
      1.2e-9,
      0.40e-9,
      0.52e-9,
      0.30e-9,
      0.32e-9,
      0.44e-9,
      0.22e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let r40_r = match build_ramp_triplet(rw40, "DDR3_DQ_40OHM rising") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }
  let r40_f = match build_ramp_triplet(fw40, "DDR3_DQ_40OHM falling") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }
  let m40 : IbisModel = {
    ..base40,
    ramp: Some({
      dv_dt_r: Some(r40_r),
      dv_dt_f: Some(r40_f),
      r_load: Some(50.0),
    }),
    rising_waveforms: [rw40],
    falling_waveforms: [fw40],
  }

  let base60 : IbisModel = {
    ..base40,
    name: "DDR3_DQ_60OHM",
    pulldown: pd60,
    pullup: pu60,
  }
  let rw60 = match
    synthesize_waveform(
      base60,
      Rising,
      50.0,
      0.75,
      0.7125,
      0.7875,
      1.4e-9,
      0.50e-9,
      0.64e-9,
      0.38e-9,
      0.40e-9,
      0.52e-9,
      0.30e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let fw60 = match
    synthesize_waveform(
      base60,
      Falling,
      50.0,
      0.75,
      0.7125,
      0.7875,
      1.4e-9,
      0.48e-9,
      0.62e-9,
      0.36e-9,
      0.38e-9,
      0.50e-9,
      0.28e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let r60_r = match build_ramp_triplet(rw60, "DDR3_DQ_60OHM rising") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }
  let r60_f = match build_ramp_triplet(fw60, "DDR3_DQ_60OHM falling") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }
  let m60 : IbisModel = {
    ..base60,
    ramp: Some({
      dv_dt_r: Some(r60_r),
      dv_dt_f: Some(r60_f),
      r_load: Some(50.0),
    }),
    rising_waveforms: [rw60],
    falling_waveforms: [fw60],
  }

  let base_smbus : IbisModel = {
    name: "SMBUS_IO",
    model_type: IOOpenDrain,
    polarity: Some(NonInverting),
    enable: None,
    vinl: Some(0.45),
    vinh: Some(1.05),
    vmeas: Some(0.75),
    cref: Some(8.0e-12),
    rref: Some(1000.0),
    vref: Some(1.5),
    c_comp: { typ: 3.0e-12, min: Some(2.2e-12), max: Some(4.0e-12), },
    c_comp_pullup: None,
    c_comp_pulldown: None,
    c_comp_power_clamp: None,
    c_comp_gnd_clamp: None,
    model_spec: None,
    temperature_range: Some({ typ: 25.0, min: Some(95.0), max: Some(0.0), }),
    voltage_range: Some({ typ: 1.5, min: Some(1.425), max: Some(1.575), }),
    pullup_reference: None,
    pulldown_reference: None,
    power_clamp_reference: None,
    gnd_clamp_reference: None,
    pulldown: pd60,
    pullup: [],
    gnd_clamp: gc_pts,
    power_clamp: [],
    ramp: None,
    rising_waveforms: [],
    falling_waveforms: [],
  }
  let rw_sm = match
    synthesize_waveform(
      base_smbus,
      Rising,
      1000.0,
      1.5,
      1.425,
      1.575,
      20.0e-9,
      8.0e-9,
      10.5e-9,
      6.0e-9,
      6.5e-9,
      9.0e-9,
      4.8e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let fw_sm = match
    synthesize_waveform(
      base_smbus,
      Falling,
      1000.0,
      1.5,
      1.425,
      1.575,
      10.0e-9,
      4.0e-9,
      5.2e-9,
      3.0e-9,
      3.2e-9,
      4.4e-9,
      2.2e-9,
    ) {
    Ok(w) => w
    Err(e) => return Err(e)
  }
  let rsm_r = match build_ramp_triplet(rw_sm, "SMBUS_IO rising") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }
  let rsm_f = match build_ramp_triplet(fw_sm, "SMBUS_IO falling") {
    Ok(rt) => rt
    Err(e) => return Err(e)
  }
  let m_smbus : IbisModel = {
    ..base_smbus,
    ramp: Some({
      dv_dt_r: Some(rsm_r),
      dv_dt_f: Some(rsm_f),
      r_load: Some(1000.0),
    }),
    rising_waveforms: [rw_sm],
    falling_waveforms: [fw_sm],
  }

  Ok({
    header: {
      ibis_ver: "5.1",
      comment_char: '|',
      file_name: "ddr3_selector.ibs",
      file_rev: "1.0",
      date: Some("2026-12-28"),
      source: Some(
        "MoonBit IBIS Clean-Room Synthetic DDR3 Programmable Bank Model",
      ),
      notes: [
        "IBIS v5.1 programmable DDR3 1.5V I/O bank exercising [Model Selector], [Model Spec], split C_comp_*, differential output NA vdiff, and I/O_open_drain.",
      ],
      disclaimer: ["Synthetic model for Signal Integrity verification."],
      copyright: Some("Copyright 2026 MoonBit IBIS Contributors"),
    },
    components: [
      {
        name: "MP15_DDR3_BANK",
        manufacturer: "MoonBit Semiconductor (Synthetic)",
        package_spec: {
          r_pkg: { typ: 0.09, min: Some(0.06), max: Some(0.13), },
          l_pkg: { typ: 1.4e-9, min: Some(0.95e-9), max: Some(2.0e-9), },
          c_pkg: { typ: 0.48e-12, min: Some(0.32e-12), max: Some(0.72e-12), },
        },
        pins: [
          {
            pin_name: "A1",
            signal_name: "DQ0",
            model_name: "DDR3_DQ_SEL",
            r_pin: Some(0.08),
            l_pin: Some(1.2e-9),
            c_pin: Some(0.45e-12),
          },
          {
            pin_name: "A2",
            signal_name: "DQ1",
            model_name: "DDR3_DQ_SEL",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "B1",
            signal_name: "DQS_P",
            model_name: "DDR3_DQ_40OHM",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "B2",
            signal_name: "DQS_N",
            model_name: "DDR3_DQ_40OHM",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "C1",
            signal_name: "SMBUS_SDA",
            model_name: "SMBUS_IO",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "D1",
            signal_name: "VDDQ",
            model_name: "POWER",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "D2",
            signal_name: "VSSQ",
            model_name: "GND",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
          {
            pin_name: "D3",
            signal_name: "RFU",
            model_name: "NC",
            r_pin: None,
            l_pin: None,
            c_pin: None,
          },
        ],
        diff_pins: [
          {
            pin_name: "B1",
            inv_pin: "B2",
            vdiff: None,
            tdelay_typ: Some(8.0e-12),
            tdelay_min: Some(5.0e-12),
            tdelay_max: Some(14.0e-12),
          },
        ],
      },
    ],
    model_selectors: [
      {
        name: "DDR3_DQ_SEL",
        entries: [
          {
            model_name: "DDR3_DQ_40OHM",
            description: "DDR3 1.5V 40-ohm strong drive strength",
          },
          {
            model_name: "DDR3_DQ_60OHM",
            description: "DDR3 1.5V 60-ohm nominal drive strength",
          },
        ],
      },
    ],
    models: [m40, m60, m_smbus],
  })
}

///|
fn fmt_scaled_si(v : Double, scale_pow10 : Int32, suffix : String) -> String {
  let mut mul = 1.0
  let mut p = scale_pow10
  while p > 0 {
    mul = mul * 10.0
    p = p - 1
  }
  while p < 0 {
    mul = mul / 10.0
    p = p + 1
  }
  let scaled = round_to(v * mul, 6)
  format_ibis_double(scaled) + suffix
}

///|
fn fmt_opt_si(v : Double?, scale_pow10 : Int32, suffix : String) -> String {
  match v {
    Some(x) => fmt_scaled_si(x, scale_pow10, suffix)
    None => "NA"
  }
}

///|
/// Serialize an `IbisFile` re-expressed in scaled SI units (`mV`, `mA`, `ps`, `kohm`/`mohm`, `fF`, `pH`)
/// and custom `[Comment Char] !_char` to test 0-ULP SI-unit & comment-char invariance.
fn format_ibis_si_twin(file : IbisFile) -> String {
  let sb = StringBuilder()
  let h = file.header
  sb.write_string("[IBIS Ver]  " + h.ibis_ver + "\n")
  sb.write_string("[Comment Char]  !_char\n")
  sb.write_string(
    "! Exact SI-scaled physical twin of cmos33_io.ibs (mV, mA, ps, mohm, fF, pH)\n",
  )
  sb.write_string("[File Name]  cmos33_io_si_twin.ibs\n")
  sb.write_string("[File Rev]  " + h.file_rev + "\n")
  match h.date {
    Some(d) => sb.write_string("[Date]  " + d + "\n")
    None => ()
  }
  match h.source {
    Some(s) => sb.write_string("[Source]  " + s + "\n")
    None => ()
  }
  sb.write_string("[Notes]\n")
  for line in h.notes {
    sb.write_string(line + "\n")
  }
  sb.write_string("[Disclaimer]\n")
  for line in h.disclaimer {
    sb.write_string(line + "\n")
  }
  match h.copyright {
    Some(c) => sb.write_string("[Copyright]  " + c + "\n")
    None => ()
  }
  sb.write_char('\n')

  for comp in file.components {
    sb.write_string("[Component]  " + comp.name + " ! component header\n")
    sb.write_string("[Manufacturer]  " + comp.manufacturer + "\n")
    sb.write_string("[Package]\n")
    sb.write_string(
      "R_pkg  " +
      fmt_scaled_si(comp.package_spec.r_pkg.typ, 3, "mohm") +
      "  " +
      fmt_opt_si(comp.package_spec.r_pkg.min, 3, "mohm") +
      "  " +
      fmt_opt_si(comp.package_spec.r_pkg.max, 3, "mohm") +
      "\n",
    )
    sb.write_string(
      "L_pkg  " +
      fmt_scaled_si(comp.package_spec.l_pkg.typ, 12, "pH") +
      "  " +
      fmt_opt_si(comp.package_spec.l_pkg.min, 12, "pH") +
      "  " +
      fmt_opt_si(comp.package_spec.l_pkg.max, 12, "pH") +
      "\n",
    )
    sb.write_string(
      "C_pkg  " +
      fmt_scaled_si(comp.package_spec.c_pkg.typ, 15, "fF") +
      "  " +
      fmt_opt_si(comp.package_spec.c_pkg.min, 15, "fF") +
      "  " +
      fmt_opt_si(comp.package_spec.c_pkg.max, 15, "fF") +
      "\n\n",
    )
    sb.write_string("[Pin]  signal_name  model_name  R_pin  L_pin  C_pin\n")
    for pin in comp.pins {
      sb.write_string(
        pin.pin_name + "  " + pin.signal_name + "  " + pin.model_name,
      )
      if pin.r_pin is Some(_) || pin.l_pin is Some(_) || pin.c_pin is Some(_) {
        sb.write_string(
          "  " +
          fmt_opt_si(pin.r_pin, 3, "mohm") +
          "  " +
          fmt_opt_si(pin.l_pin, 12, "pH") +
          "  " +
          fmt_opt_si(pin.c_pin, 15, "fF"),
        )
      }
      sb.write_char('\n')
    }
    sb.write_char('\n')
    if comp.diff_pins.length() > 0 {
      sb.write_string(
        "[Diff Pin]  inv_pin  vdiff  tdelay_typ  tdelay_min  tdelay_max\n",
      )
      for dp in comp.diff_pins {
        sb.write_string(
          dp.pin_name +
          "  " +
          dp.inv_pin +
          "  " +
          fmt_opt_si(dp.vdiff, 3, "mV") +
          "  " +
          fmt_opt_si(dp.tdelay_typ, 12, "ps") +
          "  " +
          fmt_opt_si(dp.tdelay_min, 12, "ps") +
          "  " +
          fmt_opt_si(dp.tdelay_max, 12, "ps") +
          "\n",
        )
      }
      sb.write_char('\n')
    }
  }

  for m in file.models {
    sb.write_string("[Model]  " + m.name + "\n")
    sb.write_string("Model_type  " + m.model_type.to_ibis_string() + "\n")
    match m.polarity {
      Some(p) => sb.write_string("Polarity  " + p.to_ibis_string() + "\n")
      None => ()
    }
    match m.enable {
      Some(e) => sb.write_string("Enable  " + e.to_ibis_string() + "\n")
      None => ()
    }
    match m.vinl {
      Some(v) => sb.write_string("Vinl = " + fmt_scaled_si(v, 3, "mV") + "\n")
      None => ()
    }
    match m.vinh {
      Some(v) => sb.write_string("Vinh = " + fmt_scaled_si(v, 3, "mV") + "\n")
      None => ()
    }
    match m.vmeas {
      Some(v) => sb.write_string("Vmeas = " + fmt_scaled_si(v, 3, "mV") + "\n")
      None => ()
    }
    match m.cref {
      Some(v) => sb.write_string("Cref = " + fmt_scaled_si(v, 15, "fF") + "\n")
      None => ()
    }
    match m.rref {
      Some(v) =>
        sb.write_string("Rref = " + fmt_scaled_si(v, -3, "kohm") + "\n")
      None => ()
    }
    match m.vref {
      Some(v) => sb.write_string("Vref = " + fmt_scaled_si(v, 3, "mV") + "\n")
      None => ()
    }
    sb.write_string(
      "C_comp  " +
      fmt_scaled_si(m.c_comp.typ, 15, "fF") +
      "  " +
      fmt_opt_si(m.c_comp.min, 15, "fF") +
      "  " +
      fmt_opt_si(m.c_comp.max, 15, "fF") +
      "\n\n",
    )
    match m.temperature_range {
      Some(tr) =>
        sb.write_string(
          "[Temperature Range]  " +
          format_ibis_double(tr.typ) +
          "C  " +
          fmt_opt_si(tr.min, 0, "C") +
          "  " +
          fmt_opt_si(tr.max, 0, "C") +
          "\n",
        )
      None => ()
    }
    match m.voltage_range {
      Some(tr) =>
        sb.write_string(
          "[Voltage Range]  " +
          fmt_scaled_si(tr.typ, 3, "mV") +
          "  " +
          fmt_opt_si(tr.min, 3, "mV") +
          "  " +
          fmt_opt_si(tr.max, 3, "mV") +
          "\n\n",
        )
      None => ()
    }

    let write_iv_si = fn(kw : String, pts : Array[IvPoint]) -> Unit {
      if pts.length() == 0 {
        return
      }
      sb.write_string(kw + " ! voltage in mV, current in mA\n")
      for pt in pts {
        sb.write_string(
          fmt_scaled_si(pt.voltage, 3, "mV") +
          "  " +
          fmt_scaled_si(pt.i_typ, 3, "mA") +
          "  " +
          fmt_opt_si(pt.i_min, 3, "mA") +
          "  " +
          fmt_opt_si(pt.i_max, 3, "mA") +
          "\n",
        )
      }
      sb.write_char('\n')
    }
    write_iv_si("[Pulldown]", m.pulldown)
    write_iv_si("[Pullup]", m.pullup)
    write_iv_si("[GND Clamp]", m.gnd_clamp)
    write_iv_si("[POWER Clamp]", m.power_clamp)

    match m.ramp {
      Some(r) => {
        sb.write_string("[Ramp]\n")
        let fmt_rr = fn(rr : RampRate) -> String {
          fmt_scaled_si(rr.dv, 3, "mV") + "/" + fmt_scaled_si(rr.dt, 12, "ps")
        }
        let fmt_rt = fn(lbl : String, rt : RampTriplet) -> Unit {
          sb.write_string(lbl + "  " + fmt_rr(rt.typ) + "  ")
          match rt.min {
            Some(x) => sb.write_string(fmt_rr(x))
            None => sb.write_string("NA")
          }
          sb.write_string("  ")
          match rt.max {
            Some(x) => sb.write_string(fmt_rr(x))
            None => sb.write_string("NA")
          }
          sb.write_char('\n')
        }
        match r.dv_dt_r {
          Some(rt) => fmt_rt("dV/dt_r", rt)
          None => ()
        }
        match r.dv_dt_f {
          Some(rt) => fmt_rt("dV/dt_f", rt)
          None => ()
        }
        match r.r_load {
          Some(rl) =>
            sb.write_string("R_load = " + fmt_scaled_si(rl, -3, "kohm") + "\n")
          None => ()
        }
        sb.write_char('\n')
      }
      None => ()
    }

    let write_wf_si = fn(wf : WaveformTable) -> Unit {
      match wf.edge {
        Rising => sb.write_string("[Rising Waveform]\n")
        Falling => sb.write_string("[Falling Waveform]\n")
      }
      sb.write_string(
        "R_fixture = " + fmt_scaled_si(wf.r_fixture, -3, "kohm") + "\n",
      )
      sb.write_string(
        "V_fixture = " + fmt_scaled_si(wf.v_fixture, 3, "mV") + "\n",
      )
      match wf.v_fixture_min {
        Some(v) =>
          sb.write_string("V_fixture_min = " + fmt_scaled_si(v, 3, "mV") + "\n")
        None => ()
      }
      match wf.v_fixture_max {
        Some(v) =>
          sb.write_string("V_fixture_max = " + fmt_scaled_si(v, 3, "mV") + "\n")
        None => ()
      }
      for pt in wf.points {
        sb.write_string(
          fmt_scaled_si(pt.time, 12, "ps") +
          "  " +
          fmt_scaled_si(pt.v_typ, 3, "mV") +
          "  " +
          fmt_opt_si(pt.v_min, 3, "mV") +
          "  " +
          fmt_opt_si(pt.v_max, 3, "mV") +
          "\n",
        )
      }
      sb.write_char('\n')
    }
    for w in m.rising_waveforms {
      write_wf_si(w)
    }
    for w in m.falling_waveforms {
      write_wf_si(w)
    }
  }
  sb.write_string("[End]\n")
  sb.to_string()
}

///|
/// Generate the `.ibs` text of one of the built-in original synthetic fixtures.
pub fn builtin_fixture_text(name : String) -> Result[String, IbisError] {
  match name {
    "cmos33_io" =>
      match build_cmos33_file("cmos33_io.ibs", 0.0, false) {
        Ok(f) => Ok(format_ibis(f))
        Err(e) => Err(e)
      }
    "cmos33_io_si_twin" =>
      match build_cmos33_file("cmos33_io.ibs", 0.0, false) {
        Ok(f) => Ok(format_ibis_si_twin(f))
        Err(e) => Err(e)
      }
    "sstl18_fast" =>
      match build_sstl18_file() {
        Ok(f) => Ok(format_ibis(f))
        Err(e) => Err(e)
      }
    "i2c_opendrain" =>
      match build_i2c_opendrain_file() {
        Ok(f) => Ok(format_ibis(f))
        Err(e) => Err(e)
      }
    "ddr3_selector" =>
      match build_ddr3_selector_file() {
        Ok(f) => Ok(format_ibis(f))
        Err(e) => Err(e)
      }
    "defect_vt_mismatch" =>
      match build_cmos33_file("defect_vt_mismatch.ibs", 0.35, false) {
        Ok(f) => Ok(format_ibis(f))
        Err(e) => Err(e)
      }
    "defect_nonmonotonic" =>
      match build_cmos33_file("defect_nonmonotonic.ibs", 0.0, true) {
        Ok(f) => Ok(format_ibis(f))
        Err(e) => Err(e)
      }
    _ =>
      Err(
        InvalidParameter(
          "Unknown built-in fixture '" +
          name +
          "' (available: cmos33_io, cmos33_io_si_twin, sstl18_fast, i2c_opendrain, ddr3_selector, defect_vt_mismatch, defect_nonmonotonic)",
        ),
      )
  }
}

///|
/// Parse and return one of the built-in original synthetic IBIS fixtures.
pub fn load_builtin_fixture(name : String) -> Result[IbisFile, IbisError] {
  match builtin_fixture_text(name) {
    Ok(text) => parse_ibis(text)
    Err(e) => Err(e)
  }
}
