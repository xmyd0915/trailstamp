///|
#derive(Eq)
priv enum DeliveryMode {
  Create
  Preview
  Resume
  Verify
}

///|
/// Use the underlying file, not its spelling, to detect aliases and hard links.
/// A missing/unreadable input gets its normal per-photo error when loaded.
extern "js" fn source_identity(path : String) -> String =
  #| path => {
  #|   try {
  #|     const st = process.getBuiltinModule('fs').statSync(path, {bigint:true});
  #|     return st.dev + ':' + st.ino;
  #|   } catch { return ''; }
  #| }

///|
/// A missing input has no file identity. Do not create it as a side effect
/// of delivering another photo or writing a report.
fn protect_inputs(target : String, unavailable : Array[String]) -> Unit raise {
  if !unavailable.is_empty() {
    let key = output_key(target, read_only=true)
    guard !unavailable.any(input => nested_keys(input, key)) else {
      fail("output overlaps a missing input photo: " + target)
    }
  }
}

///|
/// A destination may be absent. Inspect every component below the chosen
/// output root so an existing redirected subfolder cannot borrow other files.
extern "js" fn inspect_delivery(
  root : String,
  target : String,
  document : Bool,
  receive : (String, Double) -> Unit,
) -> String =
  #| (root, target, document, receive) => {
  #|   const fs = process.getBuiltinModule('fs'), path = process.getBuiltinModule('path');
  #|   try {
  #|     let at = path.resolve(root);
  #|     const relative = path.relative(at, path.resolve(target));
  #|     const parts = relative.split(path.sep);
  #|     if (path.isAbsolute(relative) || parts[0] === '..') {
  #|       // Reports may be saved separately, e.g. on a writable drive.
  #|       return document ? '' : 'output outside destination: ' + target;
  #|     }
  #|     for (const [i, name] of parts.entries()) {
  #|       at = path.join(at, name);
  #|       const st = fs.lstatSync(at, {bigint:true, throwIfNoEntry:false});
  #|       if (!st) return '';
  #|       if (st.isSymbolicLink()) return 'output path contains a link: ' + at;
  #|       if (i < parts.length - 1) {
  #|         if (!st.isDirectory()) return 'output parent is not a directory: ' + at;
  #|       } else {
  #|         if (!st.isFile()) return 'output is not a regular file: ' + at;
  #|         receive(st.dev + ':' + st.ino, Number(st.size));
  #|       }
  #|     }
  #|     return '';
  #|   } catch (err) { return err.message; }
  #| }

///|
fn deliver(
  mode : DeliveryMode,
  root : String,
  target : String,
  expected : Bytes,
  reserved : Map[String, Bool],
  claimed : Map[String, String],
) -> String? raise {
  match mode {
    Preview => {
      let error = new_output_path(target)
      guard error.is_empty() else { fail(error) }
      reserve_output(target, reserved)
      None
    }
    Create => {
      let error = save_output(target, expected)
      guard error.is_empty() else { fail(error) }
      None
    }
    Resume | Verify => {
      let mut id = ""
      let mut size = 0.0
      let error = inspect_delivery(root, target, false, (key, bytes) => {
        id = key
        size = bytes
      })
      guard error.is_empty() else { fail(error) }
      let action = if id.is_empty() {
        guard mode == Resume else { fail("output missing: " + target) }
        let error = save_output(target, expected)
        guard error.is_empty() else { fail(error) }
        id = source_identity(target)
        guard !id.is_empty() else {
          fail("cannot identify new output: " + target)
        }
        "written"
      } else {
        if claimed.get(id) is Some(reason) {
          fail(reason + ": " + target)
        }
        guard size == expected.length().to_double() && load(target) == expected else {
          fail("output differs from expected bytes: " + target)
        }
        if mode == Resume {
          "reused"
        } else {
          "verified"
        }
      }
      claimed[id] = "another photo already uses this output"
      Some(action)
    }
  }
}
