///|
fn sample_minimal_ibis() -> String {
  let s =
    #|[IBIS Ver]      5.1
    #|[File Name]     mini_cmos.ibs
    #|[File Rev]      1.0
    #|[Date]          2026-12-25
    #|[Source]        MoonBit IBIS Unit Test
    #|[Notes]
    #|Minimal synthetic 3.3V CMOS I/O buffer for codec round-trip testing.
    #|[Disclaimer]
    #|Synthetic test data only.
    #|[Copyright]     Copyright 2026 MoonBit IBIS Contributors
    #|
    #|[Component]     U_MINI
    #|[Manufacturer]  MoonBit Test Semi
    #|[Package]
    #|variable        typ      min      max
    #|R_pkg           150mohm  100mohm  250mohm
    #|L_pkg           2.5nH    1.5nH    4.0nH
    #|C_pkg           0.8pF    0.5pF    1.2pF
    #|
    #|[Pin]  signal_name  model_name  R_pin  L_pin  C_pin
    #|1      DQ0          MINI_IO     120mohm 2.0nH  0.7pF
    #|2      CLK_P        MINI_IO
    #|3      CLK_N        MINI_IO
    #|4      VDD          POWER
    #|5      VSS          GND
    #|6      UNUSED       NC
    #|
    #|[Diff Pin]  inv_pin  vdiff  tdelay_typ  tdelay_min  tdelay_max
    #|2           3        200mV  15ps        NA          30ps
    #|
    #|[Model]         MINI_IO
    #|Model_type      I/O
    #|Polarity        Non-Inverting
    #|Enable          Active-High
    #|Vinl = 800mV
    #|Vinh = 2.0V
    #|Vmeas = 1.65V
    #|Cref = 5pF
    #|Rref = 50ohm
    #|Vref = 0V
    #|C_comp          3.0pF    2.2pF    4.1pF
    #|
    #|[Temperature Range]  25.0  125.0  0.0
    #|[Voltage Range]      3.3V  3.0V   3.6V
    #|
    #|[Pulldown]
    #|-3.3V   -120mA   -90mA   -150mA
    #|0.0V     0.0A     0.0A    0.0A
    #|3.3V    110mA     80mA   140mA
    #|6.6V    160mA    120mA   200mA
    #|
    #|[Pullup]
    #|-3.3V   110mA     80mA   140mA
    #|0.0V     0.0A     0.0A    0.0A
    #|3.3V   -110mA    -80mA  -140mA
    #|6.6V   -160mA   -120mA  -200mA
    #|
    #|[GND Clamp]
    #|-3.3V   -400mA   -300mA  -500mA
    #|-0.7V   -5mA     -3mA    -8mA
    #|0.0V     0.0A     0.0A    0.0A
    #|3.3V     0.0A     0.0A    0.0A
    #|
    #|[POWER Clamp]
    #|-3.3V   400mA    300mA   500mA
    #|-0.7V   5mA      3mA     8mA
    #|0.0V     0.0A     0.0A    0.0A
    #|
    #|[Ramp]
    #|dV/dt_r  1.8V/450ps  1.4V/650ps  2.2V/320ps
    #|dV/dt_f  1.8V/420ps  1.4V/620ps  2.2V/300ps
    #|R_load = 50ohm
    #|
    #|[Rising Waveform]
    #|R_fixture = 50ohm
    #|V_fixture = 0.0V
    #|V_fixture_min = 0.0V
    #|V_fixture_max = 0.0V
    #|0.0ps     0.0V     0.0V    0.0V
    #|500ps     1.1V     0.9V    1.3V
    #|1.0ns     2.1V     1.75V   2.45V
    #|
    #|[Falling Waveform]
    #|R_fixture = 50ohm
    #|V_fixture = 3.3V
    #|V_fixture_min = 3.0V
    #|V_fixture_max = 3.6V
    #|0.0ps     3.3V     3.0V    3.6V
    #|500ps     2.2V     2.0V    2.3V
    #|1.0ns     1.2V     1.25V   1.15V
    #|
    #|[End]
    #|
  s
}

