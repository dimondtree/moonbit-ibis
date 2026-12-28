///|
/// Simulate nonlinear time-domain reflections on an ideal lossless transmission line `(Z0, Td)`
/// driven by `driver` into `receiver` (including receiver `[GND Clamp]` and `[POWER Clamp]` diodes
/// and optional parallel termination) using the exact Bergeron characteristic-wave lattice method.
pub fn simulate_bergeron(
  driver : IbisModel,
  receiver : IbisModel,
  config : BergeronConfig,
) -> Result[BergeronResult, IbisError] {
  if config.z0_ohm <= 0.0 || config.z0_ohm.is_nan() || config.z0_ohm.is_inf() {
    return Err(InvalidParameter("Bergeron z0_ohm must be finite and > 0"))
  }
  if config.td_s <= 0.0 || config.td_s.is_nan() || config.td_s.is_inf() {
    return Err(InvalidParameter("Bergeron td_s must be finite and > 0"))
  }
  if config.bounces < 2 || config.bounces > 2000 {
    return Err(InvalidParameter("Bergeron bounces must be within 2..=2000"))
  }
  if config.settle_band_v.is_nan() ||
    config.settle_band_v.is_inf() ||
    config.settle_band_v <= 0.0 {
    return Err(
      InvalidParameter("Bergeron settle_band_v must be finite and > 0"),
    )
  }
  let rx_term : (Double, Double)? = match
    (config.rx_r_term_ohm, config.rx_v_term_v) {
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
  if driver.model_type.is_open_drain() &&
    driver.pullup.length() == 0 &&
    rx_term is None {
    return Err(
      InvalidParameter(
        "Open-drain/open-sink driver '" +
        driver.name +
        "' requires external pull-up termination (rx_r_term_ohm, rx_v_term_v) to avoid a floating High state",
      ),
    )
  }
  if driver.model_type.is_open_source() &&
    driver.pulldown.length() == 0 &&
    rx_term is None {
    return Err(
      InvalidParameter(
        "Open-source driver '" +
        driver.name +
        "' requires external pull-down termination (rx_r_term_ohm, rx_v_term_v) to avoid a floating Low state",
      ),
    )
  }

  let (init_state, final_state) = match config.edge {
    Rising => (Low, High)
    Falling => (High, Low)
  }
  let z0 = config.z0_ohm
  let td = config.td_s
  let corner = config.corner

  // Solve initial (t < 0) and asymptotic final (t -> inf) DC steady states
  let (v_init, i_init) = match
    solve_driver_receiver_dc(
      driver,
      init_state,
      receiver,
      corner,
      rx_r_term_ohm=config.rx_r_term_ohm,
      rx_v_term_v=config.rx_v_term_v,
    ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let (v_steady_final, _) = match
    solve_driver_receiver_dc(
      driver,
      final_state,
      receiver,
      corner,
      rx_r_term_ohm=config.rx_r_term_ohm,
      rx_v_term_v=config.rx_v_term_v,
    ) {
    Ok(v) => v
    Err(e) => return Err(e)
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

  // Initial steady-state traveling waves
  let mut v_fwd = 0.5 * (v_init + z0 * i_init)
  let mut v_bwd = 0.5 * (v_init - z0 * i_init)

  let mut v_drv_cur = v_init
  let mut v_rx_cur = v_init
  let mut v_rx_max = v_init
  let mut v_rx_min = v_init
  let mut v_drv_max = v_init
  let mut v_drv_min = v_init
  let mut max_rx_clamp = abs_f(
    eval_buffer_current(receiver, v_init, HiZ, corner),
  )

  let bounces : Array[BergeronBounce] = []
  let rx_times : Array[Double] = []
  let rx_volts : Array[Double] = []

  // Step 0 (t = 0): driver switches to final_state against incoming v_bwd
  let f_drv0 = fn(v : Double) -> Double {
    eval_buffer_current(driver, v, final_state, corner) + (v - 2.0 * v_bwd) / z0
  }
  let v_s0 = match brent_solve(f_drv0, init_lo, init_hi) {
    Ok((v, _, _)) => v
    Err(e) => return Err(e)
  }
  v_fwd = v_s0 - v_bwd
  let i_line0 = (v_fwd - v_bwd) / z0
  v_drv_cur = v_s0
  v_drv_max = max_f(v_drv_max, v_drv_cur)
  v_drv_min = min_f(v_drv_min, v_drv_cur)
  let i_clamp0 = eval_buffer_current(receiver, v_rx_cur, HiZ, corner)
  bounces.push({
    step_index: 0,
    time_s: 0.0,
    node: "driver",
    v_driver_v: v_drv_cur,
    v_receiver_v: v_rx_cur,
    i_line_a: i_line0,
    v_forward_v: v_fwd,
    v_backward_v: v_bwd,
    i_rx_clamp_a: i_clamp0,
  })

  for step in 1..<=config.bounces {
    let t = step.to_double() * td
    if step % 2 == 1 {
      // Odd bounce: forward wave v_fwd arrives at receiver
      let arriving_fwd = v_fwd
      let f_rx = fn(v : Double) -> Double {
        let i_rx = eval_buffer_current(receiver, v, HiZ, corner)
        let i_term = match rx_term {
          Some((r, vt)) => (v - vt) / r
          None => 0.0
        }
        i_rx + i_term + (v - 2.0 * arriving_fwd) / z0
      }
      let v_r = match brent_solve(f_rx, init_lo, init_hi) {
        Ok((v, _, _)) => v
        Err(e) => return Err(e)
      }
      v_bwd = v_r - arriving_fwd
      let i_line = (arriving_fwd - v_bwd) / z0
      let i_clamp = eval_buffer_current(receiver, v_r, HiZ, corner)
      v_rx_cur = v_r
      v_rx_max = max_f(v_rx_max, v_rx_cur)
      v_rx_min = min_f(v_rx_min, v_rx_cur)
      max_rx_clamp = max_f(max_rx_clamp, abs_f(i_clamp))
      rx_times.push(t)
      rx_volts.push(v_rx_cur)
      bounces.push({
        step_index: step,
        time_s: t,
        node: "receiver",
        v_driver_v: v_drv_cur,
        v_receiver_v: v_rx_cur,
        i_line_a: i_line,
        v_forward_v: arriving_fwd,
        v_backward_v: v_bwd,
        i_rx_clamp_a: i_clamp,
      })
    } else {
      // Even bounce: reflected backward wave v_bwd arrives back at driver
      let arriving_bwd = v_bwd
      let f_drv = fn(v : Double) -> Double {
        eval_buffer_current(driver, v, final_state, corner) +
        (v - 2.0 * arriving_bwd) / z0
      }
      let v_s = match brent_solve(f_drv, init_lo, init_hi) {
        Ok((v, _, _)) => v
        Err(e) => return Err(e)
      }
      v_fwd = v_s - arriving_bwd
      let i_line = (v_fwd - arriving_bwd) / z0
      let i_clamp = eval_buffer_current(receiver, v_rx_cur, HiZ, corner)
      v_drv_cur = v_s
      v_drv_max = max_f(v_drv_max, v_drv_cur)
      v_drv_min = min_f(v_drv_min, v_drv_cur)
      bounces.push({
        step_index: step,
        time_s: t,
        node: "driver",
        v_driver_v: v_drv_cur,
        v_receiver_v: v_rx_cur,
        i_line_a: i_line,
        v_forward_v: v_fwd,
        v_backward_v: arriving_bwd,
        i_rx_clamp_a: i_clamp,
      })
    }
  }

  let v_high_ref = max_f(v_init, v_steady_final)
  let v_low_ref = min_f(v_init, v_steady_final)
  let overshoot_v = max_f(0.0, v_rx_max - v_high_ref)
  let undershoot_v = max_f(0.0, v_low_ref - v_rx_min)

  // Receiver logic threshold (Vinh / Vinl) crossing & ringback margin analysis
  let eff_vinl = model_vinl_at(receiver, corner)
  let eff_vinh = model_vinh_at(receiver, corner)
  let mut first_crossing : Double? = None
  let mut ringback_violation = false
  let mut ringback_margin : Double? = None
  match config.edge {
    Rising =>
      match eff_vinh {
        Some(vinh) => {
          let mut cross_idx = -1
          for i in 0..<rx_volts.length() {
            if rx_volts[i] >= vinh {
              cross_idx = i
              first_crossing = Some(rx_times[i])
              break
            }
          }
          if cross_idx >= 0 {
            let mut min_after = rx_volts[cross_idx]
            for i in (cross_idx + 1)..<rx_volts.length() {
              min_after = min_f(min_after, rx_volts[i])
            }
            let margin = min_after - vinh
            ringback_margin = Some(margin)
            ringback_violation = margin < 0.0
          }
        }
        None => ()
      }
    Falling =>
      match eff_vinl {
        Some(vinl) => {
          let mut cross_idx = -1
          for i in 0..<rx_volts.length() {
            if rx_volts[i] <= vinl {
              cross_idx = i
              first_crossing = Some(rx_times[i])
              break
            }
          }
          if cross_idx >= 0 {
            let mut max_after = rx_volts[cross_idx]
            for i in (cross_idx + 1)..<rx_volts.length() {
              max_after = max_f(max_after, rx_volts[i])
            }
            let margin = vinl - max_after
            ringback_margin = Some(margin)
            ringback_violation = margin < 0.0
          }
        }
        None => ()
      }
  }

  // Optional [Model Spec] static overshoot high / low limit compliance check
  let (spec_hi_lim, spec_lo_lim) : (Double?, Double?) = match
    receiver.model_spec {
    Some(ms) =>
      (
        match ms.s_overshoot_high {
          Some(tr) => Some(tr.at(corner))
          None => None
        },
        match ms.s_overshoot_low {
          Some(tr) => Some(tr.at(corner))
          None => None
        },
      )
    None => (None, None)
  }
  let spec_hi_viol = match spec_hi_lim {
    Some(lim) => v_rx_max > lim + 1.0e-9
    None => false
  }
  let spec_lo_viol = match spec_lo_lim {
    Some(lim) => v_rx_min < lim - 1.0e-9
    None => false
  }

  // Settling time: earliest receiver bounce after which |V_rx - V_steady| <= settle_band_v
  let mut settling_time : Double? = None
  for i in 0..<rx_volts.length() {
    let mut all_settled = true
    for j in i..<rx_volts.length() {
      if abs_f(rx_volts[j] - v_steady_final) > config.settle_band_v {
        all_settled = false
        break
      }
    }
    if all_settled {
      settling_time = Some(rx_times[i])
      break
    }
  }

  let final_residual = abs_f(v_rx_cur - v_steady_final)

  Ok({
    driver_model: driver.name,
    receiver_model: receiver.name,
    config,
    v_initial_v: v_init,
    v_steady_final_v: v_steady_final,
    v_rx_max_v: v_rx_max,
    v_rx_min_v: v_rx_min,
    v_drv_max_v: v_drv_max,
    v_drv_min_v: v_drv_min,
    overshoot_v,
    undershoot_v,
    max_rx_clamp_current_a: max_rx_clamp,
    first_crossing_time_s: first_crossing,
    ringback_violation,
    ringback_margin_v: ringback_margin,
    settling_time_s: settling_time,
    final_residual_v: final_residual,
    vinl_v: eff_vinl,
    vinh_v: eff_vinh,
    spec_overshoot_high_limit_v: spec_hi_lim,
    spec_overshoot_low_limit_v: spec_lo_lim,
    spec_overshoot_high_violation: spec_hi_viol,
    spec_overshoot_low_violation: spec_lo_viol,
    bounces,
  })
}

///|
/// Run the Bergeron transmission-line reflection simulator across all three PVT corners (`Typ`, `Min`, `Max`).
pub fn simulate_bergeron_all_corners(
  driver : IbisModel,
  receiver : IbisModel,
  z0_ohm : Double,
  td_s : Double,
  bounces : Int32,
  edge : SwitchingEdge,
  rx_r_term_ohm~ : Double? = None,
  rx_v_term_v~ : Double? = None,
  settle_band_v~ : Double = 0.05,
) -> Result[Array[BergeronResult], IbisError] {
  let out : Array[BergeronResult] = []
  for corner in Corner::all() {
    let cfg : BergeronConfig = {
      z0_ohm,
      td_s,
      bounces,
      edge,
      corner,
      rx_r_term_ohm,
      rx_v_term_v,
      settle_band_v,
    }
    match simulate_bergeron(driver, receiver, cfg) {
      Ok(r) => out.push(r)
      Err(e) => return Err(e)
    }
  }
  Ok(out)
}
