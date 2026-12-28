///|
fn linear_driver_ibis(r_on : Double, with_clamps : Bool) -> String {
  let inv_r = 1.0 / r_on
  let i_m33 = (-3.3 * inv_r).to_string()
  let i_p33 = (3.3 * inv_r).to_string()
  let i_p66 = (6.6 * inv_r).to_string()
  let pu_m33 = (3.3 * inv_r).to_string()
  let pu_p33 = (-3.3 * inv_r).to_string()
  let pu_p66 = (-6.6 * inv_r).to_string()
  let clamp_block = if with_clamps {
    let c =
      #|[GND Clamp]
      #|-3.3   -0.50   -0.40   -0.60
      #|-1.0   -0.06   -0.05   -0.08
      #|-0.6    0.0     0.0     0.0
      #|0.0     0.0     0.0     0.0
      #|3.3     0.0     0.0     0.0
      #|
      #|[POWER Clamp]
      #|-3.3    0.50    0.40    0.60
      #|-1.0    0.06    0.05    0.08
      #|-0.6    0.0     0.0     0.0
      #|0.0     0.0     0.0     0.0
      #|
    c
  } else {
    ""
  }
  "[IBIS Ver] 5.1\n[File Name] linear_test.ibs\n[File Rev] 1.0\n" +
  "[Component] U_LIN\n[Manufacturer] MoonBit Semi\n[Package]\n" +
  "R_pkg 0.1 0.05 0.2\nL_pkg 1n 0.5n 2n\nC_pkg 1p 0.5p 2p\n" +
  "[Pin]\n1 DRV LIN_DRV\n2 RX LIN_RX\n" +
  "[Model] LIN_DRV\nModel_type I/O\nVinl = 0.8V\nVinh = 2.0V\nC_comp 2p 1p 3p\n" +
  "[Voltage Range] 3.3 3.0 3.6\n" +
  "[Pulldown]\n" +
  "-3.3  " +
  i_m33 +
  "  " +
  i_m33 +
  "  " +
  i_m33 +
  "\n0.0  0.0  0.0  0.0\n" +
  "3.3  " +
  i_p33 +
  "  " +
  i_p33 +
  "  " +
  i_p33 +
  "\n6.6  " +
  i_p66 +
  "  " +
  i_p66 +
  "  " +
  i_p66 +
  "\n[Pullup]\n" +
  "-3.3  " +
  pu_m33 +
  "  " +
  pu_m33 +
  "  " +
  pu_m33 +
  "\n0.0  0.0  0.0  0.0\n" +
  "3.3  " +
  pu_p33 +
  "  " +
  pu_p33 +
  "  " +
  pu_p33 +
  "\n6.6  " +
  pu_p66 +
  "  " +
  pu_p66 +
  "  " +
  pu_p66 +
  "\n[Model] LIN_RX\nModel_type Input\nVinl = 0.8V\nVinh = 2.0V\nC_comp 2p 1p 3p\n" +
  "[Voltage Range] 3.3 3.0 3.6\n" +
  clamp_block +
  "[End]\n"
}

///|
test "exact VCC-relative Pullup/Pulldown DC load-line voltage divider" {
  let file = @ibis.parse_ibis(linear_driver_ibis(25.0, false)).unwrap()
  let drv = file.find_model("LIN_DRV").unwrap()

  // High state: R_on = 25 ohm to 3.3V driving R_load = 50 ohm to 0V => V_pin = 2.2V, I_pin = -44mA
  let pt_hi = @ibis.solve_dc_operating_point(drv, High, Typ, 50.0, 0.0).unwrap()
  assert_true((pt_hi.v_pin_v - 2.2).abs() < 1.0e-12)
  assert_true((pt_hi.i_pin_a - -0.044).abs() < 1.0e-12)
  assert_true(pt_hi.kcl_residual_a.abs() < 1.0e-13)

  // Low state: R_on = 25 ohm to 0V sinking R_load = 50 ohm from 3.3V => V_pin = 1.1V, I_pin = +44mA
  let pt_lo = @ibis.solve_dc_operating_point(drv, Low, Typ, 50.0, 3.3).unwrap()
  assert_true((pt_lo.v_pin_v - 1.1).abs() < 1.0e-12)
  assert_true((pt_lo.i_pin_a - 0.044).abs() < 1.0e-12)
  assert_true(pt_lo.kcl_residual_a.abs() < 1.0e-13)

  // Verify VCC-relative Pullup current sign at V_out = 0V (sourcing current => negative)
  // and at V_out = 6.6V (overshoot sinking into Vcc => positive)
  assert_true(
    (@ibis.eval_pullup_current(drv, 0.0, Typ) - -0.132).abs() < 1.0e-12,
  )
  assert_true((@ibis.eval_pullup_current(drv, 3.3, Typ) - 0.0).abs() < 1.0e-12)
  assert_true(
    (@ibis.eval_pullup_current(drv, 6.6, Typ) - 0.132).abs() < 1.0e-12,
  )
}