///|
test "SI scale suffixes and physical dimension validation" {
  assert_eq(@ibis.parse_ibis_number("2.5T", Dimensionless, 1), Ok(2.5e12))
  assert_eq(@ibis.parse_ibis_number("1.2G", Dimensionless, 1), Ok(1.2e9))
  assert_eq(@ibis.parse_ibis_number("3.5M", Resistance, 1), Ok(3.5e6))
  assert_eq(@ibis.parse_ibis_number("4.7kohm", Resistance, 1), Ok(4700.0))
  assert_eq(@ibis.parse_ibis_number("-250mV", Voltage, 1), Ok(-0.25))
  assert_eq(@ibis.parse_ibis_number("12.5uA", Current, 1), Ok(12.5e-6))
  assert_eq(@ibis.parse_ibis_number("450nS", Time, 1), Ok(4.5e-7))
  assert_eq(@ibis.parse_ibis_number("3.2pF", Capacitance, 1), Ok(3.2e-12))
  assert_eq(@ibis.parse_ibis_number("150fF", Capacitance, 1), Ok(1.5e-13))
  assert_eq(@ibis.parse_ibis_number("1.5e-3A", Current, 1), Ok(1.5e-3))
  assert_eq(@ibis.parse_ibis_optional_number("NA", Voltage, 1), Ok(None))
  assert_eq(@ibis.parse_ibis_optional_number("na", Current, 1), Ok(None))

  // Fail-closed rejections: capital K, mismatched unit, unknown suffix, malformed exponent
  assert_true(@ibis.parse_ibis_number("10K", Resistance, 5) is Err(_))
  assert_true(@ibis.parse_ibis_number("3.3A", Voltage, 5) is Err(_))
  assert_true(@ibis.parse_ibis_number("25mV", Current, 5) is Err(_))
  assert_true(@ibis.parse_ibis_number("10x", Voltage, 5) is Err(_))
  assert_true(@ibis.parse_ibis_number("1.0e", Voltage, 5) is Err(_))
  assert_true(@ibis.parse_ibis_number("NaN", Voltage, 5) is Err(_))
}

///|
test "parse and lossless round-trip write of IBIS v5.1 file" {
  let file = @ibis.parse_ibis(sample_minimal_ibis()).unwrap()
  assert_eq(file.header.ibis_ver, "5.1")
  assert_eq(file.header.file_name, "mini_cmos.ibs")
  assert_eq(file.header.comment_char, '|')
  assert_eq(file.components.length(), 1)
  assert_eq(file.components[0].pins.length(), 6)
  assert_eq(file.components[0].diff_pins.length(), 1)
  assert_eq(file.models.length(), 1)
  let m = file.models[0]
  assert_eq(m.model_type, IO)
  assert_eq(m.pulldown.length(), 4)
  assert_eq(m.pullup.length(), 4)
  assert_eq(m.gnd_clamp.length(), 4)
  assert_eq(m.power_clamp.length(), 3)
  assert_eq(m.rising_waveforms.length(), 1)
  assert_eq(m.falling_waveforms.length(), 1)

  let serialized = @ibis.format_ibis(file)
  let reparsed = @ibis.parse_ibis(serialized).unwrap()
  assert_eq(reparsed, file)
}

