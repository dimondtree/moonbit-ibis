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
  assert_eq(dps[0].vdiff, Some(0.15))
  assert_eq(dps[0].tdelay_typ, Some(12.0e-12))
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

///|
test "ddr3_selector fixture parses, round-trips losslessly, certifies cleanly, and reports selector summary" {
  let ddr = @ibis.load_builtin_fixture("ddr3_selector").unwrap()
  assert_eq(@ibis.parse_ibis(@ibis.format_ibis(ddr)).unwrap(), ddr)

  let sum = ddr.summary()
  assert_eq(sum.ibis_ver, "5.1")
  assert_eq(sum.total_pins, 8)
  assert_eq(sum.total_diff_pins, 1)
  assert_eq(sum.model_selector_count, 1)
  assert_eq(sum.model_selector_names, ["DDR3_DQ_SEL"])
  assert_eq(sum.model_count, 3)

  let sel = ddr.find_model_selector("DDR3_DQ_SEL").unwrap()
  assert_eq(sel.entries.length(), 2)
  assert_eq(sel.entries[0].model_name, "DDR3_DQ_40OHM")
  assert_eq(sel.entries[1].model_name, "DDR3_DQ_60OHM")
  assert_true(ddr.find_model_selector("NO_SUCH_SEL") is None)

  // Output diff pin carries vdiff = None (NA) and valid skew triplet
  let dp = ddr.components[0].diff_pins[0]
  assert_eq(dp.vdiff, None)
  assert_eq(dp.tdelay_typ, Some(8.0e-12))

  // Split C_comp_* and [Model Spec] preserved
  let m40 = ddr.find_model("DDR3_DQ_40OHM").unwrap()
  assert_true(m40.c_comp_pullup is Some(_))
  assert_true(m40.c_comp_pulldown is Some(_))
  assert_true(m40.c_comp_power_clamp is Some(_))
  assert_true(m40.c_comp_gnd_clamp is Some(_))
  assert_true(m40.model_spec is Some(_))

  let cert = @ibis.audit_ibis(ddr)
  assert_true(cert.certified)
  assert_eq(cert.error_count, 0)
  assert_eq(cert.warning_count, 0)
  assert_true(cert.max_vt_endpoint_err_pct < 0.01)
}

///|
test "[Model Selector] fail-closed guards reject empty, duplicate, colliding, and dangling references" {
  let base_hdr =
    #|[IBIS Ver] 5.1
    #|[File Name] sel_bad.ibs
    #|[File Rev] 1.0
    #|[Component] U_SEL
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.1 0.1
    #|L_pkg 1n 1n 1n
    #|C_pkg 1p 1p 1p
    #|[Pin]
    #|1 DQ0 MY_SEL
    #|
  let valid_model =
    #|[Model] M_OK
    #|Model_type Input
    #|C_comp 2p 1.5p 2.5p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[GND Clamp]
    #|-3.3 -0.2 -0.15 -0.25
    #|0.0 0.0 0.0 0.0
    #|3.3 0.0 0.0 0.0
    #|[End]
    #|

  // 1. Empty [Model Selector] rejected
  let empty_sel = base_hdr + "[Model Selector] MY_SEL\n" + valid_model
  assert_true(@ibis.parse_ibis(empty_sel) is Err(SyntaxError(_, _)))

  // 2. Duplicate [Model Selector] rejected
  let dup_sel = base_hdr +
    "[Model Selector] MY_SEL\nM_OK opt1\n[Model Selector] MY_SEL\nM_OK opt2\n" +
    valid_model
  assert_true(@ibis.parse_ibis(dup_sel) is Err(SyntaxError(_, _)))

  // 3. Name collision between [Model Selector] and [Model] rejected
  let collide = base_hdr + "[Model Selector] M_OK\nM_OK self\n" + valid_model
  assert_true(
    @ibis.parse_ibis(collide.replace_all(old="MY_SEL", new="M_OK"))
    is Err(InvalidModelReference(_, _)),
  )

  // 4. Dangling model inside [Model Selector]: strict parse fails, lenient audit emits MODEL_SELECTOR_REF
  let dangling = base_hdr +
    "[Model Selector] MY_SEL\nM_OK good\nGHOST_BUF missing\n" +
    valid_model
  assert_true(@ibis.parse_ibis(dangling) is Err(InvalidModelReference(_, _)))
  let lenient = @ibis.parse_ibis(dangling, check_pin_refs=false).unwrap()
  let cert = @ibis.audit_ibis(lenient)
  assert_false(cert.certified)
  assert_true(
    cert.findings.iter().any(fn(f) { f.code == "MODEL_SELECTOR_REF" }),
  )
}

