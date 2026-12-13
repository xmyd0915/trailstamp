///|
extern "js" fn read_file(path : String, receive : (Bytes) -> Unit) -> String =
  #| (path, receive) => {
  #|   try { receive(new Uint8Array(process.getBuiltinModule('fs').readFileSync(path))); return ''; }
  #|   catch (err) { return err.message; }
  #| }

///|
fn load(path : String) -> Bytes raise {
  let mut data = b""
  let error = read_file(path, value => data = value)
  guard error.is_empty() else { fail(error) }
  data
}

///|
extern "js" fn parse_date(text : String, fallback : String) -> Double =
  #| (text, fallback) => {
  #|   const iso = text.replace(/^(\d{4}):(\d\d):(\d\d) /, '$1-$2-$3T');
  #|   const m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.(\d{1,9}))?(Z|[+-]\d\d:\d\d)?$/.exec(iso);
  #|   if (!m) return NaN;
  #|   const zone = m[8] || fallback;
  #|   if (!/^(Z|[+-](?:(?:0\d|1[0-3]):[0-5]\d|14:00))$/.test(zone)) return NaN;
  #|   const [year, month, day, hour, minute, second] = m.slice(1,7).map(Number);
  #|   if (year < 1 || hour > 23 || minute > 59 || second > 59) return NaN;
  #|   const dt = new Date(0);
  #|   dt.setUTCFullYear(year, month - 1, day);
  #|   if (dt.getUTCFullYear() !== year || dt.getUTCMonth() !== month-1 || dt.getUTCDate() !== day) return NaN;
  #|   dt.setUTCHours(hour, minute, second, Number(((m[7] || '') + '000').slice(0,3)));
  #|   const offset = zone === 'Z' ? 0 : (zone[0] === '-' ? -1 : 1) * (Number(zone.slice(1,3))*60 + Number(zone.slice(4)));
  #|   return dt.getTime() - offset * 60000;
  #| }

///|
fn timestamp(text : String, fallback~ : String = "") -> Int64 raise {
  let ms = parse_date(text, fallback)
  guard ms.is_finite() else {
    fail("invalid date or missing UTC offset: " + text)
  }
  ms.to_int64()
}

///|
extern "js" fn iso_date(ms : Double) -> String =
  #| ms => new Date(ms).toISOString()

///|
extern "js" fn output_path(
  dir : String,
  relative : String,
  suffix : String,
) -> String =
  #| (dir, relative, suffix) => process.getBuiltinModule('path').join(dir, relative + suffix)

///|
extern "js" fn basename(path : String) -> String =
  #| path => process.getBuiltinModule('path').basename(path)

///|
extern "js" fn report_link(report : String, photo : String) -> String =
  #| (report, photo) => {
  #|   const fs = process.getBuiltinModule('fs'), path = process.getBuiltinModule('path'), url = process.getBuiltinModule('url');
  #|   const canonical = name => {
  #|     let at=path.resolve(name), tail=[];
  #|     while(!fs.existsSync(at)){const parent=path.dirname(at);if(parent===at)break;tail.unshift(path.basename(at));at=parent;}
  #|     return path.join(fs.realpathSync.native(at),...tail);
  #|   };
  #|   const from=canonical(path.dirname(report)), to=canonical(photo);
  #|   const aRoot=path.parse(from).root,bRoot=path.parse(to).root;
  #|   const rootKey=s=>process.platform==='win32'?s.replace(/[A-Z]/g,c=>c.toLowerCase()):s;
  #|   if(rootKey(aRoot)!==rootKey(bRoot))return url.pathToFileURL(to).href;
  #|   const a=from.slice(aRoot.length).split(path.sep).filter(Boolean),b=to.slice(bRoot.length).split(path.sep).filter(Boolean);
  #|   // path.win32.relative folds Unicode names which the volume may keep distinct.
  #|   let common=0;while(common<a.length&&common<b.length&&a[common]===b[common])common++;
  #|   return './'+[...Array(a.length-common).fill('..'),...b.slice(common)].map(encodeURIComponent).join('/');
  #| }

///|
extern "js" fn new_output_path(target : String) -> String =
  #| target => {
  #|   const fs = process.getBuiltinModule('fs'), path = process.getBuiltinModule('path');
  #|   try { fs.lstatSync(target); return 'output already exists: ' + target; }
  #|   catch (err) { if (err.code !== 'ENOENT') return err.message; }
  #|   let at = path.dirname(path.resolve(target));
  #|   while (true) {
  #|     let entry;
  #|     try { entry = fs.lstatSync(at); }
  #|     catch (err) { if (err.code !== 'ENOENT') return err.message; }
  #|     if (entry) {
  #|       try { return fs.statSync(at).isDirectory() ? '' : 'output parent is not a directory: ' + at; }
  #|       catch (err) { return err.message; }
  #|     }
  #|     const parent = path.dirname(at);
  #|     if (parent === at) return 'output parent does not exist: ' + at;
  #|     at = parent;
  #|   }
  #| }

