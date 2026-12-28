"""Check the CLI against three photographs from Exiv2's Furnace Creek field example."""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
import xml.etree.ElementTree as ET
from batch import check_batch
from cli_target import command
from preview import check_preview
from geojson import check_geojson
from output_paths import check_output_paths
from namespaces import check_namespaces
from report_map import check_map
from platforms import check_platforms
from project import check_project
from project_paths import check_project_paths
from delivery import check_delivery
from manifest import check_manifest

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


def fetch_sample(name):
    request = Request(UPSTREAM + name, headers={"User-Agent": "TrailStamp reference test"})
    for attempt in range(4):
        try:
            with urlopen(request, timeout=30) as reply:
                return reply.read()
        except HTTPError as error:
            error.close()
            if attempt == 3 or error.code not in (408, 429, 500, 502, 503, 504):
                raise
        except URLError as error:
            if attempt == 3 or not isinstance(error.reason, (TimeoutError, ConnectionError)):
                raise
        except (TimeoutError, ConnectionError):
            if attempt == 3:
                raise
        time.sleep(2 ** attempt)


def download_samples(folder):
    folder.mkdir(parents=True)
    for name, expected in HASHES.items():
        data = fetch_sample(name)
        if hashlib.sha256(data).hexdigest() != expected:
            raise ValueError("Unexpected SHA-256 for " + name)
        (folder / name).write_bytes(data)


def run(*args, code=0):
    proc = subprocess.run([*command(), *map(str, args)],
                          cwd=ROOT, text=True, encoding="utf-8", capture_output=True)
    if proc.returncode != code:
        raise AssertionError((proc.returncode, proc.stdout, proc.stderr))
    return [json.loads(line) for line in proc.stdout.splitlines() if line]


def jpeg_parts(data):
    """Return everything outside the EXIF segment and the raw TIFF block."""
    assert data[:2] == b"\xff\xd8"
    pos = 2
    while data[pos:pos + 1] == b"\xff":
        start = pos
        while data[pos] == 255:
            pos += 1
        marker = data[pos]
        if marker in (0xDA, 0xD9):
            break
        size = int.from_bytes(data[pos + 1:pos + 3], "big")
        end = pos + 1 + size
        if marker == 0xE1 and data[pos + 3:pos + 9] == b"Exif\x00\x00":
            return data[:start] + data[end:], data[pos + 9:end]
        pos = end
    raise AssertionError("Missing JPEG EXIF segment")


def add_app1(image, payload):
    at = 2
    if image[2:4] == b"\xff\xe0":
        at += 2 + int.from_bytes(image[4:6], "big")
    segment = b"\xff\xe1" + (len(payload) + 2).to_bytes(2, "big") + payload
    return image[:at] + segment + image[at:]


