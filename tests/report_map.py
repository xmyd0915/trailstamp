"""Check offline position overviews against actual CLI and GeoJSON output."""
import json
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
    (root / "expected.json").write_text(json.dumps(rows), encoding="utf-8")
    print("Offline overview matches real GeoJSON positions; coincident photos, dateline, poles and empty results checked.")
    return root


if __name__ == "__main__":
    import argparse
    import tempfile
    import subprocess
    from reference import run, download_samples, HASHES
    import hashlib
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--browser", nargs="+")
    args = parser.parse_args()
    def verify(work):
        samples = args.samples.resolve() if args.samples else work / "samples"
        if not args.samples:
            download_samples(samples)
        for name, digest in HASHES.items():
            assert hashlib.sha256((samples / name).read_bytes()).hexdigest() == digest, name
        root = check_map(samples, work, run)
        if args.browser:
            subprocess.run([*args.browser, str(root)], check=True)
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
