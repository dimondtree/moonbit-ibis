///|
/// End-to-end demonstration of pure MoonBit ANSI/EIA-656 IBIS parsing, round-trip formatting,
/// IBISCHK-style physical compliance auditing, DC load-line solving, and 3-corner Bergeron simulation.
fn main {
  let cases : Array[(String, String, String, Double)] = [
    ("cmos33_io", "CMOS33_IO", "CMOS33_IN", 50.0),
    ("sstl18_fast", "SSTL18_FAST", "SSTL18_RX", 65.0),
    ("i2c_opendrain", "I2C_OD", "I2C_OD", 50.0),
  ]
  for item in cases {
    let (fixture, drv_name, rx_name, z0) = item
    let file = @ibis.load_builtin_fixture(fixture).unwrap()
    let rt = @ibis.parse_ibis(@ibis.format_ibis(file)).unwrap()
    let cert = @ibis.audit_ibis(file)
    let drv = file.find_model(drv_name).unwrap()
    let rx = file.find_model(rx_name).unwrap()
    let dc_hi = if fixture == "i2c_opendrain" {
      @ibis.solve_dc_operating_point(drv, High, Typ, 1000.0, 3.3).unwrap()
    } else {
      @ibis.solve_dc_operating_point(drv, High, Typ, 50.0, 0.0).unwrap()
    }
    let vcc = @ibis.model_supply_voltage(drv, Typ)
    let dc_lo = if fixture == "i2c_opendrain" {
      @ibis.solve_dc_operating_point(drv, Low, Typ, 1000.0, 3.3).unwrap()
    } else {
      @ibis.solve_dc_operating_point(drv, Low, Typ, 50.0, vcc).unwrap()
    }
    let (rx_rt, rx_vt) = if fixture == "i2c_opendrain" {
      (Some(1000.0), Some(3.3))
    } else {
      (None, None)
    }
    let berg = @ibis.simulate_bergeron_all_corners(
      drv,
      rx,
      z0,
      1.0e-9,
      12,
      Rising,
      rx_r_term_ohm=rx_rt,
      rx_v_term_v=rx_vt,
    ).unwrap()
    let out : Json = {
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
    }
    println(out.stringify())
  }
}
