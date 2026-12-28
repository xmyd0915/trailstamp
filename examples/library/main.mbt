///|
fn main {
  try {
    let photo = @trail.parse_timestamp("2008:05:08 09:54:28", fallback="-08:00")
    let fixes : Array[@trail.Fix] = [
      {
        ms: @trail.parse_timestamp("2008-05-08T17:54:25Z"),
        lat: 36.448572837,
        lon: -116.855238480,
        ele: Some(-14.282471),
      },
      {
        ms: @trail.parse_timestamp("2008-05-08T17:54:36Z"),
        lat: 36.448581973,
        lon: -116.855262034,
        ele: Some(-14.763062),
      },
    ]
    let tracks = @trail.TrackLog::new([fixes])
    let match_ = tracks.locate_with_sources(photo, max_gap_ms=120000L)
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
