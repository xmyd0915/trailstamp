"""Check the CLI against three photographs from Exiv2's Furnace Creek field example."""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
from urllib.request import Request, urlopen
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
UPSTREAM = "https://raw.githubusercontent.com/Exiv2/exiv2/95e9f03b7ffb95083900a0e19c9bfbb64d4ca29e/test/data/"
HASHES = {
    "FurnaceCreekInn.gpx": "1cf07ac5d340844d52ba8fbce14e3c81025a5b698a35f9c9b3f439f0d3775367",
    "FurnaceCreekInn.jpg": "af6582b72a60ce583b04cadb5bffb81f858e573ea3d1f07821a4300f8be2c730",
    "FurnaceCreekInn2.jpg": "b42901120250a7ed37d01f57f9bf670123cbacdeca8956b01109571a97f7505f",
    "FurnaceCreekInn3.jpg": "9c467cc523ce00a2f786c458d735d20b9d71b628e82b6c0e81e83eca9edf913f",
}
# ExifTool 13.65 geotag results, using the camera's UTC-08:00 clock.
EXPECTED = {
    "FurnaceCreekInn.jpg": (36.44857532866836, -116.85524490381854, -14.413541320942581, "17:54:28"),
    "FurnaceCreekInn2.jpg": (36.44858031189084, -116.85525775144946, -14.675681818181818, "17:54:34"),
    "FurnaceCreekInn3.jpg": (36.44858314690529, -116.85530427819721, -14.682963520120346, "17:54:41"),
}


def read_xmp(path):
    desc = ET.parse(path).find(".//{http://www.w3.org/1999/02/22-rdf-syntax-ns#}Description")
    data = {key.rsplit("}", 1)[-1]: value for key, value in desc.attrib.items()}

    def coordinate(value):
        degrees, minutes = value[:-1].split(",")
        sign = -1 if value[-1] in "SW" else 1
        return sign * (int(degrees) + float(minutes) / 60)

    n, d = map(int, data["GPSAltitude"].split("/"))
    altitude = n / d * (-1 if data["GPSAltitudeRef"] == "1" else 1)
    return coordinate(data["GPSLatitude"]), coordinate(data["GPSLongitude"]), altitude, data["GPSTimeStamp"]


def run(*args, code=0):
    proc = subprocess.run(["moon", "run", "cmd/main", "--target", "js", "--", *map(str, args)],
                          cwd=ROOT, text=True, encoding="utf-8", capture_output=True)
    if proc.returncode != code:
        raise AssertionError((proc.returncode, proc.stdout, proc.stderr))
    return [json.loads(line) for line in proc.stdout.splitlines() if line]


def check_segments(work, real_track, photo):
    namespace = "http://www.topografix.com/GPX/1/1"

    def track_file(name, segments):
        root = ET.Element("gpx", version="1.1", creator="TrailStamp test", xmlns=namespace)
        track = ET.SubElement(root, "trk")
        for segment in segments:
            group = ET.SubElement(track, "trkseg")
            for lat, lon, when in segment:
                point = ET.SubElement(group, "trkpt", lat=str(lat), lon=str(lon))
                if when:
                    ET.SubElement(point, "time").text = "2008-05-08T" + when + "Z"
        path = work / name
        ET.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)
        return path

    start = (36.448572837, -116.855238480, "17:54:25")
    end = (36.448581973, -116.855262034, "17:54:36")
    split = track_file("split.gpx", [[start], [end]])
    untimed = track_file("untimed.gpx", [[start, (36.44, -116.85, None), end]])
    continuous = track_file("continuous.gpx", [[start, end]])
    other = track_file("other-camera.gpx", [[(51, 7, "17:54:25"), (51, 7, "17:54:36")]])

    def locate(tracks, out, code=0):
        args = []
        for path in tracks:
            args.extend(["--track", path])
        row, = run(*args, "--out", work / out, "--offset", "-08:00", photo, code=code)
        assert (work / out / (photo.name + ".xmp")).is_file() == (code == 0)
        return row

    for gap in (split, untimed):
        assert "coverage" in locate([gap], "gap-" + gap.stem, code=2)["reason"]
    for tracks, label in (([split, continuous], "two-v11"), ([split, real_track], "v10-and-v11")):
        row = locate(tracks, label)
        assert row["status"] == "located" and abs(row["lat"] - EXPECTED[photo.name][0]) < 2e-8
        assert [source["file"] for source in row["matches"]] == [str(tracks[1])]
    repeated = locate([continuous, continuous], "corroborated")
    assert len(repeated["matches"]) == 2
    assert "different positions" in locate([continuous, other], "conflict", code=2)["reason"]


