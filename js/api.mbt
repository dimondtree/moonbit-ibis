///|
const SCHEMA_V1 : String = "moonbit.ibis.v1"

///|
fn error_envelope(e : @ibis.IbisError) -> Json {
  {
    "ok": ToJson::to_json(false),
    "schema": ToJson::to_json(SCHEMA_V1),
    "error": ToJson::to_json(e),
  }
}

///|
fn resolve_default_driver(file : @ibis.IbisFile, requested : String) -> String {
  if requested != "" {
    return requested
  }
  for m in file.models {
    if m.model_type.is_driver() {
      return m.name
    }
  }
  if file.models.length() > 0 {
    file.models[0].name
  } else {
    ""
  }
}

///|
fn resolve_default_receiver(
  file : @ibis.IbisFile,
  requested : String,
  driver_name : String,
) -> String {
  if requested != "" {
    return requested
  }
  for m in file.models {
    if m.model_type == Input {
      return m.name
    }
  }
  driver_name
}

///|
/// Return the `.ibs` text of a built-in synthetic fixture (or JSON error).
#export_name("builtin_fixture_json")
pub fn builtin_fixture_json(name : String) -> String {
  let out : Json = match @ibis.builtin_fixture_text(name) {
    Err(e) => error_envelope(e)
    Ok(text) =>
      {
        "ok": ToJson::to_json(true),
        "schema": ToJson::to_json(SCHEMA_V1),
        "fixture": ToJson::to_json(name),
        "ibis_text": ToJson::to_json(text),
      }
  }
  out.stringify()
}

///|
/// Parse and inspect an ANSI/EIA-656 `.ibs` file from raw UTF-8/UTF-16 bytes.
#export_name("inspect_ibis_bytes_json")
pub fn inspect_ibis_bytes_json(ibis_bytes : Bytes) -> String {
  let out : Json = match @ibis.parse_ibis_bytes(ibis_bytes) {
    Err(e) => error_envelope(e)
    Ok(file) =>
      {
        "ok": ToJson::to_json(true),
        "schema": ToJson::to_json(SCHEMA_V1),
        "summary": ToJson::to_json(file.summary()),
        "header": ToJson::to_json(file.header),
        "components": ToJson::to_json(file.components),
        "model_selectors": ToJson::to_json(file.model_selectors),
      }
  }
  out.stringify()
}

///|
/// Parse an `.ibs` file and serialize canonically via `format_ibis`, verifying round-trip equality.
#export_name("format_ibis_bytes_json")
pub fn format_ibis_bytes_json(ibis_bytes : Bytes) -> String {
  let out : Json = match @ibis.parse_ibis_bytes(ibis_bytes) {
    Err(e) => error_envelope(e)
    Ok(file) => {
      let formatted = @ibis.format_ibis(file)
      let exact = match @ibis.parse_ibis(formatted) {
        Ok(rt) => rt == file
        Err(_) => false
      }
      {
        "ok": ToJson::to_json(true),
        "schema": ToJson::to_json(SCHEMA_V1),
        "roundtrip_exact": ToJson::to_json(exact),
        "ibis_text": ToJson::to_json(formatted),
      }
    }
  }
  out.stringify()
}

///|
/// Run IBISCHK-style physical compliance audit on raw `.ibs` bytes.
#export_name("audit_ibis_bytes_json")
pub fn audit_ibis_bytes_json(
  ibis_bytes : Bytes,
  vt_tol_pct : Double,
  vt_tol_mv : Double,
  strict_sweep : Bool,
  check_pin_refs : Bool,
) -> String {
  let out : Json = match @ibis.parse_ibis_bytes(ibis_bytes, check_pin_refs~) {
    Err(e) => error_envelope(e)
    Ok(file) => {
      if vt_tol_pct.is_nan() || vt_tol_pct.is_inf() || vt_tol_pct <= 0.0 {
        return error_envelope(
          InvalidParameter("vt_tol_pct must be finite and > 0"),
        ).stringify()
      }
      if vt_tol_mv.is_nan() || vt_tol_mv.is_inf() || vt_tol_mv < 0.0 {
        return error_envelope(
          InvalidParameter("vt_tol_mv must be finite and >= 0"),
        ).stringify()
      }
      let base = @ibis.AuditConfig::default()
      let cfg : @ibis.AuditConfig = {
        ..base,
        vt_endpoint_error_pct: vt_tol_pct,
        vt_endpoint_abs_tol_v: vt_tol_mv * 1.0e-3,
        strict_sweep_coverage: strict_sweep,
      }
      let cert = @ibis.audit_ibis(file, config=cfg)
      {
        "ok": ToJson::to_json(true),
        "schema": ToJson::to_json(SCHEMA_V1),
        "audit": ToJson::to_json(cert),
      }
    }
  }
  out.stringify()
}

