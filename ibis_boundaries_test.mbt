///|
fn encode_utf16_bytes(s : String, little_endian : Bool) -> Bytes {
  let out : Array[Byte] = if little_endian {
    [b'\xFF', b'\xFE']
  } else {
    [b'\xFE', b'\xFF']
  }
  for c in s.to_array() {
    let code = c.to_int()
    if little_endian {
      out.push((code & 0xFF).to_byte())
      out.push(((code >> 8) & 0xFF).to_byte())
    } else {
      out.push(((code >> 8) & 0xFF).to_byte())
      out.push((code & 0xFF).to_byte())
    }
  }
  Bytes::from_array(out)
}

///|
test "UTF-16 LE/BE BOM + CRLF/CR robustness and strict malformed encoding rejections" {
  let base_txt = @ibis.builtin_fixture_text("i2c_opendrain").unwrap()
  let expected = @ibis.parse_ibis(base_txt).unwrap()

  // UTF-16 LE BOM + CRLF
  let crlf_txt = base_txt.replace_all(old="\n", new="\r\n")
  let parsed_le = @ibis.parse_ibis_bytes(encode_utf16_bytes(crlf_txt, true)).unwrap()
  assert_eq(parsed_le, expected)

  // UTF-16 BE BOM + CRLF
  let parsed_be = @ibis.parse_ibis_bytes(encode_utf16_bytes(crlf_txt, false)).unwrap()
  assert_eq(parsed_be, expected)

  // UTF-8 BOM + CR-only line endings
  let cr_only = "\u{FEFF}" + base_txt.replace_all(old="\n", new="\r")
  let parsed_cr = @ibis.parse_ibis(cr_only).unwrap()
  assert_eq(parsed_cr, expected)

  // Strict rejections: empty bytes, odd-length UTF-16, unpaired high/low surrogates, overlong UTF-8
  assert_true(
    @ibis.parse_ibis_bytes(Bytes::from_array([])) is Err(InvalidEncoding(0, _)),
  )
  assert_true(
    @ibis.parse_ibis_bytes(Bytes::from_array([b'\xFF', b'\xFE', b'\x41']))
    is Err(InvalidEncoding(_, _)),
  )
  // Unpaired UTF-16 LE high surrogate (0xD800 followed by 'A' 0x0041)
  assert_true(
    @ibis.parse_ibis_bytes(
      Bytes::from_array([b'\xFF', b'\xFE', b'\x00', b'\xD8', b'\x41', b'\x00']),
    )
    is Err(InvalidEncoding(_, _)),
  )
  // Unpaired UTF-16 BE low surrogate (0xDC00)
  assert_true(
    @ibis.parse_ibis_bytes(
      Bytes::from_array([b'\xFE', b'\xFF', b'\xDC', b'\x00']),
    )
    is Err(InvalidEncoding(_, _)),
  )
  // Overlong 3-byte UTF-8 encoding of '/' (E0 80 AF)
  assert_true(
    @ibis.parse_ibis_bytes(Bytes::from_array([b'\xE0', b'\x80', b'\xAF']))
    is Err(InvalidEncoding(_, _)),
  )
}

