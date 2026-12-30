///|
/// Deterministic JSONL audit, DC load-line, and Bergeron benchmark suite across all 7 built-in fixtures.
/// Executed identically on JS, Wasm-GC, and Native backends for cross-backend parity verification.
fn audit_fixture_row(name : String) -> Result[Json, @ibis.IbisError] {
  let text = match @ibis.builtin_fixture_text(name) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let file = match @ibis.parse_ibis(text) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let rt = match @ibis.parse_ibis(@ibis.format_ibis(file)) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cert = @ibis.audit_ibis(file)
  if file.models.length() == 0 {
    return Err(MissingRequiredSection("[Model] in fixture '" + name + "'"))
  }
  let drv = file.models[0]
  let rx = if file.models.length() > 1 {
    file.models[1]
  } else {
    file.models[0]
  }
  let vcc_typ = @ibis.model_supply_voltage(drv, Typ)
  let is_od = name == "i2c_opendrain"
  let dc_hi_res = if is_od {
    @ibis.solve_dc_operating_point(drv, High, Typ, 1000.0, 3.3)
  } else {
    @ibis.solve_dc_operating_point(drv, High, Typ, 50.0, 0.0)
  }
  let dc_hi = match dc_hi_res {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let dc_lo_res = if is_od {
    @ibis.solve_dc_operating_point(drv, Low, Typ, 1000.0, 3.3)
  } else {
    @ibis.solve_dc_operating_point(drv, Low, Typ, 50.0, vcc_typ)
  }
  let dc_lo = match dc_lo_res {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let z0 = if name == "sstl18_fast" { 65.0 } else { 50.0 }
  let (rx_rt, rx_vt) = if is_od {
    (Some(1000.0), Some(3.3))
  } else {
    (None, None)
  }
  let berg_r = match
    @ibis.simulate_bergeron_all_corners(
      drv,
      rx,
      z0,
      1.0e-9,
      12,
      Rising,
      rx_r_term_ohm=rx_rt,
      rx_v_term_v=rx_vt,
    ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let berg_f = match
    @ibis.simulate_bergeron_all_corners(
      drv,
      rx,
      z0,
      1.0e-9,
      12,
      Falling,
      rx_r_term_ohm=rx_rt,
      rx_v_term_v=rx_vt,
    ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  Ok({
    "fixture": ToJson::to_json(name),
    "ibis_ver": ToJson::to_json(file.header.ibis_ver),
    "comment_char": ToJson::to_json(file.header.comment_char.to_string()),
    "roundtrip_exact": ToJson::to_json(rt == file),
    "certified": ToJson::to_json(cert.certified),
    "error_count": ToJson::to_json(cert.error_count),
    "warning_count": ToJson::to_json(cert.warning_count),
    "iv_curves_checked": ToJson::to_json(cert.iv_curves_checked),
    "vt_endpoints_checked": ToJson::to_json(cert.vt_endpoints_checked),
    "max_vt_endpoint_err_v": ToJson::to_json(cert.max_vt_endpoint_err_v),
    "max_vt_endpoint_err_pct": ToJson::to_json(cert.max_vt_endpoint_err_pct),
    "dc_hi_v": ToJson::to_json(dc_hi.v_pin_v),
    "dc_hi_i": ToJson::to_json(dc_hi.i_pin_a),
    "dc_lo_v": ToJson::to_json(dc_lo.v_pin_v),
    "dc_lo_i": ToJson::to_json(dc_lo.i_pin_a),
    "berg_rise_typ_rx_max": ToJson::to_json(berg_r[0].v_rx_max_v),
    "berg_rise_max_overshoot": ToJson::to_json(berg_r[2].overshoot_v),
    "berg_rise_max_clamp": ToJson::to_json(berg_r[2].max_rx_clamp_current_a),
    "berg_fall_max_undershoot": ToJson::to_json(berg_f[2].undershoot_v),
    "berg_fall_typ_final_res": ToJson::to_json(berg_f[0].final_residual_v),
  })
}

///|
fn main {
  for name in @ibis.available_fixtures() {
    match audit_fixture_row(name) {
      Ok(out) => println(out.stringify())
      Err(e) => {
        let err_json : Json = {
          "ok": ToJson::to_json(false),
          "fixture": ToJson::to_json(name),
          "error": ToJson::to_json(e),
        }
        println(err_json.stringify())
      }
    }
  }
}
