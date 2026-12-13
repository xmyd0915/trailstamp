///|
fn photo_geojson(rows : Array[Json]) -> Json {
  let features : Array[Json] = []
  for row in rows {
    let status = text_field(row, "status")
    if status != "located" && status != "planned" {
      continue
    }
    let prefix = if status == "planned" { "planned_" } else { "" }
    let jpeg = text_field(row, prefix + "jpeg")
    let output = if jpeg.is_empty() {
      text_field(row, prefix + "sidecar")
    } else {
      jpeg
    }
    let properties : Map[String, Json] = {
      "photo": field(row, "photo"),
      "name": field(row, "relative"),
      "utc": field(row, "utc"),
      "status": Json::string(status),
      "output": Json::string(output),
      "output_format": Json::string(
        if jpeg.is_empty() {
          "xmp"
        } else {
          "jpeg"
        },
      ),
      "elevation_m": field(row, "elevation_m"),
      "matches": field(row, "matches"),
    }
    if field(row, "delivery") is String(action) {
      properties["delivery"] = Json::string(action)
    }
    if field(row, "camera") is String(_) {
      for
        name in ["camera", "camera_utc", "clock_correction_ms", "clock_anchors"] {
        properties[name] = field(row, name)
      }
    }
    features.push({
      "type": "Feature",
      "geometry": {
        "type": "Point",
        "coordinates": [field(row, "lon"), field(row, "lat")],
      },
      "properties": Json::object(properties),
    })
  }
  { "type": "FeatureCollection", "features": Json::array(features) }
}