///|
test "Bergeron lattice matches exact analytic geometric reflection series" {
  // R_on = 25 ohm, Z0 = 50 ohm => Gamma_S = -1/3, open-circuit RX => Gamma_L = +1
  let file = @ibis.parse_ibis(linear_driver_ibis(25.0, false)).unwrap()
  let drv = file.find_model("LIN_DRV").unwrap()
  let rx = file.find_model("LIN_RX").unwrap()
  let cfg : @ibis.BergeronConfig = {
    z0_ohm: 50.0,
    td_s: 1.0e-9,
    bounces: 12,
    edge: Rising,
    corner: Typ,
    rx_r_term_ohm: None,
    rx_v_term_v: None,
    settle_band_v: 0.05,
  }
  let res = @ibis.simulate_bergeron(drv, rx, cfg).unwrap()
  assert_true(res.v_initial_v.abs() < 1.0e-12)
  assert_true((res.v_steady_final_v - 3.3).abs() < 1.0e-12)
  // Analytic bounce sequence:
  // step 0 (t=0):  V_s = 2.2
  // step 1 (t=Td): V_r = 4.4
  // step 2 (t=2Td): V_s = 11/3 = 3.6666666666666665
  // step 3 (t=3Td): V_r = 44/15 = 2.933333333333333
  // step 4 (t=4Td): V_s = 143/45 = 3.1777777777777776
  // step 5 (t=5Td): V_r = 154/45 = 3.422222222222222
  assert_true((res.bounces[0].v_driver_v - 2.2).abs() < 1.0e-12)
  assert_true((res.bounces[1].v_receiver_v - 4.4).abs() < 1.0e-12)
  assert_true((res.bounces[2].v_driver_v - 11.0 / 3.0).abs() < 1.0e-12)
  assert_true((res.bounces[3].v_receiver_v - 44.0 / 15.0).abs() < 1.0e-12)
  assert_true((res.bounces[4].v_driver_v - 143.0 / 45.0).abs() < 1.0e-12)
  assert_true((res.bounces[5].v_receiver_v - 154.0 / 45.0).abs() < 1.0e-12)
  assert_true((res.overshoot_v - 1.1).abs() < 1.0e-12)
  assert_false(res.ringback_violation)
  assert_true(res.final_residual_v < 0.01)
}

///|
test "matched impedance driver produces zero overshoot and receiver clamps clip overshoot/undershoot" {
  // 1. Source-matched driver (R_on = Z0 = 50 ohm): single bounce to exact Vcc with zero overshoot!
  let matched_file = @ibis.parse_ibis(linear_driver_ibis(50.0, false)).unwrap()
  let m_drv = matched_file.find_model("LIN_DRV").unwrap()
  let m_rx = matched_file.find_model("LIN_RX").unwrap()
  let m_res = @ibis.simulate_bergeron(
    m_drv,
    m_rx,
    @ibis.BergeronConfig::default(edge=Rising, corner=Typ),
  ).unwrap()
  assert_true((m_res.bounces[0].v_driver_v - 1.65).abs() < 1.0e-12)
  assert_true((m_res.bounces[1].v_receiver_v - 3.3).abs() < 1.0e-12)
  assert_true(m_res.overshoot_v < 1.0e-12)
  assert_true(m_res.final_residual_v < 1.0e-12)

  // 2. Overdriven 15-ohm driver into clamped receiver: POWER clamp limits overshoot below open-circuit peak!
  let clamped_file = @ibis.parse_ibis(linear_driver_ibis(15.0, true)).unwrap()
  let unclamped_file = @ibis.parse_ibis(linear_driver_ibis(15.0, false)).unwrap()
  let c_rise = @ibis.simulate_bergeron(
    clamped_file.find_model("LIN_DRV").unwrap(),
    clamped_file.find_model("LIN_RX").unwrap(),
    @ibis.BergeronConfig::default(edge=Rising, corner=Typ),
  ).unwrap()
  let u_rise = @ibis.simulate_bergeron(
    unclamped_file.find_model("LIN_DRV").unwrap(),
    unclamped_file.find_model("LIN_RX").unwrap(),
    @ibis.BergeronConfig::default(edge=Rising, corner=Typ),
  ).unwrap()
  assert_true(c_rise.v_rx_max_v < u_rise.v_rx_max_v - 0.3)
  assert_true(c_rise.max_rx_clamp_current_a > 0.01)

  // 3. Falling edge into clamped receiver: GND clamp clips negative undershoot!
  let c_fall = @ibis.simulate_bergeron(
    clamped_file.find_model("LIN_DRV").unwrap(),
    clamped_file.find_model("LIN_RX").unwrap(),
    @ibis.BergeronConfig::default(edge=Falling, corner=Typ),
  ).unwrap()
  let u_fall = @ibis.simulate_bergeron(
    unclamped_file.find_model("LIN_DRV").unwrap(),
    unclamped_file.find_model("LIN_RX").unwrap(),
    @ibis.BergeronConfig::default(edge=Falling, corner=Typ),
  ).unwrap()
  assert_true(c_fall.v_rx_min_v > u_fall.v_rx_min_v + 0.3)
  assert_true(c_fall.max_rx_clamp_current_a > 0.01)
}