///|
test "extreme SI scale suffixes (f..T) 0-ULP exponent folding and invalid unit rejections" {
  // Exact 0-ULP equivalence across all 9 ANSI/EIA-656 prefixes + scientific exponents
  assert_eq(
    @ibis.parse_ibis_number("1500fF", Capacitance, 1),
    @ibis.parse_ibis_number("1.5pF", Capacitance, 1),
  )
  assert_eq(
    @ibis.parse_ibis_number("2500pS", Time, 1),
    @ibis.parse_ibis_number("2.5ns", Time, 1),
  )
  assert_eq(
    @ibis.parse_ibis_number("4500uA", Current, 1),
    @ibis.parse_ibis_number("4.5mA", Current, 1),
  )
  assert_eq(
    @ibis.parse_ibis_number("1.25e3mV", Voltage, 1),
    @ibis.parse_ibis_number("1.25V", Voltage, 1),
  )
  assert_eq(
    @ibis.parse_ibis_number("2.5e-3kohm", Resistance, 1),
    @ibis.parse_ibis_number("2.5ohm", Resistance, 1),
  )
  assert_eq(
    @ibis.parse_ibis_number("1000kohm", Resistance, 1),
    @ibis.parse_ibis_number("1Mohm", Resistance, 1),
  )
  assert_eq(
    @ibis.parse_ibis_number("1000M", Dimensionless, 1),
    @ibis.parse_ibis_number("1G", Dimensionless, 1),
  )
  assert_eq(
    @ibis.parse_ibis_number("1000G", Dimensionless, 1),
    @ibis.parse_ibis_number("1T", Dimensionless, 1),
  )
  assert_eq(@ibis.ibis_scale_factor('f'), Some(1.0e-15))
  assert_eq(@ibis.ibis_scale_factor('T'), Some(1.0e12))
  assert_eq(@ibis.ibis_scale_factor('K'), None)

  // Dimension mismatches and overflow rejection
  assert_true(
    @ibis.parse_ibis_number("5pF", Inductance, 2) is Err(InvalidNumber(2, _, _)),
  )
  assert_true(
    @ibis.parse_ibis_number("5nH", Capacitance, 3)
    is Err(InvalidNumber(3, _, _)),
  )
  assert_true(
    @ibis.parse_ibis_number("1e400", Voltage, 4) is Err(InvalidNumber(4, _, _)),
  )
  assert_true(
    @ibis.parse_ibis_number("1e999999", Voltage, 5)
    is Err(InvalidNumber(5, _, _)),
  )
}

///|
test "[Diff Pin] 4-col and 6-col skew metadata, round-trip, and broken pin rejection" {
  let src =
    #|[IBIS Ver] 5.1
    #|[File Name] diff_skew.ibs
    #|[File Rev] 1.0
    #|[Component] U_LVDS
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.08 0.15
    #|L_pkg 1.5n 1.0n 2.0n
    #|C_pkg 0.6p 0.4p 0.9p
    #|[Pin]
    #|1  TX0_P  M_IO
    #|2  TX0_N  M_IO
    #|3  RX0_P  M_IN
    #|4  RX0_N  M_IN
    #|[Diff Pin] inv_pin vdiff tdelay_typ tdelay_min tdelay_max
    #|1  2  150mV  12ps  8ps   22ps
    #|3  4  100mV  5ps
    #|[Model] M_IO
    #|Model_type 3-state
    #|Enable Active-High
    #|C_comp 2p 1.5p 2.5p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[Pulldown]
    #|-3.3 -0.1 -0.08 -0.12
    #|0.0   0.0  0.0   0.0
    #|6.6   0.2  0.16  0.24
    #|[Pullup]
    #|-3.3  0.1  0.08  0.12
    #|0.0   0.0  0.0   0.0
    #|6.6  -0.2 -0.16 -0.24
    #|[Model] M_IN
    #|Model_type Input
    #|C_comp 1.5p 1p 2p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[GND Clamp]
    #|-3.3 -0.2 -0.15 -0.25
    #|0.0   0.0  0.0   0.0
    #|3.3   0.0  0.0   0.0
    #|[End]
    #|
  let file = @ibis.parse_ibis(src).unwrap()
  let dps = file.components[0].diff_pins
  assert_eq(dps.length(), 2)
  assert_eq(dps[0].pin_name, "1")
  assert_eq(dps[0].inv_pin, "2")
  assert_eq(dps[0].vdiff, 0.15)
  assert_eq(dps[0].tdelay_typ, 12.0e-12)
  assert_eq(dps[0].tdelay_min, Some(8.0e-12))
  assert_eq(dps[0].tdelay_max, Some(22.0e-12))
  assert_eq(dps[1].tdelay_min, None)
  assert_eq(dps[1].tdelay_max, None)
  assert_eq(@ibis.parse_ibis(@ibis.format_ibis(file)).unwrap(), file)

  // Dangling inv_pin in [Diff Pin] fails closed in parse_ibis and flags DIFF_PIN_REF in audit_ibis
  let bad_dp = src.replace_all(old="3  4  100mV", new="3  99 100mV")
  assert_true(@ibis.parse_ibis(bad_dp) is Err(InvalidModelReference(_, _)))
  let parsed_lenient = @ibis.parse_ibis(bad_dp, check_pin_refs=false).unwrap()
  let cert = @ibis.audit_ibis(parsed_lenient)
  assert_false(cert.certified)
  assert_true(cert.findings.iter().any(fn(f) { f.code == "DIFF_PIN_REF" }))
}

