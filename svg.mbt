///|
fn xml_escape(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    match c {
      '&' => sb.write_string("&amp;")
      '<' => sb.write_string("&lt;")
      '>' => sb.write_string("&gt;")
      '"' => sb.write_string("&quot;")
      '\'' => sb.write_string("&#39;")
      _ => sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
fn fmt_fixed(v : Double, decimals : Int32) -> String {
  if v.is_nan() {
    return "NaN"
  }
  if v.is_inf() {
    return if v < 0.0 { "-Inf" } else { "Inf" }
  }
  let neg = v < 0.0
  let mut scale = 1.0
  for _ in 0..<decimals {
    scale = scale * 10.0
  }
  let scaled = @math.round(abs_f(v) * scale).to_int64()
  let mut div : Int64 = 1
  for _ in 0..<decimals {
    div = div * 10
  }
  let whole = scaled / div
  let frac = scaled % div
  let sb = StringBuilder()
  if neg && (whole > 0 || frac > 0) {
    sb.write_char('-')
  }
  sb.write_string(whole.to_string())
  if decimals > 0 {
    sb.write_char('.')
    let f_str = frac.to_string()
    let pad = decimals - f_str.length()
    for _ in 0..<pad {
      sb.write_char('0')
    }
    sb.write_string(f_str)
  }
  sb.to_string()
}

///|
fn map_x(
  v : Double,
  vmin : Double,
  vmax : Double,
  x0 : Double,
  w : Double,
) -> Double {
  let span = if vmax > vmin { vmax - vmin } else { 1.0 }
  x0 + (v - vmin) / span * w
}

///|
fn map_y(
  v : Double,
  vmin : Double,
  vmax : Double,
  y0 : Double,
  h : Double,
) -> Double {
  let span = if vmax > vmin { vmax - vmin } else { 1.0 }
  y0 + h - (v - vmin) / span * h
}

///|
fn write_polyline(
  sb : StringBuilder,
  xs : Array[Double],
  ys : Array[Double],
  color : String,
  width : String,
  dash : String,
) -> Unit {
  if xs.length() < 2 {
    return
  }
  sb.write_string("<polyline fill=\"none\" stroke=\"")
  sb.write_string(color)
  sb.write_string("\" stroke-width=\"")
  sb.write_string(width)
  if dash != "" {
    sb.write_string("\" stroke-dasharray=\"")
    sb.write_string(dash)
  }
  sb.write_string("\" points=\"")
  for i in 0..<xs.length() {
    if i > 0 {
      sb.write_char(' ')
    }
    sb.write_string(fmt_fixed(xs[i], 1))
    sb.write_char(',')
    sb.write_string(fmt_fixed(ys[i], 1))
  }
  sb.write_string("\"/>\n")
}

///|
/// Render a self-contained pure-MoonBit 3-panel Signal Integrity SVG engineering dashboard:
/// - Panel 1 (Top-Left): Combined I-V curves (`Pulldown+Clamps`, `Pullup+Clamps`, `Clamps`) + 50-ohm DC load lines & Brent intersections.
/// - Panel 2 (Top-Right): `[Rising Waveform]` & `[Falling Waveform]` V-t curves with exact DC steady-state endpoint markers.
/// - Panel 3 (Bottom): 3-corner (`Typ`/`Min`/`Max`) Bergeron lossless transmission-line reflection waveforms with `Vinh`/`Vinl` bands.
pub fn render_si_svg(
  file : IbisFile,
  driver_model_name : String,
  receiver_model_name : String,
  bergeron_config~ : BergeronConfig = BergeronConfig::default(),
  title~ : String = "",
) -> Result[String, IbisError] {
  let driver = match file.find_model(driver_model_name) {
    Some(m) => m
    None =>
      return Err(
        InvalidModelReference(
          driver_model_name,
          "Driver [Model] '" + driver_model_name + "' not found",
        ),
      )
  }
  let receiver = match file.find_model(receiver_model_name) {
    Some(m) => m
    None =>
      return Err(
        InvalidModelReference(
          receiver_model_name,
          "Receiver [Model] '" + receiver_model_name + "' not found",
        ),
      )
  }
  let berg_corners = match
    simulate_bergeron_all_corners(
      driver,
      receiver,
      bergeron_config.z0_ohm,
      bergeron_config.td_s,
      bergeron_config.bounces,
      bergeron_config.edge,
      rx_r_term_ohm=bergeron_config.rx_r_term_ohm,
      rx_v_term_v=bergeron_config.rx_v_term_v,
      settle_band_v=bergeron_config.settle_band_v,
    ) {
    Ok(arr) => arr
    Err(e) => return Err(e)
  }
  let berg_typ = berg_corners[0]
  let berg_min = berg_corners[1]
  let berg_max = berg_corners[2]
  let cert = audit_ibis(file)

  let vcc = max_f(abs_f(model_supply_voltage(driver, Typ)), 1.0)
  let chart_title = if title != "" {
    title
  } else {
    "MoonBit IBIS SI Dashboard — " +
    file.header.file_name +
    " (" +
    driver.name +
    " -> " +
    receiver.name +
    ")"
  }

  let sb = StringBuilder()
  sb.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 1160 760\" width=\"1160\" height=\"760\" font-family=\"ui-sans-serif, system-ui, -apple-system, Segoe UI, Roboto, sans-serif\">\n",
  )
  sb.write_string("<rect width=\"1160\" height=\"760\" fill=\"#0f172a\"/>\n")

  // Header Banner
  sb.write_string(
    "<rect x=\"20\" y=\"16\" width=\"1120\" height=\"56\" rx=\"10\" fill=\"#1e293b\" stroke=\"#334155\"/>\n",
  )
  sb.write_string(
    "<text x=\"36\" y=\"42\" fill=\"#f8fafc\" font-size=\"17\" font-weight=\"700\">",
  )
  sb.write_string(xml_escape(chart_title))
  sb.write_string("</text>\n")
  let badge_color = if cert.certified { "#10b981" } else { "#ef4444" }
  let badge_label = if cert.certified {
    "IBISCHK PASS"
  } else {
    "IBISCHK FAIL (" + cert.error_count.to_string() + " ERR)"
  }
  sb.write_string(
    "<rect x=\"950\" y=\"28\" width=\"174\" height=\"30\" rx=\"6\" fill=\"" +
    badge_color +
    "\"/>\n",
  )
  sb.write_string(
    "<text x=\"1037\" y=\"48\" text-anchor=\"middle\" fill=\"#0f172a\" font-size=\"12\" font-weight=\"700\">" +
    xml_escape(badge_label) +
    "</text>\n",
  )
  sb.write_string(
    "<text x=\"36\" y=\"62\" fill=\"#94a3b8\" font-size=\"11\">IBIS v" +
    xml_escape(file.header.ibis_ver) +
    " | Z0=" +
    fmt_fixed(bergeron_config.z0_ohm, 1) +
    " ohm | Td=" +
    fmt_fixed(bergeron_config.td_s * 1.0e9, 2) +
    " ns | Max V-t DC Residual: " +
    fmt_fixed(cert.max_vt_endpoint_err_pct, 2) +
    "% (" +
    fmt_fixed(cert.max_vt_endpoint_err_v * 1000.0, 2) +
    " mV)</text>\n",
  )

  // ================= PANEL 1: Combined I-V + DC Load Lines =================
  let p1x = 76.0
  let p1y = 122.0
  let p1w = 480.0
  let p1h = 230.0
  sb.write_string(
    "<rect x=\"20\" y=\"88\" width=\"552\" height=\"300\" rx=\"10\" fill=\"#1e293b\" stroke=\"#334155\"/>\n",
  )
  sb.write_string(
    "<text x=\"36\" y=\"110\" fill=\"#e2e8f0\" font-size=\"13\" font-weight=\"600\">1. Combined Driver I-V Curves &amp; 50-ohm DC Load Lines (Typ)</text>\n",
  )
  sb.write_string(
    "<rect x=\"76\" y=\"122\" width=\"480\" height=\"230\" fill=\"#0b1120\" stroke=\"#334155\"/>\n",
  )

  let iv_vmin = -0.5 * vcc
  let iv_vmax = 1.5 * vcc
  let iv_steps = 80
  let iv_vs : Array[Double] = []
  let i_low : Array[Double] = []
  let i_high : Array[Double] = []
  let i_hiz : Array[Double] = []
  let mut i_min = -0.05
  let mut i_max = 0.05
  for k in 0..<=iv_steps {
    let v = iv_vmin + (iv_vmax - iv_vmin) * k.to_double() / iv_steps.to_double()
    iv_vs.push(v)
    let il = eval_buffer_current(driver, v, Low, Typ)
    let ih = eval_buffer_current(driver, v, High, Typ)
    let iz = eval_buffer_current(driver, v, HiZ, Typ)
    i_low.push(il)
    i_high.push(ih)
    i_hiz.push(iz)
    i_min = min_f(i_min, min_f(il, min_f(ih, iz)))
    i_max = max_f(i_max, max_f(il, max_f(ih, iz)))
  }
  // Clamp visual Y-axis to readable +/- 220 mA envelope if clamps explode at extremes
  let i_lo_plot = max_f(i_min, -0.22)
  let i_hi_plot = min_f(i_max, 0.22)

  // Grid lines for Panel 1
  for g in 0..<=4 {
    let gy = p1y + p1h * g.to_double() / 4.0
    let val_ma = (i_hi_plot - (i_hi_plot - i_lo_plot) * g.to_double() / 4.0) *
      1000.0
    sb.write_string(
      "<line x1=\"76\" y1=\"" +
      fmt_fixed(gy, 1) +
      "\" x2=\"556\" y2=\"" +
      fmt_fixed(gy, 1) +
      "\" stroke=\"#1e293b\" stroke-width=\"1\"/>\n",
    )
    sb.write_string(
      "<text x=\"70\" y=\"" +
      fmt_fixed(gy + 4.0, 1) +
      "\" text-anchor=\"end\" fill=\"#94a3b8\" font-size=\"10\">" +
      fmt_fixed(val_ma, 0) +
      "mA</text>\n",
    )
  }
  for g in 0..<=4 {
    let gx = p1x + p1w * g.to_double() / 4.0
    let val_v = iv_vmin + (iv_vmax - iv_vmin) * g.to_double() / 4.0
    sb.write_string(
      "<line x1=\"" +
      fmt_fixed(gx, 1) +
      "\" y1=\"122\" x2=\"" +
      fmt_fixed(gx, 1) +
      "\" y2=\"352\" stroke=\"#1e293b\" stroke-width=\"1\"/>\n",
    )
    sb.write_string(
      "<text x=\"" +
      fmt_fixed(gx, 1) +
      "\" y=\"367\" text-anchor=\"middle\" fill=\"#94a3b8\" font-size=\"10\">" +
      fmt_fixed(val_v, 2) +
      "V</text>\n",
    )
  }
  let y_zero = map_y(0.0, i_lo_plot, i_hi_plot, p1y, p1h)
  sb.write_string(
    "<line x1=\"76\" y1=\"" +
    fmt_fixed(y_zero, 1) +
    "\" x2=\"556\" y2=\"" +
    fmt_fixed(y_zero, 1) +
    "\" stroke=\"#475569\" stroke-dasharray=\"4,3\"/>\n",
  )

  let px_iv : Array[Double] = []
  let py_low : Array[Double] = []
  let py_high : Array[Double] = []
  let py_hiz : Array[Double] = []
  let py_load0 : Array[Double] = []
  let py_loadv : Array[Double] = []
  for k in 0..<=iv_steps {
    let v = iv_vs[k]
    px_iv.push(map_x(v, iv_vmin, iv_vmax, p1x, p1w))
    py_low.push(
      map_y(
        max_f(min_f(i_low[k], i_hi_plot), i_lo_plot),
        i_lo_plot,
        i_hi_plot,
        p1y,
        p1h,
      ),
    )
    py_high.push(
      map_y(
        max_f(min_f(i_high[k], i_hi_plot), i_lo_plot),
        i_lo_plot,
        i_hi_plot,
        p1y,
        p1h,
      ),
    )
    py_hiz.push(
      map_y(
        max_f(min_f(i_hiz[k], i_hi_plot), i_lo_plot),
        i_lo_plot,
        i_hi_plot,
        p1y,
        p1h,
      ),
    )
    // Load line: I_buf = -(V - V_term) / 50
    let l0 = max_f(min_f(-v / 50.0, i_hi_plot), i_lo_plot)
    let lv = max_f(min_f((vcc - v) / 50.0, i_hi_plot), i_lo_plot)
    py_load0.push(map_y(l0, i_lo_plot, i_hi_plot, p1y, p1h))
    py_loadv.push(map_y(lv, i_lo_plot, i_hi_plot, p1y, p1h))
  }
  write_polyline(sb, px_iv, py_load0, "#64748b", "1.2", "5,4")
  write_polyline(sb, px_iv, py_loadv, "#94a3b8", "1.2", "5,4")
  write_polyline(sb, px_iv, py_hiz, "#f59e0b", "1.4", "3,3")
  write_polyline(sb, px_iv, py_low, "#38bdf8", "2.2", "")
  write_polyline(sb, px_iv, py_high, "#34d399", "2.2", "")

  // Highlight exact Brent DC operating points on 50-ohm load lines (explicitly annotate any solver failure)
  let p1_diag : Array[String] = []
  match solve_dc_operating_point(driver, High, Typ, 50.0, 0.0) {
    Ok(pt) => {
      let cx = map_x(pt.v_pin_v, iv_vmin, iv_vmax, p1x, p1w)
      let cy = map_y(
        max_f(min_f(pt.i_pin_a, i_hi_plot), i_lo_plot),
        i_lo_plot,
        i_hi_plot,
        p1y,
        p1h,
      )
      sb.write_string(
        "<circle cx=\"" +
        fmt_fixed(cx, 1) +
        "\" cy=\"" +
        fmt_fixed(cy, 1) +
        "\" r=\"4.5\" fill=\"#34d399\" stroke=\"#0f172a\" stroke-width=\"1.5\"/>\n",
      )
    }
    Err(e) =>
      p1_diag.push(
        "High 50-ohm DC Q-point unavailable: " + ToJson::to_json(e).stringify(),
      )
  }
  match solve_dc_operating_point(driver, Low, Typ, 50.0, vcc) {
    Ok(pt) => {
      let cx = map_x(pt.v_pin_v, iv_vmin, iv_vmax, p1x, p1w)
      let cy = map_y(
        max_f(min_f(pt.i_pin_a, i_hi_plot), i_lo_plot),
        i_lo_plot,
        i_hi_plot,
        p1y,
        p1h,
      )
      sb.write_string(
        "<circle cx=\"" +
        fmt_fixed(cx, 1) +
        "\" cy=\"" +
        fmt_fixed(cy, 1) +
        "\" r=\"4.5\" fill=\"#38bdf8\" stroke=\"#0f172a\" stroke-width=\"1.5\"/>\n",
      )
    }
    Err(e) =>
      p1_diag.push(
        "Low 50-ohm DC Q-point unavailable: " + ToJson::to_json(e).stringify(),
      )
  }
  for di in 0..<p1_diag.length() {
    let dy = p1y + 16.0 + di.to_double() * 14.0
    sb.write_string(
      "<text x=\"84\" y=\"" +
      fmt_fixed(dy, 1) +
      "\" fill=\"#f87171\" font-size=\"10\">! " +
      xml_escape(p1_diag[di]) +
      "</text>\n",
    )
  }
  sb.write_string(
    "<text x=\"80\" y=\"381\" fill=\"#38bdf8\" font-size=\"10\">■ Pulldown+Clamps</text>" +
    "<text x=\"195\" y=\"381\" fill=\"#34d399\" font-size=\"10\">■ Pullup+Clamps</text>" +
    "<text x=\"305\" y=\"381\" fill=\"#f59e0b\" font-size=\"10\">┅ Clamps</text>" +
    "<text x=\"375\" y=\"381\" fill=\"#94a3b8\" font-size=\"10\">┅ 50Ω Load Lines &amp; DC Q-Points</text>\n",
  )

  // ================= PANEL 2: V-t Waveforms + DC Endpoint Markers =================
  let p2x = 644.0
  let p2y = 122.0
  let p2w = 480.0
  let p2h = 230.0
  sb.write_string(
    "<rect x=\"588\" y=\"88\" width=\"552\" height=\"300\" rx=\"10\" fill=\"#1e293b\" stroke=\"#334155\"/>\n",
  )
  sb.write_string(
    "<text x=\"604\" y=\"110\" fill=\"#e2e8f0\" font-size=\"13\" font-weight=\"600\">2. Switching V-t Waveforms &amp; DC Steady-State Endpoints</text>\n",
  )
  sb.write_string(
    "<rect x=\"644\" y=\"122\" width=\"480\" height=\"230\" fill=\"#0b1120\" stroke=\"#334155\"/>\n",
  )

  let mut vt_tmax = 1.0e-9
  let mut vt_vmin = 0.0
  let mut vt_vmax = vcc * 1.1
  let all_wfs : Array[WaveformTable] = []
  for w in driver.rising_waveforms {
    all_wfs.push(w)
  }
  for w in driver.falling_waveforms {
    all_wfs.push(w)
  }
  for w in all_wfs {
    for pt in w.points {
      vt_tmax = max_f(vt_tmax, pt.time)
      for c in Corner::all() {
        let v = pt.voltage_at(c)
        vt_vmin = min_f(vt_vmin, v)
        vt_vmax = max_f(vt_vmax, v)
      }
    }
  }
  vt_vmin = vt_vmin - 0.15
  vt_vmax = vt_vmax + 0.15

  for g in 0..<=4 {
    let gy = p2y + p2h * g.to_double() / 4.0
    let val_v = vt_vmax - (vt_vmax - vt_vmin) * g.to_double() / 4.0
    sb.write_string(
      "<line x1=\"644\" y1=\"" +
      fmt_fixed(gy, 1) +
      "\" x2=\"1124\" y2=\"" +
      fmt_fixed(gy, 1) +
      "\" stroke=\"#1e293b\"/>\n",
    )
    sb.write_string(
      "<text x=\"638\" y=\"" +
      fmt_fixed(gy + 4.0, 1) +
      "\" text-anchor=\"end\" fill=\"#94a3b8\" font-size=\"10\">" +
      fmt_fixed(val_v, 2) +
      "V</text>\n",
    )
    let gx = p2x + p2w * g.to_double() / 4.0
    let val_ns = vt_tmax * 1.0e9 * g.to_double() / 4.0
    sb.write_string(
      "<line x1=\"" +
      fmt_fixed(gx, 1) +
      "\" y1=\"122\" x2=\"" +
      fmt_fixed(gx, 1) +
      "\" y2=\"352\" stroke=\"#1e293b\"/>\n",
    )
    sb.write_string(
      "<text x=\"" +
      fmt_fixed(gx, 1) +
      "\" y=\"367\" text-anchor=\"middle\" fill=\"#94a3b8\" font-size=\"10\">" +
      fmt_fixed(val_ns, 2) +
      "ns</text>\n",
    )
  }

  let p2_diag : Array[String] = []
  for w in all_wfs {
    let col = match w.edge {
      Rising => "#34d399"
      Falling => "#f472b6"
    }
    let xs_t : Array[Double] = []
    let ys_typ : Array[Double] = []
    let ys_min : Array[Double] = []
    let ys_max : Array[Double] = []
    for pt in w.points {
      xs_t.push(map_x(pt.time, 0.0, vt_tmax, p2x, p2w))
      ys_typ.push(map_y(pt.voltage_at(Typ), vt_vmin, vt_vmax, p2y, p2h))
      ys_min.push(map_y(pt.voltage_at(Min), vt_vmin, vt_vmax, p2y, p2h))
      ys_max.push(map_y(pt.voltage_at(Max), vt_vmin, vt_vmax, p2y, p2h))
    }
    write_polyline(sb, xs_t, ys_min, col, "1.0", "3,3")
    write_polyline(sb, xs_t, ys_max, col, "1.0", "3,3")
    write_polyline(sb, xs_t, ys_typ, col, "2.2", "")

    // Draw exact Brent DC steady-state endpoint markers (Typ), annotating any solver error
    let (s_st, e_st) = match w.edge {
      Rising => (Low, High)
      Falling => (High, Low)
    }
    let r_dut = match w.r_dut {
      Some(v) => v
      None => 0.0
    }
    match
      solve_waveform_dc_endpoint(
        driver,
        s_st,
        Typ,
        w.r_fixture,
        w.v_fixture,
        r_dut~,
      ) {
      Ok(vdc) => {
        let mx = map_x(w.points[0].time, 0.0, vt_tmax, p2x, p2w)
        let my = map_y(vdc, vt_vmin, vt_vmax, p2y, p2h)
        sb.write_string(
          "<rect x=\"" +
          fmt_fixed(mx - 3.5, 1) +
          "\" y=\"" +
          fmt_fixed(my - 3.5, 1) +
          "\" width=\"7\" height=\"7\" fill=\"#fbbf24\" stroke=\"#0f172a\"/>\n",
        )
      }
      Err(e) =>
        p2_diag.push(
          "V-t start DC solve error: " + ToJson::to_json(e).stringify(),
        )
    }
    match
      solve_waveform_dc_endpoint(
        driver,
        e_st,
        Typ,
        w.r_fixture,
        w.v_fixture,
        r_dut~,
      ) {
      Ok(vdc) => {
        let mx = map_x(
          w.points[w.points.length() - 1].time,
          0.0,
          vt_tmax,
          p2x,
          p2w,
        )
        let my = map_y(vdc, vt_vmin, vt_vmax, p2y, p2h)
        sb.write_string(
          "<rect x=\"" +
          fmt_fixed(mx - 3.5, 1) +
          "\" y=\"" +
          fmt_fixed(my - 3.5, 1) +
          "\" width=\"7\" height=\"7\" fill=\"#fbbf24\" stroke=\"#0f172a\"/>\n",
        )
      }
      Err(e) =>
        p2_diag.push(
          "V-t end DC solve error: " + ToJson::to_json(e).stringify(),
        )
    }
  }
  for di in 0..<p2_diag.length() {
    let dy = p2y + 16.0 + di.to_double() * 14.0
    sb.write_string(
      "<text x=\"652\" y=\"" +
      fmt_fixed(dy, 1) +
      "\" fill=\"#f87171\" font-size=\"10\">! " +
      xml_escape(p2_diag[di]) +
      "</text>\n",
    )
  }
  sb.write_string(
    "<text x=\"648\" y=\"381\" fill=\"#34d399\" font-size=\"10\">■ Rising V-t (Typ/Min/Max)</text>" +
    "<text x=\"800\" y=\"381\" fill=\"#f472b6\" font-size=\"10\">■ Falling V-t</text>" +
    "<text x=\"890\" y=\"381\" fill=\"#fbbf24\" font-size=\"10\">◆ Exact Brent DC Endpoints</text>\n",
  )

  // ================= PANEL 3: 3-Corner Bergeron Reflection Lattice =================
  let p3x = 76.0
  let p3y = 438.0
  let p3w = 1048.0
  let p3h = 250.0
  sb.write_string(
    "<rect x=\"20\" y=\"404\" width=\"1120\" height=\"340\" rx=\"10\" fill=\"#1e293b\" stroke=\"#334155\"/>\n",
  )
  let edge_lbl = match bergeron_config.edge {
    Rising => "Rising"
    Falling => "Falling"
  }
  sb.write_string(
    "<text x=\"36\" y=\"426\" fill=\"#e2e8f0\" font-size=\"13\" font-weight=\"600\">3. Lossless Transmission-Line Bergeron Reflection Waveforms (" +
    edge_lbl +
    " Edge, Z0=" +
    fmt_fixed(bergeron_config.z0_ohm, 1) +
    " ohm, Td=" +
    fmt_fixed(bergeron_config.td_s * 1.0e9, 2) +
    " ns, Typ/Min/Max)</text>\n",
  )
  sb.write_string(
    "<rect x=\"76\" y=\"438\" width=\"1048\" height=\"250\" fill=\"#0b1120\" stroke=\"#334155\"/>\n",
  )

  let b_tmax = bergeron_config.bounces.to_double() * bergeron_config.td_s
  let mut b_vmin = min_f(
    berg_typ.v_rx_min_v,
    min_f(berg_min.v_rx_min_v, berg_max.v_rx_min_v),
  )
  let mut b_vmax = max_f(
    berg_typ.v_rx_max_v,
    max_f(berg_min.v_rx_max_v, berg_max.v_rx_max_v),
  )
  b_vmin = min_f(b_vmin, -0.2) - 0.2
  b_vmax = max_f(b_vmax, vcc + 0.2) + 0.2

  // Vinh / Vinl shaded uncertainty band
  match (receiver.vinl, receiver.vinh) {
    (Some(vl), Some(vh)) => {
      let y_hi = map_y(vh, b_vmin, b_vmax, p3y, p3h)
      let y_lo = map_y(vl, b_vmin, b_vmax, p3y, p3h)
      sb.write_string(
        "<rect x=\"76\" y=\"" +
        fmt_fixed(y_hi, 1) +
        "\" width=\"1048\" height=\"" +
        fmt_fixed(max_f(1.0, y_lo - y_hi), 1) +
        "\" fill=\"#f59e0b\" fill-opacity=\"0.12\"/>\n",
      )
      sb.write_string(
        "<line x1=\"76\" y1=\"" +
        fmt_fixed(y_hi, 1) +
        "\" x2=\"1124\" y2=\"" +
        fmt_fixed(y_hi, 1) +
        "\" stroke=\"#f59e0b\" stroke-dasharray=\"5,4\" stroke-width=\"1\"/>\n",
      )
      sb.write_string(
        "<line x1=\"76\" y1=\"" +
        fmt_fixed(y_lo, 1) +
        "\" x2=\"1124\" y2=\"" +
        fmt_fixed(y_lo, 1) +
        "\" stroke=\"#f59e0b\" stroke-dasharray=\"5,4\" stroke-width=\"1\"/>\n",
      )
      sb.write_string(
        "<text x=\"1118\" y=\"" +
        fmt_fixed(y_hi - 3.0, 1) +
        "\" text-anchor=\"end\" fill=\"#fbbf24\" font-size=\"10\">Vinh=" +
        fmt_fixed(vh, 2) +
        "V</text>\n",
      )
      sb.write_string(
        "<text x=\"1118\" y=\"" +
        fmt_fixed(y_lo + 11.0, 1) +
        "\" text-anchor=\"end\" fill=\"#fbbf24\" font-size=\"10\">Vinl=" +
        fmt_fixed(vl, 2) +
        "V</text>\n",
      )
    }
    (None, _) | (_, None) => ()
  }

  for g in 0..<=5 {
    let gy = p3y + p3h * g.to_double() / 5.0
    let val_v = b_vmax - (b_vmax - b_vmin) * g.to_double() / 5.0
    sb.write_string(
      "<line x1=\"76\" y1=\"" +
      fmt_fixed(gy, 1) +
      "\" x2=\"1124\" y2=\"" +
      fmt_fixed(gy, 1) +
      "\" stroke=\"#1e293b\"/>\n",
    )
    sb.write_string(
      "<text x=\"70\" y=\"" +
      fmt_fixed(gy + 4.0, 1) +
      "\" text-anchor=\"end\" fill=\"#94a3b8\" font-size=\"10\">" +
      fmt_fixed(val_v, 2) +
      "V</text>\n",
    )
  }
  for g in 0..<=6 {
    let gx = p3x + p3w * g.to_double() / 6.0
    let val_ns = b_tmax * 1.0e9 * g.to_double() / 6.0
    sb.write_string(
      "<line x1=\"" +
      fmt_fixed(gx, 1) +
      "\" y1=\"438\" x2=\"" +
      fmt_fixed(gx, 1) +
      "\" y2=\"688\" stroke=\"#1e293b\"/>\n",
    )
    sb.write_string(
      "<text x=\"" +
      fmt_fixed(gx, 1) +
      "\" y=\"703\" text-anchor=\"middle\" fill=\"#94a3b8\" font-size=\"10\">" +
      fmt_fixed(val_ns, 2) +
      "ns</text>\n",
    )
  }

  // Draw piecewise-constant step waveforms for receiver (Min, Max, Typ) and driver (Typ)
  let plot_step_trace = fn(
    res : BergeronResult,
    use_rx : Bool,
    color : String,
    width : String,
    dash : String,
  ) -> Unit {
    let xs : Array[Double] = []
    let ys : Array[Double] = []
    let mut prev_v = res.v_initial_v
    xs.push(map_x(0.0, 0.0, b_tmax, p3x, p3w))
    ys.push(map_y(prev_v, b_vmin, b_vmax, p3y, p3h))
    for b in res.bounces {
      let v = if use_rx { b.v_receiver_v } else { b.v_driver_v }
      let x = map_x(b.time_s, 0.0, b_tmax, p3x, p3w)
      xs.push(x)
      ys.push(map_y(prev_v, b_vmin, b_vmax, p3y, p3h))
      xs.push(x)
      ys.push(map_y(v, b_vmin, b_vmax, p3y, p3h))
      prev_v = v
    }
    write_polyline(sb, xs, ys, color, width, dash)
  }
  plot_step_trace(berg_typ, false, "#64748b", "1.4", "4,4")
  plot_step_trace(berg_min, true, "#60a5fa", "1.6", "5,3")
  plot_step_trace(berg_max, true, "#f87171", "1.8", "5,3")
  plot_step_trace(berg_typ, true, "#34d399", "2.6", "")

  sb.write_string(
    "<text x=\"80\" y=\"728\" fill=\"#34d399\" font-size=\"11\">■ RX Typ (Overshoot=" +
    fmt_fixed(berg_typ.overshoot_v * 1000.0, 1) +
    "mV, Undershoot=" +
    fmt_fixed(berg_typ.undershoot_v * 1000.0, 1) +
    "mV)</text>" +
    "<text x=\"460\" y=\"728\" fill=\"#f87171\" font-size=\"11\">┅ RX Max (Peak=" +
    fmt_fixed(berg_max.v_rx_max_v, 3) +
    "V, Clamp=" +
    fmt_fixed(berg_max.max_rx_clamp_current_a * 1000.0, 1) +
    "mA)</text>" +
    "<text x=\"805\" y=\"728\" fill=\"#60a5fa\" font-size=\"11\">┅ RX Min</text>" +
    "<text x=\"880\" y=\"728\" fill=\"#94a3b8\" font-size=\"11\">┅ DRV Typ</text>\n",
  )

  sb.write_string("</svg>\n")
  Ok(sb.to_string())
}

///|
/// Generate a complete, zero-dependency, single-file offline HTML Signal Integrity & IBISCHK Audit Report
/// embedding the interactive SVG dashboard, 3-corner DC operating points, V-t endpoint residual table,
/// Bergeron reflection metrics, and itemized physical compliance findings.
pub fn render_html_report(
  file : IbisFile,
  driver_model_name : String,
  receiver_model_name : String,
  audit_config~ : AuditConfig = AuditConfig::default(),
  bergeron_config~ : BergeronConfig = BergeronConfig::default(),
  title~ : String = "",
) -> Result[String, IbisError] {
  let driver = match file.find_model(driver_model_name) {
    Some(m) => m
    None =>
      return Err(
        InvalidModelReference(
          driver_model_name,
          "Driver [Model] '" + driver_model_name + "' not found",
        ),
      )
  }
  let receiver = match file.find_model(receiver_model_name) {
    Some(m) => m
    None =>
      return Err(
        InvalidModelReference(
          receiver_model_name,
          "Receiver [Model] '" + receiver_model_name + "' not found",
        ),
      )
  }
  let svg = match
    render_si_svg(
      file,
      driver_model_name,
      receiver_model_name,
      bergeron_config~,
      title~,
    ) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let cert = audit_ibis(file, config=audit_config)
  let berg_all = match
    simulate_bergeron_all_corners(
      driver,
      receiver,
      bergeron_config.z0_ohm,
      bergeron_config.td_s,
      bergeron_config.bounces,
      bergeron_config.edge,
      rx_r_term_ohm=bergeron_config.rx_r_term_ohm,
      rx_v_term_v=bergeron_config.rx_v_term_v,
      settle_band_v=bergeron_config.settle_band_v,
    ) {
    Ok(arr) => arr
    Err(e) => return Err(e)
  }

  let doc_title = if title != "" {
    title
  } else {
    "MoonBit IBIS Signal Integrity Audit Report — " + file.header.file_name
  }
  let sb = StringBuilder()
  sb.write_string("<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n")
  sb.write_string("<meta charset=\"utf-8\"/>\n")
  sb.write_string("<title>" + xml_escape(doc_title) + "</title>\n")
  sb.write_string(
    "<style>body{margin:0;padding:24px;background:#0b1120;color:#e2e8f0;font-family:ui-sans-serif,system-ui,-apple-system,Segoe UI,Roboto,sans-serif;line-height:1.5}" +
    ".wrap{max-width:1200px;margin:0 auto}h1,h2{color:#f8fafc}h2{margin-top:28px;border-bottom:1px solid #334155;padding-bottom:6px}" +
    ".badge{display:inline-block;padding:4px 12px;border-radius:6px;font-weight:700;font-size:13px;color:#0f172a}" +
    ".pass{background:#10b981}.fail{background:#ef4444}.warn{background:#f59e0b}" +
    ".cards{display:grid;grid-template-columns:repeat(4,1fr);gap:12px;margin:16px 0}" +
    ".card{background:#1e293b;border:1px solid #334155;border-radius:8px;padding:12px}" +
    ".card .k{font-size:12px;color:#94a3b8}.card .v{font-size:20px;font-weight:700;color:#f8fafc}" +
    "table{width:100%;border-collapse:collapse;margin:12px 0;font-size:13px;background:#1e293b;border-radius:8px;overflow:hidden}" +
    "th,td{padding:8px 10px;border-bottom:1px solid #334155;text-align:left}th{background:#0f172a;color:#94a3b8;font-weight:600}" +
    ".svg-box{background:#0f172a;border:1px solid #334155;border-radius:10px;padding:8px;overflow-x:auto}</style>\n",
  )
  sb.write_string("</head>\n<body>\n<div class=\"wrap\">\n")
  sb.write_string("<h1>" + xml_escape(doc_title) + "</h1>\n")
  let status_cls = if cert.certified { "pass" } else { "fail" }
  let status_txt = if cert.certified {
    "CERTIFIED PASS (0 Errors)"
  } else {
    "AUDIT FAILED (" + cert.error_count.to_string() + " Errors)"
  }
  sb.write_string(
    "<p><span class=\"badge " +
    status_cls +
    "\">" +
    xml_escape(status_txt) +
    "</span> &nbsp; IBIS v" +
    xml_escape(file.header.ibis_ver) +
    " &middot; Rev " +
    xml_escape(file.header.file_rev) +
    " &middot; Driver: <code>" +
    xml_escape(driver.name) +
    "</code> &rarr; Receiver: <code>" +
    xml_escape(receiver.name) +
    "</code></p>\n",
  )

  sb.write_string("<div class=\"cards\">\n")
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Models Audited</div><div class=\"v\">" +
    cert.models_audited.to_string() +
    "</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">I-V Curves Checked</div><div class=\"v\">" +
    cert.iv_curves_checked.to_string() +
    "</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">V-t Endpoints Checked</div><div class=\"v\">" +
    cert.vt_endpoints_checked.to_string() +
    "</div></div>\n",
  )
  sb.write_string(
    "<div class=\"card\"><div class=\"k\">Max V-t DC Residual</div><div class=\"v\">" +
    fmt_fixed(cert.max_vt_endpoint_err_pct, 2) +
    "%</div></div>\n",
  )
  sb.write_string("</div>\n")

  sb.write_string("<div class=\"svg-box\">\n")
  sb.write_string(svg)
  sb.write_string("</div>\n")

  // Bergeron 3-Corner Table
  sb.write_string(
    "<h2>3-Corner Bergeron Transmission-Line SI Summary</h2>\n<table><thead><tr>" +
    "<th>Corner</th><th>V_init (V)</th><th>V_steady (V)</th><th>RX Min / Max (V)</th>" +
    "<th>Overshoot (mV)</th><th>Undershoot (mV)</th><th>Peak RX Clamp (mA)</th><th>Ringback</th>" +
    "</tr></thead><tbody>\n",
  )
  for r in berg_all {
    let rb = if r.ringback_violation { "VIOLATION" } else { "PASS" }
    sb.write_string(
      "<tr><td>" +
      r.config.corner.label() +
      "</td><td>" +
      fmt_fixed(r.v_initial_v, 4) +
      "</td><td>" +
      fmt_fixed(r.v_steady_final_v, 4) +
      "</td><td>" +
      fmt_fixed(r.v_rx_min_v, 3) +
      " / " +
      fmt_fixed(r.v_rx_max_v, 3) +
      "</td><td>" +
      fmt_fixed(r.overshoot_v * 1000.0, 2) +
      "</td><td>" +
      fmt_fixed(r.undershoot_v * 1000.0, 2) +
      "</td><td>" +
      fmt_fixed(r.max_rx_clamp_current_a * 1000.0, 2) +
      "</td><td>" +
      rb +
      "</td></tr>\n",
    )
  }
  sb.write_string("</tbody></table>\n")

  // V-t Endpoint Residuals Table
  sb.write_string(
    "<h2>V-t vs I-V Exact DC Steady-State Endpoint Verification</h2>\n<table><thead><tr>" +
    "<th>Model</th><th>Edge</th><th>Corner</th><th>Fixture</th><th>Start Vt / DC (V)</th>" +
    "<th>End Vt / DC (V)</th><th>Max Err (%)</th><th>Status</th></tr></thead><tbody>\n",
  )
  for vr in cert.vt_residuals {
    let el = match vr.edge {
      Rising => "Rising"
      Falling => "Falling"
    }
    let st = if vr.passed { "PASS" } else { "FAIL" }
    sb.write_string(
      "<tr><td>" +
      xml_escape(vr.model_name) +
      "</td><td>" +
      el +
      " #" +
      vr.waveform_index.to_string() +
      "</td><td>" +
      vr.corner.label() +
      "</td><td>" +
      fmt_fixed(vr.r_fixture_ohm, 1) +
      "Ω @ " +
      fmt_fixed(vr.v_fixture_v, 2) +
      "V</td><td>" +
      fmt_fixed(vr.vt_start_v, 4) +
      " / " +
      fmt_fixed(vr.dc_start_v, 4) +
      "</td><td>" +
      fmt_fixed(vr.vt_end_v, 4) +
      " / " +
      fmt_fixed(vr.dc_end_v, 4) +
      "</td><td>" +
      fmt_fixed(max_f(vr.start_err_pct, vr.end_err_pct), 3) +
      "%</td><td>" +
      st +
      "</td></tr>\n",
    )
  }
  sb.write_string("</tbody></table>\n")

  // Findings Table
  sb.write_string("<h2>IBISCHK Compliance Findings</h2>\n")
  if cert.findings.length() == 0 {
    sb.write_string(
      "<p>Zero errors and zero warnings detected across all models and corners.</p>\n",
    )
  } else {
    sb.write_string(
      "<table><thead><tr><th>Severity</th><th>Code</th><th>Model</th><th>Corner</th><th>Diagnostic</th></tr></thead><tbody>\n",
    )
    for fd in cert.findings {
      let sev_s = match fd.severity {
        Error => "ERROR"
        Warning => "WARN"
        Info => "INFO"
      }
      sb.write_string(
        "<tr><td>" +
        sev_s +
        "</td><td><code>" +
        xml_escape(fd.code) +
        "</code></td><td>" +
        xml_escape(fd.model_name) +
        "</td><td>" +
        xml_escape(fd.corner) +
        "</td><td>" +
        xml_escape(fd.message) +
        "</td></tr>\n",
      )
    }
    sb.write_string("</tbody></table>\n")
  }

  sb.write_string("</div>\n</body>\n</html>\n")
  Ok(sb.to_string())
}