def check_exiftool(command, track, photos, out, work):
    def exiftool(*args):
        result = subprocess.run([*command, *map(str, args)], check=True, capture_output=True,
                                text=True, encoding="utf-8")
        return result.stdout

    def metadata(path):
        return json.loads(exiftool("-json", "-n", "-DateTimeOriginal", "-GPSLatitude",
                                   "-GPSLongitude", "-GPSAltitude", "-GPSDateTime", "-GPSMapDatum",
                                   path.as_posix()))[0]

    def instant(date):
        day, clock = date.split(" ")
        return datetime.fromisoformat(day.replace(":", "-") + "T" + clock.replace("Z", "+00:00"))

    for photo in photos:
        original = metadata(photo)
        reference = work / ("exiftool-" + photo.name)
        exiftool("-o", reference.as_posix(), "-api", "GeoMaxIntSecs=120", "-api", "GeoMaxExtSecs=0",
                 "-geotag", track.as_posix(), "-geotime=" + original["DateTimeOriginal"] + "-08:00",
                 photo.as_posix())
        expected = metadata(reference)
        actual = metadata(out / (photo.name + ".xmp"))
        for tag, tolerance in (("GPSLatitude", 2e-8), ("GPSLongitude", 2e-8), ("GPSAltitude", 0.00051)):
            assert abs(actual[tag] - expected[tag]) < tolerance, (photo.name, tag, actual, expected)
        assert instant(actual["GPSDateTime"]) == instant(expected["GPSDateTime"])
        assert actual["GPSMapDatum"] == "WGS-84"
    print("ExifTool", exiftool("-ver").strip(), "independently read all three XMPs and reproduced their locations.")


def verify(folder, work, exiftool=None):
    def check_originals():
        for name, expected in HASHES.items():
            assert hashlib.sha256((folder / name).read_bytes()).hexdigest() == expected, name

    check_originals()
    track = folder / "FurnaceCreekInn.gpx"
    photos = [folder / name for name in EXPECTED]
    out = work / "sidecars"
    args = ["--track", track, "--offset", "-08:00", "--out", out, *photos]
    records = run(*args)
    assert len(records) == len(photos)
    for photo, row in zip(photos, records):
        assert row["photo"] == str(photo) and row["status"] == "located"
        a, b, h, when = read_xmp(out / (photo.name + ".xmp"))
        lat, lon, height, clock = EXPECTED[photo.name]
        assert abs(a-lat) < 2e-8 and abs(b-lon) < 2e-8 and abs(h-height) < 0.00051
        assert when == row["utc"] == "2008-05-08T" + clock + ".000Z"
    first, = records[0]["matches"]
    assert first == {
        "file": str(track), "track": 1, "segment": 1,
        "from_utc": "2008-05-08T17:54:25.000Z", "to_utc": "2008-05-08T17:54:36.000Z",
    }
    assert 34 < records[0]["original_distance_m"] < 36
    assert all("original_distance_m" not in rec for rec in records[1:])
    original_sidecars = {p: p.read_bytes() for p in out.iterdir()}
    assert all(row["status"] == "skipped" for row in run(*args, code=2))
    assert all(p.read_bytes() == data for p, data in original_sidecars.items())
    wrong = work / "wrong-offset"
    failed = run("--track", track, "--offset", "-07:00", "--out", wrong, *photos, code=2)
    assert all(row["status"] == "skipped" and "coverage" in row["reason"] for row in failed)
    assert not list(wrong.glob("*.xmp"))
    anchors = ["--sync", "2008-05-08T16:54:28Z=2008-05-08T17:54:28Z",
               "--sync", "2008-05-08T16:54:41Z=2008-05-08T17:54:41Z"]
    fixed = run("--track", track, "--offset", "-07:00", "--out", work/"synced", *anchors, *photos)
    assert [r["utc"] for r in fixed] == [r["utc"] for r in records]
    check_segments(work, track, photos[0])
    if exiftool:
        check_exiftool(exiftool, track, photos, out, work)
    check_originals()
    print("3 real JPEGs located. XMP matches reference values. Time offset, calibration, multi-file GPX,"
          " segment breaks, conflicting tracks and original SHA-256 checks passed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=Path, help="use previously downloaded upstream inputs")
    parser.add_argument("--exiftool", nargs="+", metavar="COMMAND",
                        help="also recompute coordinates with a local ExifTool, e.g. --exiftool exiftool")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="trailstamp-test-") as temp:
        work = Path(temp)
        if args.samples:
            folder = args.samples.resolve()
        else:
            folder = work / "samples"
            folder.mkdir()
            for name in HASHES:
                with urlopen(Request(UPSTREAM + name, headers={"User-Agent":"TrailStamp reference test"}), timeout=30) as reply:
                    (folder/name).write_bytes(reply.read())
        verify(folder, work, args.exiftool)