///|
test "Open_drain, Open_source, 3-state, and Terminator audit requirements & DC behavior" {
  let src =
    #|[IBIS Ver] 5.1
    #|[File Name] model_types_audit.ibs
    #|[File Rev] 1.0
    #|[Component] U_MT
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.1 0.1
    #|L_pkg 1n 1n 1n
    #|C_pkg 1p 1p 1p
    #|[Pin]
    #|1 OD_PIN   M_OD
    #|2 OS_PIN   M_OSRC
    #|3 TS_PIN   M_3S
    #|4 TERM_PIN M_TERM
    #|[Model] M_OD
    #|Model_type Open_drain
    #|C_comp 2p 2p 2p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[Pulldown]
    #|-3.3 -0.1 -0.1 -0.1
    #|0.0   0.0  0.0  0.0
    #|6.6   0.2  0.2  0.2
    #|[Ramp]
    #|dV/dt_r 1.5/2n 1.2/3n 1.8/1.5n
    #|dV/dt_f 1.5/1n 1.2/1.5n 1.8/0.8n
    #|[Model] M_OSRC
    #|Model_type Open_source
    #|C_comp 2p 2p 2p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[Pullup]
    #|-3.3  0.1  0.1  0.1
    #|0.0   0.0  0.0  0.0
    #|6.6  -0.2 -0.2 -0.2
    #|[Ramp]
    #|dV/dt_r 1.5/1n 1.2/1.5n 1.8/0.8n
    #|dV/dt_f 1.5/2n 1.2/3n 1.8/1.5n
    #|[Model] M_3S
    #|Model_type 3-state
    #|Enable Active-Low
    #|C_comp 2p 2p 2p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[Pulldown]
    #|-3.3 -0.1 -0.1 -0.1
    #|0.0   0.0  0.0  0.0
    #|6.6   0.2  0.2  0.2
    #|[Pullup]
    #|-3.3  0.1  0.1  0.1
    #|0.0   0.0  0.0  0.0
    #|6.6  -0.2 -0.2 -0.2
    #|[Ramp]
    #|dV/dt_r 1.8/0.5n 1.5/0.7n 2.1/0.4n
    #|dV/dt_f 1.8/0.5n 1.5/0.7n 2.1/0.4n
    #|[Model] M_TERM
    #|Model_type Terminator
    #|C_comp 1p 1p 1p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[GND Clamp]
    #|-3.3 -0.066 -0.066 -0.066
    #|0.0   0.0    0.0    0.0
    #|3.3   0.066  0.066  0.066
    #|[End]
    #|
  let file = @ibis.parse_ibis(src).unwrap()
  let cert = @ibis.audit_ibis(file)
  assert_true(cert.certified)
  assert_eq(cert.error_count, 0)

  // Terminator behaves as 50-ohm resistor to GND in HiZ: driven by 50-ohm to 3.3V => V_pin = 1.65V
  let term = file.find_model("M_TERM").unwrap()
  let q_term = @ibis.solve_dc_operating_point(term, HiZ, Typ, 50.0, 3.3).unwrap()
  assert_true((q_term.v_pin_v - 1.65).abs() < 1.0e-12)

  // Open_source Low state has no pulldown -> pulls cleanly to external 100-ohm to 0V
  let osrc = file.find_model("M_OSRC").unwrap()
  let q_os = @ibis.solve_dc_operating_point(osrc, Low, Typ, 100.0, 0.0).unwrap()
  assert_true(q_os.v_pin_v.abs() < 1.0e-12)

  // Missing required [Pullup] on 3-state triggers MODEL_IV_REQUIRED error
  let broken_3s = src.replace_all(
    old="[Pullup]\n-3.3  0.1  0.1  0.1\n0.0   0.0  0.0  0.0\n6.6  -0.2 -0.2 -0.2\n[Ramp]\ndV/dt_r 1.8/0.5n",
    new="[Ramp]\ndV/dt_r 1.8/0.5n",
  )
  let bfile = @ibis.parse_ibis(broken_3s).unwrap()
  let bcert = @ibis.audit_ibis(bfile)
  assert_false(bcert.certified)
  assert_true(
    bcert.findings.iter().any(fn(f) { f.code == "MODEL_IV_REQUIRED" }),
  )
}

