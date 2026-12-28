///|
test "zone conversion must stay within the four-digit Exif GPS year range" {
  for text in ["0001-01-01T00:00:00+00:01", "9999-12-31T23:59:59-00:01"] {
    assert_true((Some(parse_timestamp(text)) catch { _ => None }) is None)
  }
}

///|
test "Furnace Creek photo and GPX use the same UTC timeline" {
  let camera = parse_timestamp("2008:05:08 09:54:28", fallback="-08:00")
  assert_eq(camera, 1210269268000L)
  assert_eq(camera, parse_timestamp("2008-05-08T17:54:28Z"))
  assert_eq(
    camera,
    parse_timestamp("2008-05-08T09:54:28-08:00", fallback="+02:00"),
  )
}

///|
test "offsets cross civil days, dates and years without a host timezone" {
  assert_eq(parse_timestamp("1970-01-01T14:00:00+14:00"), 0L)
  assert_eq(parse_timestamp("1969-12-31T10:00:00-14:00"), 0L)
  assert_eq(parse_timestamp("2024-02-29T05:45:00+05:45"), 1709164800000L)
  assert_eq(
    parse_timestamp("2027:01:01 00:04:00", fallback="+08:00"),
    1798733040000L,
  )
}

///|
test "fractional seconds truncate after milliseconds, including before 1970" {
  assert_eq(parse_timestamp("1970-01-01T00:00:00.1Z"), 100L)
  assert_eq(parse_timestamp("1970-01-01T00:00:00.07Z"), 70L)
  assert_eq(parse_timestamp("1969-12-31T23:59:59.999999999Z"), -1L)
  assert_eq(
    parse_timestamp("2008:05:08 09:54:28.0004", fallback="-08:00"),
    1210269268000L,
  )
}

///|
test "Gregorian century rules and the first and last supported instants" {
  assert_eq(parse_timestamp("0001-01-01T00:00:00Z"), -62135596800000L)
  assert_eq(parse_timestamp("1900-03-01T00:00:00Z"), -2203891200000L)
  assert_eq(parse_timestamp("2000-02-29T12:34:56Z"), 951827696000L)
  assert_eq(parse_timestamp("9999-12-31T23:59:59.999Z"), 253402300799999L)
}

///|
test "reject missing offsets and impossible or malformed timestamps" {
  for
    text in [
      "", "2008:05:08 09:54:28", "2008-05-08T17:54:28", "0000-01-01T00:00:00Z", "1900-02-29T10:00:00Z",
      "2026-04-31T00:00:00Z", "2026-00-01T00:00:00Z", "2026-13-01T00:00:00Z", "2026-01-00T00:00:00Z",
      "2026-01-01T24:00:00Z", "2026-01-01T12:60:00Z", "2026-01-01T12:59:60Z", "2026-01-01T12:00:00.Z",
      "2026-01-01T12:00:00.1234567890Z", "2026-01-01T12:00:00+14:01", "2026-01-01T12:00:00-12:60",
      "2026-01-01T12:00:00Zx", "2026:01-01 12:00:00Z", "2026-01-01T12:00:00+", "2026-01-01T1a:00:00Z",
      "2026-01-01T00:00:00.123z",
    ] {
    assert_true((Some(parse_timestamp(text)) catch { _ => None }) is None)
  }
}
