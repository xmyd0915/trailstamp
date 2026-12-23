"""Check offline position overviews against actual CLI and GeoJSON output."""
import json
import os
import shutil
import unicodedata
from html.parser import HTMLParser
from pathlib import Path


class MapReport(HTMLParser):
    def __init__(self, source):
        super().__init__()
        self.pins = []
        self.ids = set()
        self.maps = []
        self.feed(source)

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if "id" in attrs:
            assert attrs["id"] not in self.ids, attrs["id"]
            self.ids.add(attrs["id"])
        if tag == "svg" and attrs.get("id") == "photo-map":
            self.maps.append(attrs)
        if tag == "a" and "map-pin" in attrs.get("class", "").split():
            self.pins.append(attrs)


def check_map(folder, work, run):
    root = work / "position-map"
    root.mkdir()
    photos = [folder / name for name in ("FurnaceCreekInn.jpg", "FurnaceCreekInn2.jpg", "FurnaceCreekInn3.jpg")]
    bad = root / "broken.jpg"
    bad.write_bytes(b"broken camera transfer")
    report, geojson = root / "preview.html", root / "positions.geojson"
    rows = run("--track", folder / "FurnaceCreekInn.gpx", "--offset", "-08:00",
               "--out", root / "tagged", "--dry-run", "--report", report,
               "--geojson", geojson, *photos, bad, code=2)
    page = MapReport(report.read_text(encoding="utf-8"))
    assert len(page.maps) == 1, "the photo report has no offline position overview"
    assert len(page.pins) == 3
    features = json.loads(geojson.read_text(encoding="utf-8"))["features"]
    for index, (pin, row, feature) in enumerate(zip(page.pins, rows, features)):
        assert pin["data-rows"] == str(index)
        assert pin["href"] == f"#photo-{index}" and f"photo-{index}" in page.ids
        assert abs(float(pin["data-lat"]) - row["lat"]) < 1e-10
        assert abs(float(pin["data-lon"]) - row["lon"]) < 1e-10
        assert feature["geometry"]["coordinates"] == [row["lon"], row["lat"]]
    assert float(page.pins[0]["data-x"]) > float(page.pins[2]["data-x"]), "east must be right"
    assert float(page.pins[0]["data-y"]) > float(page.pins[2]["data-y"]), "north must be up"
    assert not (root / "tagged").exists()

    def controlled(name, coords):
        track = root / (name + ".gpx")
        points = ''.join(f'<trkpt lat="{lat}" lon="{lon}"><time>2008-05-08T17:54:{sec}Z</time></trkpt>'
                         for sec, (lat, lon) in zip(("28", "34", "41"), coords))
        track.write_text('<gpx xmlns="http://www.topografix.com/GPX/1/1" version="1.1" creator="TrailStamp test">'
                         '<trk><trkseg>' + points + '</trkseg></trk></gpx>', encoding="utf-8")
        report = root / (name + ".html")
        run("--track", track, "--offset", "-08:00", "--out", root / name,
            "--dry-run", "--report", report, *photos)
        return MapReport(report.read_text(encoding="utf-8"))

    same = controlled("same-position", [(35, 140)] * 3)
    assert len(same.pins) == 1 and same.pins[0]["data-rows"] == "0,1,2"
    dateline = controlled("dateline", [(10, 179.9), (10.1, -179.9), (10.2, -180)])
    xs = [float(pin["data-x"]) for pin in dateline.pins]
    assert max(xs) - min(xs) < .21, "the dateline was plotted as a trip around the world"
    assert xs[0] < xs[2] < xs[1]
    poles = controlled("pole", [(90, -120), (90, 0), (90, 150)])
    assert len(poles.pins) == 1, "all longitudes at the pole identify the same place"
    controlled("nearby", [(35, 140), (35.00001, 140.00001), (36, 141)])
    empty = root / "empty.html"
    run("--track", folder / "FurnaceCreekInn.gpx", "--offset", "-07:00",
        "--out", root / "empty-output", "--report", empty, *photos, code=2)
    no_positions = MapReport(empty.read_text(encoding="utf-8"))
    assert not no_positions.pins and "map-empty" in no_positions.ids
    # Generate a real delivery, then relocate its entire directory tree.
    staging = root / "移交前 café #%"
    names = ["相机 A/café # 1%.jpg", "相机 B/café # 1%.jpg", "相机 B/第二天/e\u0301 & 海边.jpeg"]
    for photo, name in zip(photos, names):
        target = staging / "原照片" / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(photo, target)
    track = staging / "轨迹 # %.gpx"
    shutil.copyfile(folder / "FurnaceCreekInn.gpx", track)
    report = staging / "浏览" / "索引 #%.html"
    delivered = run("--track", track, "--offset", "-08:00", "--photos", staging / "原照片",
                    "--out", staging / "成品照片", "--format", "jpeg", "--report", report,
                    "--receipt", staging / "check.html", "--manifest", staging / "成品照片/list.json",
                    "--geojson", staging / "浏览" / "位置 #%.geojson")
    assert len(delivered) == 3 and all(row["status"] == "located" for row in delivered)
    sibling_report = staging / "K" / "index.html"
    sibling = run("--track", track, "--offset", "-08:00", "--out", staging / "\u212a",
                  "--format", "jpeg", "--report", sibling_report, photos[0])
    assert sibling[0]["status"] == "located"
    moved = root / "已移动 & cafe\u0301 #%"
    assert staging.resolve().parent == root.resolve() and moved.resolve().parent == root.resolve()
    staging.rename(moved)
    received = moved / "成品照片"
    # ZIP tools often preserve only whole seconds. Exercise actual browser
    # reads on that boundary, keeping every original photograph untouched.
    for copy in received.rglob("*"):
        if copy.is_file() and copy.suffix.lower() in (".jpg", ".jpeg"):
            os.utime(copy, (1704067200, 1704067200))
    (root / "empty-folder").mkdir()
    edited = root / "incomplete"

    def copy_decomposed(source, destination):
        # Model a copy tool that rewrites accents even on an NFC-preserving disk.
        target = Path(destination)
        return shutil.copyfile(source, target.with_name(unicodedata.normalize("NFD", target.name)))

    shutil.copytree(received, edited, copy_function=copy_decomposed)
    assert [r["status"] for r in run("--check-manifest", edited / "list.json")] == ["verified"] * 3
    # Use the enumerated spelling to modify a file. NFC is an identifier,
    # not necessarily an openable path on an exFAT volume.
    copies = {unicodedata.normalize("NFC", p.relative_to(edited).as_posix()): p
              for p in edited.rglob("*") if p.suffix.lower() in (".jpg", ".jpeg")}
    canonical = [unicodedata.normalize("NFC", name) for name in names]
    assert set(copies) == set(canonical)
    copies[canonical[0]].unlink()
    altered = copies[canonical[1]]
    raw = altered.read_bytes()
    altered.write_bytes(raw[:-1] + bytes([raw[-1] ^ 1]))
    (edited / "extra & 'photo'.XMP").write_bytes(b"unrelated")
    comparison = run("--check-manifest", edited / "list.json", code=2)
    assert [(r["path"], r["status"]) for r in comparison] == [
        (canonical[0], "missing"), (canonical[1], "changed"), (canonical[2], "verified"),
        ("extra & 'photo'.XMP", "extra")], comparison
    run("--track", moved / track.name, "--offset", "-08:00",
        "--photos", moved / "原照片", "--out", root / "xmp", "--receipt", root / "sidecars.html")
    (root / "receipt-test.json").write_text(json.dumps({
        "page": (moved / "check.html").relative_to(root).as_posix(),
        "folder": received.relative_to(root).as_posix(), "expected": comparison,
    }, ensure_ascii=False), encoding="utf-8")
    portable = {"report": (moved / report.relative_to(staging)).relative_to(root).as_posix(),
                "photos": [(moved / Path(row["jpeg"]).relative_to(staging)).relative_to(root).as_posix()
                           for row in delivered]}
    sibling_portable = {"report": (moved / sibling_report.relative_to(staging)).relative_to(root).as_posix(),
                        "photos": [(moved / Path(sibling[0]["jpeg"]).relative_to(staging)).relative_to(root).as_posix()]}
    from project import make_project, write_project
    project_root = root / "camera-project"
    config = write_project(project_root, make_project(folder, project_root))
    project_rows = run("--project", config, "--report", project_root / "index.html", code=2)
    Path(project_rows[0]["jpeg"]).unlink()
    resumed = run("--project", config, "--resume", "--report", project_root / "resume.html", code=2)
    assert resumed[0]["delivery"] == "written" and sum(r.get("delivery") == "reused" for r in resumed) == 5
    run("--project", config, "--verify", "--report", project_root / "verify.html", code=2)
    relocated = root / "moved-camera-project"
    assert project_root.resolve().parent == root.resolve() and relocated.resolve().parent == root.resolve()
    project_root.rename(relocated)
    project_portable = {
        "report": (relocated / "index.html").relative_to(root).as_posix(),
        "photos": [(relocated / Path(row["jpeg"]).relative_to(project_root)).relative_to(root).as_posix()
                   for row in project_rows if row["status"] == "located"],
        "cameras": {"相机 A": 3, "相机 B": 4},
        "resume": (relocated / "resume.html").relative_to(root).as_posix(),
        "verify": (relocated / "verify.html").relative_to(root).as_posix(),
    }
    (root / "portable.json").write_text(json.dumps([portable, sibling_portable, project_portable], ensure_ascii=False), encoding="utf-8")
    (root / "expected.json").write_text(json.dumps(rows), encoding="utf-8")
    print("Offline overview matches real GeoJSON positions; coincident photos, dateline, poles and empty results checked.")
    return root


