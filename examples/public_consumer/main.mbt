///|
/// Standalone external consumer verifying the public API surface of `dimondtree/ibis@0.2.2`
/// across JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`) backends.
fn run_consumer() -> Result[Json, @ibis.IbisError] {
  let cmos = match @ibis.load_builtin_fixture("cmos33_io") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let twin = match @ibis.load_builtin_fixture("cmos33_io_si_twin") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let sstl = match @ibis.load_builtin_fixture("sstl18_fast") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let ddr = match @ibis.load_builtin_fixture("ddr3_selector") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let bad = match @ibis.load_builtin_fixture("defect_vt_mismatch") {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  let cmos_rt = match @ibis.parse_ibis(@ibis.format_ibis(cmos)) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let ddr_rt = match @ibis.parse_ibis(@ibis.format_ibis(ddr)) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let roundtrip_exact = cmos_rt == cmos && ddr_rt == ddr
  let cert_clean = @ibis.audit_ibis(cmos)
  let cert_ddr = @ibis.audit_ibis(ddr)
  let cert_bad = @ibis.audit_ibis(bad)
  let diff_twin = match
    @ibis.diff_ibis(cmos, twin, v_tol_v=1.0e-12, i_tol_a=1.0e-12) {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  let drv = match sstl.find_model("SSTL18_FAST") {
    Some(m) => m
    None =>
      return Err(
        InvalidModelReference("SSTL18_FAST", "Driver model not found"),
      )
  }
  let rx = match sstl.find_model("SSTL18_RX") {
    Some(m) => m
    None =>
      return Err(
        InvalidModelReference("SSTL18_RX", "Receiver model not found"),
      )
  }
  let dc_hi = match
    @ibis.solve_dc_operating_point(drv, High, Typ, 50.0, 0.0) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let berg_all = match
    @ibis.simulate_bergeron_all_corners(drv, rx, 65.0, 0.8e-9, 14, Rising) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let svg = match @ibis.render_si_svg(cmos, "CMOS33_IO", "CMOS33_IN") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let html = match
    @ibis.render_html_report(sstl, "SSTL18_FAST", "SSTL18_RX") {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  Ok({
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
  })
}

///|
fn main {
  match run_consumer() {
    Ok(out) => println(out.stringify())
    Err(e) => {
      let err_json : Json = {
        "ok": ToJson::to_json(false),
        "error": ToJson::to_json(e),
      }
      println(err_json.stringify())
    }
  }
}
