///|
fn table_voltage_bounds(pts : Array[IvPoint]) -> (Double, Double) {
  let n = pts.length()
  if n == 0 {
    return (0.0, 0.0)
  }
  let v0 = pts[0].voltage
  let v1 = pts[n - 1].voltage
  if v0 <= v1 {
    (v0, v1)
  } else {
    (v1, v0)
  }
}

///|
fn check_iv_axis_strict(pts : Array[IvPoint]) -> Bool {
  let n = pts.length()
  if n < 2 {
    return false
  }
  let mut dir = 0
  for i in 1..<n {
    let dv = pts[i].voltage - pts[i - 1].voltage
    if dv == 0.0 {
      return false
    }
    let step_dir = if dv > 0.0 { 1 } else { -1 }
    if dir == 0 {
      dir = step_dir
    } else if step_dir != dir {
      return false
    }
  }
  true
}

///|
fn check_vt_axis_strict(pts : Array[VtPoint]) -> Bool {
  let n = pts.length()
  if n < 2 {
    return false
  }
  if pts[0].time < 0.0 {
    return false
  }
  for i in 1..<n {
    if pts[i].time <= pts[i - 1].time {
      return false
    }
  }
  true
}

///|
fn sort_doubles(arr : Array[Double]) -> Unit {
  // Simple insertion sort (fast & deterministic for small/medium voltage grids)
  let n = arr.length()
  for i in 1..<n {
    let key = arr[i]
    let mut j = i - 1
    while j >= 0 && arr[j] > key {
      arr[j + 1] = arr[j]
      j = j - 1
    }
    arr[j + 1] = key
  }
}

///|
fn build_combined_voltage_grid(
  model : IbisModel,
  corner : Corner,
) -> Array[Double] {
  let vcc = max_f(abs_f(model_supply_voltage(model, corner)), 0.5)
  let lo = -vcc
  let hi = 2.0 * vcc
  let grid : Array[Double] = []
  let steps = 120
  for k in 0..<=steps {
    grid.push(lo + (hi - lo) * k.to_double() / steps.to_double())
  }
  let pd_ref = model_pulldown_ref(model, corner)
  let pu_ref = model_pullup_ref(model, corner)
  let gc_ref = model_gnd_clamp_ref(model, corner)
  let pc_ref = model_power_clamp_ref(model, corner)
  for pt in model.pulldown {
    let v = pt.voltage + pd_ref
    if v >= lo && v <= hi {
      grid.push(v)
    }
  }
  for pt in model.pullup {
    let v = pu_ref - pt.voltage
    if v >= lo && v <= hi {
      grid.push(v)
    }
  }
  for pt in model.gnd_clamp {
    let v = pt.voltage + gc_ref
    if v >= lo && v <= hi {
      grid.push(v)
    }
  }
  for pt in model.power_clamp {
    let v = pc_ref - pt.voltage
    if v >= lo && v <= hi {
      grid.push(v)
    }
  }
  sort_doubles(grid)
  // Deduplicate near-identical samples
  let uniq : Array[Double] = []
  for v in grid {
    if uniq.length() == 0 || v - uniq[uniq.length() - 1] > 1.0e-9 {
      uniq.push(v)
    }
  }
  uniq
}

///|
/// Measure 20%-80% transition duration `(dv_20_80, dt_20_80)` on a V-t waveform table.
fn measure_vt_20_80(wf : WaveformTable, corner : Corner) -> (Double, Double)? {
  let pts = wf.points
  let n = pts.length()
  if n < 2 {
    return None
  }
  let v_start = pts[0].voltage_at(corner)
  let v_end = pts[n - 1].voltage_at(corner)
  let swing = abs_f(v_end - v_start)
  if swing < 0.05 {
    return None
  }
  let v20 = v_start + 0.2 * (v_end - v_start)
  let v80 = v_start + 0.8 * (v_end - v_start)
  let rising = v_end > v_start
  let mut t20 : Double? = None
  let mut t80 : Double? = None
  for i in 1..<n {
    let va = pts[i - 1].voltage_at(corner)
    let vb = pts[i].voltage_at(corner)
    let ta = pts[i - 1].time
    let tb = pts[i].time
    if t20 is None {
      let crossed = if rising {
        va <= v20 && vb >= v20
      } else {
        va >= v20 && vb <= v20
      }
      if crossed && vb != va {
        t20 = Some(ta + (v20 - va) * (tb - ta) / (vb - va))
      }
    }
    if t80 is None {
      let crossed = if rising {
        va <= v80 && vb >= v80
      } else {
        va >= v80 && vb <= v80
      }
      if crossed && vb != va {
        t80 = Some(ta + (v80 - va) * (tb - ta) / (vb - va))
      }
    }
  }
  match (t20, t80) {
    (Some(a), Some(b)) => if b > a { Some((0.6 * swing, b - a)) } else { None }
    _ => None
  }
}

