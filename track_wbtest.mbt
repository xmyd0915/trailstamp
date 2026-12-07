///|
test "locate on either side of the date line without crossing a GPX gap" {
  let start : Fix = { ms: 0L, lat: 30.0, lon: 179.0, ele: Some(0.0), }
  let end : Fix = { ms: 10000L, lat: 32.0, lon: -179.0, ele: Some(10.0), }
  let other = { ..end, ms: 20000L, }
  let log = TrackLog::new([[start, end], [other]])
  let middle = log.locate(5000L, max_gap_ms=10000L)
  assert_eq(middle.lat, 31.0)
  assert_eq(middle.lon, -180.0)
  assert_eq(middle.ele, Some(5.0))
  assert_true(
    (Some(log.locate(15000L, max_gap_ms=60000L)) catch { _ => None }) is None,
  )
  assert_true(
    (Some(log.locate(5000L, max_gap_ms=9999L)) catch { _ => None }) is None,
  )
  assert_eq(log.locate(10000L, max_gap_ms=1L).lon, -179.0)
}

///|
test "ambiguity is reported instead of picking a different journey" {
  let fix : Fix = { ms: 0L, lat: 0.0, lon: 20.0, ele: None, }
  let other = { ..fix, lon: 33.0, }
  let log = TrackLog::new([[fix], [other]])
  assert_true(
    (Some(log.locate(0L, max_gap_ms=1000L)) catch { _ => None }) is None,
  )
}

///|
test "clock anchors recover offset and progressive drift" {
  assert_eq(correct_clock(5000L, []), 5000L)
  assert_eq(correct_clock(5000L, [(0L, 1000L)]), 6000L)
  assert_eq(correct_clock(5000L, [(0L, 1000L), (10000L, 11100L)]), 6050L)
  assert_true(
    (Some(correct_clock(5000L, [(0L, 1L), (0L, 2L)])) catch { _ => None })
    is None,
  )
  assert_true(
    (Some(correct_clock(5001L, [(0L, 0L), (5000L, 5010L)])) catch { _ => None })
    is None,
  )
}

///|
test "newest-first tracks allow exact duplicates and preserve missing elevation" {
  let start : Fix = { ms: 1000L, lat: 28.0, lon: 12.0, ele: None, }
  let end = { ..start, ms: 3000L, lat: 30.0, ele: Some(9.0), }
  let forward = [start, end]
  let descending = [end, end, start]
  let log = TrackLog::new([descending, forward])
  let mid = log.locate(2000L, max_gap_ms=2000L)
  assert_eq(mid.lat, 29.0)
  assert_eq(mid.ele, None)
  assert_eq(descending[0].ms, 3000L)
}

///|
test "conflicting fixes at one instant and out-of-order fixes are rejected" {
  let first : Fix = { ms: 1000L, lat: 1.0, lon: -110.0, ele: None, }
  let conflict = { ..first, lon: -112.0, }
  assert_true(
    (Some(TrackLog::new([[first, conflict]])) catch { _ => None }) is None,
  )
  let later = { ..first, ms: 3000L, }
  let between = { ..first, ms: 2000L, }
  assert_true(
    (Some(TrackLog::new([[first, later, between]])) catch { _ => None }) is None,
  )
}

///|
test "matching windows refer to the original segments even after empty segments" {
  let a : Fix = { ms: 10L, lat: 1.0, lon: 2.0, ele: None, }
  let b = { ..a, ms: 20L, }
  let log = TrackLog::new([[], [b, a], [a]])
  let exact = log.locate_with_sources(10L, max_gap_ms=1L)
  assert_eq(exact.windows.length(), 2)
  assert_eq(exact.windows[0].segment, 1)
  assert_eq(exact.windows[1].segment, 2)
  assert_eq(exact.windows[0].from_ms, exact.windows[0].to_ms)
  let between = log.locate_with_sources(15L, max_gap_ms=10L)
  assert_eq(between.windows[0].from_ms, 10L)
  assert_eq(between.windows[0].to_ms, 20L)
}

///|
test "an absent altitude can corroborate a measured fix, in either file order" {
  let bare : Fix = { ms: 1000L, lat: 36.4, lon: 180.0, ele: None, }
  let measured = { ..bare, lon: -180.0, ele: Some(-14.4), }
  for
    segments in [[[bare], [measured]], [[measured], [bare]], [[bare, measured]]] {
    let log = TrackLog::new(segments)
    let result = log.locate_with_sources(1000L, max_gap_ms=1L)
    assert_eq(result.fix.ele, Some(-14.4))
    assert_eq(result.fix.lon, -180.0)
    assert_eq(result.windows.length(), segments.length())
  }
  let conflicting = { ..measured, ele: Some(999.0), }
  let log = TrackLog::new([[measured], [conflicting]])
  assert_true(
    (Some(log.locate(1000L, max_gap_ms=1L)) catch { _ => None }) is None,
  )
}
