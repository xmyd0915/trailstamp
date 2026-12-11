///|
priv struct CameraProfile {
  name : String
  offset : String
  anchors : Array[(Int64, Int64)]
}

///|
priv struct TripProject {
  tracks : Array[String]
  out : String
  jpeg : Bool
  gap : Int32
  photos : Array[PhotoInput]
}

///|
fn project_object(
  value : Json,
  keys : Array[String],
  label : String,
) -> Map[String, Json] raise {
  guard value is Object(fields) else { fail(label + " must be an object") }
  for key, _ in fields {
    guard keys.contains(key) else { fail(label + ": unknown field " + key) }
  }
  fields
}

///|
fn project_text(
  fields : Map[String, Json],
  key : String,
  label : String,
  default~ : String? = None,
) -> String raise {
  match fields.get(key) {
    Some(String(text)) if !text.trim().is_empty() => text
    None =>
      match default {
        Some(text) => text
        None => fail(label + "." + key + " is required")
      }
    _ => fail(label + "." + key + " must be a nonempty string")
  }
}

///|
fn project_integer(
  value : Json?,
  label : String,
  default : Int32,
) -> Int32 raise {
  match value {
    None => default
    Some(Number(n, ..)) if n >= 1.0 && n <= 2147483647.0 && n == n.floor() =>
      n.to_int()
    _ => fail(label + " must be a positive integer no greater than 2147483647")
  }
}

///|
fn read_project(path : String) -> TripProject raise {
  let text = @utf8.decode(load(path))
  let fields = project_object(
    @json.parse(
      if text.has_prefix("\uFEFF") {
        text[1:]
      } else {
        text[:]
      },
      reject_duplicate_keys=true,
    ),
    ["version", "tracks", "out", "format", "max_gap", "cameras"],
    "project",
  )
  guard fields.get("version") is Some(Number(1.0, ..)) else {
    fail("project.version must be 1")
  }
  let out = project_path(path, project_text(fields, "out", "project"))
  let format = project_text(fields, "format", "project", default=Some("xmp"))
  guard format == "jpeg" || format == "xmp" else {
    fail("project.format expects xmp or jpeg")
  }
  let gap = project_integer(fields.get("max_gap"), "project.max_gap", 120)
  guard fields.get("tracks") is Some(Array(track_files)) &&
    !track_files.is_empty() else {
    fail("project.tracks must be a nonempty array")
  }
  let tracks = []
  for value in track_files {
    guard value is String(file) && !file.trim().is_empty() else {
      fail("project.tracks must contain nonempty paths")
    }
    tracks.push(project_path(path, file))
  }
  guard fields.get("cameras") is Some(Array(cameras)) && !cameras.is_empty() else {
    fail("project.cameras must be a nonempty array")
  }
  let roots : Array[String] = []
  let outputs : Array[String] = []
  let photos : Array[PhotoInput] = []
  for index, value in cameras {
    let label = "project.cameras[\{index}]"
    let camera = project_object(
      value,
      ["name", "photos", "offset", "sync"],
      label,
    )
    let name = project_text(camera, "name", label)
    guard portable_camera_name(name) else {
      fail(
        label +
        ".name must be a portable folder name (no reserved names or path separators)",
      )
    }
    let offset = project_text(camera, "offset", label, default=Some(""))
    if !offset.is_empty() {
      ignore(timestamp("2000-01-01T00:00:00", fallback=offset))
    }
    let anchors = []
    if camera.get("sync") is Some(sync) {
      guard sync is Array(pairs) && pairs.length() <= 2 else {
        fail(label + ".sync must be an array of at most two clock pairs")
      }
      for i, pair in pairs {
        let where_ = label + ".sync[\{i}]"
        let fields = project_object(pair, ["camera", "gps"], where_)
        anchors.push(
          (
            timestamp(project_text(fields, "camera", where_)),
            timestamp(project_text(fields, "gps", where_)),
          ),
        )
      }
    }
    if !anchors.is_empty() {
      ignore(@trail.correct_clock(anchors[0].0, anchors))
    }
    let profile : CameraProfile = { name, offset, anchors, }
    let root = project_path(path, project_text(camera, "photos", label))
    let output = output_path(out, name, "")
    for other in roots {
      guard !paths_overlap(root, other) else {
        fail(label + ".photos overlaps another camera directory: " + root)
      }
    }
    for other in outputs {
      guard !paths_overlap(output, other) else {
        fail(label + ".name aliases another camera output: " + name)
      }
    }
    roots.push(root)
    outputs.push(output)
    let batch : Array[PhotoInput] = []
    let error = scan_photos(root, out, (path, relative) => {
      batch.push({
        path,
        relative: output_path(name, relative, ""),
        camera: Some(profile),
      })
    })
    guard error.is_empty() else { fail(label + ".photos: " + error) }
    guard !batch.is_empty() else {
      fail(label + ".photos contains no JPEG files")
    }
    batch.sort_by_key(photo => photo.relative)
    for photo in batch {
      photos.push(photo)
    }
  }
  { tracks, out, jpeg: format == "jpeg", gap, photos, }
}

///|
extern "js" fn project_path(project : String, name : String) -> String =
  #| (project, name) => {
  #|   const path=process.getBuiltinModule('path');
  #|   return path.resolve(path.dirname(path.resolve(project)), name);
  #| }

///|
extern "js" fn portable_camera_name(name : String) -> Bool =
  #| name => name.length > 0 && !/[<>:"/\\|?*\x00-\x1f]|[. ]$/.test(name)
  #|   && !/^(?:CON|PRN|AUX|NUL|COM[1-9\u00b9\u00b2\u00b3]|LPT[1-9\u00b9\u00b2\u00b3])(?:\.|$)/i.test(name)
