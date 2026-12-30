///|
/// End-to-end demonstration of pure MoonBit ANSI/EIA-656 IBIS parsing, round-trip formatting,
/// IBISCHK-style physical compliance auditing, DC load-line solving, and 3-corner Bergeron simulation.
fn run_case(
  fixture : String,
  drv_name : String,
  rx_name : String,
  z0 : Double,
) -> Result[Json, @ibis.IbisError] {
  let file = match @ibis.load_builtin_fixture(fixture) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let rt = match @ibis.parse_ibis(@ibis.format_ibis(file)) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cert = @ibis.audit_ibis(file)
  let drv = match file.find_model(drv_name) {
    Some(m) => m
    None =>
      return Err(
        InvalidModelReference(drv_name, "Driver model not found in fixture"),
      )
  }
  let rx = match file.find_model(rx_name) {
    Some(m) => m
    None =>
      return Err(
        InvalidModelReference(rx_name, "Receiver model not found in fixture"),
      )
  }
  let dc_hi_res = if fixture == "i2c_opendrain" {
    @ibis.solve_dc_operating_point(drv, High, Typ, 1000.0, 3.3)
  } else {
    @ibis.solve_dc_operating_point(drv, High, Typ, 50.0, 0.0)
  }
  let dc_hi = match dc_hi_res {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let vcc = @ibis.model_supply_voltage(drv, Typ)
  let dc_lo_res = if fixture == "i2c_opendrain" {
    @ibis.solve_dc_operating_point(drv, Low, Typ, 1000.0, 3.3)
  } else {
    @ibis.solve_dc_operating_point(drv, Low, Typ, 50.0, vcc)
  }
  let dc_lo = match dc_lo_res {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let (rx_rt, rx_vt) = if fixture == "i2c_opendrain" {
    (Some(1000.0), Some(3.3))
  } else {
    (None, None)
  }
  let berg = match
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
  Ok({
    "fixture": ToJson::to_json(fixture),
    "ibis_ver": ToJson::to_json(file.header.ibis_ver),
    "roundtrip_exact": ToJson::to_json(rt == file),
    "certified": ToJson::to_json(cert.certified),
    "error_count": ToJson::to_json(cert.error_count),
    "max_vt_endpoint_err_pct": ToJson::to_json(cert.max_vt_endpoint_err_pct),
    "dc_high_50ohm_v": ToJson::to_json(dc_hi.v_pin_v),
    "dc_low_50ohm_v": ToJson::to_json(dc_lo.v_pin_v),
    "bergeron_typ_overshoot_v": ToJson::to_json(berg[0].overshoot_v),
    "bergeron_max_overshoot_v": ToJson::to_json(berg[2].overshoot_v),
    "bergeron_max_rx_clamp_a": ToJson::to_json(berg[2].max_rx_clamp_current_a),
  })
}

///|
fn main {
  let cases : Array[(String, String, String, Double)] = [
    ("cmos33_io", "CMOS33_IO", "CMOS33_IN", 50.0),
    ("sstl18_fast", "SSTL18_FAST", "SSTL18_RX", 65.0),
    ("i2c_opendrain", "I2C_OD", "I2C_OD", 50.0),
  ]
  for item in cases {
    let (fixture, drv_name, rx_name, z0) = item
    match run_case(fixture, drv_name, rx_name, z0) {
      Ok(out) => println(out.stringify())
      Err(e) => {
        let err_json : Json = {
          "ok": ToJson::to_json(false),
          "fixture": ToJson::to_json(fixture),
          "error": ToJson::to_json(e),
        }
        println(err_json.stringify())
      }
    }
  }
}
