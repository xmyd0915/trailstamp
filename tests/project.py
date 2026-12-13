"""Two constructed camera clocks over the fixed Exiv2 field-photo originals."""
import copy
import hashlib
import json
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile


def make_project(folder, root):
    root.mkdir(parents=True)
    shutil.copyfile(folder / "FurnaceCreekInn.gpx", root / "walk.gpx")
    originals = [folder / f"FurnaceCreekInn{n}.jpg" for n in ("", "2", "3")]
    # Camera A is set to local +08 rather than the original -08 clock.
    # Camera B is fast by 120/126/133 seconds: two anchors recover 28/34/41.
    times = {
        "A": [b"2008:05:09 01:54:28", b"2008:05:09 01:54:34", b"2008:05:09 01:54:41"],
        "B": [b"2008:05:08 09:56:28", b"2008:05:08 09:56:40", b"2008:05:08 09:56:54"],
    }
    for camera, dates in times.items():
        for index, (photo, date) in enumerate(zip(originals, dates)):
            data = photo.read_bytes()
            old = [b"2008:05:08 09:54:28", b"2008:05:08 09:54:34", b"2008:05:08 09:54:41"][index]
            assert old in data, photo
            target = root / "photos" / camera / ("IMG_0001.JPG" if index == 0 else f"day 2/位置 # {index}%.jpg")
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data.replace(old, date))
    (root / "photos/B/broken.jpg").write_bytes(b"interrupted transfer")
    example = Path(__file__).resolve().parents[1] / "examples/multi-camera/trip.json"
    return json.loads(example.read_text(encoding="utf-8"))


def write_project(root, data):
    path = root / "trip.json"
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    return path


