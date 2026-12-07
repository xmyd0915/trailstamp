///|
fn dms(value : Double) -> Array[@meta.Rational] {
  let units = (value.abs() * 3600.0 * 1000000.0).round().to_int64()
  [
    { num: units / 3600000000L, den: 1L, },
    { num: units / 60000000L % 60L, den: 1L, },
    { num: units % 60000000L, den: 1000000L, },
  ]
}

///|
fn gps_template(fix : @trail.Fix, little : Bool) -> Bytes raise {
  let day = iso_date(fix.ms.to_double())
  let date = day[0:4].to_owned() +
    ":" +
    day[5:7].to_owned() +
    ":" +
    day[8:10].to_owned()
  let tod = (fix.ms % 86400000L + 86400000L) % 86400000L
  let gps : Array[@meta.IfdEntry] = [
    { tag: 0, type_code: 1, value: Raw([2, 3, 0, 0]), },
    {
      tag: 1,
      type_code: 2,
      value: Text(if fix.lat < 0.0 { "S" } else { "N" }),
    },
    { tag: 2, type_code: 5, value: Rationals(dms(fix.lat)), },
    {
      tag: 3,
      type_code: 2,
      value: Text(if fix.lon < 0.0 { "W" } else { "E" }),
    },
    { tag: 4, type_code: 5, value: Rationals(dms(fix.lon)), },
    {
      tag: 7,
      type_code: 5,
      value: Rationals([
        { num: tod / 3600000L, den: 1L, },
        { num: tod / 60000L % 60L, den: 1L, },
        { num: tod % 60000L, den: 1000L, },
      ]),
    },
    { tag: 18, type_code: 2, value: Text("WGS-84"), },
    { tag: 29, type_code: 2, value: Text(date), },
  ]
  if fix.ele is Some(height) {
    guard height.abs() <= 4294967.295 else {
      fail("altitude exceeds the EXIF rational range")
    }
    gps.push({
      tag: 5,
      type_code: 1,
      value: Raw([if height < 0.0 { 1 } else { 0 }]),
    })
    gps.push({
      tag: 6,
      type_code: 5,
      value: Rationals([
        { num: (height.abs() * 1000.0).round().to_int64(), den: 1000L, },
      ]),
    })
  }
  @meta.encode_tiff({
    little,
    ifd0: [],
    exif: [],
    gps,
    interop: [],
    has_ifd1: false,
  })
}

///|
fn word(data : Bytes, at : Int32, width : Int32, little : Bool) -> Int32 raise {
  guard at >= 0 && at <= data.length() - width else {
    fail("truncated EXIF directory")
  }
  let mut n = 0L
  for i in 0..<width {
    let index = if little { width - i - 1 } else { i }
    n = n * 256L + data[at + index].to_int64()
  }
  guard n <= 2147483647L else { fail("invalid EXIF offset or count") }
  n.to_int()
}

///|
fn word_bytes(n : Int32, width : Int32, little : Bool) -> Array[Byte] {
  Array::makei(width, i => {
    let index = if little { i } else { width - i - 1 }
    ((n >> (index * 8)) & 255).to_byte()
  })
}

///|
priv struct Ifd {
  rows : Map[Int32, Array[Byte]]
  next : Array[Byte]
}

///|
fn read_ifd(data : Bytes, at : Int32, little : Bool) -> Ifd raise {
  let rows : Map[Int32, Array[Byte]] = Map([])
  if at == 0 {
    return { rows, next: [0, 0, 0, 0], }
  }
  let n = word(data, at, 2, little)
  let end = at + 2 + n * 12
  guard at >= 8 && end <= data.length() - 4 else {
    fail("truncated EXIF directory")
  }
  for i in 0..<n {
    let pos = at + 2 + i * 12
    let tag = word(data, pos, 2, little)
    guard !rows.contains(tag) else { fail("duplicate EXIF directory tag") }
    rows[tag] = data[pos:pos + 12].to_array()
  }
  { rows, next: data[end:end + 4].to_array(), }
}

///|
fn align_word(out : Array[Byte]) -> Int32 {
  if out.length() % 2 != 0 {
    out.push(0)
  }
  out.length()
}

///|
fn append_ifd(out : Array[Byte], dir : Ifd, little : Bool) -> Int32 {
  let offset = align_word(out)
  let tags = dir.rows.keys().to_array()
  tags.sort()
  out.append(word_bytes(tags.length(), 2, little))
  for tag in tags {
    out.append(dir.rows.get(tag).unwrap())
  }
  out.append(dir.next)
  offset
}

///|
fn set_pointer(
  bytes : Array[Byte],
  at : Int32,
  offset : Int32,
  little : Bool,
) -> Unit {
  for i, b in word_bytes(offset, 4, little) {
    bytes[at + i] = b
  }
}

///|
/// Append the updated GPS and root directories. Original offsets stay valid for
/// thumbnails, MakerNotes and other camera-specific values the program never interprets.
fn update_gps(original : Bytes, fix : @trail.Fix) -> Bytes raise {
  guard original.length() >= 8 else { fail("truncated EXIF header") }
  let little = original[0] == b'I'
  let root = read_ifd(original, word(original, 4, 4, little), little)
  let old_gps = match root.rows.get(@meta.tag_gps_ifd) {
    Some(row) => word(Bytes::from_array(row), 8, 4, little)
    None => 0
  }
  let gps = read_ifd(original, old_gps, little)
  let template = gps_template(fix, little)
  let template_root = read_ifd(template, word(template, 4, 4, little), little)
  let pointer = template_root.rows.get(@meta.tag_gps_ifd).unwrap()
  let new_fields = read_ifd(
    template,
    word(Bytes::from_array(pointer), 8, 4, little),
    little,
  )
  let out = original.to_array()
  // Missing elevation in this track must also clear an older photo altitude.
  gps.rows.remove(5)
  gps.rows.remove(6)
  for tag, row in new_fields.rows {
    let field = Bytes::from_array(row)
    let size = @meta.type_size(word(field, 2, 2, little)).unwrap() *
      word(field, 4, 4, little)
    if size > 4 {
      let start = word(field, 8, 4, little)
      let offset = align_word(out)
      out.append(template[start:start + size].to_array())
      set_pointer(row, 8, offset, little)
    }
    gps.rows[tag] = row
  }
  set_pointer(pointer, 8, append_ifd(out, gps, little), little)
  root.rows[@meta.tag_gps_ifd] = pointer
  let new_root = append_ifd(out, root, little)
  set_pointer(out, 4, new_root, little)
  guard out.length() <= 65527 else {
    fail("updated EXIF exceeds one JPEG APP1 segment")
  }
  Bytes::from_array(out)
}

///|
fn tagged_jpeg(image : Bytes, fix : @trail.Fix) -> Bytes raise {
  let map = @meta.jpeg_inspect(image)
  for span in map.xmp {
    let (start, end) = span
    let packet = @utf8.decode_lossy(image[start:end]).replace(
      old="\u0000",
      new="",
    )
    if packet.contains("GPSLatitude") ||
      packet.contains("GPSLongitude") ||
      packet.contains("GPSAltitude") ||
      packet.contains("GPSTimeStamp") ||
      packet.contains("http://ns.adobe.com/xmp/extension/") {
      fail(
        "embedded XMP also carries GPS or extended metadata; use --format xmp",
      )
    }
  }
  guard map.exif is Some((start, end)) else { fail("JPEG has no EXIF") }
  @meta.jpeg_replace_exif(image, update_gps(image[start:end].to_owned(), fix))
}