///|
test "negative-resistance non-monotonicity detected in Pullup+Clamps and honors tolerance config" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let m0 = cmos.models[0]
  // Inject a +25mA non-monotonic glitch in Pullup table around V_table = 2.0V
  let glitched_pu : Array[@ibis.IvPoint] = []
  for pt in m0.pullup {
    if (pt.voltage - 2.0).abs() < 0.01 {
      glitched_pu.push({
        voltage: pt.voltage,
        i_typ: pt.i_typ + 0.025,
        i_min: Some(pt.current_at(Min) + 0.018),
        i_max: Some(pt.current_at(Max) + 0.032),
      })
    } else {
      glitched_pu.push(pt)
    }
  }
  let file : @ibis.IbisFile = {
    ..cmos,
    models: [{ ..m0, pullup: glitched_pu, }, cmos.models[1]],
  }
  let cert = @ibis.audit_ibis(file)
  assert_false(cert.certified)
  let mut pu_mono_hits = 0
  for fd in cert.findings {
    if fd.code == "IV_COMBINED_NONMONOTONIC" &&
      fd.message.contains("Pullup+Clamps") {
      pu_mono_hits = pu_mono_hits + 1
    }
  }
  assert_eq(pu_mono_hits, 3) // Caught in Typ, Min, and Max corners!

  // Relaxing monotonicity_tol_a above glitch amplitude clears IV_COMBINED_NONMONOTONIC
  let base_cfg = @ibis.AuditConfig::default()
  let relaxed = @ibis.audit_ibis(file, config={
    ..base_cfg,
    monotonicity_tol_a: 0.05,
    vt_endpoint_error_pct: 50.0,
  })
  assert_false(
    relaxed.findings.iter().any(fn(f) { f.code == "IV_COMBINED_NONMONOTONIC" }),
  )
}