///|
extern "js" fn resolved_output_key(
  target : String,
  read_only : Bool,
  receive : (String) -> Unit,
) -> String =
  #| (() => {
  #| const cases = new Map(), windowsFolds = new Map();
  #| return (target, readOnly, receive) => {
  #|   const fs = process.getBuiltinModule('fs'), path = process.getBuiltinModule('path');
  #|   let full = path.resolve(target), at = full, tail = [];
  #|   try {
  #|     while (!fs.existsSync(at)) {
  #|       const parent = path.dirname(at);
  #|       if (parent === at) throw new Error('output parent does not exist: ' + at);
  #|       tail.unshift(path.basename(at)); at = parent;
  #|     }
  #|     full = path.join(fs.realpathSync.native(at), ...tail);
  #|     let insensitive = process.platform === 'win32';
  #|     if (process.platform === 'darwin') {
  #|       const st = fs.statSync(at, {bigint:true}), dev = String(st.dev);
  #|       if (!cases.has(dev)) {
  #|         // Probe existing names only: a preview must never create a case-test file.
  #|         const probe = (parent, name) => {
  #|           const alternate = name.replace(/[a-zA-Z]/, c => c === c.toLowerCase() ? c.toUpperCase() : c.toLowerCase());
  #|           if (alternate === name) return undefined;
  #|           const a = fs.lstatSync(path.join(parent, name), {bigint:true});
  #|           const b = fs.lstatSync(path.join(parent, alternate), {bigint:true, throwIfNoEntry:false});
  #|           return !!b && a.dev === b.dev && a.ino === b.ino;
  #|         };
  #|         let dir = st.isDirectory() ? at : path.dirname(at), found;
  #|         while (found === undefined) {
  #|           const parent = path.dirname(dir);
  #|           if (parent !== dir && fs.statSync(parent, {bigint:true}).dev === st.dev) {
  #|             found = probe(parent, path.basename(dir));
  #|             if (found === undefined) { dir = parent; continue; }
  #|           } else {
  #|             const name = fs.readdirSync(dir).find(n => /[a-zA-Z]/.test(n));
  #|             if (name) found = probe(dir, name);
  #|             else {
  #|               const plist = process.getBuiltinModule('child_process').execFileSync('/usr/sbin/diskutil', ['info','-plist',dir], {encoding:'utf8',stdio:'pipe',timeout:5000});
  #|               const personality = /<key>FileSystemPersonality<\/key>\s*<string>([^<]+)<\/string>/.exec(plist)?.[1];
  #|               if (!personality || !/APFS|HFS|FAT/i.test(personality)) throw new Error('cannot determine filename comparison for ' + dir);
  #|               found = !/case-sensitive/i.test(personality);
  #|             }
  #|           }
  #|         }
  #|         cases.set(dev, found);
  #|       }
  #|       insensitive = cases.get(dev);
  #|       full = full.normalize('NFD');
  #|     }
  #|     if(process.platform==='win32' && readOnly){
  #|       // No writes during verification. Existing files are matched by ID.
  #|       // For missing names conservatively reject ambiguous document paths.
  #|       full=full.toUpperCase().toLowerCase();
  #|     }else if(process.platform==='win32'){
  #|       const st=fs.statSync(at,{bigint:true}),dir=st.isDirectory()?at:path.dirname(at),dev=String(st.dev);
  #|       let scratch;
  #|       try{
  #|         full=[...full].map(c=>{
  #|           const lower=c.toLowerCase();if(c===lower||c.codePointAt(0)<128)return lower;
  #|           const key=dev+':'+c;if(windowsFolds.has(key))return windowsFolds.get(key);
  #|           // Unicode language casing is not the volume's filename table.
  #|           // Test only changed non-ASCII characters in an owned, empty probe.
  #|           if(!scratch)scratch=fs.mkdtempSync(path.join(dir,'.trailstamp-names-'));
  #|           const file=path.join(scratch,'n'+c);let folded=c;
  #|           try{
  #|             fs.writeFileSync(file,'',{flag:'wx'});
  #|             const original=fs.statSync(file,{bigint:true});
  #|             const alternate=fs.statSync(path.join(scratch,'n'+lower),{bigint:true,throwIfNoEntry:false});
  #|             if(alternate&&original.dev===alternate.dev&&original.ino===alternate.ino)folded=lower;
  #|           }finally{if(fs.existsSync(file))fs.unlinkSync(file);}
  #|           windowsFolds.set(key,folded);return folded;
  #|         }).join('');
  #|       }finally{if(scratch)fs.rmdirSync(scratch);}
  #|     }else if(insensitive)full=full.toLowerCase();
  #|     receive(full);
  #|     return '';
  #|   } catch (err) { return err.message; }
  #| };
  #| })()

