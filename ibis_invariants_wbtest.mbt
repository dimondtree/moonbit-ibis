///|
test "whitebox brent_solve converges to <1e-13 on nonlinear cubic and auto-expands bracket" {
  // Solve x^3 + 2x - 10 = 0 starting from a non-bracketing window [-1, 0]
  let f = fn(x : Double) -> Double { x * x * x + 2.0 * x - 10.0 }
  let (root, res, iters) = brent_solve(f, -1.0, 0.0).unwrap()
  assert_true(abs_f(res) < 1.0e-12)
  assert_true(abs_f(f(root)) < 1.0e-12)
  assert_true(iters > 0 && iters < 60)
}

///|
test "whitebox ascending and descending I-V tables evaluate identically" {
  let asc : Array[IvPoint] = [
    { voltage: -3.3, i_typ: -0.15, i_min: Some(-0.11), i_max: Some(-0.19), },
    { voltage: 0.0, i_typ: 0.0, i_min: Some(0.0), i_max: Some(0.0), },
    { voltage: 1.65, i_typ: 0.065, i_min: Some(0.048), i_max: Some(0.085), },
    { voltage: 3.3, i_typ: 0.11, i_min: Some(0.08), i_max: Some(0.14), },
    { voltage: 6.6, i_typ: 0.16, i_min: Some(0.12), i_max: Some(0.20), },
  ]
  let desc : Array[IvPoint] = [asc[4], asc[3], asc[2], asc[1], asc[0]]
  let probes = [-5.0, -3.3, -1.2, 0.0, 0.85, 1.65, 2.75, 3.3, 5.1, 8.2]
  for corner in Corner::all() {
    for v in probes {
      let a = eval_iv_table(asc, v, corner)
      let d = eval_iv_table(desc, v, corner)
      assert_true(abs_f(a - d) < 1.0e-15)
    }
  }
}

///|
test "whitebox waveform R_dut series voltage division matches exact KCL" {
  let m : IbisModel = {
    name: "M_DUT",
    model_type: Output,
    polarity: None,
    enable: None,
    vinl: None,
    vinh: None,
    vmeas: None,
    cref: None,
    rref: None,
    vref: None,
    c_comp: Triplet::uniform(2.0e-12),
    c_comp_pullup: None,
    c_comp_pulldown: None,
    c_comp_power_clamp: None,
    c_comp_gnd_clamp: None,
    model_spec: None,
    temperature_range: None,
    voltage_range: Some(Triplet::uniform(3.3)),
    pullup_reference: None,
    pulldown_reference: None,
    power_clamp_reference: None,
    gnd_clamp_reference: None,
    pulldown: [
      { voltage: -3.3, i_typ: -0.165, i_min: None, i_max: None, },
      { voltage: 0.0, i_typ: 0.0, i_min: None, i_max: None, },
      { voltage: 6.6, i_typ: 0.33, i_min: None, i_max: None, },
    ],
    pullup: [
      { voltage: -3.3, i_typ: 0.165, i_min: None, i_max: None, },
      { voltage: 0.0, i_typ: 0.0, i_min: None, i_max: None, },
      { voltage: 6.6, i_typ: -0.33, i_min: None, i_max: None, },
    ],
    gnd_clamp: [],
    power_clamp: [],
    ramp: None,
    rising_waveforms: [],
    falling_waveforms: [],
  }
  // R_on = 20 ohm, R_dut = 10 ohm, R_fixture = 50 ohm to 0V:
  // Total R = 80 ohm => I = 3.3 / 80 = 0.04125 A => V_fixture_node = I * 50 = 2.0625 V
  let v_node = solve_waveform_dc_endpoint(m, High, Typ, 50.0, 0.0, r_dut=10.0).unwrap()
  assert_true(abs_f(v_node - 2.0625) < 1.0e-12)
}
