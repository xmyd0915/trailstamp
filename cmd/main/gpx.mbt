///|
// GPX uses expanded XML names. moongpx 0.1.0 expects unprefixed names,
// so resolve namespaces before handing it the GPX data to validate.
// This is a positioning input adapter; it does not round-trip GPX files.
fn gpx_attributes(element : @xml.NamespaceElement) -> Array[(String, String)] {
  let attributes = []
  for attribute in element.attributes {
    // The GPX schemas declare unqualified attributes. A foreign cam:lat
    // cannot substitute for lat, even when it has the same local name.
    if attribute.name.namespace_uri is None {
      attributes.push((attribute.name.local_name, attribute.value))
    }
  }
  attributes
}

///|
fn gpx_namespace(element : @xml.NamespaceElement) -> String raise {
  guard element.name.local_name == "gpx" else {
    fail("expected a GPX root element")
  }
  let mut version = ""
  for (name, value) in gpx_attributes(element) {
    if name == "version" {
      version = value
    }
  }
  let uri = match version {
    "1.0" => "http://www.topografix.com/GPX/1/0"
    "1.1" => "http://www.topografix.com/GPX/1/1"
    _ => fail("GPX version must be 1.0 or 1.1")
  }
  guard element.name.namespace_uri == Some(uri) else {
    fail("GPX root namespace must match version " + version + ": " + uri)
  }
  uri
}

///|
fn read_gpx(input : String) -> @gpx.Gpx raise {
  let reader = @xml.NamespaceReader::from_string(input)
  let writer = @xml.Writer::new()
  let mut uri = ""
  let mut skipped_depth = 0
  while true {
    let event = reader.read_event()
    match event.kind {
      Start(element) | Empty(element) => {
        let empty = event.kind is Empty(_)
        if uri.is_empty() {
          uri = gpx_namespace(element)
        }
        if skipped_depth > 0 {
          if !empty {
            skipped_depth += 1
          }
        } else if element.name.namespace_uri != Some(uri) {
          // Skip the whole subtree, including any GPX-looking descendants.
          if !empty {
            skipped_depth = 1
          }
        } else {
          let name = element.name.local_name
          let attributes = gpx_attributes(element)
          if empty || name == "extensions" {
            writer.empty_element(name, attributes)
            // Extension payloads never supply positioning values.
            if !empty {
              skipped_depth = 1
            }
          } else {
            writer.start_element(name, attributes)
          }
        }
      }
      End(name) =>
        if skipped_depth > 0 {
          skipped_depth -= 1
        } else {
          writer.end_element(name.local_name)
        }
      Text(text) | CData(text) => if skipped_depth == 0 { writer.text(text) }
      Eof => break
      _ => ()
    }
  }
  match @gpx.parse_gpx_any(writer.to_string()) {
    Ok(document) => document
    Err(errors) => {
      // These positions refer to the normalized document, not the input.
      // Keep actionable codes and messages without misleading source locations.
      let messages = errors.map(fn(error) {
        error.severity.to_string() + " " + error.code + " " + error.message
      })
      fail(messages.join("\n"))
    }
  }
}
