///|
/// Standalone external consumer verifying the public API surface of `dimondtree/ibis@0.2.0`
/// across JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`) backends.
fn main {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let twin = @ibis.load_builtin_fixture("cmos33_io_si_twin").unwrap()
  let sstl = @ibis.load_builtin_fixture("sstl18_fast").unwrap()
  let ddr = @ibis.load_builtin_fixture("ddr3_selector").unwrap()
  let bad = @ibis.load_builtin_fixture("defect_vt_mismatch").unwrap()

  let roundtrip_exact = @ibis.parse_ibis(@ibis.format_ibis(cmos)).unwrap() ==
    cmos &&
    @ibis.parse_ibis(@ibis.format_ibis(ddr)).unwrap() == ddr
  let cert_clean = @ibis.audit_ibis(cmos)
  let cert_ddr = @ibis.audit_ibis(ddr)
  let cert_bad = @ibis.audit_ibis(bad)
  let diff_twin = @ibis.diff_ibis(cmos, twin, v_tol_v=1.0e-12, i_tol_a=1.0e-12).unwrap()

  let drv = sstl.find_model("SSTL18_FAST").unwrap()
  let rx = sstl.find_model("SSTL18_RX").unwrap()
  let dc_hi = @ibis.solve_dc_operating_point(drv, High, Typ, 50.0, 0.0).unwrap()
  let berg_all = @ibis.simulate_bergeron_all_corners(
    drv,
    rx,
    65.0,
    0.8e-9,
    14,
    Rising,
  ).unwrap()
  let svg = @ibis.render_si_svg(cmos, "CMOS33_IO", "CMOS33_IN").unwrap()
  let html = @ibis.render_html_report(sstl, "SSTL18_FAST", "SSTL18_RX").unwrap()

  let out : Json = {
    "ok": ToJson::to_json(true),
    "roundtrip_exact": ToJson::to_json(roundtrip_exact),
    "clean_certified": ToJson::to_json(cert_clean.certified && cert_ddr.certified),
    "ddr_selectors": ToJson::to_json(ddr.model_selectors.length()),
    "defect_certified": ToJson::to_json(cert_bad.certified),
    "defect_errors": ToJson::to_json(cert_bad.error_count),
    "si_twin_passed": ToJson::to_json(diff_twin.passed),
    "si_twin_max_iv_delta": ToJson::to_json(diff_twin.max_iv_delta_a),
    "si_twin_max_dc_delta": ToJson::to_json(diff_twin.max_dc_point_delta_v),
    "sstl_dc_high_v": ToJson::to_json(dc_hi.v_pin_v),
    "sstl_max_overshoot_v": ToJson::to_json(berg_all[2].overshoot_v),
    "sstl_max_clamp_a": ToJson::to_json(berg_all[2].max_rx_clamp_current_a),
    "svg_bytes": ToJson::to_json(svg.length()),
    "html_bytes": ToJson::to_json(html.length()),
  }
  println(out.stringify())
}
