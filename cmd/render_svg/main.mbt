///|
/// Render a complete zero-dependency 3-panel Signal Integrity SVG dashboard to stdout.
fn main {
  match @ibis.load_builtin_fixture("cmos33_io") {
    Err(e) => println(ToJson::to_json(e).stringify())
    Ok(file) =>
      match
        @ibis.render_si_svg(
          file,
          "CMOS33_IO",
          "CMOS33_IN",
          bergeron_config=@ibis.BergeronConfig::default(edge=Rising, corner=Typ),
        ) {
        Ok(svg) => println(svg)
        Err(e) => println(ToJson::to_json(e).stringify())
      }
  }
}
