///|
fn write_triplet_line(
  sb : StringBuilder,
  prefix : String,
  tr : Triplet,
) -> Unit {
  sb.write_string(prefix)
  sb.write_string(format_ibis_double(tr.typ))
  sb.write_string("  ")
  sb.write_string(format_ibis_optional(tr.min))
  sb.write_string("  ")
  sb.write_string(format_ibis_optional(tr.max))
  sb.write_char('\n')
}

///|
fn write_ramp_ratio(sb : StringBuilder, r : RampRate) -> Unit {
  sb.write_string(format_ibis_double(r.dv))
  sb.write_char('/')
  sb.write_string(format_ibis_double(r.dt))
}

///|
fn write_ramp_triplet(
  sb : StringBuilder,
  label : String,
  rt : RampTriplet,
) -> Unit {
  sb.write_string(label)
  sb.write_string("  ")
  write_ramp_ratio(sb, rt.typ)
  sb.write_string("  ")
  match rt.min {
    Some(r) => write_ramp_ratio(sb, r)
    None => sb.write_string("NA")
  }
  sb.write_string("  ")
  match rt.max {
    Some(r) => write_ramp_ratio(sb, r)
    None => sb.write_string("NA")
  }
  sb.write_char('\n')
}

///|
fn write_iv_table(
  sb : StringBuilder,
  keyword : String,
  points : Array[IvPoint],
) -> Unit {
  if points.length() == 0 {
    return
  }
  sb.write_string(keyword)
  sb.write_char('\n')
  for pt in points {
    sb.write_string(format_ibis_double(pt.voltage))
    sb.write_string("  ")
    sb.write_string(format_ibis_double(pt.i_typ))
    sb.write_string("  ")
    sb.write_string(format_ibis_optional(pt.i_min))
    sb.write_string("  ")
    sb.write_string(format_ibis_optional(pt.i_max))
    sb.write_char('\n')
  }
  sb.write_char('\n')
}

///|
fn write_waveform(sb : StringBuilder, wf : WaveformTable) -> Unit {
  match wf.edge {
    Rising => sb.write_string("[Rising Waveform]\n")
    Falling => sb.write_string("[Falling Waveform]\n")
  }
  sb.write_string("R_fixture = ")
  sb.write_string(format_ibis_double(wf.r_fixture))
  sb.write_char('\n')
  sb.write_string("V_fixture = ")
  sb.write_string(format_ibis_double(wf.v_fixture))
  sb.write_char('\n')
  match wf.v_fixture_min {
    Some(v) => {
      sb.write_string("V_fixture_min = ")
      sb.write_string(format_ibis_double(v))
      sb.write_char('\n')
    }
    None => ()
  }
  match wf.v_fixture_max {
    Some(v) => {
      sb.write_string("V_fixture_max = ")
      sb.write_string(format_ibis_double(v))
      sb.write_char('\n')
    }
    None => ()
  }
  match wf.c_fixture {
    Some(v) => {
      sb.write_string("C_fixture = ")
      sb.write_string(format_ibis_double(v))
      sb.write_char('\n')
    }
    None => ()
  }
  match wf.l_fixture {
    Some(v) => {
      sb.write_string("L_fixture = ")
      sb.write_string(format_ibis_double(v))
      sb.write_char('\n')
    }
    None => ()
  }
  match wf.r_dut {
    Some(v) => {
      sb.write_string("R_dut = ")
      sb.write_string(format_ibis_double(v))
      sb.write_char('\n')
    }
    None => ()
  }
  match wf.l_dut {
    Some(v) => {
      sb.write_string("L_dut = ")
      sb.write_string(format_ibis_double(v))
      sb.write_char('\n')
    }
    None => ()
  }
  match wf.c_dut {
    Some(v) => {
      sb.write_string("C_dut = ")
      sb.write_string(format_ibis_double(v))
      sb.write_char('\n')
    }
    None => ()
  }
  for pt in wf.points {
    sb.write_string(format_ibis_double(pt.time))
    sb.write_string("  ")
    sb.write_string(format_ibis_double(pt.v_typ))
    sb.write_string("  ")
    sb.write_string(format_ibis_optional(pt.v_min))
    sb.write_string("  ")
    sb.write_string(format_ibis_optional(pt.v_max))
    sb.write_char('\n')
  }
  sb.write_char('\n')
}