def check_project(folder, work, run, expected, jpeg_parts, exiftool=None, pixels=False):
    root = work / "multi camera & 行程"
    data = make_project(folder, root)
    config = write_project(root, data)
    original = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in (root / "photos").rglob("*.jpg")}
    original.update({p: hashlib.sha256(p.read_bytes()).hexdigest() for p in (root / "photos").rglob("*.JPG")})
    planned = run("--project", config, "--dry-run", "--report", root / "preview.html",
                  "--geojson", root / "preview.geojson", code=2)
    assert len(planned) == 7 and sum(r["status"] == "planned" for r in planned) == 6
    assert not (root / "tagged").exists()
    rows = run("--project", config, "--report", root / "report.html", "--geojson", root / "photos.geojson", code=2)
    assert len(rows) == len(planned)
    for actual, preview in zip(rows, planned):
        assert actual["camera"] in ("相机 A", "相机 B")
        if actual["status"] == "skipped":
            assert actual == preview and actual["camera"] == "相机 B"
            continue
        name = Path(actual["photo"]).name
        index = 0 if name == "IMG_0001.JPG" else (1 if "1%" in name else 2)
        expected_name = ["FurnaceCreekInn.jpg", "FurnaceCreekInn2.jpg", "FurnaceCreekInn3.jpg"][index]
        lat, lon, ele, time = expected[expected_name]
        assert actual["utc"] == "2008-05-08T" + time + ".000Z", actual
        assert abs(actual["lat"] - lat) < 2e-8 and abs(actual["lon"] - lon) < 2e-8
        assert abs(actual["elevation_m"] - ele) < 1e-6
        assert actual["clock_correction_ms"] == (0 if actual["camera"] == "相机 A" else [-120000, -126000, -133000][index])
        assert len(actual["clock_anchors"]) == (0 if actual["camera"] == "相机 A" else 2)
        assert actual["camera_utc"] == (actual["utc"] if actual["camera"] == "相机 A" else ["2008-05-08T17:56:28.000Z", "2008-05-08T17:56:40.000Z", "2008-05-08T17:56:54.000Z"][index])
        target = Path(actual["jpeg"])
        assert target.relative_to(root / "tagged").parts[0] == actual["camera"]
        assert jpeg_parts(target.read_bytes())[0] == jpeg_parts(Path(actual["photo"]).read_bytes())[0]
        for key in ("camera", "camera_utc", "clock_correction_ms", "clock_anchors", "utc", "lat", "lon", "matches"):
            assert actual[key] == preview[key], key
        assert actual["jpeg"] == preview["planned_jpeg"]
        if pixels:
            from PIL import Image
            with Image.open(target) as a, Image.open(actual["photo"]) as b:
                assert a.mode == b.mode and a.size == b.size and a.tobytes() == b.tobytes()
    for name in ("photos.geojson", "preview.geojson"):
        features = json.loads((root / name).read_text(encoding="utf-8"))["features"]
        successes = [r for r in (planned if name.startswith("preview") else rows) if r["status"] != "skipped"]
        assert len(features) == 6
        for feature, result in zip(features, successes):
            for key in ("camera", "camera_utc", "clock_correction_ms", "clock_anchors"):
                assert feature["properties"][key] == result[key], key
    from html.parser import HTMLParser
    class Clocks(HTMLParser):
        def __init__(self, text):
            super().__init__()
            self.cameras, self.corrections = [], []
            self.feed(text)
        def handle_starttag(self, tag, attrs):
            attrs = dict(attrs)
            if tag == "tr" and "data-camera" in attrs:
                self.cameras.append(attrs["data-camera"])
            if "data-correction-ms" in attrs:
                self.corrections.append(int(attrs["data-correction-ms"]))
    for name in ("preview.html", "report.html"):
        page = Clocks((root / name).read_text(encoding="utf-8"))
        assert page.cameras == [r["camera"] for r in rows]
        assert page.corrections == [r["clock_correction_ms"] for r in rows if r["status"] != "skipped"]
    if exiftool:
        targets = [Path(r["jpeg"]) for r in rows if r["status"] == "located"]
        proc = subprocess.run([*exiftool, "-json", "-n", "-GPSLatitude", "-GPSLongitude", "-GPSAltitude",
                               "-GPSDateTime", *[p.as_posix() for p in targets]],
                              check=True, capture_output=True, text=True, encoding="utf-8")
        metadata = {Path(v["SourceFile"]).resolve(): v for v in json.loads(proc.stdout)}
        for result in rows:
            if result["status"] != "located":
                continue
            tags = metadata[Path(result["jpeg"]).resolve()]
            assert abs(tags["GPSLatitude"] - result["lat"]) < 2e-8
            assert abs(tags["GPSLongitude"] - result["lon"]) < 2e-8
            assert abs(tags["GPSAltitude"] - result["elevation_m"]) < 0.00051
            assert tags["GPSDateTime"].replace("2008:05:08 ", "2008-05-08T").replace("Z", ".000Z") == result["utc"]
        print("ExifTool independently read both cameras' six GPS JPEGs; coordinates, altitude and corrected UTC agree.")
    assert all(hashlib.sha256(p.read_bytes()).hexdigest() == digest for p, digest in original.items())
    assert all(r["status"] == "skipped" for r in run("--project", config, code=2))

    def reject(change, *args):
        bad = copy.deepcopy(data)
        bad["out"] = "must not exist"
        change(bad)
        write_project(root, bad)
        assert run("--project", config, *args, code=1) == []
        assert not (root / "must not exist").exists()

    reject(lambda d: d.update(version=2))
    reject(lambda d: d.update(max_gap=0))
    reject(lambda d: d.update(max_gap=1.5))
    reject(lambda d: d.update(format="heic"))
    reject(lambda d: d.update(track=["walk.gpx"]))
    reject(lambda d: d.update(cameras=[]))
    reject(lambda d: d["cameras"][1].update(offset="+25:00"))
    reject(lambda d: d["cameras"][1].update(offest="-08:00"))
    reject(lambda d: d["cameras"][1].update(sync=[{}]))
    reject(lambda d: d["cameras"][1]["sync"].reverse())
    reject(lambda d: d["cameras"][1].update(photos="missing"))
    reject(lambda d: d["cameras"][1].update(photos="photos"))
    reject(lambda d: d["cameras"][1].update(photos="photos/A"))
    reject(lambda d: d["cameras"][1].update(name="相机 A"))
    for name in ("../escape", "A/B", "A\\B", "CON", "nul.jpg", "C:", "a.", "a ", ".", "", "a\n"):
        reject(lambda d: d["cameras"][1].update(name=name))
    for args in (("--offset", "-08:00"), ("--track", root / "walk.gpx"), ("--out", root / "override"),
                 ("--photos", root / "photos"), ("--format", "jpeg"), ("--max-gap", "60"),
                 ("--sync", "2008-05-08T00:00:00Z=2008-05-08T00:00:00Z"), (root / "photos/A/IMG_0001.JPG",),
                 ("--project", config)):
        reject(lambda d: None, *args)
    if (root / "photos/a").exists():
        reject(lambda d: d["cameras"][1].update(photos="photos/a"))
    probe = root / "CaseProbe"
    probe.write_bytes(b"case")
    if (root / "caseprobe").exists():
        reject(lambda d: [d["cameras"][0].update(name="Camera"), d["cameras"][1].update(name="camera")])
    # An existing output directory inside a camera must be excluded on rerun.
    nested = copy.deepcopy(data)
    nested["out"] = "photos/A/delivery"
    write_project(root, nested)
    assert len(run("--project", config, code=2)) == 7
    assert len(run("--project", config, code=2)) == 7
    nested_out, saved = root / "photos/A/delivery", root / "saved-delivery"
    assert nested_out.resolve().is_relative_to(root.resolve()) and saved.parent == root
    nested_out.rename(saved)
    write_project(root, data)
    # Parsed strings must be distinct keys, including escaped spelling.
    config.write_text('{"version":1,"\\u0076ersion":1}', encoding="utf-8")
    assert run("--project", config, code=1) == []
    write_project(root, data)
    # A fixed correction and XMP output reuse the same per-camera pipeline.
    single = copy.deepcopy(data)
    single["out"] = "fixed-sidecars"
    single["format"] = "xmp"
    single["cameras"] = [single["cameras"][1]]
    single["cameras"][0]["sync"] = single["cameras"][0]["sync"][:1]
    write_project(root, single)
    fixed = run("--project", config, code=2)
    first = next(r for r in fixed if Path(r["photo"]).name == "IMG_0001.JPG")
    assert first["utc"] == "2008-05-08T17:54:28.000Z" and first["clock_correction_ms"] == -120000
    assert Path(first["sidecar"]).read_text(encoding="utf-8").find('2008-05-08T17:54:28.000Z') >= 0
    # Explicit EXIF timezone overrides the profile fallback (a real JPEG with
    # a controlled minimal Exif block, preserving the original compressed image).
    from reference import add_app1
    date, zone = b"2008:05:08 09:54:28\0", b"-08:00\0"
    def entry(tag, kind, count, address):
        return struct.pack("<HHII", tag, kind, count, address)
    tiff = (b"II*\0" + struct.pack("<I", 8) + struct.pack("<H", 1) + entry(0x8769, 4, 1, 26)
            + struct.pack("<I", 0) + struct.pack("<H", 2)
            + entry(0x9003, 2, len(date), 56) + entry(0x9011, 2, len(zone), 56 + len(date))
            + struct.pack("<I", 0) + date + zone)
    explicit = root / "explicit"
    explicit.mkdir()
    image = jpeg_parts((folder / "FurnaceCreekInn.jpg").read_bytes())[0]
    (explicit / "one.jpg").write_bytes(add_app1(image, b"Exif\0\0" + tiff))
    single["cameras"] = [{"name": "explicit", "photos": "explicit", "offset": "+08:00"}]
    single["out"] = "explicit-out"
    write_project(root, single)
    actual, = run("--project", config)
    assert actual["utc"] == "2008-05-08T17:54:28.000Z" and actual["clock_correction_ms"] == 0
    # Reopen from a different cwd, then move the entire tree and resolve the
    # same relative config again. Do not rewrite the profile paths.
    single = copy.deepcopy(data)
    single["out"] = "reopened"
    write_project(root, single)
    from reference import ROOT
    subprocess.run(["moon", "build", "--target", "js", "--release"], cwd=ROOT, check=True, capture_output=True)
    entrypoint = ROOT / "_build/js/release/build/cmd/main/main.js"
    def elsewhere(path, cwd):
        proc = subprocess.run(["node", str(entrypoint), "--project", str(path), "--dry-run"],
                              cwd=cwd, capture_output=True, text=True, encoding="utf-8")
        assert proc.returncode == 2, (proc.stdout, proc.stderr)
        return [json.loads(line) for line in proc.stdout.splitlines()]
    reopened = elsewhere(config, work)
    assert [r.get("utc") for r in reopened] == [r.get("utc") for r in rows]
    moved = work / "relocated 项目"
    assert root.resolve().parent == moved.resolve().parent == work.resolve()
    root.rename(moved)
    relocated = elsewhere(moved / "trip.json", work)
    assert [r.get("utc") for r in relocated] == [r.get("utc") for r in rows]
    assert all(Path(r["photo"]).is_relative_to(moved) for r in relocated)
    assert not (moved / "reopened").exists()
    # Windows editors may write a UTF-8 BOM; paths and times stay the same.
    project = moved / "trip.json"
    project.write_text(project.read_text(encoding="utf-8"), encoding="utf-8-sig")
    bom = elsewhere(project, work)
    assert [r.get("utc") for r in bom] == [r.get("utc") for r in relocated]
    print("Multi-camera trip: separate timezones/drift, six correct JPEGs, one damaged skip; preview agrees; invalid projects write nothing.")


if __name__ == "__main__":
    import argparse
    from reference import ROOT, EXPECTED, HASHES, run, jpeg_parts, download_samples
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=Path, help="use the fixed Exiv2 originals already downloaded")
    parser.add_argument("--demo", type=Path, help="create a new trip directory to try --project yourself")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="trailstamp-project-") as temporary:
        samples = options.samples.resolve() if options.samples else Path(temporary) / "samples"
        if not options.samples:
            download_samples(samples)
        for name, digest in HASHES.items():
            assert hashlib.sha256((samples / name).read_bytes()).hexdigest() == digest, name
        if options.demo:
            destination = options.demo.resolve()
            if destination.exists():
                raise SystemExit("Choose a new --demo directory; existing contents are preserved.")
            config = write_project(destination, make_project(samples, destination))
            print("Created a demo using copies with constructed camera clocks:", config.name)
        else:
            check_project(samples, Path(temporary), run, EXPECTED, jpeg_parts)
