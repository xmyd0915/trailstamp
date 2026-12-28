///|
fn timestamp_digits(text : String, start : Int32, count : Int32) -> Int32 raise {
  let mut n = 0
  for i in start..<(start + count) {
    let digit = text[i].to_int() - '0'.to_int()
    guard digit >= 0 && digit <= 9 else { fail("expected digits in " + text) }
    n = n * 10 + digit
  }
  n
}

///|
fn offset_minutes(zone : String) -> Int32 raise {
  if zone == "Z" {
    return 0
  }
  guard zone.length() == 6 &&
    (zone[0:1] == "+" || zone[0:1] == "-") &&
    zone[3:4] == ":" else {
    fail("invalid or missing UTC offset: " + zone)
  }
  let hour = timestamp_digits(zone, 1, 2)
  let minute = timestamp_digits(zone, 4, 2)
  guard minute < 60 && (hour < 14 || (hour == 14 && minute == 0)) else {
    fail("UTC offset out of range: " + zone)
  }
  let total = hour * 60 + minute
  if zone[0:1] == "-" {
    -total
  } else {
    total
  }
}

///|
// Day offsets at the start of each month, plus the end of a common year.
let month_starts : FixedArray[Int32] = [
  0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365,
]

///|
/// Parse a GPX timestamp (YYYY-MM-DDThh:mm:ss) or Exif camera time
/// (YYYY:MM:DD hh:mm:ss) to Unix milliseconds. Supply Z or a signed
/// HH:MM offset. A suffix on the timestamp takes priority over fallback.
/// Fractions of 1–9 digits are truncated to milliseconds.
pub fn parse_timestamp(text : String, fallback~ : String = "") -> Int64 raise {
  guard text.length() >= 19 &&
    text.length() <= 35 &&
    text[13:14] == ":" &&
    text[16:17] == ":" &&
    (
      (text[4:5] == "-" && text[7:8] == "-" && text[10:11] == "T") ||
      (text[4:5] == ":" && text[7:8] == ":" && text[10:11] == " ")
    ) else {
    fail("invalid timestamp: " + text)
  }
  let year = timestamp_digits(text, 0, 4)
  let month = timestamp_digits(text, 5, 2)
  let day = timestamp_digits(text, 8, 2)
  let hour = timestamp_digits(text, 11, 2)
  let minute = timestamp_digits(text, 14, 2)
  let second = timestamp_digits(text, 17, 2)
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let leap_day = if leap && month == 2 { 1 } else { 0 }
  guard year > 0 &&
    month >= 1 &&
    month <= 12 &&
    day >= 1 &&
    day <= month_starts[month] - month_starts[month - 1] + leap_day &&
    hour < 24 &&
    minute < 60 &&
    second < 60 else {
    fail("invalid date or time: " + text)
  }
  let mut at = 19
  let mut millis = 0
  if text.get_char(at) == Some('.') {
    at += 1
    let start = at
    while at < text.length() {
      let digit = text[at].to_int() - '0'.to_int()
      if digit < 0 || digit > 9 {
        break
      }
      if at - start < 3 {
        millis = millis * 10 + digit
      }
      at += 1
    }
    match at - start {
      1 => millis *= 100
      2 => millis *= 10
      n if n >= 3 && n <= 9 => ()
      _ => fail("invalid fractional seconds: " + text)
    }
  }
  let zone = if at == text.length() { fallback } else { text[at:].to_owned() }
  let offset = offset_minutes(zone)
  // Count completed Gregorian years and months before the local date.
  // 719162 days separate 0001-01-01 from the Unix epoch.
  let y = year - 1
  let since_january = month_starts[month - 1] +
    day -
    1 +
    (if leap && month > 2 { 1 } else { 0 })
  let epoch_day = 365 * y + y / 4 - y / 100 + y / 400 - 719162 + since_january
  let utc = epoch_day.to_int64() * 86400000L +
    ((hour * 60 + minute - offset) * 60 + second).to_int64() * 1000L +
    millis.to_int64()
  guard valid_time(utc) else { fail("UTC timestamp out of range: " + text) }
  utc
}
