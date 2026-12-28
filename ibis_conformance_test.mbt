///|
test "all 8 ANSI/EIA-656 Model_type variants and NA corner fallback semantics" {
  let ibis_src =
    #|[IBIS Ver]  3.2
    #|[File Name] all_types.ibs
    #|[File Rev]  1.0
    #|[Component] U_TYPES
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg  0.1  NA   0.2
    #|L_pkg  1.0n NA   NA
    #|C_pkg  1.0p 0.5p NA
    #|[Pin]
    #|1  P1  M_IN
    #|2  P2  M_OUT
    #|3  P3  M_IO
    #|4  P4  M_3S
    #|5  P5  M_OD
    #|6  P6  M_OSINK
    #|7  P7  M_OSRC
    #|8  P8  M_TERM
    #|[Model] M_IN
    #|Model_type Input
    #|C_comp 1p NA NA
    #|[Voltage Range] 3.3 NA NA
    #|[GND Clamp]
    #|-3.3 -0.2 NA NA
    #|0.0 0.0 NA NA
    #|3.3 0.0 NA NA
    #|[Model] M_OUT
    #|Model_type Output
    #|Polarity Inverting
    #|C_comp 2p 1.5p 2.5p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[Pulldown]
    #|-3.3 -0.1 NA NA
    #|0.0 0.0 NA NA
    #|6.6 0.2 NA NA
    #|[Pullup]
    #|-3.3 0.1 NA NA
    #|0.0 0.0 NA NA
    #|6.6 -0.2 NA NA
    #|[Model] M_IO
    #|Model_type I/O
    #|Enable Active-Low
    #|C_comp 2p NA NA
    #|[Voltage Range] 3.3 NA NA
    #|[Pulldown]
    #|-3.3 -0.1 NA NA
    #|0.0 0.0 NA NA
    #|6.6 0.2 NA NA
    #|[Pullup]
    #|-3.3 0.1 NA NA
    #|0.0 0.0 NA NA
    #|6.6 -0.2 NA NA
    #|[Model] M_3S
    #|Model_type 3-state
    #|Enable Active-High
    #|C_comp 2p NA NA
    #|[Voltage Range] 3.3 NA NA
    #|[Pulldown]
    #|-3.3 -0.1 NA NA
    #|0.0 0.0 NA NA
    #|6.6 0.2 NA NA
    #|[Pullup]
    #|-3.3 0.1 NA NA
    #|0.0 0.0 NA NA
    #|6.6 -0.2 NA NA
    #|[Model] M_OD
    #|Model_type Open_drain
    #|C_comp 2p NA NA
    #|[Voltage Range] 3.3 NA NA
    #|[Pulldown]
    #|-3.3 -0.1 NA NA
    #|0.0 0.0 NA NA
    #|6.6 0.2 NA NA
    #|[Model] M_OSINK
    #|Model_type Open_sink
    #|C_comp 2p NA NA
    #|[Voltage Range] 3.3 NA NA
    #|[Pulldown]
    #|-3.3 -0.1 NA NA
    #|0.0 0.0 NA NA
    #|6.6 0.2 NA NA
    #|[Model] M_OSRC
    #|Model_type Open_source
    #|C_comp 2p NA NA
    #|[Voltage Range] 3.3 NA NA
    #|[Pullup]
    #|-3.3 0.1 NA NA
    #|0.0 0.0 NA NA
    #|6.6 -0.2 NA NA
    #|[Model] M_TERM
    #|Model_type Terminator
    #|C_comp 1p NA NA
    #|[Voltage Range] 3.3 NA NA
    #|[GND Clamp]
    #|-3.3 -0.1 NA NA
    #|0.0 0.0 NA NA
    #|3.3 0.1 NA NA
    #|[End]
    #|
  let file = @ibis.parse_ibis(ibis_src).unwrap()
  assert_eq(file.models.length(), 8)
  assert_eq(file.find_model("M_IN").unwrap().model_type, Input)
  assert_eq(file.find_model("M_OUT").unwrap().model_type, Output)
  assert_eq(file.find_model("M_IO").unwrap().model_type, IO)
  assert_eq(file.find_model("M_3S").unwrap().model_type, ThreeState)
  assert_eq(file.find_model("M_OD").unwrap().model_type, OpenDrain)
  assert_eq(file.find_model("M_OSINK").unwrap().model_type, OpenSink)
  assert_eq(file.find_model("M_OSRC").unwrap().model_type, OpenSource)
  assert_eq(file.find_model("M_TERM").unwrap().model_type, Terminator)

  // Verify NA Min/Max corner falls back to Typ identically
  let m_od = file.find_model("M_OD").unwrap()
  let pt_typ = @ibis.solve_dc_operating_point(m_od, Low, Typ, 100.0, 3.3).unwrap()
  let pt_min = @ibis.solve_dc_operating_point(m_od, Low, Min, 100.0, 3.3).unwrap()
  let pt_max = @ibis.solve_dc_operating_point(m_od, Low, Max, 100.0, 3.3).unwrap()
  assert_eq(pt_typ.v_pin_v, pt_min.v_pin_v)
  assert_eq(pt_typ.v_pin_v, pt_max.v_pin_v)

  // Open_drain driving High has no pullup -> pulls cleanly to external V_term = 3.3V
  let od_hi = @ibis.solve_dc_operating_point(m_od, High, Typ, 1000.0, 3.3).unwrap()
  assert_true((od_hi.v_pin_v - 3.3).abs() < 1.0e-12)

  // Round-trip preserves NA entries cleanly
  assert_eq(@ibis.parse_ibis(@ibis.format_ibis(file)).unwrap(), file)
}

