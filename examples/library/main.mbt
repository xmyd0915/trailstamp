///|
fn main {
  let fixes : Array[@trail.Fix] = [
    {
      ms: 1210269265000L,
      lat: 36.448572837,
      lon: -116.855238480,
      ele: Some(-14.282471),
    },
    {
      ms: 1210269276000L,
      lat: 36.448581973,
      lon: -116.855262034,
      ele: Some(-14.763062),
    },
  ]
  try {
    let tracks = @trail.TrackLog::new([fixes])
    let match_ = tracks.locate_with_sources(1210269268000L, max_gap_ms=120000L)
    let window = match_.windows[0]
    let record : Json = {
      "latitude": match_.fix.lat,
      "longitude": match_.fix.lon,
      "segment": window.segment,
      "window_ms": (window.to_ms - window.from_ms).to_double(),
    }
    println(record.stringify())
  } catch {
    err => abort(err.to_string())
  }
}