///|
/// Run IBISCHK-style physical compliance verification across all components, models,
/// PVT corners (`Typ`, `Min`, `Max`), I-V tables, clamps, `[Ramp]`, and V-t waveforms.
///
/// Never swallows sub-errors; returns `certified = false` when any `Error`-severity
/// check fails or when zero valid models / I-V curves are verified.
pub fn audit_ibis(
  file : IbisFile,
  config~ : AuditConfig = AuditConfig::default(),
) -> IbisAuditCertificate {
  let findings : Array[AuditFinding] = []
  let vt_residuals : Array[VtEndpointResidual] = []
  let model_summaries : Array[ModelAuditSummary] = []

  let mut error_count = 0
  let mut warning_count = 0
  let mut pins_checked = 0
  let mut iv_curves_checked = 0
  let mut vt_endpoints_checked = 0
  let mut global_max_vt_err_v = 0.0
  let mut global_max_vt_err_pct = 0.0

  let push_finding = fn(
    sev : AuditSeverity,
    code : String,
    model_name : String,
    corner : String,
    msg : String,
  ) -> Unit {
    match sev {
      Error => error_count = error_count + 1
      Warning => warning_count = warning_count + 1
      Info => ()
    }
    findings.push({ severity: sev, code, model_name, corner, message: msg, })
  }

  // 1. Component-to-Model Referential Integrity
  if file.components.length() == 0 {
    push_finding(
      Error,
      "MISSING_COMPONENT",
      "",
      "all",
      "IBIS file contains zero [Component] sections",
    )
  }
  for comp in file.components {
    for pin in comp.pins {
      pins_checked = pins_checked + 1
      if !is_reserved_pin_model(pin.model_name) &&
        file.find_model(pin.model_name) is None &&
        file.find_model_selector(pin.model_name) is None {
        push_finding(
          Error,
          "PIN_MODEL_REF",
          pin.model_name,
          "all",
          "Component '" +
          comp.name +
          "' pin '" +
          pin.pin_name +
          "' (" +
          pin.signal_name +
          ") references undefined [Model] or [Model Selector] '" +
          pin.model_name +
          "'",
        )
      }
    }
    for dp in comp.diff_pins {
      let mut found_pos = false
      let mut found_neg = false
      for pin in comp.pins {
        if pin.pin_name == dp.pin_name {
          found_pos = true
        }
        if pin.pin_name == dp.inv_pin {
          found_neg = true
        }
      }
      if !found_pos || !found_neg {
        push_finding(
          Error,
          "DIFF_PIN_REF",
          comp.name,
          "all",
          "[Diff Pin] pair (" +
          dp.pin_name +
          ", " +
          dp.inv_pin +
          ") references undeclared pin(s)",
        )
      }
    }
  }

  for ms in file.model_selectors {
    if ms.entries.length() == 0 {
      push_finding(
        Error,
        "MODEL_SELECTOR_EMPTY",
        ms.name,
        "all",
        "[Model Selector] '" + ms.name + "' declares zero models",
      )
    }
    for ent in ms.entries {
      if file.find_model(ent.model_name) is None {
        push_finding(
          Error,
          "MODEL_SELECTOR_REF",
          ms.name,
          "all",
          "[Model Selector] '" +
          ms.name +
          "' references undefined [Model] '" +
          ent.model_name +
          "'",
        )
      }
    }
  }

  if file.models.length() == 0 {
    push_finding(
      Error,
      "MISSING_MODEL",
      "",
      "all",
      "IBIS file contains zero [Model] sections",
    )
  }

  // 2. Per-Model Physical & Electrical Compliance Checks
  for model in file.models {
    let m_err_start = error_count
    let m_warn_start = warning_count
    let mut m_iv_tables = 0
    let mut m_waveforms = 0
    let mut m_mono_ok = true
    let mut m_cov_ok = true
    let mut m_max_vt_err_v = 0.0
    let mut m_max_vt_err_pct = 0.0

    // Required I-V table presence by Model_type
    if model.model_type.has_pulldown() && model.pulldown.length() == 0 {
      push_finding(
        Error,
        "MODEL_IV_REQUIRED",
        model.name,
        "all",
        "Model_type " +
        model.model_type.to_ibis_string() +
        " requires a [Pulldown] I-V table",
      )
    }
    if model.model_type.has_pullup() && model.pullup.length() == 0 {
      push_finding(
        Error,
        "MODEL_IV_REQUIRED",
        model.name,
        "all",
        "Model_type " +
        model.model_type.to_ibis_string() +
        " requires a [Pullup] I-V table",
      )
    }

    // Receiver threshold ordering & [Model Spec] overshoot ordering
    match (model.vinl, model.vinh) {
      (Some(vl), Some(vh)) =>
        if vl >= vh {
          push_finding(
            Error,
            "VINL_VINH_ORDER",
            model.name,
            "all",
            "Vinl (" +
            vl.to_string() +
            "V) must be strictly less than Vinh (" +
            vh.to_string() +
            "V)",
          )
        }
      (None, _) | (_, None) => ()
    }
    match model.model_spec {
      Some(ms) =>
        for corner in Corner::all() {
          let c_label = corner.label()
          match (ms.vinl, ms.vinh) {
            (Some(vl), Some(vh)) =>
              if vl.at(corner) >= vh.at(corner) {
                push_finding(
                  Error,
                  "MODEL_SPEC_ORDER",
                  model.name,
                  c_label,
                  "[Model Spec] Vinl (" +
                  vl.at(corner).to_string() +
                  "V) must be strictly less than Vinh (" +
                  vh.at(corner).to_string() +
                  "V)",
                )
              }
            (None, _) | (_, None) => ()
          }
          match (ms.s_overshoot_low, ms.s_overshoot_high) {
            (Some(lo), Some(hi)) =>
              if lo.at(corner) >= hi.at(corner) {
                push_finding(
                  Error,
                  "MODEL_SPEC_ORDER",
                  model.name,
                  c_label,
                  "[Model Spec] S_overshoot_low (" +
                  lo.at(corner).to_string() +
                  "V) must be strictly less than S_overshoot_high (" +
                  hi.at(corner).to_string() +
                  "V)",
                )
              }
            (None, _) | (_, None) => ()
          }
          match (ms.d_overshoot_low, ms.d_overshoot_high) {
            (Some(lo), Some(hi)) =>
              if lo.at(corner) >= hi.at(corner) {
                push_finding(
                  Error,
                  "MODEL_SPEC_ORDER",
                  model.name,
                  c_label,
                  "[Model Spec] D_overshoot_low (" +
                  lo.at(corner).to_string() +
                  "V) must be strictly less than D_overshoot_high (" +
                  hi.at(corner).to_string() +
                  "V)",
                )
              }
            (None, _) | (_, None) => ()
          }
        }
      None => ()
    }

    // Axis strict monotonicity & sweep coverage for each present I-V table
    let cov_sev : AuditSeverity = if config.strict_sweep_coverage {
      Error
    } else {
      Warning
    }
    let check_table_cov = fn(
      tbl_name : String,
      pts : Array[IvPoint],
      min_mult : Double,
      max_mult : Double,
    ) -> Unit {
      if pts.length() == 0 {
        return
      }
      m_iv_tables = m_iv_tables + 1
      iv_curves_checked = iv_curves_checked + 1
      if !check_iv_axis_strict(pts) {
        m_mono_ok = false
        push_finding(
          Error,
          "IV_AXIS_NONMONOTONIC",
          model.name,
          "all",
          tbl_name + " voltage axis is not strictly monotonic",
        )
      }
      let (v_lo, v_hi) = table_voltage_bounds(pts)
      let vcc_typ = abs_f(model_supply_voltage(model, Typ))
      let req_lo = min_mult * vcc_typ
      let req_hi = max_mult * vcc_typ
      if v_lo > req_lo + 0.005 || v_hi < req_hi - 0.005 {
        m_cov_ok = false
        push_finding(
          cov_sev,
          "IV_SWEEP_COVERAGE",
          model.name,
          "typ",
          tbl_name +
          " sweep [" +
          v_lo.to_string() +
          "V, " +
          v_hi.to_string() +
          "V] does not cover ANSI/EIA-656 range [" +
          req_lo.to_string() +
          "V, " +
          req_hi.to_string() +
          "V]",
        )
      }
    }
    check_table_cov("[Pulldown]", model.pulldown, -1.0, 2.0)
    check_table_cov("[Pullup]", model.pullup, -1.0, 2.0)
    check_table_cov("[GND Clamp]", model.gnd_clamp, -1.0, 1.0)
    check_table_cov("[POWER Clamp]", model.power_clamp, -1.0, 0.0)

    // Combined I-V Monotonicity & Clamp Zero-Crossing/Passivity across all 3 corners
    for corner in Corner::all() {
      let c_label = corner.label()
      let grid = build_combined_voltage_grid(model, corner)

      let check_combined_mono = fn(
        state : DriveState,
        state_name : String,
      ) -> Unit {
        let mut prev_v = grid[0]
        let mut prev_i = eval_buffer_current(model, prev_v, state, corner)
        let mut worst_dip = 0.0
        let mut worst_v = prev_v
        for k in 1..<grid.length() {
          let v = grid[k]
          let cur_i = eval_buffer_current(model, v, state, corner)
          let dip = prev_i - cur_i
          if dip > worst_dip {
            worst_dip = dip
            worst_v = v
          }
          prev_v = v
          prev_i = cur_i
        }
        if worst_dip > config.monotonicity_tol_a {
          m_mono_ok = false
          push_finding(
            Error,
            "IV_COMBINED_NONMONOTONIC",
            model.name,
            c_label,
            "Combined " +
            state_name +
            " I-V curve exhibits negative-resistance dip of " +
            (worst_dip * 1000.0).to_string() +
            " mA near V=" +
            worst_v.to_string() +
            "V",
          )
        }
      }

      if model.pulldown.length() > 0 {
        check_combined_mono(Low, "Pulldown+Clamps")
      }
      if model.pullup.length() > 0 {
        check_combined_mono(High, "Pullup+Clamps")
      }
      if model.gnd_clamp.length() > 0 || model.power_clamp.length() > 0 {
        check_combined_mono(HiZ, "Clamps-Only")
      }

      // Clamp zero-crossing & passivity checks
      if model.gnd_clamp.length() > 0 {
        let i0 = eval_iv_table(model.gnd_clamp, 0.0, corner)
        if abs_f(i0) > config.clamp_zero_tol_a {
          push_finding(
            Error,
            "CLAMP_ZERO_CROSSING",
            model.name,
            c_label,
            "[GND Clamp] current at V=0 is " +
            (i0 * 1000.0).to_string() +
            " mA (exceeds " +
            (config.clamp_zero_tol_a * 1000.0).to_string() +
            " mA tolerance)",
          )
        }
        let vcc = abs_f(model_supply_voltage(model, corner))
        let i_neg = eval_iv_table(model.gnd_clamp, -vcc, corner)
        if i_neg > config.clamp_zero_tol_a {
          push_finding(
            Error,
            "CLAMP_PASSIVITY",
            model.name,
            c_label,
            "[GND Clamp] has positive current (" +
            i_neg.to_string() +
            " A) at V=-Vcc (inverted sign convention)",
          )
        }
      }
      if model.power_clamp.length() > 0 {
        let i0 = eval_iv_table(model.power_clamp, 0.0, corner)
        if abs_f(i0) > config.clamp_zero_tol_a {
          push_finding(
            Error,
            "CLAMP_ZERO_CROSSING",
            model.name,
            c_label,
            "[POWER Clamp] current at V_table=0 is " +
            (i0 * 1000.0).to_string() +
            " mA (exceeds " +
            (config.clamp_zero_tol_a * 1000.0).to_string() +
            " mA tolerance)",
          )
        }
        let vcc = abs_f(model_supply_voltage(model, corner))
        let i_over = eval_iv_table(model.power_clamp, -vcc, corner)
        if i_over < -config.clamp_zero_tol_a {
          push_finding(
            Error,
            "CLAMP_PASSIVITY",
            model.name,
            c_label,
            "[POWER Clamp] has negative current (" +
            i_over.to_string() +
            " A) at V_table=-Vcc (inverted VCC-relative sign convention)",
          )
        }
      }
    }

    // Golden IBISCHK Check: Exact DC steady-state endpoint consistency for all V-t waveforms
    let audit_waveforms = fn(wfs : Array[WaveformTable]) -> Unit {
      for wi in 0..<wfs.length() {
        let wf = wfs[wi]
        m_waveforms = m_waveforms + 1
        if !check_vt_axis_strict(wf.points) {
          push_finding(
            Error,
            "VT_TIME_NONMONOTONIC",
            model.name,
            "all",
            "Waveform #" +
            wi.to_string() +
            " time axis is not strictly increasing or contains negative time",
          )
          continue
        }
        let (start_state, end_state) = match wf.edge {
          Rising => (Low, High)
          Falling => (High, Low)
        }
        let r_dut = match wf.r_dut {
          Some(v) => v
          None => 0.0
        }
        for corner in Corner::all() {
          let c_label = corner.label()
          let v_fix = wf.v_fixture_at(corner)
          let dc_start = match
            solve_waveform_dc_endpoint(
              model,
              start_state,
              corner,
              wf.r_fixture,
              v_fix,
              r_dut~,
            ) {
            Ok(v) => v
            Err(e) => {
              push_finding(
                Error,
                "VT_SOLVER_ERROR",
                model.name,
                c_label,
                "Failed to solve start DC operating point for waveform #" +
                wi.to_string() +
                ": " +
                ToJson::to_json(e).stringify(),
              )
              continue
            }
          }
          let dc_end = match
            solve_waveform_dc_endpoint(
              model,
              end_state,
              corner,
              wf.r_fixture,
              v_fix,
              r_dut~,
            ) {
            Ok(v) => v
            Err(e) => {
              push_finding(
                Error,
                "VT_SOLVER_ERROR",
                model.name,
                c_label,
                "Failed to solve end DC operating point for waveform #" +
                wi.to_string() +
                ": " +
                ToJson::to_json(e).stringify(),
              )
              continue
            }
          }
          let vt_start = wf.points[0].voltage_at(corner)
          let vt_end = wf.points[wf.points.length() - 1].voltage_at(corner)
          let start_err_v = abs_f(vt_start - dc_start)
          let end_err_v = abs_f(vt_end - dc_end)
          let swing = max_f(abs_f(dc_end - dc_start), 0.01)
          let start_err_pct = 100.0 * start_err_v / swing
          let end_err_pct = 100.0 * end_err_v / swing
          let start_ok = start_err_pct <= config.vt_endpoint_error_pct ||
            start_err_v <= config.vt_endpoint_abs_tol_v
          let end_ok = end_err_pct <= config.vt_endpoint_error_pct ||
            end_err_v <= config.vt_endpoint_abs_tol_v
          let passed = start_ok && end_ok

          vt_endpoints_checked = vt_endpoints_checked + 1
          let worst_v = max_f(start_err_v, end_err_v)
          let worst_pct = max_f(start_err_pct, end_err_pct)
          m_max_vt_err_v = max_f(m_max_vt_err_v, worst_v)
          m_max_vt_err_pct = max_f(m_max_vt_err_pct, worst_pct)
          global_max_vt_err_v = max_f(global_max_vt_err_v, worst_v)
          global_max_vt_err_pct = max_f(global_max_vt_err_pct, worst_pct)

          vt_residuals.push({
            model_name: model.name,
            edge: wf.edge,
            waveform_index: wi,
            corner,
            r_fixture_ohm: wf.r_fixture,
            v_fixture_v: v_fix,
            vt_start_v: vt_start,
            dc_start_v: dc_start,
            start_err_v,
            start_err_pct,
            vt_end_v: vt_end,
            dc_end_v: dc_end,
            end_err_v,
            end_err_pct,
            passed,
          })

          if !passed {
            let edge_lbl = match wf.edge {
              Rising => "Rising"
              Falling => "Falling"
            }
            push_finding(
              Error,
              "VT_ENDPOINT_MISMATCH",
              model.name,
              c_label,
              edge_lbl +
              " Waveform #" +
              wi.to_string() +
              " (R_fix=" +
              wf.r_fixture.to_string() +
              "ohm, V_fix=" +
              v_fix.to_string() +
              "V) disagrees with I-V DC load line: start Vt=" +
              vt_start.to_string() +
              "V vs DC=" +
              dc_start.to_string() +
              "V (" +
              start_err_pct.to_string() +
              "%), end Vt=" +
              vt_end.to_string() +
              "V vs DC=" +
              dc_end.to_string() +
              "V (" +
              end_err_pct.to_string() +
              "%)",
            )
          }
        }
      }
    }
    audit_waveforms(model.rising_waveforms)
    audit_waveforms(model.falling_waveforms)

    // [Ramp] validation & cross-check against V-t 20%-80% slew rate
    match model.ramp {
      Some(ramp) => {
        let r_load = match ramp.r_load {
          Some(r) => r
          None => 50.0
        }
        if r_load <= 0.0 {
          push_finding(
            Error,
            "RAMP_INVALID",
            model.name,
            "all",
            "[Ramp] R_load must be strictly positive",
          )
        }
        let check_ramp_edge = fn(
          rt_opt : RampTriplet?,
          wfs : Array[WaveformTable],
          label : String,
        ) -> Unit {
          match rt_opt {
            None => ()
            Some(rt) =>
              for corner in Corner::all() {
                let rr = rt.at(corner)
                if rr.dv <= 0.0 || rr.dt <= 0.0 {
                  push_finding(
                    Error,
                    "RAMP_INVALID",
                    model.name,
                    corner.label(),
                    "[Ramp] " + label + " must have positive dV and dt",
                  )
                  continue
                }
                let ramp_slew = rr.slew_rate_v_per_s()
                for wf in wfs {
                  if abs_f(wf.r_fixture - r_load) <= 0.05 * r_load {
                    match measure_vt_20_80(wf, corner) {
                      Some((dv_vt, dt_vt)) => {
                        let vt_slew = dv_vt / dt_vt
                        let rel = abs_f(vt_slew - ramp_slew) /
                          max_f(ramp_slew, 1.0)
                        if rel > config.ramp_rel_tol {
                          push_finding(
                            Warning,
                            "RAMP_VT_DISCREPANCY",
                            model.name,
                            corner.label(),
                            "[Ramp] " +
                            label +
                            " slew (" +
                            (ramp_slew * 1.0e-9).to_string() +
                            " V/ns) differs by " +
                            (rel * 100.0).to_string() +
                            "% from matching V-t waveform (" +
                            (vt_slew * 1.0e-9).to_string() +
                            " V/ns)",
                          )
                        }
                        break
                      }
                      None => ()
                    }
                  }
                }
              }
          }
        }
        check_ramp_edge(ramp.dv_dt_r, model.rising_waveforms, "dV/dt_r")
        check_ramp_edge(ramp.dv_dt_f, model.falling_waveforms, "dV/dt_f")
      }
      None =>
        if model.model_type.is_driver() {
          push_finding(
            Warning,
            "MISSING_RAMP",
            model.name,
            "all",
            "Driver model '" + model.name + "' is missing a [Ramp] section",
          )
        }
    }

    model_summaries.push({
      model_name: model.name,
      model_type: model.model_type,
      iv_tables_checked: m_iv_tables,
      waveforms_checked: m_waveforms,
      monotonic_all_corners: m_mono_ok,
      sweep_coverage_ok: m_cov_ok,
      max_vt_endpoint_err_v: m_max_vt_err_v,
      max_vt_endpoint_err_pct: m_max_vt_err_pct,
      error_count: error_count - m_err_start,
      warning_count: warning_count - m_warn_start,
    })
  }

  // Anti-vacuous audit guard: fail closed if zero I-V tables were verified
  if iv_curves_checked == 0 {
    push_finding(
      Error,
      "NO_IV_CURVES",
      "",
      "all",
      "No valid I-V tables were audited in this IBIS file",
    )
  }

  let certified = error_count == 0 &&
    file.models.length() > 0 &&
    iv_curves_checked > 0

  {
    file_name: file.header.file_name,
    ibis_ver: file.header.ibis_ver,
    certified,
    error_count,
    warning_count,
    models_audited: file.models.length(),
    pins_checked,
    iv_curves_checked,
    vt_endpoints_checked,
    max_vt_endpoint_err_v: global_max_vt_err_v,
    max_vt_endpoint_err_pct: global_max_vt_err_pct,
    vt_residuals,
    model_summaries,
    findings,
  }
}