///|
test "[Model Spec] parses all 14 parameters, round-trips, and audits inverted spec limits" {
  let src =
    #|[IBIS Ver] 5.1
    #|[File Name] model_spec.ibs
    #|[File Rev] 1.0
    #|[Component] U_SPEC
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.1 0.1
    #|L_pkg 1n 1n 1n
    #|C_pkg 1p 1p 1p
    #|[Pin]
    #|1 A M_SPEC
    #|[Model] M_SPEC
    #|Model_type Input
    #|C_comp 2p 1.5p 2.5p
    #|[Model Spec]
    #|Vinl 0.65V 0.60V 0.70V
    #|Vinh = 1.15V 1.10V 1.20V
    #|Vmeas 0.90V
    #|Vref 0.90V 0.85V 0.95V
    #|Cref 3pF 2pF 4pF
    #|Rref 50ohm 45ohm 55ohm
    #|S_overshoot_high 2.1V 2.0V 2.2V
    #|S_overshoot_low -0.3V -0.3V -0.3V
    #|D_overshoot_high 2.5V 2.4V 2.6V
    #|D_overshoot_low -0.6V -0.6V -0.6V
    #|D_overshoot_time 0.5ns 0.4ns 0.6ns
    #|Pulse_high 2.2V 2.1V 2.3V
    #|Pulse_low -0.4V -0.4V -0.4V
    #|Pulse_time 0.8ns 0.7ns 0.9ns
    #|[Voltage Range] 1.8 1.7 1.9
    #|[GND Clamp]
    #|-1.8 -0.2 -0.15 -0.25
    #|0.0 0.0 0.0 0.0
    #|1.8 0.0 0.0 0.0
    #|[End]
    #|
  let file = @ibis.parse_ibis(src).unwrap()
  assert_eq(@ibis.parse_ibis(@ibis.format_ibis(file)).unwrap(), file)
  let ms = file.models[0].model_spec.unwrap()
  assert_eq(ms.vmeas.unwrap().typ, 0.9)
  assert_eq(ms.pulse_time.unwrap().at(Max), 0.9e-9)
  assert_eq(@ibis.model_vinh_at(file.models[0], Max), Some(1.2))
  assert_eq(@ibis.model_vinl_at(file.models[0], Min), Some(0.6))
  assert_true(@ibis.audit_ibis(file).certified)

  // Inverted S_overshoot_low >= S_overshoot_high fails audit with MODEL_SPEC_ORDER
  let inverted = src.replace_all(
    old="S_overshoot_low -0.3V -0.3V -0.3V",
    new="S_overshoot_low 2.5V 2.5V 2.5V",
  )
  let inv_cert = @ibis.audit_ibis(@ibis.parse_ibis(inverted).unwrap())
  assert_false(inv_cert.certified)
  assert_true(
    inv_cert.findings.iter().any(fn(f) { f.code == "MODEL_SPEC_ORDER" }),
  )
}

///|
test "Bergeron flags [Model Spec] S_overshoot_high violation on unterminated trace and clears with termination" {
  let ddr = @ibis.load_builtin_fixture("ddr3_selector").unwrap()
  let drv = ddr.find_model("DDR3_DQ_40OHM").unwrap()
  // Tighten S_overshoot_high to 1.65V on receiver so high-Z0 reflection violates spec
  let base_spec = drv.model_spec.unwrap()
  let strict_rx : @ibis.IbisModel = {
    ..drv,
    model_spec: Some({
      ..base_spec,
      s_overshoot_high: Some(@ibis.Triplet::uniform(1.65)),
    }),
  }
  let untermed = @ibis.simulate_bergeron(drv, strict_rx, {
    z0_ohm: 75.0,
    td_s: 0.8e-9,
    bounces: 12,
    edge: Rising,
    corner: Max,
    rx_r_term_ohm: None,
    rx_v_term_v: None,
    settle_band_v: 0.05,
  }).unwrap()
  assert_eq(untermed.spec_overshoot_high_limit_v, Some(1.65))
  assert_true(untermed.spec_overshoot_high_violation)

  let termed = @ibis.simulate_bergeron(drv, strict_rx, {
    z0_ohm: 75.0,
    td_s: 0.8e-9,
    bounces: 12,
    edge: Rising,
    corner: Max,
    rx_r_term_ohm: Some(75.0),
    rx_v_term_v: Some(0.75),
    settle_band_v: 0.05,
  }).unwrap()
  assert_false(termed.spec_overshoot_high_violation)
  assert_false(termed.spec_overshoot_low_violation)
}