def check_camera_metadata(photo, track, work):
    """Build a little-endian JPEG with a real embedded thumbnail and a fractional exposure."""
    stream, _ = jpeg_parts(photo.read_bytes())
    date = b"2008:05:08 09:54:28\x00"
    zone = b"-08:00\x00"

    def row(tag, kind, count, data):
        if isinstance(data, int):
            data = struct.pack("<I", data)
        return struct.pack("<HHI", tag, kind, count) + data

    def ifd(rows, after=0):
        return struct.pack("<H", len(rows)) + b"".join(rows) + struct.pack("<I", after)

    root_at = 8
    exif_at = root_at + 2 + 2 * 12 + 4
    thumbnail_ifd = exif_at + 2 + 3 * 12 + 4
    date_at = thumbnail_ifd + 2 + 3 * 12 + 4
    thumbnail_at = date_at + len(date) + len(zone) + 1
    root = ifd([row(0x112, 3, 1, 6), row(0x8769, 4, 1, exif_at)], thumbnail_ifd)
    exif = ifd([row(0x9003, 2, len(date), date_at), row(0x9011, 2, len(zone), date_at + len(date)),
                row(0x9291, 2, 4, b"125\x00")])
    thumb = ifd([row(0x103, 3, 1, 6), row(0x201, 4, 1, thumbnail_at), row(0x202, 4, 1, len(stream))])
    tiff = b"II\x2a\x00" + struct.pack("<I", root_at) + root + exif + thumb + date + zone + b"\x00" + stream
    camera = work / "camera-le.jpg"
    camera.write_bytes(add_app1(stream, b"Exif\x00\x00" + tiff))
    args = ["--track", track, "--out", work / "camera", "--format", "jpeg"]
    result, = run(*args, camera)
    assert result["utc"] == "2008-05-08T17:54:28.125Z"
    copy = Path(result["jpeg"])
    copy_stream, copy_tiff = jpeg_parts(copy.read_bytes())
    assert copy_stream == stream and copy_tiff[8:len(tiff)] == tiff[8:]
    new_root = struct.unpack_from("<I", copy_tiff, 4)[0]
    root_count = struct.unpack_from("<H", copy_tiff, new_root)[0]
    assert struct.unpack_from("<I", copy_tiff, new_root + 2 + 12 * root_count)[0] == thumbnail_ifd
    assert copy_tiff[thumbnail_at:thumbnail_at + len(stream)] == stream

    xmp = b'http://ns.adobe.com/xap/1.0/\x00'
    xmp += (b'<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
            b'<rdf:Description xmlns:exif="http://ns.adobe.com/exif/1.0/" exif:GPSLatitude="40,1N"/>'
            b'</rdf:RDF></x:xmpmeta>')
    mixed = work / "previous-xmp.jpg"
    mixed.write_bytes(add_app1(camera.read_bytes(), xmp))
    skipped, = run(*args, mixed, code=2)
    assert "embedded XMP" in skipped["reason"] and not (work / "camera" / mixed.name).exists()
    assert run("--track", track, "--out", work/"xmp-for-mixed", mixed)[0]["status"] == "located"
    return copy, stream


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
    for i, tracks in enumerate(([continuous, real_track], [real_track, continuous])):
        label = "same-place-with-elevation-" + str(i)
        row = locate(tracks, label)
        assert len(row["matches"]) == 2
        _, _, height, _ = read_xmp(work / label / (photo.name + ".xmp"))
        assert abs(height - EXPECTED[photo.name][2]) < 0.00051
    assert "different positions" in locate([continuous, other], "conflict", code=2)["reason"]
    target = work / "no-elevation"
    run("--track", continuous, "--offset", "-08:00", "--out", target, "--format", "jpeg", photo)

    def gps_tags(image):
        _, tiff = jpeg_parts(image.read_bytes())
        order = "<" if tiff[:2] == b"II" else ">"
        root, = struct.unpack_from(order + "I", tiff, 4)

        def entries(at):
            count, = struct.unpack_from(order + "H", tiff, at)
            rows = tiff[at + 2:at + 2 + count * 12]
            return {tag: value for tag, _, _, value in struct.iter_unpack(order + "HHII", rows)}

        return entries(entries(root)[0x8825])

    assert {5, 6}.issubset(gps_tags(photo))
    updated = gps_tags(target / photo.name)
    assert {1, 2, 3, 4}.issubset(updated) and {5, 6}.isdisjoint(updated)


def check_split_trip(work, real_track, photos):
    """Replay one real trip as two recorder files and check the provenance of each image."""
    source = ET.parse(real_track)
    points = {p.findtext("{*}time"): p for p in source.findall(".//{*}trkpt")}

    def write_gpx(name, version, segments):
        root = ET.Element("gpx", version=version, creator="TrailStamp field replay",
                          xmlns="http://www.topografix.com/GPX/" + version.replace(".", "/"))
        track = ET.SubElement(root, "trk")
        for times in segments:
            group = ET.SubElement(track, "trkseg")
            for clock in times:
                when = "2008-05-08T" + clock + "Z"
                original = points[when]
                point = ET.SubElement(group, "trkpt", lat=original.get("lat"), lon=original.get("lon"))
                ET.SubElement(point, "ele").text = original.findtext("{*}ele")
                ET.SubElement(point, "time").text = when
        path = work / name
        ET.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)
        return path

    first = write_gpx("first.gpx", "1.0", [["17:54:00"], ["17:54:25", "17:54:36"]])
    second = write_gpx("second.gpx", "1.1", [["17:54:40", "17:54:46"]])
    out = work / "replayed"
    rows = run("--track", first, "--track", second, "--offset", "-08:00", "--out", out, *photos)
    assert len(rows) == 3
    for row, photo, (file, number) in zip(rows, photos, ((first, 2), (first, 2), (second, 1))):
        match, = row["matches"]
        assert row["status"] == "located" and match["file"] == str(file) and match["segment"] == number
        lat, lon, ele, _ = read_xmp(out / (photo.name + ".xmp"))
        want_lat, want_lon, want_ele, _ = EXPECTED[photo.name]
        assert abs(lat - want_lat) < 2e-8 and abs(lon - want_lon) < 2e-8 and abs(ele - want_ele) < 0.00051
    broken = write_gpx("interrupted.gpx", "1.1", [["17:54:40"], ["17:54:46"]])
    out = work / "interrupted-trip"
    rows = run("--track", first, "--track", broken, "--offset", "-08:00", "--out", out, *photos, code=2)
    assert [row["status"] for row in rows] == ["located", "located", "skipped"]
    assert "coverage" in rows[2]["reason"]
    assert {p.name for p in out.glob("*.xmp")} == {p.name + ".xmp" for p in photos[:2]}
    print("Two-file field replay: 3 photos located; after a recorder break, 2 located and 1 skipped.")