///|
test "[Ramp] vs V-t 20%-80% slew cross-check detects discrepancy and missing [Ramp] warning" {
  let cmos_txt = @ibis.builtin_fixture_text("cmos33_io").unwrap()
  // Make dV/dt_r artificially 4x faster than the V-t waveform => triggers RAMP_VT_DISCREPANCY warning
  let bad_ramp = cmos_txt.replace_all(old="R_load = 50", new="R_load = 50")
  let file = @ibis.parse_ibis(bad_ramp).unwrap()
  let m0 = file.models[0]
  let altered_model : @ibis.IbisModel = {
    ..m0,
    ramp: Some({
      dv_dt_r: Some({
        typ: { dv: 1.5, dt: 40.0e-12, },
        min: Some({ dv: 1.2, dt: 50.0e-12, }),
        max: Some({ dv: 1.8, dt: 30.0e-12, }),
      }),
      dv_dt_f: m0.ramp.unwrap().dv_dt_f,
      r_load: Some(50.0),
    }),
  }
  let altered_file : @ibis.IbisFile = {
    ..file,
    models: [altered_model, file.models[1]],
  }
  let cert = @ibis.audit_ibis(altered_file)
  assert_true(cert.certified) // Warning, not Error
  assert_true(cert.warning_count >= 3)
  assert_true(
    cert.findings.iter().any(fn(f) { f.code == "RAMP_VT_DISCREPANCY" }),
  )

  // Missing [Ramp] on a driver model produces MISSING_RAMP warning
  let no_ramp_file : @ibis.IbisFile = {
    ..file,
    models: [{ ..m0, ramp: None, }, file.models[1]],
  }
  let nr_cert = @ibis.audit_ibis(no_ramp_file)
  assert_true(nr_cert.findings.iter().any(fn(f) { f.code == "MISSING_RAMP" }))
}

///|
test "multi-corner (Typ/Min/Max) Bergeron rising & falling overshoot, undershoot, and clamp ordering" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let drv = cmos.find_model("CMOS33_IO").unwrap()
  let rx = cmos.find_model("CMOS33_IN").unwrap()

  // Rising edge: Max (fast/strong) corner > Typ > Min (slow/weak) overshoot and clamp current
  let rise = @ibis.simulate_bergeron_all_corners(
    drv,
    rx,
    50.0,
    1.0e-9,
    14,
    Rising,
  ).unwrap()
  let r_typ = rise[0]
  let r_min = rise[1]
  let r_max = rise[2]
  assert_true(r_max.overshoot_v > r_typ.overshoot_v)
  assert_true(r_typ.overshoot_v > r_min.overshoot_v)
  assert_true(r_max.max_rx_clamp_current_a > r_min.max_rx_clamp_current_a)
  assert_true(r_typ.first_crossing_time_s is Some(_))
  assert_true(r_typ.settling_time_s is Some(_))
  assert_true(r_typ.final_residual_v < 0.01)

  // Falling edge: Max corner exhibits deepest undershoot & strongest GND clamp conduction
  let fall = @ibis.simulate_bergeron_all_corners(
    drv,
    rx,
    50.0,
    1.0e-9,
    14,
    Falling,
  ).unwrap()
  let f_typ = fall[0]
  let f_min = fall[1]
  let f_max = fall[2]
  assert_true(f_max.undershoot_v > f_typ.undershoot_v)
  assert_true(f_typ.undershoot_v > f_min.undershoot_v)
  assert_true(f_max.max_rx_clamp_current_a > f_min.max_rx_clamp_current_a)
  assert_true(f_typ.first_crossing_time_s is Some(_))
  assert_true(f_typ.v_rx_min_v < 0.0)
}

///|
test "V_fixture_min and V_fixture_max corner-specific V-t audit verification" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let m0 = cmos.models[0]
  // Corrupt ONLY V_fixture_min on the first falling waveform (3.0V -> 2.4V)
  let fw0 = m0.falling_waveforms[0]
  let bad_fw0 : @ibis.WaveformTable = { ..fw0, v_fixture_min: Some(2.4), }
  let bad_m0 : @ibis.IbisModel = {
    ..m0,
    falling_waveforms: [bad_fw0, m0.falling_waveforms[1]],
  }
  let bad_file : @ibis.IbisFile = { ..cmos, models: [bad_m0, cmos.models[1]], }
  let cert = @ibis.audit_ibis(bad_file)
  assert_false(cert.certified)
  // Only the Min corner of Falling Waveform #0 should fail!
  let mut min_fail = false
  let mut typ_fail = false
  for fd in cert.findings {
    if fd.code == "VT_ENDPOINT_MISMATCH" {
      if fd.corner == "min" {
        min_fail = true
      }
      if fd.corner == "typ" {
        typ_fail = true
      }
    }
  }
  assert_true(min_fail)
  assert_false(typ_fail)
}