///|
/// Solve exact nonlinear DC load-line operating point(s) for a model and resistive termination.
#export_name("dc_point_bytes_json")
pub fn dc_point_bytes_json(
  ibis_bytes : Bytes,
  model_name : String,
  state_str : String,
  corner_str : String,
  r_load_ohm : Double,
  v_term_v : Double,
) -> String {
  let out : Json = match @ibis.parse_ibis_bytes(ibis_bytes) {
    Err(e) => error_envelope(e)
    Ok(file) => {
      let mname = resolve_default_driver(file, model_name)
      match file.find_model(mname) {
        None =>
          error_envelope(
            InvalidModelReference(mname, "Model '" + mname + "' not found"),
          )
        Some(model) =>
          match @ibis.DriveState::parse(state_str) {
            Err(e) => error_envelope(e)
            Ok(state) =>
              if corner_str == "all" || corner_str == "" {
                let pts : Array[Json] = []
                for c in @ibis.Corner::all() {
                  match
                    @ibis.solve_dc_operating_point(
                      model, state, c, r_load_ohm, v_term_v,
                    ) {
                    Ok(pt) => pts.push(ToJson::to_json(pt))
                    Err(e) => return error_envelope(e).stringify()
                  }
                }
                {
                  "ok": ToJson::to_json(true),
                  "schema": ToJson::to_json(SCHEMA_V1),
                  "model": ToJson::to_json(mname),
                  "points": Json::array(pts),
                }
              } else {
                match @ibis.Corner::parse(corner_str) {
                  Err(e) => error_envelope(e)
                  Ok(corner) =>
                    match
                      @ibis.solve_dc_operating_point(
                        model, state, corner, r_load_ohm, v_term_v,
                      ) {
                      Err(e) => error_envelope(e)
                      Ok(pt) =>
                        {
                          "ok": ToJson::to_json(true),
                          "schema": ToJson::to_json(SCHEMA_V1),
                          "point": ToJson::to_json(pt),
                        }
                    }
                }
              }
          }
      }
    }
  }
  out.stringify()
}

///|
/// Run lossless Bergeron transmission-line reflection simulation across one or all 3 PVT corners.
#export_name("simulate_bergeron_bytes_json")
pub fn simulate_bergeron_bytes_json(
  ibis_bytes : Bytes,
  driver_name : String,
  receiver_name : String,
  z0_ohm : Double,
  td_ns : Double,
  bounces : Int32,
  edge_str : String,
  corner_str : String,
  rx_r_term_ohm : Double,
  rx_v_term_v : Double,
) -> String {
  let out : Json = match @ibis.parse_ibis_bytes(ibis_bytes) {
    Err(e) => error_envelope(e)
    Ok(file) => {
      let dname = resolve_default_driver(file, driver_name)
      let rname = resolve_default_receiver(file, receiver_name, dname)
      match (file.find_model(dname), file.find_model(rname)) {
        (None, _) =>
          error_envelope(
            InvalidModelReference(
              dname,
              "Driver model '" + dname + "' not found",
            ),
          )
        (_, None) =>
          error_envelope(
            InvalidModelReference(
              rname,
              "Receiver model '" + rname + "' not found",
            ),
          )
        (Some(drv), Some(rx)) =>
          match @ibis.SwitchingEdge::parse(edge_str) {
            Err(e) => error_envelope(e)
            Ok(edge) => {
              let td_s = td_ns * 1.0e-9
              if rx_r_term_ohm.is_nan() ||
                rx_r_term_ohm.is_inf() ||
                rx_r_term_ohm < 0.0 {
                return error_envelope(
                  InvalidParameter(
                    "rx_r_term_ohm must be finite and >= 0 (0 = unterminated)",
                  ),
                ).stringify()
              }
              let rx_rt : Double? = if rx_r_term_ohm > 0.0 {
                Some(rx_r_term_ohm)
              } else {
                None
              }
              let rx_vt : Double? = if rx_r_term_ohm > 0.0 {
                Some(rx_v_term_v)
              } else {
                None
              }
              if corner_str == "all" || corner_str == "" {
                match
                  @ibis.simulate_bergeron_all_corners(
                    drv,
                    rx,
                    z0_ohm,
                    td_s,
                    bounces,
                    edge,
                    rx_r_term_ohm=rx_rt,
                    rx_v_term_v=rx_vt,
                  ) {
                  Err(e) => error_envelope(e)
                  Ok(results) =>
                    {
                      "ok": ToJson::to_json(true),
                      "schema": ToJson::to_json(SCHEMA_V1),
                      "results": ToJson::to_json(results),
                    }
                }
              } else {
                match @ibis.Corner::parse(corner_str) {
                  Err(e) => error_envelope(e)
                  Ok(corner) =>
                    match
                      @ibis.simulate_bergeron(drv, rx, {
                        z0_ohm,
                        td_s,
                        bounces,
                        edge,
                        corner,
                        rx_r_term_ohm: rx_rt,
                        rx_v_term_v: rx_vt,
                        settle_band_v: 0.05,
                      }) {
                      Err(e) => error_envelope(e)
                      Ok(res) =>
                        {
                          "ok": ToJson::to_json(true),
                          "schema": ToJson::to_json(SCHEMA_V1),
                          "result": ToJson::to_json(res),
                        }
                    }
                }
              }
            }
          }
      }
    }
  }
  out.stringify()
}