///|
test "custom [Comment Char], UTF-8 BOM, CRLF, and UTF-16 LE/BE BOM support" {
  let custom =
    #|[IBIS Ver] 4.2
    #|[Comment Char] !_char
    #|! Now exclamation marks are comments; vertical bars are NOT comments
    #|[File Name] custom_comment.ibs
    #|[File Rev] 1.0
    #|[Component] U1 ! inline comment
    #|[Manufacturer] MoonBit Semi
    #|[Package]
    #|R_pkg 0.1 0.05 0.2 ! ohm
    #|L_pkg 1n 0.5n 2n
    #|C_pkg 1p 0.5p 2p
    #|[Pin]
    #|1 A M1
    #|[Model] M1
    #|Model_type Input
    #|C_comp 2p 1p 3p
    #|[Voltage Range] 3.3 3.0 3.6
    #|[GND Clamp]
    #|-3.3 -0.2 -0.15 -0.25
    #|0.0 0.0 0.0 0.0
    #|3.3 0.0 0.0 0.0
    #|[End]
    #|
  // Add UTF-8 BOM + CRLF
  let crlf = "\u{FEFF}" + custom.replace_all(old="\n", new="\r\n")
  let parsed = @ibis.parse_ibis(crlf).unwrap()
  assert_eq(parsed.header.comment_char, '!')
  assert_eq(parsed.header.ibis_ver, "4.2")
  assert_eq(parsed.models[0].name, "M1")

  // Round-trip preserving custom comment char
  let rt = @ibis.parse_ibis(@ibis.format_ibis(parsed)).unwrap()
  assert_eq(rt, parsed)

  // Encode same ASCII text as UTF-16 LE with BOM and verify byte parser succeeds
  let chars = custom.to_array()
  let le_arr : Array[Byte] = [b'\xFF', b'\xFE']
  let be_arr : Array[Byte] = [b'\xFE', b'\xFF']
  for c in chars {
    let code = c.to_int()
    le_arr.push((code & 0xFF).to_byte())
    le_arr.push(((code >> 8) & 0xFF).to_byte())
    be_arr.push(((code >> 8) & 0xFF).to_byte())
    be_arr.push((code & 0xFF).to_byte())
  }
  let p_le = @ibis.parse_ibis_bytes(Bytes::from_array(le_arr)).unwrap()
  let p_be = @ibis.parse_ibis_bytes(Bytes::from_array(be_arr)).unwrap()
  assert_eq(p_le, parsed)
  assert_eq(p_be, parsed)

  // Invalid UTF-8 byte sequence must fail closed (never silently insert U+FFFD)
  let bad_utf8 = Bytes::from_array([b'\xFF', b'\x20', b'\x80'])
  assert_true(@ibis.parse_ibis_bytes(bad_utf8) is Err(InvalidEncoding(_, _)))
}

///|
test "fail-closed parser rejections: missing [End], unknown keyword, non-monotonic axis, bad pin ref" {
  // 1. Missing [End]
  let no_end = sample_minimal_ibis().replace_all(old="[End]", new="")
  assert_true(@ibis.parse_ibis(no_end) is Err(MissingRequiredSection("[End]")))

  // 2. Unsupported semantic keyword must fail closed with line number
  let bad_kw = sample_minimal_ibis().replace_all(
    old="[End]",
    new="[Algorithmic Model]\nExecutable linux_gcc64 foo.so foo.ami\n[End]",
  )
  assert_true(@ibis.parse_ibis(bad_kw) is Err(UnsupportedKeyword(_, _)))

  // 3. Non-monotonic V-t time axis must fail closed
  let bad_vt = sample_minimal_ibis().replace_all(
    old="1.0ns     2.1V",
    new="400ps     2.1V",
  )
  assert_true(@ibis.parse_ibis(bad_vt) is Err(NonMonotonicAxis(_, _)))

  // 4. Unreferenced [Pin] model name must fail closed by default
  let bad_ref = sample_minimal_ibis().replace_all(
    old="1      DQ0          MINI_IO",
    new="1      DQ0          NON_EXISTENT_MODEL",
  )
  assert_true(@ibis.parse_ibis(bad_ref) is Err(InvalidModelReference(_, _)))
  // While check_pin_refs=false permits parsing for auditor inspection
  assert_true(@ibis.parse_ibis(bad_ref, check_pin_refs=false) is Ok(_))

  // 5. Invalid [Comment Char] directive must fail closed
  let bad_cc = "[IBIS Ver] 5.1\n[Comment Char] A_char\n[End]\n"
  assert_true(@ibis.parse_ibis(bad_cc) is Err(SyntaxError(2, _)))
}
