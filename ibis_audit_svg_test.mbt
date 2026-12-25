///|
test "clean built-in fixtures pass IBISCHK-style audit with zero errors and <0.1% V-t DC residual" {
  for name in ["cmos33_io", "cmos33_io_si_twin", "sstl18_fast", "i2c_opendrain"] {
    let file = @ibis.load_builtin_fixture(name).unwrap()
    let cert = @ibis.audit_ibis(file)
    assert_true(cert.certified)
    assert_eq(cert.error_count, 0)
    assert_eq(cert.warning_count, 0)
    assert_true(cert.iv_curves_checked > 0)
    assert_true(cert.vt_endpoints_checked > 0)
    assert_true(cert.max_vt_endpoint_err_pct < 0.1)
    assert_true(cert.max_vt_endpoint_err_v < 1.0e-4)
  }
}

///|
test "SI unit scaling invariance: cmos33_io vs cmos33_io_si_twin yields 0.0 drift" {
  let base = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let twin = @ibis.load_builtin_fixture("cmos33_io_si_twin").unwrap()
  assert_eq(base.header.comment_char, '|')
  assert_eq(twin.header.comment_char, '!')

  let report = @ibis.diff_ibis(base, twin, v_tol_v=1.0e-12, i_tol_a=1.0e-12).unwrap()
  assert_true(report.passed)
  assert_eq(report.max_iv_delta_a, 0.0)
  assert_eq(report.max_dc_point_delta_v, 0.0)
  assert_eq(report.max_vt_delta_v, 0.0)
  assert_eq(report.max_bergeron_delta_v, 0.0)
}

///|
test "defective fixtures fail closed in IBISCHK-style audit and diff regression gate" {
  // 1. V-t vs I-V DC endpoint mismatch (+350 mV -> ~16% mismatch)
  let vt_bad = @ibis.load_builtin_fixture("defect_vt_mismatch").unwrap()
  let cert_vt = @ibis.audit_ibis(vt_bad)
  assert_false(cert_vt.certified)
  assert_true(cert_vt.error_count >= 3)
  assert_true(cert_vt.max_vt_endpoint_err_pct > 10.0)
  let mut saw_vt_code = false
  for fd in cert_vt.findings {
    if fd.code == "VT_ENDPOINT_MISMATCH" {
      saw_vt_code = true
    }
  }
  assert_true(saw_vt_code)

  // 2. Combined I-V negative-resistance glitch + insufficient sweep coverage
  let nm_bad = @ibis.load_builtin_fixture("defect_nonmonotonic").unwrap()
  let cert_nm = @ibis.audit_ibis(nm_bad)
  assert_false(cert_nm.certified)
  let mut saw_mono = false
  let mut saw_cov = false
  for fd in cert_nm.findings {
    if fd.code == "IV_COMBINED_NONMONOTONIC" {
      saw_mono = true
    }
    if fd.code == "IV_SWEEP_COVERAGE" {
      saw_cov = true
    }
  }
  assert_true(saw_mono)
  assert_true(saw_cov)

  // 3. Audit catches dangling pin model reference when parsed with check_pin_refs=false
  let raw_bad_pin = @ibis.builtin_fixture_text("cmos33_io")
    .unwrap()
    .replace_all(old="DQ0  CMOS33_IO", new="DQ0  MISSING_BUF")
  let parsed_unchecked = @ibis.parse_ibis(raw_bad_pin, check_pin_refs=false).unwrap()
  let cert_ref = @ibis.audit_ibis(parsed_unchecked)
  assert_false(cert_ref.certified)
  let mut saw_pin_ref = false
  for fd in cert_ref.findings {
    if fd.code == "PIN_MODEL_REF" {
      saw_pin_ref = true
    }
  }
  assert_true(saw_pin_ref)

  // 4. Snapshot diff catches regression between clean baseline and V-t defective candidate
  let clean = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let diff_res = @ibis.diff_ibis(clean, vt_bad, v_tol_v=0.01, i_tol_a=0.001).unwrap()
  assert_false(diff_res.passed)
  assert_true(diff_res.max_vt_delta_v > 0.30)
}

///|
test "fast 1.8V SSTL driver exhibits overshoot and clamp conduction on 65-ohm trace" {
  let file = @ibis.load_builtin_fixture("sstl18_fast").unwrap()
  let drv = file.find_model("SSTL18_FAST").unwrap()
  let rx = file.find_model("SSTL18_RX").unwrap()
  let all_c = @ibis.simulate_bergeron_all_corners(
    drv,
    rx,
    65.0,
    0.8e-9,
    14,
    Rising,
  ).unwrap()
  assert_eq(all_c.length(), 3)
  let fast = all_c[2] // Max corner
  assert_true(fast.overshoot_v > 0.55)
  assert_true(fast.max_rx_clamp_current_a > 0.01)
  // Adding 65-ohm parallel termination to Vtt=0.9V eliminates overshoot completely!
  let termed = @ibis.simulate_bergeron(drv, rx, {
    z0_ohm: 65.0,
    td_s: 0.8e-9,
    bounces: 14,
    edge: Rising,
    corner: Max,
    rx_r_term_ohm: Some(65.0),
    rx_v_term_v: Some(0.9),
    settle_band_v: 0.05,
  }).unwrap()
  assert_true(termed.overshoot_v < 1.0e-9)
}

///|
test "pure MoonBit SVG dashboard and standalone offline HTML report generation" {
  let file = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let svg = @ibis.render_si_svg(
    file,
    "CMOS33_IO",
    "CMOS33_IN",
    title="CMOS 3.3V <SI & Audit>",
  ).unwrap()
  assert_true(svg.has_prefix("<svg "))
  assert_true(svg.contains("</svg>"))
  assert_true(svg.contains("IBISCHK PASS"))
  // Verify XML special characters were escaped cleanly
  assert_true(svg.contains("&lt;SI &amp; Audit&gt;"))

  let html = @ibis.render_html_report(file, "CMOS33_IO", "CMOS33_IN").unwrap()
  assert_true(html.has_prefix("<!DOCTYPE html>"))
  assert_true(html.contains("</html>"))
  assert_true(html.contains("CERTIFIED PASS"))
  assert_true(html.contains("<svg "))
  assert_true(html.contains("CMOS33_IO"))
}
