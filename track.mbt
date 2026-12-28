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
/// A checked set of independent GPS segments. Use TrackLog::new to build it.
struct TrackLog {
  segments : Array[(Int32, Array[Fix])]
}

///|
/// Endpoints used for a match. segment indexes the input array passed to TrackLog::new.
pub(all) struct FixWindow {
  segment : Int32
  from_ms : Int64
  to_ms : Int64
}

///|
pub(all) struct TrackMatch {
  fix : Fix
  windows : Array[FixWindow]
}

///|
fn valid_time(ms : Int64) -> Bool {
  ms >= -62135596800000L && ms <= 253402300799999L
}

///|
fn agree_on_fix(a : Fix, b : Fix) -> Fix? {
  // Both notations for the antimeridian identify the same point.
  let lon = if a.lon == b.lon {
    a.lon
  } else if (a.lon - b.lon).abs() == 360.0 {
    -180.0
  } else {
    return None
  }
  guard a.ms == b.ms && a.lat == b.lat else { return None }
  let ele = match (a.ele, b.ele) {
    (Some(x), Some(y)) if x != y => return None
    (Some(_), _) => a.ele
    _ => b.ele
  }
  Some({ ..a, lon, ele, })
}

///|
/// Keep segment boundaries intact. Also accepts logs recorded newest first.
pub fn TrackLog::new(segments : Array[Array[Fix]]) -> TrackLog raise {
  let checked = []
  for index, input in segments {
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
        if p.ms == last.ms {
          guard agree_on_fix(last, p) is Some(combined) else {
            fail("conflicting or unordered times in a GPS segment")
          }
          unique[unique.length() - 1] = combined
          continue
        }
        guard p.ms > last.ms else {
          fail("conflicting or unordered times in a GPS segment")
        }
      }
      unique.push(p)
    }
    checked.push((index, unique))
  }
  guard !checked.is_empty() else { fail("track has no timed fixes") }
  { segments: checked, }
}

///|
fn segment_fix(
  points : Array[Fix],
  ms : Int64,
  gap : Int64,
) -> (Fix, Int64, Int64)? {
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
    return Some((b, b.ms, b.ms))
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
  Some(({ ms, lat: a.lat + f * (b.lat - a.lat), lon, ele, }, a.ms, b.ms))
}

///|
/// Locate a camera exposure only where a segment supplies sufficient evidence.
pub fn TrackLog::locate(
  self : TrackLog,
  ms : Int64,
  max_gap_ms~ : Int64,
) -> Fix raise {
  self.locate_with_sources(ms, max_gap_ms~).fix
}

///|
/// Return the bounding fixes for each segment that agrees on the exposure's location.
pub fn TrackLog::locate_with_sources(
  self : TrackLog,
  ms : Int64,
  max_gap_ms~ : Int64,
) -> TrackMatch raise {
  guard max_gap_ms > 0L else { fail("maximum gap must be positive") }
  let mut found : Fix? = None
  let windows = []
  for entry in self.segments {
    let (segment, points) = entry
    if segment_fix(points, ms, max_gap_ms) is Some((p, from_ms, to_ms)) {
      found = match found {
        None => Some(p)
        Some(other) =>
          match agree_on_fix(other, p) {
            Some(combined) => Some(combined)
            None =>
              fail("multiple tracks give different positions at this time")
          }
      }
      windows.push({ segment, from_ms, to_ms, })
    }
  }
  guard found is Some(p) else {
    fail("no track coverage within the allowed gap")
  }
  { fix: p, windows, }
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