///|
test "split-rail [Pullup/Pulldown/Clamp Reference] non-zero voltage coordinate transforms" {
  let ibis_src =
    #|[IBIS Ver] 5.1
    #|[File Name] split_rail.ibs
    #|[File Rev] 1.0
    #|[Component] U_SPLIT
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.1 0.1
    #|L_pkg 1n 1n 1n
    #|C_pkg 1p 1p 1p
    #|[Pin]
    #|1 IO1 SPLIT_DRV
    #|[Model] SPLIT_DRV
    #|Model_type Output
    #|C_comp 2p 2p 2p
    #|[Voltage Range]          2.5  2.3  2.7
    #|[Pullup Reference]       2.5  2.3  2.7
    #|[Pulldown Reference]     0.2  0.2  0.2
    #|[POWER Clamp Reference]  3.3  3.0  3.6
    #|[GND Clamp Reference]   -0.1 -0.1 -0.1
    #|[Pulldown]
    #|-2.5  -0.1  -0.1  -0.1
    #|0.0    0.0   0.0   0.0
    #|5.0    0.2   0.2   0.2
    #|[Pullup]
    #|-2.5   0.1   0.1   0.1
    #|0.0    0.0   0.0   0.0
    #|5.0   -0.2  -0.2  -0.2
    #|[GND Clamp]
    #|-3.3  -0.2  -0.2  -0.2
    #|-0.6   0.0   0.0   0.0
    #|0.0    0.0   0.0   0.0
    #|3.3    0.0   0.0   0.0
    #|[POWER Clamp]
    #|-3.3   0.2   0.2   0.2
    #|-0.6   0.0   0.0   0.0
    #|0.0    0.0   0.0   0.0
    #|[End]
    #|
  let file = @ibis.parse_ibis(ibis_src).unwrap()
  let m = file.find_model("SPLIT_DRV").unwrap()
  // Pulldown ref = 0.2V, R_pd = 25 ohm => zero current at V_out = 0.2V!
  assert_true(@ibis.eval_pulldown_current(m, 0.2, Typ).abs() < 1.0e-12)
  // Pullup ref = 2.5V, R_pu = 25 ohm => zero current at V_out = 2.5V!
  assert_true(@ibis.eval_pullup_current(m, 2.5, Typ).abs() < 1.0e-12)
  // POWER Clamp ref = 3.3V => diode starts conducting above 3.3 + 0.6 = 3.9V, still 0 at 3.8V!
  assert_true(@ibis.eval_power_clamp_current(m, 3.8, Typ).abs() < 1.0e-12)
  assert_true(@ibis.eval_power_clamp_current(m, 4.5, Typ) > 0.04)
  // GND Clamp ref = -0.1V => diode starts conducting below -0.1 - 0.6 = -0.7V, still 0 at -0.65V!
  assert_true(@ibis.eval_gnd_clamp_current(m, -0.65, Typ).abs() < 1.0e-12)
  assert_true(@ibis.eval_gnd_clamp_current(m, -1.5, Typ) < -0.05)
}

