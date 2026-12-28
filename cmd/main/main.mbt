///|
let usage =
  #|TrailStamp — locate photos on one or more GPS tracks
  #|  trailstamp --track FILE.gpx [--track FILE.gpx] --out DIR [--offset -08:00] PHOTO.jpg ...
  #|  trailstamp --project trip.json [--dry-run|--resume|--verify] [--report FILE.html] [--geojson FILE]
  #|  --sync CAMERA=GPS    one or two paired ISO timestamps, each with a UTC offset
  #|  --max-gap SECONDS   largest interval to interpolate within a segment (default 120)
  #|  --format xmp|jpeg   write a PHOTO.jpg.xmp sidecar (default) or a new GPS-tagged JPEG
  #|  --photos DIR        process JPEGs in this directory and its subdirectories
  #|  --report FILE.html  write an offline photo gallery with locations and skipped files
  #|  --dry-run           preview locations and destinations without writing JPEGs or XMPs
  #|  --resume            reuse byte-identical outputs and create missing ones only
  #|  --verify            check outputs against the current inputs without writing photos
  #|  --manifest FILE.json    create a portable inventory for a complete delivery
  #|  --receipt FILE.html     save a standalone offline folder checker for the recipient
  #|  trailstamp --check-manifest FILE.json [--folder DIR]    verify a received folder offline
  #|  --geojson FILE      export located or previewed photo positions for GIS tools
  #|Use a separate output folder for JPEG copies. Each photo produces one JSON status line.

///|
priv struct SegmentSource {
  file : String
  track : Int32
  segment : Int32
}

///|
priv struct PhotoInput {
  path : String
  relative : String
  camera : CameraProfile?
}

///|
fn read_tracks(
  paths : Array[String],
) -> (@trail.TrackLog, Array[SegmentSource]) raise {
  let segments = []
  let sources = []
  for path in paths {
    let document = read_gpx(@utf8.decode(load(path))) catch {
      e => fail(path + ": " + describe_error(e))
    }
    for track_index, track in document.tracks {
      for segment_index, segment in track.segments {
        let source : SegmentSource = {
          file: path,
          track: track_index + 1,
          segment: segment_index + 1,
        }
        let mut run : Array[@trail.Fix] = []
        for pt in segment.points {
          match pt.time {
            Some(t) =>
              run.push({
                ms: @trail.parse_timestamp(t),
                lat: pt.lat.to_double(),
                lon: pt.lon.to_double(),
                ele: pt.ele,
              })
            None => {
              if !run.is_empty() {
                segments.push(run)
                sources.push(source)
              }
              run = []
            }
          }
        }
        if !run.is_empty() {
          segments.push(run)
          sources.push(source)
        }
      }
    }
  }
  (@trail.TrackLog::new(segments), sources)
}

///|
fn describe_match(
  found : @trail.TrackMatch,
  sources : Array[SegmentSource],
) -> Json {
  let windows : Array[Json] = []
  for window in found.windows {
    let source = sources[window.segment]
    windows.push({
      "file": source.file,
      "track": source.track,
      "segment": source.segment,
      "from_utc": iso_date(window.from_ms.to_double()),
      "to_utc": iso_date(window.to_ms.to_double()),
    })
  }
  Json::array(windows)
}

///|
fn exif_text(meta : @meta.TiffBlock, tag : Int32) -> String? {
  match meta.exif_find(tag) {
    Some(entry) => entry.value.text()
    None => None
  }
}

///|
fn exposure(
  data : Bytes,
  fallback : String,
) -> (Int64, (Double, Double)?) raise {
  guard @meta.jpeg_decode(data) is Some(meta) else { fail("JPEG has no EXIF") }
  guard meta.date_time_original() is Some(date) else {
    fail("missing EXIF DateTimeOriginal")
  }
  let fraction = exif_text(meta, 0x9291).unwrap_or("").trim().to_owned()
  let offset = exif_text(meta, 0x9011).unwrap_or("").trim().to_owned()
  let time = @trail.parse_timestamp(
    if fraction.is_empty() {
      date
    } else {
      date + "." + fraction
    },
    fallback=if offset.is_empty() { fallback } else { offset },
  )
  (time, meta.gps_lat_lon())
}

///|
fn distance_metres(fix : @trail.Fix, lat : Double, lon : Double) -> Double {
  let radians = @math.PI / 180.0
  let dy = @math.sin((fix.lat - lat) * radians / 2.0)
  let dx = @math.sin((fix.lon - lon) * radians / 2.0)
  let h = dy * dy +
    @math.cos(fix.lat * radians) * @math.cos(lat * radians) * dx * dx
  let bounded = if h < 0.0 { 0.0 } else if h > 1.0 { 1.0 } else { h }
  2.0 * 6371008.8 * @math.asin(bounded.sqrt())
}