///|
/// Snapshot regression diff helper comparing a `baseline` and `candidate` `.ibs` file across
/// I-V curves, 50-ohm DC load-line operating points, V-t waveforms, and Bergeron overshoot/undershoot.
pub fn diff_ibis(
  baseline : IbisFile,
  candidate : IbisFile,
  v_tol_v~ : Double = 0.01,
  i_tol_a~ : Double = 0.001,
  z0_ohm~ : Double = 50.0,
  td_s~ : Double = 1.0e-9,
) -> Result[IbisDiffReport, IbisError] {
  if v_tol_v.is_nan() ||
    v_tol_v.is_inf() ||
    v_tol_v < 0.0 ||
    i_tol_a.is_nan() ||
    i_tol_a.is_inf() ||
    i_tol_a < 0.0 {
    return Err(
      InvalidParameter(
        "diff tolerances v_tol_v and i_tol_a must be finite and >= 0",
      ),
    )
  }
  if z0_ohm.is_nan() ||
    z0_ohm.is_inf() ||
    z0_ohm <= 0.0 ||
    td_s.is_nan() ||
    td_s.is_inf() ||
    td_s <= 0.0 {
    return Err(InvalidParameter("diff z0_ohm and td_s must be finite and > 0"))
  }
  let missing_models : Array[String] = []
  let added_models : Array[String] = []
  let model_diffs : Array[ModelDiffEntry] = []
  let notes : Array[String] = []

  for bm in baseline.models {
    if candidate.find_model(bm.name) is None {
      missing_models.push(bm.name)
      notes.push("Missing model in candidate: " + bm.name)
    }
  }
  for cm in candidate.models {
    if baseline.find_model(cm.name) is None {
      added_models.push(cm.name)
      notes.push("Added model in candidate: " + cm.name)
    }
  }

  let mut max_iv = 0.0
  let mut max_dc = 0.0
  let mut max_vt = 0.0
  let mut max_berg = 0.0
  let mut all_within = missing_models.length() == 0 &&
    added_models.length() == 0

  for bm in baseline.models {
    let cm = match candidate.find_model(bm.name) {
      Some(m) => m
      None => continue
    }
    let mut m_iv = 0.0
    let mut m_dc = 0.0
    let mut m_vt = 0.0
    let mut m_over = 0.0
    let mut m_under = 0.0

    for corner in Corner::all() {
      let vcc = max_f(abs_f(model_supply_voltage(bm, corner)), 1.0)
      let lo = -vcc
      let hi = 2.0 * vcc
      for k in 0..<=64 {
        let v = lo + (hi - lo) * k.to_double() / 64.0
        for st in [Low, High, HiZ] {
          let ib = eval_buffer_current(bm, v, st, corner)
          let ic = eval_buffer_current(cm, v, st, corner)
          m_iv = max_f(m_iv, abs_f(ib - ic))
        }
      }

      // DC operating point comparison on standard 50-ohm loads
      let probes : Array[(DriveState, Double)] = [
        (Low, vcc),
        (High, 0.0),
        (HiZ, 0.5 * vcc),
      ]
      for probe in probes {
        let (st, v_term) = probe
        let pb = match solve_dc_operating_point(bm, st, corner, 50.0, v_term) {
          Ok(p) => p
          Err(e) => return Err(e)
        }
        let pc = match solve_dc_operating_point(cm, st, corner, 50.0, v_term) {
          Ok(p) => p
          Err(e) => return Err(e)
        }
        m_dc = max_f(m_dc, abs_f(pb.v_pin_v - pc.v_pin_v))
      }

      // V-t waveform comparison
      let compare_wf_list = fn(
        a : Array[WaveformTable],
        b : Array[WaveformTable],
      ) -> Unit {
        let count = if a.length() < b.length() {
          a.length()
        } else {
          b.length()
        }
        if a.length() != b.length() {
          notes.push(
            "Model '" +
            bm.name +
            "' waveform count changed (" +
            a.length().to_string() +
            " -> " +
            b.length().to_string() +
            ")",
          )
        }
        for wi in 0..<count {
          let wa = a[wi]
          let wb = b[wi]
          let t_end = max_f(
            wa.points[wa.points.length() - 1].time,
            wb.points[wb.points.length() - 1].time,
          )
          for k in 0..<=40 {
            let t = t_end * k.to_double() / 40.0
            let va = eval_vt_waveform(wa, t, corner)
            let vb = eval_vt_waveform(wb, t, corner)
            m_vt = max_f(m_vt, abs_f(va - vb))
          }
        }
      }
      compare_wf_list(bm.rising_waveforms, cm.rising_waveforms)
      compare_wf_list(bm.falling_waveforms, cm.falling_waveforms)

      // Bergeron reflection overshoot / undershoot comparison for driver models
      if bm.model_type.is_driver() && cm.model_type.is_driver() {
        let (rx_r_opt, rx_v_opt) : (Double?, Double?) = if bm.model_type.is_open_drain() &&
          bm.pullup.length() == 0 {
          let r_pu = match bm.rref {
            Some(r) => if r > 0.0 { r } else { 1000.0 }
            None => 1000.0
          }
          let v_pu = match bm.vref {
            Some(v) => v
            None => vcc
          }
          (Some(r_pu), Some(v_pu))
        } else if bm.model_type.is_open_source() && bm.pulldown.length() == 0 {
          let r_pd = match bm.rref {
            Some(r) => if r > 0.0 { r } else { 1000.0 }
            None => 1000.0
          }
          let v_pd = match bm.vref {
            Some(v) => v
            None => 0.0
          }
          (Some(r_pd), Some(v_pd))
        } else {
          (None, None)
        }
        for edge in [Rising, Falling] {
          let cfg : BergeronConfig = {
            z0_ohm,
            td_s,
            bounces: 10,
            edge,
            corner,
            rx_r_term_ohm: rx_r_opt,
            rx_v_term_v: rx_v_opt,
            settle_band_v: 0.05,
          }
          let rb = match simulate_bergeron(bm, bm, cfg) {
            Ok(r) => r
            Err(e) => return Err(e)
          }
          let rc = match simulate_bergeron(cm, cm, cfg) {
            Ok(r) => r
            Err(e) => return Err(e)
          }
          m_over = max_f(m_over, abs_f(rb.overshoot_v - rc.overshoot_v))
          m_under = max_f(m_under, abs_f(rb.undershoot_v - rc.undershoot_v))
        }
      }
    }

    let wf_count_match = bm.rising_waveforms.length() ==
      cm.rising_waveforms.length() &&
      bm.falling_waveforms.length() == cm.falling_waveforms.length()
    let within = wf_count_match &&
      m_iv <= i_tol_a &&
      m_dc <= v_tol_v &&
      m_vt <= v_tol_v &&
      m_over <= v_tol_v &&
      m_under <= v_tol_v
    if !within {
      all_within = false
    }
    max_iv = max_f(max_iv, m_iv)
    max_dc = max_f(max_dc, m_dc)
    max_vt = max_f(max_vt, m_vt)
    max_berg = max_f(max_berg, max_f(m_over, m_under))
    model_diffs.push({
      model_name: bm.name,
      max_iv_delta_a: m_iv,
      max_dc_point_delta_v: m_dc,
      max_vt_delta_v: m_vt,
      bergeron_overshoot_delta_v: m_over,
      bergeron_undershoot_delta_v: m_under,
      within_tolerance: within,
    })
  }

  Ok({
    baseline_file: baseline.header.file_name,
    candidate_file: candidate.header.file_name,
    passed: all_within,
    v_tol_v,
    i_tol_a,
    missing_models,
    added_models,
    max_iv_delta_a: max_iv,
    max_dc_point_delta_v: max_dc,
    max_vt_delta_v: max_vt,
    max_bergeron_delta_v: max_berg,
    model_diffs,
    notes,
  })
}