///|
test "all 15 ANSI/EIA-656 Model_type categories round-trip with accurate driver/receiver predicates" {
  let all_types : Array[@ibis.ModelType] = [
    Input,
    Output,
    IO,
    ThreeState,
    OpenDrain,
    OpenSink,
    OpenSource,
    IOOpenDrain,
    IOOpenSink,
    IOOpenSource,
    InputEcl,
    OutputEcl,
    IOEcl,
    ThreeStateEcl,
    Terminator,
  ]
  for mt in all_types {
    let s = mt.to_ibis_string()
    assert_eq(@ibis.ModelType::from_ibis_string(s, 1).unwrap(), mt)
  }
  assert_true(@ibis.ModelType::IOOpenDrain.is_driver())
  assert_true(@ibis.ModelType::IOOpenDrain.is_receiver())
  assert_true(@ibis.ModelType::IOOpenDrain.is_open_drain())
  assert_false(@ibis.ModelType::IOOpenDrain.has_pullup())
  assert_true(@ibis.ModelType::IOOpenSource.is_open_source())
  assert_false(@ibis.ModelType::IOOpenSource.has_pulldown())
  assert_false(@ibis.ModelType::InputEcl.is_driver())
  assert_true(@ibis.ModelType::InputEcl.is_receiver())
  assert_true(@ibis.ModelType::IOEcl.is_driver())
  assert_true(@ibis.ModelType::IOEcl.is_receiver())
}

///|
test "real-world vendor IBIS syntax idioms parse cleanly while keeping strict dimension & K guards" {
  let vendor_ibs =
    #|[IBIS Ver] 5.1
    #|[File Name]
    #|vendor_idioms.ibs
    #|[File Rev]
    #|2.3
    #|[Component] U_VENDOR
    #|[Manufacturer]
    #|Vendor Semiconductor Corp
    #|[Package]
    #|variable typ min max
    #|R_pkg 100mohm 80mohm 120mohm
    #|L_pkg 1.5nh 1.0nh 2.0nh
    #|C_pkg 0.8pf 0.5pf 1.1pf
    #|[Pin]
    #|1 A M_VEND
    #|2 B M_VEND
    #|[Diff Pin]
    #|1 2 NA NA NA NA
    #|[Model] M_VEND
    #|Model_type = I/O
    #|Polarity = Non-Inverting
    #|Enable = Active-High
    #|Vinl 0.8v
    #|Vinh 2.0volts
    #|Vmeas 1.65v
    #|C_comp 2.0pf 1.5pf 2.5pf
    #|C_comp_pullup 0.7pf 0.5pf 0.9pf
    #|C_comp_pulldown 0.7pf 0.5pf 0.9pf
    #|[Temperature Range]
    #|25degC 125c 0c
    #|[Voltage Range]
    #|3.3v 3.0v 3.6v
    #|[Pulldown]
    #|Voltage I(typ) I(min) I(max)
    #|-3.3v -165ma -165ma -165ma
    #|0.0v 0.0a 0.0a 0.0a
    #|6.6v 330ma 330ma 330ma
    #|[Pullup]
    #|Voltage I(typ) I(min) I(max)
    #|-3.3v 165ma 165ma 165ma
    #|0.0v 0.0a 0.0a 0.0a
    #|6.6v -330ma -330ma -330ma
    #|[Rising Waveform]
    #|R_fixture 50ohm
    #|V_fixture 0.0v
    #|time V(typ) V(min) V(max)
    #|0.0sec 0.0v 0.0v 0.0v
    #|1.0ns 2.357142857142857v 2.142857142857143v 2.5714285714285716v
    #|[End]
    #|
  let file = @ibis.parse_ibis(vendor_ibs).unwrap()
  assert_eq(file.header.file_name, "vendor_idioms.ibs")
  assert_eq(file.header.file_rev, "2.3")
  assert_eq(file.components[0].manufacturer, "Vendor Semiconductor Corp")
  assert_eq(file.components[0].diff_pins[0].vdiff, None)
  assert_eq(file.components[0].diff_pins[0].tdelay_typ, None)
  assert_eq(file.models[0].vinl, Some(0.8))
  assert_eq(file.models[0].vinh, Some(2.0))
  assert_eq(@ibis.parse_ibis(@ibis.format_ibis(file)).unwrap(), file)
  assert_true(@ibis.audit_ibis(file).certified)

  // Uppercase K and mismatched physical dimensions remain strictly rejected
  assert_true(@ibis.parse_ibis_number("10K", Resistance, 1) is Err(_))
  assert_true(@ibis.parse_ibis_number("10mV", Current, 1) is Err(_))
  assert_true(@ibis.parse_ibis_number("50F", Resistance, 1) is Err(_))
}