///|
/// Serialize an `IbisFile` AST back to canonical ANSI/EIA-656 `.ibs` text for lossless round-trip I/O.
pub fn format_ibis(file : IbisFile) -> String {
  let sb = StringBuilder()
  let h = file.header
  sb.write_string("[IBIS Ver]  ")
  sb.write_string(h.ibis_ver)
  sb.write_char('\n')
  if h.comment_char != '|' {
    sb.write_string("[Comment Char]  ")
    sb.write_char(h.comment_char)
    sb.write_string("_char\n")
  }
  sb.write_string("[File Name]  ")
  sb.write_string(h.file_name)
  sb.write_char('\n')
  sb.write_string("[File Rev]  ")
  sb.write_string(h.file_rev)
  sb.write_char('\n')
  match h.date {
    Some(d) => {
      sb.write_string("[Date]  ")
      sb.write_string(d)
      sb.write_char('\n')
    }
    None => ()
  }
  match h.source {
    Some(s) => {
      sb.write_string("[Source]  ")
      sb.write_string(s)
      sb.write_char('\n')
    }
    None => ()
  }
  if h.notes.length() > 0 {
    sb.write_string("[Notes]\n")
    for line in h.notes {
      sb.write_string(line)
      sb.write_char('\n')
    }
  }
  if h.disclaimer.length() > 0 {
    sb.write_string("[Disclaimer]\n")
    for line in h.disclaimer {
      sb.write_string(line)
      sb.write_char('\n')
    }
  }
  match h.copyright {
    Some(c) => {
      sb.write_string("[Copyright]  ")
      sb.write_string(c)
      sb.write_char('\n')
    }
    None => ()
  }
  sb.write_char('\n')

  for comp in file.components {
    sb.write_string("[Component]  ")
    sb.write_string(comp.name)
    sb.write_char('\n')
    sb.write_string("[Manufacturer]  ")
    sb.write_string(comp.manufacturer)
    sb.write_char('\n')
    sb.write_string("[Package]\n")
    write_triplet_line(sb, "R_pkg  ", comp.package_spec.r_pkg)
    write_triplet_line(sb, "L_pkg  ", comp.package_spec.l_pkg)
    write_triplet_line(sb, "C_pkg  ", comp.package_spec.c_pkg)
    sb.write_char('\n')

    sb.write_string("[Pin]  signal_name  model_name  R_pin  L_pin  C_pin\n")
    for pin in comp.pins {
      sb.write_string(pin.pin_name)
      sb.write_string("  ")
      sb.write_string(pin.signal_name)
      sb.write_string("  ")
      sb.write_string(pin.model_name)
      if pin.r_pin is Some(_) || pin.l_pin is Some(_) || pin.c_pin is Some(_) {
        sb.write_string("  ")
        sb.write_string(format_ibis_optional(pin.r_pin))
        sb.write_string("  ")
        sb.write_string(format_ibis_optional(pin.l_pin))
        sb.write_string("  ")
        sb.write_string(format_ibis_optional(pin.c_pin))
      }
      sb.write_char('\n')
    }
    sb.write_char('\n')

    if comp.diff_pins.length() > 0 {
      sb.write_string(
        "[Diff Pin]  inv_pin  vdiff  tdelay_typ  tdelay_min  tdelay_max\n",
      )
      for dp in comp.diff_pins {
        sb.write_string(dp.pin_name)
        sb.write_string("  ")
        sb.write_string(dp.inv_pin)
        sb.write_string("  ")
        sb.write_string(format_ibis_optional(dp.vdiff))
        sb.write_string("  ")
        sb.write_string(format_ibis_optional(dp.tdelay_typ))
        sb.write_string("  ")
        sb.write_string(format_ibis_optional(dp.tdelay_min))
        sb.write_string("  ")
        sb.write_string(format_ibis_optional(dp.tdelay_max))
        sb.write_char('\n')
      }
      sb.write_char('\n')
    }
  }

  for ms in file.model_selectors {
    sb.write_string("[Model Selector]  ")
    sb.write_string(ms.name)
    sb.write_char('\n')
    for ent in ms.entries {
      sb.write_string(ent.model_name)
      if ent.description != "" {
        sb.write_string("  ")
        sb.write_string(ent.description)
      }
      sb.write_char('\n')
    }
    sb.write_char('\n')
  }

  for m in file.models {
    sb.write_string("[Model]  ")
    sb.write_string(m.name)
    sb.write_char('\n')
    sb.write_string("Model_type  ")
    sb.write_string(m.model_type.to_ibis_string())
    sb.write_char('\n')
    match m.polarity {
      Some(p) => {
        sb.write_string("Polarity  ")
        sb.write_string(p.to_ibis_string())
        sb.write_char('\n')
      }
      None => ()
    }
    match m.enable {
      Some(e) => {
        sb.write_string("Enable  ")
        sb.write_string(e.to_ibis_string())
        sb.write_char('\n')
      }
      None => ()
    }
    match m.vinl {
      Some(v) => {
        sb.write_string("Vinl = ")
        sb.write_string(format_ibis_double(v))
        sb.write_char('\n')
      }
      None => ()
    }
    match m.vinh {
      Some(v) => {
        sb.write_string("Vinh = ")
        sb.write_string(format_ibis_double(v))
        sb.write_char('\n')
      }
      None => ()
    }
    match m.vmeas {
      Some(v) => {
        sb.write_string("Vmeas = ")
        sb.write_string(format_ibis_double(v))
        sb.write_char('\n')
      }
      None => ()
    }
    match m.cref {
      Some(v) => {
        sb.write_string("Cref = ")
        sb.write_string(format_ibis_double(v))
        sb.write_char('\n')
      }
      None => ()
    }
    match m.rref {
      Some(v) => {
        sb.write_string("Rref = ")
        sb.write_string(format_ibis_double(v))
        sb.write_char('\n')
      }
      None => ()
    }
    match m.vref {
      Some(v) => {
        sb.write_string("Vref = ")
        sb.write_string(format_ibis_double(v))
        sb.write_char('\n')
      }
      None => ()
    }
    write_triplet_line(sb, "C_comp  ", m.c_comp)
    match m.c_comp_pullup {
      Some(tr) => write_triplet_line(sb, "C_comp_pullup  ", tr)
      None => ()
    }
    match m.c_comp_pulldown {
      Some(tr) => write_triplet_line(sb, "C_comp_pulldown  ", tr)
      None => ()
    }
    match m.c_comp_power_clamp {
      Some(tr) => write_triplet_line(sb, "C_comp_power_clamp  ", tr)
      None => ()
    }
    match m.c_comp_gnd_clamp {
      Some(tr) => write_triplet_line(sb, "C_comp_gnd_clamp  ", tr)
      None => ()
    }
    sb.write_char('\n')

    match m.model_spec {
      Some(ms) => {
        sb.write_string("[Model Spec]\n")
        match ms.vinl {
          Some(tr) => write_triplet_line(sb, "Vinl  ", tr)
          None => ()
        }
        match ms.vinh {
          Some(tr) => write_triplet_line(sb, "Vinh  ", tr)
          None => ()
        }
        match ms.vmeas {
          Some(tr) => write_triplet_line(sb, "Vmeas  ", tr)
          None => ()
        }
        match ms.vref {
          Some(tr) => write_triplet_line(sb, "Vref  ", tr)
          None => ()
        }
        match ms.cref {
          Some(tr) => write_triplet_line(sb, "Cref  ", tr)
          None => ()
        }
        match ms.rref {
          Some(tr) => write_triplet_line(sb, "Rref  ", tr)
          None => ()
        }
        match ms.s_overshoot_high {
          Some(tr) => write_triplet_line(sb, "S_overshoot_high  ", tr)
          None => ()
        }
        match ms.s_overshoot_low {
          Some(tr) => write_triplet_line(sb, "S_overshoot_low  ", tr)
          None => ()
        }
        match ms.d_overshoot_high {
          Some(tr) => write_triplet_line(sb, "D_overshoot_high  ", tr)
          None => ()
        }
        match ms.d_overshoot_low {
          Some(tr) => write_triplet_line(sb, "D_overshoot_low  ", tr)
          None => ()
        }
        match ms.d_overshoot_time {
          Some(tr) => write_triplet_line(sb, "D_overshoot_time  ", tr)
          None => ()
        }
        match ms.pulse_high {
          Some(tr) => write_triplet_line(sb, "Pulse_high  ", tr)
          None => ()
        }
        match ms.pulse_low {
          Some(tr) => write_triplet_line(sb, "Pulse_low  ", tr)
          None => ()
        }
        match ms.pulse_time {
          Some(tr) => write_triplet_line(sb, "Pulse_time  ", tr)
          None => ()
        }
        sb.write_char('\n')
      }
      None => ()
    }

    match m.temperature_range {
      Some(tr) => write_triplet_line(sb, "[Temperature Range]  ", tr)
      None => ()
    }
    match m.voltage_range {
      Some(tr) => write_triplet_line(sb, "[Voltage Range]  ", tr)
      None => ()
    }
    match m.pullup_reference {
      Some(tr) => write_triplet_line(sb, "[Pullup Reference]  ", tr)
      None => ()
    }
    match m.pulldown_reference {
      Some(tr) => write_triplet_line(sb, "[Pulldown Reference]  ", tr)
      None => ()
    }
    match m.power_clamp_reference {
      Some(tr) => write_triplet_line(sb, "[POWER Clamp Reference]  ", tr)
      None => ()
    }
    match m.gnd_clamp_reference {
      Some(tr) => write_triplet_line(sb, "[GND Clamp Reference]  ", tr)
      None => ()
    }
    sb.write_char('\n')

    write_iv_table(sb, "[Pulldown]", m.pulldown)
    write_iv_table(sb, "[Pullup]", m.pullup)
    write_iv_table(sb, "[GND Clamp]", m.gnd_clamp)
    write_iv_table(sb, "[POWER Clamp]", m.power_clamp)

    match m.ramp {
      Some(r) => {
        sb.write_string("[Ramp]\n")
        match r.dv_dt_r {
          Some(rt) => write_ramp_triplet(sb, "dV/dt_r", rt)
          None => ()
        }
        match r.dv_dt_f {
          Some(rt) => write_ramp_triplet(sb, "dV/dt_f", rt)
          None => ()
        }
        match r.r_load {
          Some(rl) => {
            sb.write_string("R_load = ")
            sb.write_string(format_ibis_double(rl))
            sb.write_char('\n')
          }
          None => ()
        }
        sb.write_char('\n')
      }
      None => ()
    }

    for wf in m.rising_waveforms {
      write_waveform(sb, wf)
    }
    for wf in m.falling_waveforms {
      write_waveform(sb, wf)
    }
  }

  sb.write_string("[End]\n")
  sb.to_string()
}