def check_exiftool(command, track, photos, out, jpeg_out, work, camera_check):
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
        for path in (out / (photo.name + ".xmp"), jpeg_out / photo.name):
            actual = metadata(path)
            for tag, tolerance in (("GPSLatitude", 2e-8), ("GPSLongitude", 2e-8), ("GPSAltitude", 0.00051)):
                assert abs(actual[tag] - expected[tag]) < tolerance, (path.name, tag, actual, expected)
            assert instant(actual["GPSDateTime"]) == instant(expected["GPSDateTime"])
            assert actual["GPSMapDatum"] == "WGS-84"
    camera, thumbnail = camera_check
    camera_info, = json.loads(exiftool("-json", "-n", "-Orientation", "-ExifByteOrder", "-GPSDateTime", camera.as_posix()))
    assert camera_info["Orientation"] == 6 and camera_info["ExifByteOrder"] == "II"
    assert instant(camera_info["GPSDateTime"]).isoformat() == "2008-05-08T17:54:28.125000+00:00"
    extracted = subprocess.run([*command, "-b", "-ThumbnailImage", camera.as_posix()], check=True, capture_output=True)
    assert extracted.stdout == thumbnail
    print("ExifTool", exiftool("-ver").strip(), "reproduced and read all three XMPs and JPEG copies,"
          " and extracted the little-endian sample's original thumbnail.")


def verify(folder, work, exiftool=None, pixels=False, gis=False):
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
    check_split_trip(work, track, photos)
    check_namespaces(folder, work, run, EXPECTED, read_xmp, jpeg_parts, exiftool)
    check_batch(folder, work, run, jpeg_parts)
    check_project(folder, work, run, EXPECTED, jpeg_parts, exiftool, pixels)
    check_project_paths(folder, work, run)
    check_delivery(folder, work, run)
    check_manifest(folder, work, run)
    check_preview(folder, work, run)
    check_geojson(folder, work, run, EXPECTED, gis=gis)
    check_output_paths(folder, work, run)
    check_platforms(folder, work, run)
    check_map(folder, work, run)
    jpeg_out = work / "tagged-photos"
    jpeg_args = ["--track", track, "--offset", "-08:00", "--out", jpeg_out, "--format", "jpeg", *photos]
    located = run(*jpeg_args)
    for row, photo in zip(located, photos):
        target = jpeg_out / photo.name
        assert row["jpeg"] == str(target) and row["status"] == "located"
        original_stream, original_tiff = jpeg_parts(photo.read_bytes())
        copy_stream, copy_tiff = jpeg_parts(target.read_bytes())
        assert original_stream == copy_stream
        assert original_tiff[:4] == copy_tiff[:4] and original_tiff[8:] == copy_tiff[8:len(original_tiff)]
    assert all(row["status"] == "skipped" for row in run(*jpeg_args, code=2))
    camera_check = check_camera_metadata(photos[0], track, work)
    if pixels:
        from PIL import Image
        for photo in photos:
            with Image.open(photo) as before, Image.open(jpeg_out / photo.name) as after:
                assert before.size == after.size and before.mode == after.mode
                assert before.tobytes() == after.tobytes(), photo.name
                gps = after.getexif().get_ifd(0x8825)
                lat, lon, altitude, _ = EXPECTED[photo.name]
                for ref, value, expected in ((1, 2, lat), (3, 4, lon)):
                    degrees, minutes, seconds = map(float, gps[value])
                    sign = -1 if gps[ref] in ("S", "W") else 1
                    assert abs(sign * (degrees + minutes / 60 + seconds / 3600) - expected) < 2e-8
                sign = -1 if gps[5] in (1, b"\x01") else 1
                assert abs(sign * float(gps[6]) - altitude) < 0.00051
        print("Pillow read all three EXIF locations and decoded identical pixels for every original/copy pair.")
    if exiftool:
        check_exiftool(exiftool, track, photos, out, jpeg_out, work, camera_check)
    check_originals()
    print("3 real JPEGs located. XMP matches reference values. Time offset, calibration, multi-file GPX,"
          " segment breaks, conflicting tracks and original SHA-256 checks passed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    inputs = parser.add_mutually_exclusive_group()
    inputs.add_argument("--samples", type=Path, help="use previously downloaded upstream inputs")
    inputs.add_argument("--save-samples", type=Path, help="keep verified inputs in a new folder for reuse")
    parser.add_argument("--pixels", action="store_true", help="also compare decoded image pixels with Pillow")
    parser.add_argument("--gis", action="store_true", help="also read GeoJSON using Fiona and GDAL")
    parser.add_argument("--exiftool", nargs="+", metavar="COMMAND",
                        help="also recompute coordinates with a local ExifTool, e.g. --exiftool exiftool")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="trailstamp-test-") as temp:
        work = Path(temp)
        if args.samples:
            folder = args.samples.resolve()
        else:
            folder = args.save_samples.resolve() if args.save_samples else work / "samples"
            download_samples(folder)
        verify(folder, work, args.exiftool, pixels=args.pixels, gis=args.gis)