if __name__ == "__main__":
    import argparse
    import tempfile
    import subprocess
    import os
    from reference import run, download_samples, HASHES
    import hashlib
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--browser", nargs="+")
    parser.add_argument("--engines", nargs="+", default=["chromium"],
                        choices=["chromium", "firefox", "webkit"])
    args = parser.parse_args()
    def verify(work):
        samples = args.samples.resolve() if args.samples else work / "samples"
        if not args.samples:
            download_samples(samples)
        for name, digest in HASHES.items():
            assert hashlib.sha256((samples / name).read_bytes()).hexdigest() == digest, name
        root = check_map(samples, work, run)
        for engine in args.engines if args.browser else []:
            subprocess.run([*args.browser, str(root)], check=True,
                           env={**os.environ, "TRAILSTAMP_ENGINE": engine})
            from PIL import Image
            with Image.open(root / "marker.png") as image:
                assert image.mode in ("RGB", "RGBA"), image.mode
                width, height = image.size
                stride = 3 if image.mode == "RGB" else 4
                pixels = image.tobytes()
                # Count antialiased white glyph pixels, excluding the marker's border.
                light = sum(all(value > 160 for value in pixels[(y*width+x)*stride:(y*width+x)*stride+3])
                            for y in range(8, height-8) for x in range(8, width-8))
                assert light >= 3, "the marker count is laid out but not actually painted"
    if args.output:
        args.output.mkdir(parents=True, exist_ok=True)
        verify(args.output.resolve())
    else:
        with tempfile.TemporaryDirectory(prefix="trailstamp-map-") as tmp:
            verify(Path(tmp))
