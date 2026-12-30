# MoonBit IBIS Executable Public API Guide (`README.mbt.md`)

- **Mooncakes Package**: [`dimondtree/ibis@0.2.2`](https://mooncakes.io/docs/dimondtree/ibis) (`Apache-2.0`, `moonc >= 1.0.0-rc3`)
- **Install**: `moon add dimondtree/ibis@0.2.2`

All code blocks below are executable MoonBit documentation tests (`mbt check`) compiled and verified automatically by `moon test` across JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`) in both debug and `--release` modes.

## 1. ANSI/EIA-656 Parse, Lossless Round-Trip & 0-ULP SI Scaling Invariance

```mbt check
///|
test "readme ibis parse, lossless format round-trip, and SI unit invariance" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let twin = @ibis.load_builtin_fixture("cmos33_io_si_twin").unwrap()

  assert_eq(cmos.header.ibis_ver, "5.1")
  assert_eq(cmos.header.comment_char, '|')
  assert_eq(twin.header.comment_char, '!')

  // Canonical format_ibis round-trips losslessly
  let reparsed = @ibis.parse_ibis(@ibis.format_ibis(cmos)).unwrap()
  assert_eq(reparsed, cmos)

  // Identical model written in mV/mA/ps/kohm/fF/pH + !_char has exact 0.0 drift
  let diff = @ibis.diff_ibis(cmos, twin, v_tol_v=1.0e-12, i_tol_a=1.0e-12).unwrap()
  assert_true(diff.passed)
  assert_eq(diff.max_iv_delta_a, 0.0)
  assert_eq(diff.max_dc_point_delta_v, 0.0)
  assert_eq(diff.max_vt_delta_v, 0.0)
  assert_eq(diff.max_bergeron_delta_v, 0.0)
}
```

## 2. IBISCHK-Style Physical Compliance Audit (`IbisAuditCertificate`)

```mbt check
///|
test "readme ibischk compliance audit passes clean models and fails defective ones" {
  let clean = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let cert_ok = @ibis.audit_ibis(clean)
  assert_true(cert_ok.certified)
  assert_eq(cert_ok.error_count, 0)
  assert_true(cert_ok.max_vt_endpoint_err_pct < 0.01)

  let vt_bad = @ibis.load_builtin_fixture("defect_vt_mismatch").unwrap()
  let cert_vt = @ibis.audit_ibis(vt_bad)
  assert_false(cert_vt.certified)
  assert_true(cert_vt.error_count >= 3)
  assert_true(cert_vt.max_vt_endpoint_err_pct > 10.0)

  let nm_bad = @ibis.load_builtin_fixture("defect_nonmonotonic").unwrap()
  let cert_nm = @ibis.audit_ibis(nm_bad)
  assert_false(cert_nm.certified)
  assert_true(cert_nm.error_count >= 4)
}
```

## 3. Exact Brent DC Load-Line & 3-Corner Bergeron Reflection Simulation

```mbt check
///|
test "readme dc load-line solver and 3-corner bergeron transmission-line simulator" {
  let sstl = @ibis.load_builtin_fixture("sstl18_fast").unwrap()
  let drv = sstl.find_model("SSTL18_FAST").unwrap()
  let rx = sstl.find_model("SSTL18_RX").unwrap()

  // Solve nonlinear High-state DC operating point into 50-ohm load to GND
  let q_hi = @ibis.solve_dc_operating_point(drv, High, Typ, 50.0, 0.0).unwrap()
  assert_true(q_hi.kcl_residual_a.abs() < 1.0e-13)
  assert_true(q_hi.v_pin_v > 1.3 && q_hi.v_pin_v < 1.5)

  // Unterminated 65-ohm PCB trace triggers strong Max-corner overshoot and ESD clamp current
  let all_c = @ibis.simulate_bergeron_all_corners(
    drv,
    rx,
    65.0,
    0.8e-9,
    14,
    Rising,
  ).unwrap()
  assert_eq(all_c.length(), 3)
  assert_true(all_c[2].overshoot_v > 0.55)
  assert_true(all_c[2].max_rx_clamp_current_a > 0.01)

  // Adding matched 65-ohm parallel termination to Vtt = 0.9V eliminates overshoot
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
```

## 4. Zero-Dependency SVG Dashboard & Offline HTML Audit Report

```mbt check
///|
test "readme pure moonbit svg dashboard and standalone offline html report" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let svg = @ibis.render_si_svg(cmos, "CMOS33_IO", "CMOS33_IN").unwrap()
  assert_true(svg.has_prefix("<svg "))
  assert_true(svg.contains("IBISCHK PASS"))
  assert_true(svg.contains("</svg>"))

  let html = @ibis.render_html_report(cmos, "CMOS33_IO", "CMOS33_IN").unwrap()
  assert_true(html.has_prefix("<!DOCTYPE html>"))
  assert_true(html.contains("CERTIFIED PASS"))
  assert_true(html.contains("</html>"))
}
```

## 5. Programmable `[Model Selector]`, `[Model Spec]` Limits & Fail-Closed Open-Drain Guard

```mbt check
///|
test "readme model selector, model spec overshoot limits, and open-drain termination guard" {
  let ddr = @ibis.load_builtin_fixture("ddr3_selector").unwrap()
  let sel = ddr.find_model_selector("DDR3_DQ_SEL").unwrap()
  assert_eq(sel.entries.length(), 2)
  assert_true(@ibis.audit_ibis(ddr).certified)

  // Open-drain driver without external pull-up fails closed instead of returning a floating node
  let smbus = ddr.find_model("SMBUS_IO").unwrap()
  assert_true(
    @ibis.simulate_bergeron(smbus, smbus, @ibis.BergeronConfig::default())
    is Err(InvalidParameter(_)),
  )
}
```
