///|
/// All handoff paths are independent of the sender's working directory.
priv struct ManifestFile {
  path : String
  size : Int32
  digest : String
}

///|
extern "js" fn canonical_name(name : String) -> String =
  #| name => name.normalize('NFC')

///|
/// Use the same locale-independent order as the offline receipt.
extern "js" fn handoff_order(a : String, b : String) -> Int32 =
  #| (a,b) => a < b ? -1 : a > b ? 1 : 0

///|
extern "js" fn manifest_name(relative : String) -> String =
  #| name => name.split(process.getBuiltinModule('path').sep).join('/').normalize('NFC')

///|
extern "js" fn is_media(name : String) -> Bool =
  #| name => /\.(?:jpe?g|xmp)$/i.test(name)

///|
/// A document written after the scan must not materialize as a photo.
/// NTFS streams can create a differently named, otherwise empty host file.
extern "js" fn handoff_document_name(name : String) -> String =
  #| name => {
  #|   const path=process.getBuiltinModule('path');
  #|   if (name.endsWith('/') || name.endsWith(path.sep)) return '';
  #|   const full=path.resolve(name);
  #|   if (process.platform==='win32') {
  #|     const parts=full.slice(path.parse(full).root.length).split(path.sep);
  #|     if (parts.some(part=>/:|[. ]$/.test(part))) return '';
  #|   }
  #|   return path.basename(full);
  #| }

///|
extern "js" fn valid_digest(text : String) -> Bool =
  #| text => /^[0-9a-f]{64}$/.test(text)

///|
extern "js" fn file_digest(bytes : Bytes) -> String =
  #| bytes => process.getBuiltinModule('crypto').createHash('sha256').update(bytes).digest('hex')

///|
fn validate_entry(path : String, seen : Map[String, Bool]) -> Unit raise {
  guard is_media(path) else {
    fail("manifest expects a JPEG or XMP file: " + path)
  }
  let mut prefix = ""
  for part in path.split("/") {
    let name = part.to_owned()
    guard portable_camera_name(name) else {
      fail("non-portable manifest path: " + path)
    }
    if !prefix.is_empty() {
      guard seen.get(prefix) != Some(true) else {
        fail("manifest path crosses a file: " + path)
      }
      seen[prefix] = false
      prefix += "/"
    }
    prefix += name
  }
  guard !seen.contains(path) else {
    fail("duplicate or ambiguous manifest path: " + path)
  }
  seen[path] = true
}

///|
fn manifest_json(files : Array[ManifestFile]) -> Json {
  let entries : Array[Json] = files.map(file => {
    "path": Json::string(file.path),
    "bytes": Json::number(file.size.to_double()),
    "sha256": Json::string(file.digest),
  })
  { "version": 1, "algorithm": "sha256", "files": Json::array(entries) }
}

///|
/// Check the directory itself before opening the inventory or creating photos.
/// The sender may be about to create a new delivery folder.
extern "js" fn handoff_root_error(folder : String, creating : Bool) -> String =
  #| (folder,creating) => {
  #|   try {
  #|     const path=process.getBuiltinModule('path').resolve(folder);
  #|     const st=process.getBuiltinModule('fs').lstatSync(path,{throwIfNoEntry:false});
  #|     return (st ? st.isDirectory() : creating) ? '' : 'expected a regular delivery directory: '+folder;
  #|   } catch(err) { return err.message; }
  #| }

///|
extern "js" fn regular_manifest(path : String) -> Bool =
  #| path => {
  #|   try {
  #|     const st=process.getBuiltinModule('fs').lstatSync(path);
  #|     return st.isFile() && st.nlink<=1;
  #|   }
  #|   catch { return false; }
  #| }

///|
fn read_manifest(file : String) -> Array[ManifestFile] raise {
  guard !handoff_document_name(file).is_empty() && regular_manifest(file) else {
    fail("expected a regular manifest file: " + file)
  }
  let text = @utf8.decode(load(file))
  let value = @json.parse(
    if text.has_prefix("\uFEFF") {
      text[1:]
    } else {
      text[:]
    },
    reject_duplicate_keys=true,
  )
  let top = project_object(value, ["version", "algorithm", "files"], "manifest")
  guard top.get("version") is Some(Number(1.0, ..)) &&
    top.get("algorithm") is Some(String("sha256")) &&
    top.get("files") is Some(Array(items)) &&
    !items.is_empty() else {
    fail("expected a nonempty TrailStamp v1 sha256 manifest")
  }
  let files = []
  let seen : Map[String, Bool] = Map([])
  for value in items {
    let fields = project_object(
      value,
      ["path", "bytes", "sha256"],
      "manifest entry",
    )
    let path = canonical_name(project_text(fields, "path", "manifest entry"))
    validate_entry(path, seen)
    let digest = project_text(fields, "sha256", "manifest entry")
    guard valid_digest(digest) else { fail("invalid SHA-256 for " + path) }
    let size = project_integer(fields.get("bytes"), "bytes", 0)
    guard size > 0 else { fail("missing byte count for " + path) }
    files.push(ManifestFile::{ path, size, digest, })
  }
  files
}

