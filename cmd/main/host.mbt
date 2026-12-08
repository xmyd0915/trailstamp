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
extern "js" fn scan_photos(
  root : String,
  output : String,
  receive : (String, String) -> Unit,
) -> String =
  #| (root, output, receive) => {
  #|   const fs = process.getBuiltinModule('fs'), path = process.getBuiltinModule('path');
  #|   try {
  #|     // Resolve existing ancestors so output aliases are excluded on case-insensitive volumes too.
  #|     const canonical = value => {
  #|       let at = path.resolve(value), tail = [];
  #|       while (!fs.existsSync(at)) { tail.unshift(path.basename(at)); at = path.dirname(at); }
  #|       return path.join(fs.realpathSync(at), ...tail);
  #|     };
  #|     const source = canonical(root), dest = canonical(output);
  #|     const pending = [''];
  #|     while (pending.length) {
  #|       const relative = pending.pop(), current = path.join(root, relative);
  #|       if (relative && canonical(current) === dest && source !== dest) continue;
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