///|
fn output_key(target : String, read_only~ : Bool = false) -> String raise {
  let mut key = ""
  let error = resolved_output_key(target, read_only, value => key = value)
  guard error.is_empty() else { fail(error) }
  key
}

///|
extern "js" fn parent_key(key : String) -> String =
  #| key => process.getBuiltinModule('path').dirname(key)

///|
extern "js" fn nested_keys(a : String, b : String) -> Bool =
  #| (a,b) => {
  #|   const sep = process.getBuiltinModule('path').sep;
  #|   return a === b || a.startsWith(b + sep) || b.startsWith(a + sep);
  #| }

///|
fn paths_overlap(
  a : String,
  b : String,
  read_only~ : Bool = false,
) -> Bool raise {
  nested_keys(output_key(a, read_only~), output_key(b, read_only~))
}

///|
fn reserve_output(target : String, reserved : Map[String, Bool]) -> Unit raise {
  let key = output_key(target)
  guard reserved.get(key) is None else {
    fail("another photo already needs this output path: " + target)
  }
  let parents = []
  let mut at = key
  while true {
    let parent = parent_key(at)
    if parent == at {
      break
    }
    guard reserved.get(parent) != Some(true) else {
      fail("another photo plans a file in this output's parent path: " + target)
    }
    parents.push(parent)
    at = parent
  }
  for parent in parents {
    reserved[parent] = false
  }
  reserved[key] = true
}

///|
extern "js" fn scan_photos(
  root : String,
  output : String,
  receive : (String, String) -> Unit,
) -> String =
  #| (root, output, receive) => {
  #|   const fs = process.getBuiltinModule('fs'), path = process.getBuiltinModule('path');
  #|   try {
  #|     // File identity survives path case aliases; bigint retains full Windows file IDs.
  #|     const source = fs.statSync(root, {bigint:true});
  #|     const dest = fs.statSync(output, {bigint:true, throwIfNoEntry:false});
  #|     const same = (a,b) => a.dev === b.dev && a.ino === b.ino;
  #|     const exclude = dest && !same(source, dest);
  #|     const pending = [''];
  #|     while (pending.length) {
  #|       const relative = pending.pop(), current = path.join(root, relative);
  #|       if (relative && exclude && same(fs.statSync(current, {bigint:true}), dest)) continue;
  #|       const entries = fs.readdirSync(current, {withFileTypes: true}).sort((a,b) => a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
  #|       for (const entry of entries) {
  #|         const child = path.join(relative, entry.name);
  #|         if (entry.isDirectory()) pending.push(child);
  #|         else if (entry.isFile() && /\.jpe?g$/i.test(entry.name)) receive(path.join(root, child), child);
  #|       }
  #|     }
  #|     return '';
  #|   } catch (err) { return err.message; }
  #| }

///|
/// Publish each output with exclusive creation even for concurrent invocations.
extern "js" fn save_output(target : String, content : Bytes) -> String =
  #| (target, content) => {
  #|   const fs = process.getBuiltinModule('fs'), path = process.getBuiltinModule('path');
  #|   let staging;
  #|   try {
  #|     const dir = path.dirname(target);
  #|     fs.mkdirSync(dir, {recursive:true});
  #|     staging = fs.mkdtempSync(path.join(dir, '.trailstamp-'));
  #|     const tmp = path.join(staging, 'output');
  #|     fs.writeFileSync(tmp, content, {flag:'wx'});
  #|     try { fs.linkSync(tmp, target); }
  #|     catch (err) {
  #|       if (!['ENOSYS','ENOTSUP','EOPNOTSUPP','EPERM'].includes(err.code)) throw err;
  #|       fs.copyFileSync(tmp, target, fs.constants.COPYFILE_EXCL);
  #|     }
  #|     return '';
  #|   } catch (err) { return err.code === 'EEXIST' ? 'output already exists: ' + target : err.message; }
  #|   finally {
  #|     if (staging) {
  #|       try {
  #|         const tmp = path.join(staging, 'output');
  #|         if (fs.existsSync(tmp)) fs.unlinkSync(tmp);
  #|         fs.rmdirSync(staging);
  #|       } catch (err) { process.stderr.write('Temporary output cleanup failed: ' + err.message + '\n'); }
  #|     }
  #|   }
  #| }

///|
extern "js" fn exit_status(code : Int32) -> Unit =
  #| code => { process.exitCode = code; }

///|
extern "js" fn stderr(message : String) -> Unit =
  #| message => { process.stderr.write(message + '\n'); }