///|
fn xmp_coordinate(
  value : Double,
  positive : String,
  negative : String,
) -> String {
  let units = (value.abs() * 60.0 * 10000000.0).round().to_int64()
  let degrees = units / 600000000L
  let minutes = units / 10000000L % 60L
  let fraction = (10000000L + units % 10000000L).to_string()[1:]
  let hemisphere = if value < 0.0 { negative } else { positive }
  "\{degrees},\{minutes}.\{fraction}\{hemisphere}"
}

///|
fn sidecar(fix : @trail.Fix) -> String raise {
  let lat = xmp_coordinate(fix.lat, "N", "S")
  let lon = xmp_coordinate(fix.lon, "E", "W")
  let time = iso_date(fix.ms.to_double())
  let elevation = match fix.ele {
    None => ""
    Some(z) => {
      guard z.abs() < 9007199254740.0 else {
        fail("elevation exceeds XMP millimetre precision")
      }
      let mm = (z.abs() * 1000.0).round().to_int64()
      let reference = if z < 0.0 { "1" } else { "0" }
      " exif:GPSAltitude=\"\{mm}/1000\" exif:GPSAltitudeRef=\"\{reference}\""
    }
  }
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
  "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">" +
  "<rdf:Description rdf:about=\"\" xmlns:exif=\"http://ns.adobe.com/exif/1.0/\"" +
  " exif:GPSMapDatum=\"WGS-84\" exif:GPSLatitude=\"\{lat}\" exif:GPSLongitude=\"\{lon}\"" +
  " exif:GPSTimeStamp=\"\{time}\"\{elevation}/></rdf:RDF></x:xmpmeta>\n"
}

///|
fn describe_error(err : Error) -> String {
  match err {
    Failure(s) =>
      match s.split_once(" FAILED: ") {
        Some((where_, message)) if where_.contains(".mbt:") =>
          message.to_owned()
        _ => s
      }
    _ => err.to_string()
  }
}