///|
/// The list of paths we open always comes from the selected directory.
/// Even a well-formed manifest never supplies a filesystem path to open.
extern "js" fn scan_handoff(
  folder : String,
  receive : (String, String, Bool) -> Unit,
) -> String =
  #| (folder, receive) => {
  #|   const fs=process.getBuiltinModule('fs'), path=process.getBuiltinModule('path');
  #|   try {
  #|     const base=path.resolve(folder), pending=[[base,'']];
  #|     if (!fs.lstatSync(base).isDirectory()) return 'expected a regular delivery directory: '+folder;
  #|     while (pending.length) {
  #|       const [dir,prefix]=pending.pop();
  #|       for (const entry of fs.readdirSync(dir,{withFileTypes:true})) {
  #|         const full=path.join(dir,entry.name), name=prefix+entry.name;
  #|         if (entry.isSymbolicLink()) receive(name,full,false);
  #|         else if (entry.isDirectory()) pending.push([full,name+'/']);
  #|         else if (/\.(?:jpe?g|xmp)$/i.test(name)) receive(name,full,entry.isFile());
  #|       }
  #|     }
  #|     return '';
  #|   } catch(err) { return err.message; }
  #| }

///|
/// Read one file at a time with a fixed-size buffer; an unreadable entry
/// must never pass as a matching file.
extern "js" fn compare_handoff(
  path : String,
  size : Int32,
  digest : String,
) -> String =
  #| (path,size,digest) => {
  #|   const fs=process.getBuiltinModule('fs');
  #|   let fd;
  #|   try {
  #|     const st=fs.lstatSync(path,{bigint:true});
  #|     if (!st.isFile() || st.nlink>1n) return 'unsafe';
  #|     if (st.size!==BigInt(size)) return 'changed';
  #|     fd=fs.openSync(path,'r');
  #|     const actual=fs.fstatSync(fd,{bigint:true});
  #|     if (!actual.isFile() || actual.nlink>1n || actual.dev!==st.dev || actual.ino!==st.ino) return 'unsafe';
  #|     const hash=process.getBuiltinModule('crypto').createHash('sha256');
  #|     const buf=new Uint8Array(Math.min(size,262144));
  #|     let total=0;
  #|     for (;;) {
  #|       const n=fs.readSync(fd,buf,0,buf.length,null);
  #|       if (!n) break;
  #|       total+=n;
  #|       if (total>size) return 'changed';
  #|       hash.update(buf.subarray(0,n));
  #|     }
  #|     return total===size && hash.digest('hex')===digest ? 'verified' : 'changed';
  #|   } catch { return 'unreadable'; }
  #|   finally { if (fd!==undefined) fs.closeSync(fd); }
  #| }

///|
fn check_handoff(
  folder : String,
  expected : Array[ManifestFile],
  emit : (String, String) -> Unit,
) -> Bool raise {
  let observed : Map[String, String] = Map([])
  let issues : Map[String, String] = Map([])
  let error = scan_handoff(folder, (relative, full, regular) => {
    let name = canonical_name(relative)
    if observed.contains(name) {
      issues[name] = "ambiguous"
    } else if !regular {
      issues[name] = "unsafe"
    }
    observed[name] = full
  })
  guard error.is_empty() else { fail(error) }
  let mut ok = true
  for file in expected {
    let status = match (issues.get(file.path), observed.get(file.path)) {
      (Some(problem), _) => problem
      (None, None) => "missing"
      (None, Some(actual)) => compare_handoff(actual, file.size, file.digest)
    }
    if status != "verified" {
      ok = false
    }
    emit(file.path, status)
    observed.remove(file.path)
  }
  let extra = observed.keys().to_array()
  extra.sort_by(handoff_order)
  for name in extra {
    emit(name, issues.get(name).unwrap_or("extra"))
  }
  ok && extra.is_empty()
}

///|
fn verify_manifest(args : Array[String]) -> Unit raise {
  guard (
      args.length() == 2 ||
      (
        args.length() == 4 &&
        args[2] == "--folder" &&
        !args[3].is_empty() &&
        !args[3].has_prefix("--")
      )
    ) &&
    !args[1].is_empty() &&
    !args[1].has_prefix("--") else {
    fail("expected --check-manifest FILE.json [--folder DIR]")
  }
  let folder = if args.length() == 4 {
    args[3]
  } else {
    project_path(args[1], ".")
  }
  let error = handoff_root_error(folder, false)
  guard error.is_empty() else { fail(error) }
  let files = read_manifest(args[1])
  let ok = check_handoff(folder, files, (name, status) => {
    let row : Json = {
      "path": Json::string(name),
      "status": Json::string(status),
    }
    println(row.stringify())
  })
  if !ok {
    exit_status(2)
  }
}