///|
/// Snapshot regression diff comparing two `.ibs` buffers across I-V, DC, V-t, and Bergeron metrics.
#export_name("diff_ibis_bytes_json")
pub fn diff_ibis_bytes_json(
  base_bytes : Bytes,
  cand_bytes : Bytes,
  v_tol_v : Double,
  i_tol_a : Double,
  z0_ohm : Double,
  td_ns : Double,
) -> String {
  let out : Json = match @ibis.parse_ibis_bytes(base_bytes) {
    Err(e) => error_envelope(e)
    Ok(base) =>
      match @ibis.parse_ibis_bytes(cand_bytes) {
        Err(e) => error_envelope(e)
        Ok(cand) =>
          match
            @ibis.diff_ibis(
              base,
              cand,
              v_tol_v~,
              i_tol_a~,
              z0_ohm~,
              td_s=td_ns * 1.0e-9,
            ) {
            Err(e) => error_envelope(e)
            Ok(report) =>
              {
                "ok": ToJson::to_json(true),
                "schema": ToJson::to_json(SCHEMA_V1),
                "diff": ToJson::to_json(report),
              }
          }
      }
  }
  out.stringify()
}

///|
/// Render a 3-panel SVG Signal Integrity dashboard from raw `.ibs` bytes (or JSON error).
#export_name("render_svg_bytes")
pub fn render_svg_bytes(
  ibis_bytes : Bytes,
  driver_name : String,
  receiver_name : String,
  z0_ohm : Double,
  td_ns : Double,
  bounces : Int32,
  edge_str : String,
  title : String,
) -> String {
  match @ibis.parse_ibis_bytes(ibis_bytes) {
    Err(e) => error_envelope(e).stringify()
    Ok(file) =>
      match @ibis.SwitchingEdge::parse(edge_str) {
        Err(e) => error_envelope(e).stringify()
        Ok(edge) => {
          let dname = resolve_default_driver(file, driver_name)
          let rname = resolve_default_receiver(file, receiver_name, dname)
          match
            @ibis.render_si_svg(
              file,
              dname,
              rname,
              bergeron_config={
                z0_ohm,
                td_s: td_ns * 1.0e-9,
                bounces,
                edge,
                corner: Typ,
                rx_r_term_ohm: None,
                rx_v_term_v: None,
                settle_band_v: 0.05,
              },
              title~,
            ) {
            Err(e) => error_envelope(e).stringify()
            Ok(svg) => svg
          }
        }
      }
  }
}

///|
/// Render a standalone offline HTML SI Audit Report from raw `.ibs` bytes (or JSON error).
#export_name("render_html_bytes")
pub fn render_html_bytes(
  ibis_bytes : Bytes,
  driver_name : String,
  receiver_name : String,
  z0_ohm : Double,
  td_ns : Double,
  bounces : Int32,
  edge_str : String,
  title : String,
) -> String {
  match @ibis.parse_ibis_bytes(ibis_bytes) {
    Err(e) => error_envelope(e).stringify()
    Ok(file) =>
      match @ibis.SwitchingEdge::parse(edge_str) {
        Err(e) => error_envelope(e).stringify()
        Ok(edge) => {
          let dname = resolve_default_driver(file, driver_name)
          let rname = resolve_default_receiver(file, receiver_name, dname)
          match
            @ibis.render_html_report(
              file,
              dname,
              rname,
              bergeron_config={
                z0_ohm,
                td_s: td_ns * 1.0e-9,
                bounces,
                edge,
                corner: Typ,
                rx_r_term_ohm: None,
                rx_v_term_v: None,
                settle_band_v: 0.05,
              },
              title~,
            ) {
            Err(e) => error_envelope(e).stringify()
            Ok(html) => html
          }
        }
      }
  }
}
