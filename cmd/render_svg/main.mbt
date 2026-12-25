///|
/// Render a complete zero-dependency 3-panel Signal Integrity SVG dashboard to stdout.
fn main {
  let file = @ibis.load_builtin_fixture("cmos33_io").unwrap()
  let svg = @ibis.render_si_svg(
    file,
    "CMOS33_IO",
    "CMOS33_IN",
    bergeron_config=@ibis.BergeronConfig::default(edge=Rising, corner=Typ),
  ).unwrap()
  println(svg)
}
