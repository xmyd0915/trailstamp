///|
/// A WGS 84 fix at a Unix timestamp in milliseconds. Elevation is in metres.
#derive(Eq)
pub(all) struct Fix {
  ms : Int64
  lat : Double
  lon : Double
  ele : Double?
}

///|
pub struct TrackLog {
  priv segments : Array[Array[Fix]]
}

///|
fn valid_time(ms : Int64) -> Bool {
  ms >= -62135596800000L && ms <= 253402300799999L
}

///|
/// Keep segment boundaries intact. Also accepts logs recorded newest first.
pub fn TrackLog::new(segments : Array[Array[Fix]]) -> TrackLog raise {
  let checked = []
  for input in segments {
    if input.is_empty() {
      continue
    }
    let points = if input[0].ms > input[input.length() - 1].ms {
      input.rev()
    } else {
      input.copy()
    }
    let unique : Array[Fix] = []
    for p in points {
      guard valid_time(p.ms) &&
        p.lat.is_finite() &&
        p.lon.is_finite() &&
        p.lat.abs() <= 90.0 &&
        p.lon.abs() <= 180.0 else {
        fail("invalid GPS fix")
      }
      if p.ele is Some(z) && !z.is_finite() {
        fail("invalid GPS elevation")
      }
      if !unique.is_empty() {
        let last = unique[unique.length() - 1]
        if p == last {
          continue
        }
        guard p.ms > last.ms else {
          fail("conflicting or unordered times in a GPS segment")
        }
      }
      unique.push(p)
    }
    checked.push(unique)
  }
  guard !checked.is_empty() else { fail("track has no timed fixes") }
  { segments: checked, }
}

///|
fn segment_fix(points : Array[Fix], ms : Int64, gap : Int64) -> Fix? {
  if ms < points[0].ms || ms > points[points.length() - 1].ms {
    return None
  }
  let mut low = 0
  let mut high = points.length() - 1
  while low < high {
    let mid = low + (high - low) / 2
    if points[mid].ms < ms {
      low = mid + 1
    } else {
      high = mid
    }
  }
  let b = points[low]
  if b.ms == ms {
    return Some(b)
  }
  let a = points[low - 1]
  if b.ms - a.ms > gap {
    return None
  }
  let f = (ms - a.ms).to_double() / (b.ms - a.ms).to_double()
  let mut delta = b.lon - a.lon
  if delta > 180.0 {
    delta -= 360.0
  }
  if delta < -180.0 {
    delta += 360.0
  }
  let mut lon = a.lon + f * delta
  if lon >= 180.0 {
    lon -= 360.0
  }
  if lon < -180.0 {
    lon += 360.0
  }
  let ele = match (a.ele, b.ele) {
    (Some(x), Some(y)) => Some(x + f * (y - x))
    _ => None
  }
  Some({ ms, lat: a.lat + f * (b.lat - a.lat), lon, ele, })
}

///|
/// Locate a camera exposure only where a segment supplies sufficient evidence.
pub fn TrackLog::locate(
  self : TrackLog,
  ms : Int64,
  max_gap_ms~ : Int64,
) -> Fix raise {
  guard max_gap_ms > 0L else { fail("maximum gap must be positive") }
  let mut found : Fix? = None
  for segment in self.segments {
    if segment_fix(segment, ms, max_gap_ms) is Some(p) {
      if found is Some(other) && other != p {
        fail("multiple tracks give different positions at this time")
      }
      found = Some(p)
    }
  }
  guard found is Some(p) else {
    fail("no track coverage within the allowed gap")
  }
  p
}

///|
/// Each anchor pairs a camera timestamp with the simultaneous GPS timestamp.
/// Two anchors calibrate drift only over the measured interval.
pub fn correct_clock(
  ms : Int64,
  anchors : Array[(Int64, Int64)],
) -> Int64 raise {
  guard valid_time(ms) else { fail("camera timestamp is out of range") }
  for pair in anchors {
    guard valid_time(pair.0) && valid_time(pair.1) else {
      fail("clock anchor is out of range")
    }
  }
  let corrected = match anchors {
    [] => ms
    [(camera, gps)] => gps + (ms - camera)
    [(c1, g1), (c2, g2)] => {
      guard c2 > c1 && g2 > g1 else {
        fail("clock anchors must increase on both clocks")
      }
      guard ms >= c1 && ms <= c2 else {
        fail("exposure is outside the two clock anchors")
      }
      let f = (ms - c1).to_double() / (c2 - c1).to_double()
      g1 + (f * (g2 - g1).to_double()).round().to_int64()
    }
    _ => fail("supply at most two clock anchors")
  }
  guard valid_time(corrected) else {
    fail("corrected timestamp is out of range")
  }
  corrected
}