///|
test "descending-order I-V tables match ascending tables identically across DC and Bergeron" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let rev_iv = fn(arr : Array[@ibis.IvPoint]) -> Array[@ibis.IvPoint] {
    let out : Array[@ibis.IvPoint] = []
    let n = arr.length()
    for i in 0..<n {
      out.push(arr[n - 1 - i])
    }
    out
  }
  let m0 = cmos.models[0]
  let m1 = cmos.models[1]
  let desc_file : @ibis.IbisFile = {
    ..cmos,
    models: [
      {
        ..m0,
        pulldown: rev_iv(m0.pulldown),
        pullup: rev_iv(m0.pullup),
        gnd_clamp: rev_iv(m0.gnd_clamp),
        power_clamp: rev_iv(m0.power_clamp),
      },
      {
        ..m1,
        gnd_clamp: rev_iv(m1.gnd_clamp),
        power_clamp: rev_iv(m1.power_clamp),
      },
    ],
  }
  // Round-trip through format_ibis -> parse_ibis preserves descending order cleanly
  let rt = @ibis.parse_ibis(@ibis.format_ibis(desc_file)).unwrap()
  assert_eq(rt, desc_file)
  // Audit passes cleanly and diff against ascending original yields 0.0 drift
  assert_true(@ibis.audit_ibis(rt).certified)
  let diff = @ibis.diff_ibis(cmos, rt, v_tol_v=1.0e-12, i_tol_a=1.0e-12).unwrap()
  assert_true(diff.passed)
  assert_true(diff.max_iv_delta_a < 1.0e-15)
  assert_true(diff.max_dc_point_delta_v < 1.0e-15)
  assert_true(diff.max_bergeron_delta_v < 1.0e-15)
}

///|
test "next-line triplet keywords, multi-line metadata sections, and lossless round-trip" {
  let src =
    #|[IBIS Ver]  4.1
    #|[File Name] multiline_meta.ibs
    #|[File Rev]  2.3
    #|[Date]
    #|2026-12-26
    #|[Source]
    #|MoonBit EDA Lab
    #|Suite B
    #|[Notes]
    #|Line 1 of notes
    #|Line 2 of notes
    #|[Disclaimer]
    #|Disclaimer A
    #|Disclaimer B
    #|[Copyright]
    #|Copyright 2026 MoonBit IBIS Contributors
    #|[Component] U_META
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.1 0.1
    #|L_pkg 1n  1n  1n
    #|C_pkg 1p  1p  1p
    #|[Pin]
    #|1 A M1
    #|[Model] M1
    #|Model_type Input
    #|C_comp 2p 1.5p 2.5p
    #|[Temperature Range]
    #|25.0 125.0 0.0
    #|[Voltage Range]
    #|3.3 3.0 3.6
    #|[GND Clamp]
    #|-3.3 -0.2 -0.15 -0.25
    #|0.0   0.0  0.0   0.0
    #|3.3   0.0  0.0   0.0
    #|[End]
    #|
  let file = @ibis.parse_ibis(src).unwrap()
  assert_eq(file.header.date, Some("2026-12-26"))
  assert_eq(file.header.source, Some("MoonBit EDA Lab Suite B"))
  assert_eq(file.header.notes.length(), 2)
  assert_eq(file.header.disclaimer.length(), 2)
  assert_eq(
    file.header.copyright,
    Some("Copyright 2026 MoonBit IBIS Contributors"),
  )
  assert_eq(file.models[0].temperature_range.unwrap().typ, 25.0)
  assert_eq(file.models[0].voltage_range.unwrap().typ, 3.3)
  assert_eq(@ibis.parse_ibis(@ibis.format_ibis(file)).unwrap(), file)
}