///|
fn run(args : Array[String]) -> Unit raise {
  if args.is_empty() || args == ["--help"] || args == ["-h"] {
    println(usage)
    return
  }
  if args[0] == "--check-manifest" {
    verify_manifest(args)
    return
  }
  let tracks = []
  let photos : Array[PhotoInput] = []
  let mut project = ""
  let mut direct = false
  let mut photo_dir = ""
  let mut report = ""
  let mut geojson = ""
  let mut manifest = ""
  let mut receipt = ""
  let anchors = []
  let mut out = ""
  let mut offset = ""
  let mut jpeg = false
  let mut mode = Create
  let mut gap = 120
  let mut i = 0
  while i < args.length() {
    let arg = args[i]
    if arg == "--dry-run" || arg == "--resume" || arg == "--verify" {
      let requested = match arg {
        "--dry-run" => Preview
        "--resume" => Resume
        _ => Verify
      }
      guard mode == Create || mode == requested else {
        fail("choose only one of --dry-run, --resume and --verify")
      }
      mode = requested
      i += 1
      continue
    }
    if arg == "--" {
      for path in args[i + 1:] {
        photos.push({ path, relative: basename(path), camera: None, })
      }
      direct = true
      break
    }
    if arg.has_prefix("--") {
      guard i + 1 < args.length() else { fail("missing value for " + arg) }
      let val = args[i + 1]
      guard !val.is_empty() && !val.has_prefix("--") else {
        fail(
          "missing value for " + arg + " (use ./ for a path starting with --)",
        )
      }
      if arg != "--project" &&
        arg != "--report" &&
        arg != "--geojson" &&
        arg != "--manifest" &&
        arg != "--receipt" {
        direct = true
      }
      match arg {
        "--project" => {
          guard project.is_empty() && !val.is_empty() else {
            fail("supply one nonempty --project path")
          }
          project = val
        }
        "--track" => tracks.push(val)
        "--out" => out = val
        "--report" => report = val
        "--manifest" => {
          guard manifest.is_empty() && val.has_suffix(".json") else {
            fail("supply one --manifest FILE.json")
          }
          manifest = val
        }
        "--receipt" => {
          guard receipt.is_empty() && val.has_suffix(".html") else {
            fail("supply one --receipt FILE.html")
          }
          receipt = val
        }
        "--geojson" => geojson = val
        "--photos" => {
          guard photo_dir.is_empty() else {
            fail("supply one --photos directory containing the camera folders")
          }
          photo_dir = val
        }
        "--format" =>
          match val {
            "jpeg" => jpeg = true
            "xmp" => jpeg = false
            _ => fail("--format expects xmp or jpeg")
          }
        "--offset" => {
          ignore(@trail.parse_timestamp("2000-01-01T00:00:00", fallback=val))
          offset = val
        }
        "--max-gap" => gap = @string.parse_int(val)
        "--sync" => {
          guard val.split_once("=") is Some((camera, gps)) else {
            fail("--sync expects CAMERA=GPS")
          }
          anchors.push(
            (
              @trail.parse_timestamp(camera.to_owned()),
              @trail.parse_timestamp(gps.to_owned()),
            ),
          )
        }
        _ => fail("unknown option " + arg)
      }
      i += 2
    } else {
      direct = true
      photos.push({ path: arg, relative: basename(arg), camera: None, })
      i += 1
    }
  }
  let preview = mode == Preview
  let handoff = !manifest.is_empty() || !receipt.is_empty()
  guard !(handoff && preview) else {
    fail("a handoff needs actual files, not --dry-run")
  }
  let read_only = mode == Verify
  if !project.is_empty() {
    guard !direct else {
      fail(
        "--project accepts --dry-run, --resume or --verify, plus --report, --geojson, --manifest and --receipt",
      )
    }
    let trip = read_project(project, read_only~) catch {
      e => fail(project + ": " + describe_error(e))
    }
    for path in trip.tracks {
      tracks.push(path)
    }
    for photo in trip.photos {
      photos.push(photo)
    }
    out = trip.out
    jpeg = trip.jpeg
    gap = trip.gap
  }
  guard !tracks.is_empty() &&
    (!photos.is_empty() || !photo_dir.is_empty()) &&
    !out.is_empty() &&
    gap > 0 else {
    fail("supply --track, --out, at least one photo and a positive maximum gap")
  }
  if !anchors.is_empty() {
    ignore(@trail.correct_clock(anchors[0].0, anchors))
  }
  if handoff {
    let error = handoff_root_error(out, mode != Verify)
    guard error.is_empty() else { fail(error) }
  }
  if !photo_dir.is_empty() {
    let error = scan_photos(photo_dir, out, (path, relative) => {
      photos.push({ path, relative, camera: None, })
    })
    guard error.is_empty() else { fail(error) }
    guard !photos.is_empty() else {
      fail("photo directory contains no JPEG files")
    }
    photos.sort_by_key(photo => photo.relative)
  }
  let (log, sources) = read_tracks(tracks)
  let documents = []
  if !report.is_empty() {
    documents.push(report)
  }
  if !geojson.is_empty() {
    documents.push(geojson)
  }
  let inventory : Array[ManifestFile] = []
  if handoff {
    if !manifest.is_empty() {
      documents.push(manifest)
    }
    if !receipt.is_empty() {
      documents.push(receipt)
    }
    let seen : Map[String, Bool] = Map([])
    for input in photos {
      let name = manifest_name(input.relative) +
        (if jpeg { "" } else { ".xmp" })
      validate_entry(name, seen)
      let path = output_path(
        out,
        input.relative,
        if jpeg {
          ""
        } else {
          ".xmp"
        },
      )
      let error = inspect_delivery(out, path, false, (_, _) => ())
      guard error.is_empty() else { fail(error) }
    }
  }
  for i, document in documents {
    if handoff {
      let name = handoff_document_name(document)
      guard !name.is_empty() && !is_media(name) else {
        fail("expected a separate non-media document: " + document)
      }
    }
    for j in 0..<i {
      guard !paths_overlap(document, documents[j], read_only~) else {
        fail("document output paths overlap")
      }
    }
  }
  let checking = mode == Resume || mode == Verify || handoff
  let claimed : Map[String, String] = Map([])
  let unavailable = []
  if checking {
    for input in photos {
      let id = source_identity(input.path)
      if !id.is_empty() {
        claimed[id] = "output is an input photo"
      } else if mode == Resume || !documents.is_empty() {
        unavailable.push(output_key(input.path, read_only=true))
      }
    }
  }
  for document in documents {
    let error = new_output_path(document)
    guard error.is_empty() else { fail(error) }
    if checking {
      let error = inspect_delivery(out, document, true, (_, _) => ())
      guard error.is_empty() else { fail(error) }
      protect_inputs(document, unavailable)
    }
  }
  if !documents.is_empty() || (mode == Resume && !unavailable.is_empty()) {
    for photo in photos {
      let output = output_path(
        out,
        photo.relative,
        if jpeg {
          ""
        } else {
          ".xmp"
        },
      )
      if mode == Resume || handoff {
        protect_inputs(output, unavailable)
      }
      for document in documents {
        guard !paths_overlap(document, output, read_only~) else {
          fail("document and photo output paths overlap: " + document)
        }
      }
    }
  }
  let results = []
  let reserved : Map[String, Bool] = Map([])
  for input in photos {
    let photo = input.path
    let status : Json = try {
      let data = load(photo)
      let (fallback, calibration) = match input.camera {
        Some(camera) => (camera.offset, camera.anchors)
        None => (offset, anchors)
      }
      let (camera_time, original) = exposure(data, fallback)
      let time = @trail.correct_clock(camera_time, calibration)
      let found = log.locate_with_sources(
        time,
        max_gap_ms=gap.to_int64() * 1000L,
      )
      let fix = found.fix
      let target = output_path(
        out,
        input.relative,
        if jpeg {
          ""
        } else {
          ".xmp"
        },
      )
      let content = if jpeg {
        tagged_jpeg(data, fix)
      } else {
        @utf8.encode(sidecar(fix))
      }
      let delivery = deliver(mode, out, target, content, reserved, claimed)
      if handoff {
        inventory.push({
          path: manifest_name(input.relative) + (if jpeg { "" } else { ".xmp" }),
          size: content.length(),
          digest: file_digest(content),
        })
      }
      let fields : Map[String, Json] = {
        "photo": Json::string(photo),
        "relative": Json::string(input.relative),
        "utc": Json::string(iso_date(time.to_double())),
        "lat": Json::number(fix.lat),
        "lon": Json::number(fix.lon),
        "matches": describe_match(found, sources),
        "status": Json::string(if preview { "planned" } else { "located" }),
      }
      let output_field = if jpeg { "jpeg" } else { "sidecar" }
      if delivery is Some(action) {
        fields["delivery"] = Json::string(action)
      }
      fields[if preview { "planned_" + output_field } else { output_field }] = Json::string(
        target,
      )
      if fix.ele is Some(height) {
        fields["elevation_m"] = Json::number(height)
      }
      if original is Some((lat, lon)) && lat.abs() <= 90.0 && lon.abs() <= 180.0 {
        fields["original_distance_m"] = Json::number(
          distance_metres(fix, lat, lon),
        )
      }
      if input.camera is Some(camera) {
        fields["camera"] = Json::string(camera.name)
        fields["camera_utc"] = Json::string(iso_date(camera_time.to_double()))
        fields["clock_correction_ms"] = Json::number(
          (time - camera_time).to_double(),
        )
        fields["clock_anchors"] = Json::array(
          camera.anchors.map(pair => {
            "camera_utc": iso_date(pair.0.to_double()),
            "gps_utc": iso_date(pair.1.to_double()),
          }),
        )
      }
      Json::object(fields)
    } catch {
      e => {
        exit_status(2)
        let fields : Map[String, Json] = {
          "photo": Json::string(photo),
          "relative": Json::string(input.relative),
          "status": Json::string("skipped"),
          "reason": Json::string(describe_error(e)),
        }
        if input.camera is Some(camera) {
          fields["camera"] = Json::string(camera.name)
        }
        Json::object(fields)
      }
    }
    println(status.stringify())
    if !documents.is_empty() {
      results.push(status)
    }
  }
  if handoff {
    inventory.sort_by((a, b) => handoff_order(a.path, b.path))
    if inventory.length() == photos.length() &&
      check_handoff(out, inventory, (path, status) => {
        if status != "verified" {
          stderr(status + ": " + path)
        }
      }) {
      let payload = manifest_json(inventory).stringify()
      if !manifest.is_empty() {
        let error = save_output(manifest, @utf8.encode(payload))
        guard error.is_empty() else { fail("saving manifest failed: " + error) }
      }
      if !receipt.is_empty() {
        let error = save_output(receipt, @utf8.encode(render_receipt(payload)))
        guard error.is_empty() else { fail("saving receipt failed: " + error) }
      }
    } else {
      stderr("handoff incomplete: no manifest or receipt written")
      exit_status(2)
    }
  }
  if !geojson.is_empty() {
    let error = save_output(
      geojson,
      @utf8.encode(photo_geojson(results).stringify()),
    )
    guard error.is_empty() else { fail("saving GeoJSON failed: " + error) }
  }
  if !report.is_empty() {
    let error = save_output(
      report,
      @utf8.encode(render_report(results, report, mode~, geojson~)),
    )
    guard error.is_empty() else { fail("saving report failed: " + error) }
  }
}

///|
fn main {
  run(@env.args()[2:].to_owned()) catch {
    e => {
      stderr(describe_error(e))
      exit_status(1)
    }
  }
}