///|
test "audit detects clamp sign inversion, zero-crossing offset, ramp discrepancy, and vacuous empty file" {
  // 1. Vacuous empty IbisFile must NEVER certify as passed
  let empty : @ibis.IbisFile = {
    header: {
      ibis_ver: "5.1",
      comment_char: '|',
      file_name: "empty.ibs",
      file_rev: "1.0",
      date: None,
      source: None,
      notes: [],
      disclaimer: [],
      copyright: None,
    },
    components: [],
    model_selectors: [],
    models: [],
  }
  let empty_cert = @ibis.audit_ibis(empty)
  assert_false(empty_cert.certified)
  assert_true(empty_cert.error_count >= 3)

  // 2. Inverted POWER Clamp sign + non-zero GND Clamp at 0V must fail closed
  let bad_clamp =
    #|[IBIS Ver] 5.1
    #|[File Name] bad_clamp.ibs
    #|[File Rev] 1.0
    #|[Component] U1
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.1 0.1
    #|L_pkg 1n 1n 1n
    #|C_pkg 1p 1p 1p
    #|[Pin]
    #|1 A BAD_IN
    #|[Model] BAD_IN
    #|Model_type Input
    #|Vinl = 2.0V
    #|Vinh = 0.8V
    #|C_comp 2p 2p 2p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[GND Clamp]
    #|-3.3  -0.2  -0.2  -0.2
    #|0.0    0.05  0.05  0.05
    #|3.3    0.05  0.05  0.05
    #|[POWER Clamp]
    #|-3.3  -0.2  -0.2  -0.2
    #|0.0    0.0   0.0   0.0
    #|[End]
    #|
  let bc = @ibis.parse_ibis(bad_clamp).unwrap()
  let bc_cert = @ibis.audit_ibis(bc)
  assert_false(bc_cert.certified)
  let mut saw_zero = false
  let mut saw_passivity = false
  let mut saw_vin = false
  for fd in bc_cert.findings {
    if fd.code == "CLAMP_ZERO_CROSSING" {
      saw_zero = true
    }
    if fd.code == "CLAMP_PASSIVITY" {
      saw_passivity = true
    }
    if fd.code == "VINL_VINH_ORDER" {
      saw_vin = true
    }
  }
  assert_true(saw_zero)
  assert_true(saw_passivity)
  assert_true(saw_vin)
}

///|
test "Bergeron ringback violation detection and invalid parameter guards" {
  // Very low-impedance 8-ohm driver into 100-ohm unterminated trace with Vinh=2.5V triggers ringback below Vinh!
  let src =
    #|[IBIS Ver] 5.1
    #|[File Name] ringback.ibs
    #|[File Rev] 1.0
    #|[Component] U_RB
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.1 0.1
    #|L_pkg 1n 1n 1n
    #|C_pkg 1p 1p 1p
    #|[Pin]
    #|1 D RB_DRV
    #|2 R RB_RX
    #|[Model] RB_DRV
    #|Model_type Output
    #|C_comp 1p 1p 1p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[Pulldown]
    #|-3.3 -0.4125 -0.4125 -0.4125
    #|0.0   0.0     0.0     0.0
    #|6.6   0.825   0.825   0.825
    #|[Pullup]
    #|-3.3  0.4125  0.4125  0.4125
    #|0.0   0.0     0.0     0.0
    #|6.6  -0.825  -0.825  -0.825
    #|[Model] RB_RX
    #|Model_type Input
    #|Vinl = 0.8V
    #|Vinh = 2.5V
    #|C_comp 1p 1p 1p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[End]
    #|
  let file = @ibis.parse_ibis(src).unwrap()
  let drv = file.find_model("RB_DRV").unwrap()
  let rx = file.find_model("RB_RX").unwrap()
  let res = @ibis.simulate_bergeron(drv, rx, {
    z0_ohm: 100.0,
    td_s: 1.0e-9,
    bounces: 12,
    edge: Rising,
    corner: Typ,
    rx_r_term_ohm: None,
    rx_v_term_v: None,
    settle_band_v: 0.05,
  }).unwrap()
  // Gamma_S = (8 - 100)/(8 + 100) = -0.852 => V_r(Td) = 6.11V, V_r(3Td) = 0.90V < Vinh(2.5V)!
  assert_true(res.ringback_violation)
  assert_true(res.ringback_margin_v.unwrap() < 0.0)

  // Invalid parameter rejections
  assert_true(
    @ibis.solve_dc_operating_point(drv, High, Typ, 0.0, 0.0) is Err(_),
  )
  assert_true(
    @ibis.simulate_bergeron(drv, rx, {
      z0_ohm: -50.0,
      td_s: 1.0e-9,
      bounces: 10,
      edge: Rising,
      corner: Typ,
      rx_r_term_ohm: None,
      rx_v_term_v: None,
      settle_band_v: 0.05,
    })
    is Err(_),
  )
  assert_true(@ibis.render_si_svg(file, "MISSING", "RB_RX") is Err(_))
  assert_true(@ibis.render_html_report(file, "RB_DRV", "MISSING") is Err(_))
}