///|
test "diff_ibis catches missing models, added models, and waveform count mismatches" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let sstl = @ibis.load_builtin_fixture("sstl18_fast").unwrap()
  let diff_mis = @ibis.diff_ibis(cmos, sstl).unwrap()
  assert_false(diff_mis.passed)
  assert_eq(diff_mis.missing_models.length(), 2)
  assert_eq(diff_mis.added_models.length(), 2)

  // Drop one rising waveform from candidate => diff_ibis must fail closed
  let m0 = cmos.models[0]
  let fewer_wf : @ibis.IbisFile = {
    ..cmos,
    models: [
      { ..m0, rising_waveforms: [m0.rising_waveforms[0]], },
      cmos.models[1],
    ],
  }
  let diff_wf = @ibis.diff_ibis(cmos, fewer_wf).unwrap()
  assert_false(diff_wf.passed)
  assert_true(diff_wf.notes.length() > 0)
}

///|
test "SVG renderer annotates unsolvable waveform fixture errors without silent swallowing" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let m0 = cmos.models[0]
  // Inject invalid negative r_fixture programmatically on a waveform to trigger solver error in Panel 2
  let bad_wf : @ibis.WaveformTable = {
    ..m0.rising_waveforms[0],
    r_fixture: -10.0,
  }
  let bad_file : @ibis.IbisFile = {
    ..cmos,
    models: [{ ..m0, rising_waveforms: [bad_wf], }, cmos.models[1]],
  }
  let svg = @ibis.render_si_svg(bad_file, "CMOS33_IO", "CMOS33_IN").unwrap()
  assert_true(svg.contains("V-t start DC solve error"))
  assert_true(svg.contains("V-t end DC solve error"))
  assert_true(svg.contains("IBISCHK FAIL"))
}

///|
test "parser rejects duplicate models/components, unclosed brackets, bad row arity, and late fixture params" {
  let base = @ibis.builtin_fixture_text("i2c_opendrain").unwrap()

  // 1. Unclosed '[' bracket
  assert_true(
    @ibis.parse_ibis("[IBIS Ver 5.1\n[End]\n") is Err(SyntaxError(1, _)),
  )
  // 2. Empty '[]' keyword
  assert_true(@ibis.parse_ibis("[]\n[End]\n") is Err(SyntaxError(1, _)))
  // 3. Duplicate [Model] name
  let dup_m = base.replace_all(
    old="[End]",
    new="[Model] I2C_OD\nModel_type Input\nC_comp 1p 1p 1p\n[Voltage Range] 3.3 3.0 3.6\n[End]",
  )
  assert_true(@ibis.parse_ibis(dup_m) is Err(SyntaxError(_, _)))

  // 4. Duplicate [Component] name
  let dup_c = base.replace_all(
    old="[Model]  I2C_OD",
    new="[Component] MP33_I2C_CTRL\n[Manufacturer] X\n[Package]\nR_pkg 0.1 0.1 0.1\nL_pkg 1n 1n 1n\nC_pkg 1p 1p 1p\n[Pin]\n1 A I2C_OD\n[Model]  I2C_OD",
  )
  assert_true(@ibis.parse_ibis(dup_c) is Err(SyntaxError(_, _)))

  // 5. Wrong I-V row column count (3 instead of 4)
  let bad_iv_cols = base.replace_all(
    old="-3.3  -0.028186  -0.020903  -0.037824",
    new="-3.3  -0.028186  -0.020903",
  )
  assert_true(@ibis.parse_ibis(bad_iv_cols) is Err(SyntaxError(_, _)))

  // 6. Waveform fixture parameter appearing after V-t rows
  let late_param = base.replace_all(
    old="[Falling Waveform]",
    new="C_fixture = 2pF\n[Falling Waveform]",
  )
  assert_true(@ibis.parse_ibis(late_param) is Err(SyntaxError(_, _)))
}