///|
test "open-drain and open-source Bergeron fail closed without external termination and pass with pull-up" {
  let i2c = @ibis.load_builtin_fixture("i2c_opendrain").unwrap()
  let od = i2c.find_model("I2C_OD").unwrap()

  // Unterminated Open_drain MUST fail closed instead of returning floating bracket endpoint 14.9V!
  let bad = @ibis.simulate_bergeron(od, od, @ibis.BergeronConfig::default())
  assert_true(bad is Err(InvalidParameter(_)))

  // With 1 kohm pull-up to 3.3V, simulation succeeds cleanly to exact steady state
  let ok = @ibis.simulate_bergeron(od, od, {
    z0_ohm: 50.0,
    td_s: 1.0e-9,
    bounces: 12,
    edge: Rising,
    corner: Typ,
    rx_r_term_ohm: Some(1000.0),
    rx_v_term_v: Some(3.3),
    settle_band_v: 0.05,
  }).unwrap()
  assert_true((ok.v_steady_final_v - 3.3).abs() < 1.0e-6)

  // Same for I/O_open_drain in ddr3_selector
  let ddr = @ibis.load_builtin_fixture("ddr3_selector").unwrap()
  let smbus = ddr.find_model("SMBUS_IO").unwrap()
  assert_true(
    @ibis.simulate_bergeron(smbus, smbus, @ibis.BergeronConfig::default())
    is Err(InvalidParameter(_)),
  )
}

///|
test "diff_ibis handles open-drain and ddr3_selector fixtures cleanly with exact 0.0 self-diff" {
  let i2c = @ibis.load_builtin_fixture("i2c_opendrain").unwrap()
  let d_i2c = @ibis.diff_ibis(i2c, i2c, v_tol_v=1.0e-12, i_tol_a=1.0e-12).unwrap()
  assert_true(d_i2c.passed)
  assert_eq(d_i2c.max_iv_delta_a, 0.0)
  assert_eq(d_i2c.max_dc_point_delta_v, 0.0)
  assert_eq(d_i2c.max_bergeron_delta_v, 0.0)

  let ddr = @ibis.load_builtin_fixture("ddr3_selector").unwrap()
  let d_ddr = @ibis.diff_ibis(ddr, ddr, v_tol_v=1.0e-12, i_tol_a=1.0e-12).unwrap()
  assert_true(d_ddr.passed)
  assert_eq(d_ddr.model_diffs.length(), 3)
  assert_eq(d_ddr.max_bergeron_delta_v, 0.0)
}

///|
test "NaN and Inf numerical parameters are rejected fail-closed across solver, bergeron, and diff" {
  let cmos = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let drv = cmos.find_model("CMOS33_IO").unwrap()
  let rx = cmos.find_model("CMOS33_IN").unwrap()
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0

  assert_true(
    @ibis.solve_waveform_dc_endpoint(drv, High, Typ, 50.0, 0.0, r_dut=nan)
    is Err(InvalidParameter(_)),
  )
  assert_true(
    @ibis.solve_waveform_dc_endpoint(drv, High, Typ, 50.0, 0.0, r_dut=inf)
    is Err(InvalidParameter(_)),
  )
  assert_true(
    @ibis.simulate_bergeron(drv, rx, {
      ..@ibis.BergeronConfig::default(),
      settle_band_v: nan,
    })
    is Err(InvalidParameter(_)),
  )
  assert_true(
    @ibis.simulate_bergeron(drv, rx, {
      ..@ibis.BergeronConfig::default(),
      settle_band_v: inf,
    })
    is Err(InvalidParameter(_)),
  )
  assert_true(
    @ibis.diff_ibis(cmos, cmos, v_tol_v=nan) is Err(InvalidParameter(_)),
  )
  assert_true(
    @ibis.diff_ibis(cmos, cmos, z0_ohm=-50.0) is Err(InvalidParameter(_)),
  )
  assert_true(@ibis.diff_ibis(cmos, cmos, td_s=0.0) is Err(InvalidParameter(_)))
}
