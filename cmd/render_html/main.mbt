///|
/// Render a complete single-file offline HTML SI & IBISCHK Audit Report to stdout.
fn main {
  match @ibis.load_builtin_fixture("sstl18_fast") {
    Err(e) => println(ToJson::to_json(e).stringify())
    Ok(file) =>
      match
        @ibis.render_html_report(file, "SSTL18_FAST", "SSTL18_RX", bergeron_config={
          z0_ohm: 65.0,
          td_s: 0.8e-9,
          bounces: 14,
          edge: Rising,
          corner: Typ,
          rx_r_term_ohm: None,
          rx_v_term_v: None,
          settle_band_v: 0.05,
        }) {
        Ok(html) => println(html)
        Err(e) => println(ToJson::to_json(e).stringify())
      }
  }
}