///|
test "IbisFile::summary and enum parsers cover valid and invalid inputs" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let sum = cmos.summary()
  assert_eq(sum.ibis_ver, "5.1")
  assert_eq(sum.component_count, 1)
  assert_eq(sum.total_pins, 7)
  assert_eq(sum.total_diff_pins, 1)
  assert_eq(sum.model_count, 2)
  assert_eq(sum.total_waveforms, 4)
  assert_eq(sum.total_vt_points, 100)
  assert_true(cmos.find_component("MP33_TRANSCEIVER") is Some(_))
  assert_true(cmos.find_component("UNKNOWN") is None)

  assert_eq(@ibis.Corner::parse("TYP"), Ok(Typ))
  assert_eq(@ibis.Corner::parse("minimum"), Ok(Min))
  assert_eq(@ibis.Corner::parse("MAX"), Ok(Max))
  assert_true(@ibis.Corner::parse("fast") is Err(InvalidParameter(_)))

  assert_eq(@ibis.DriveState::parse("pulldown"), Ok(Low))
  assert_eq(@ibis.DriveState::parse("1"), Ok(High))
  assert_eq(@ibis.DriveState::parse("hi-z"), Ok(HiZ))
  assert_true(@ibis.DriveState::parse("bogus") is Err(InvalidParameter(_)))

  assert_eq(@ibis.SwitchingEdge::parse("lh"), Ok(Rising))
  assert_eq(@ibis.SwitchingEdge::parse("fall"), Ok(Falling))
  assert_true(@ibis.SwitchingEdge::parse("both") is Err(InvalidParameter(_)))
}

///|
test "waveform fixture with R_dut, C_fixture, L_fixture, L_dut, C_dut parses and round-trips cleanly" {
  let src =
    #|[IBIS Ver] 5.1
    #|[File Name] full_fixture_params.ibs
    #|[File Rev] 1.0
    #|[Component] U_FIX
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.1 0.1
    #|L_pkg 1n 1n 1n
    #|C_pkg 1p 1p 1p
    #|[Pin]
    #|1 D M_DRV
    #|[Model] M_DRV
    #|Model_type Output
    #|C_comp 2p 1.5p 2.5p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[Pulldown]
    #|-3.3 -0.165 -0.165 -0.165
    #|0.0   0.0    0.0    0.0
    #|6.6   0.33   0.33   0.33
    #|[Pullup]
    #|-3.3  0.165  0.165  0.165
    #|0.0   0.0    0.0    0.0
    #|6.6  -0.33  -0.33  -0.33
    #|[Ramp]
    #|dV/dt_r 1.2/0.5n 1.0/0.6n 1.4/0.4n
    #|dV/dt_f 1.2/0.5n 1.0/0.6n 1.4/0.4n
    #|R_load = 50ohm
    #|[Rising Waveform]
    #|R_fixture = 50ohm
    #|V_fixture = 0.0V
    #|V_fixture_min = 0.0V
    #|V_fixture_max = 0.0V
    #|C_fixture = 1.5pF
    #|L_fixture = 0.8nH
    #|R_dut = 10ohm
    #|L_dut = 0.5nH
    #|C_dut = 0.4pF
    #|0.0ns  0.0      0.0     0.0
    #|0.5ns  1.03125  0.9375  1.125
    #|1.0ns  2.0625   1.875   2.25
    #|[End]
    #|
  let file = @ibis.parse_ibis(src).unwrap()
  assert_eq(@ibis.parse_ibis(@ibis.format_ibis(file)).unwrap(), file)
  // Exact R_dut=10 + R_on=20 + R_fixture=50 => V_node = Vcc * 50 / 80 (Typ: 2.0625V, Min: 1.875V, Max: 2.25V)
  let cert = @ibis.audit_ibis(file)
  assert_true(cert.certified)
  assert_eq(cert.error_count, 0)
  assert_true(cert.max_vt_endpoint_err_v < 1.0e-12)
}
