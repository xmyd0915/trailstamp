"""Namespace spelling must not change a trip or borrow foreign positioning fields."""
from pathlib import Path
from datetime import datetime
import json
import subprocess
import xml.etree.ElementTree as ET


def check_namespaces(folder, work, run, expected, read_xmp, jpeg_parts, exiftool=None):
    photos = [folder / name for name in expected]
    real = ET.parse(folder / "FurnaceCreekInn.gpx").getroot()
    uri10 = "http://www.topografix.com/GPX/1/0"
    uri11 = "http://www.topografix.com/GPX/1/1"
    points = real.findall(f".//{{{uri10}}}trkpt")
    fixtures = work / "namespaces"
    fixtures.mkdir()
    products = []

    def locate(name, content, *, fmt="xmp"):
        track = fixtures / (name + ".gpx")
        track.write_text(content, encoding="utf-8")
        # ElementTree independently resolves the expanded names in each valid fixture.
        ET.parse(track)
        out = fixtures / name
        rows = run("--track", track, "--offset", "-08:00", "--out", out,
                   "--format", fmt, *photos)
        assert len(rows) == len(photos), (name, rows)
        for row, photo in zip(rows, photos):
            lat, lon, height, clock = expected[photo.name]
            assert row["status"] == "located", (name, row)
            assert abs(row["lat"] - lat) < 2e-8
            assert abs(row["lon"] - lon) < 2e-8
            assert row["utc"] == "2008-05-08T" + clock + ".000Z"
            if fmt == "xmp":
                a, b, h, when = read_xmp(Path(row["sidecar"]))
                assert abs(a-lat) < 2e-8 and abs(b-lon) < 2e-8 and abs(h-height) < .00051
                assert when == row["utc"]
            else:
                assert jpeg_parts(Path(row["jpeg"]).read_bytes())[0] == jpeg_parts(photo.read_bytes())[0]
        products.extend(rows)
        return rows

    # Same real GPX 1.0 document, only its namespace spelling changed.
    ET.register_namespace("gps", uri10)
    locate("prefixed-original", ET.tostring(real, encoding="unicode"), fmt="jpeg")
    templates = {}
    for version, uri in (("1.0", uri10), ("1.1", uri11)):
        ET.register_namespace("gps", uri)
        root = ET.Element(f"{{{uri}}}gpx", version=version, creator="TrailStamp namespace test")
        segment = ET.SubElement(ET.SubElement(root, f"{{{uri}}}trk"), f"{{{uri}}}trkseg")
        for point in points:
            p = ET.SubElement(segment, f"{{{uri}}}trkpt", point.attrib)
            for field in ("ele", "time"):
                value = point.find(f"{{{uri10}}}{field}")
                if value is not None:
                    ET.SubElement(p, f"{{{uri}}}{field}").text = value.text
        content = ET.tostring(root, encoding="unicode")
        templates[version] = content
        locate("prefix-" + version, content)
        mixed = content.replace('<gps:trkseg>', f'<part:trkseg xmlns:part="{uri}">')
        mixed = mixed.replace('</gps:trkseg>', '</part:trkseg>')
        mixed = mixed.replace('<gps:time>', f'<time xmlns="{uri}">').replace('</gps:time>', '</time>')
        locate("mixed-prefix-" + version, mixed)

    content = templates["1.1"]
    # A foreign default namespace hides a fake time; a different prefix restores GPX.
    decorated = content.replace('<gps:time>', '<time xmlns="urn:camera:extra">1999-01-01T00:00:00Z</time><gps:time>')
    decorated = decorated.replace('<gps:ele>', '<ele xmlns="urn:camera:extra">99999</ele><gps:ele>')
    locate("foreign-fields", decorated)
    # Rebinding the original prefix inside extensions must not add a second track.
    extension = (f'<gps:extensions><gps:trk xmlns:gps="urn:camera:extra" xmlns:g="{uri11}">'
                 '<g:trkseg><g:trkpt lat="1" lon="2"><g:time>2008-05-08T17:54:28Z</g:time>'
                 '</g:trkpt></g:trkseg></gps:trk></gps:extensions>')
    locate("rebound-extension", content.replace('</gps:gpx>', extension + '</gps:gpx>'))
    # Foreign elements outside extensions may be ignored, never flattened into GPX parents.
    foreign_track = extension.split('<gps:extensions>', 1)[1].rsplit('</gps:extensions>', 1)[0]
    locate("foreign-track", content.replace('</gps:gpx>', foreign_track + '</gps:gpx>'))
    texts = content.replace('<gps:trk>', '<gps:trk><gps:name><![CDATA[GPS < & camera]]></gps:name>')
    texts = texts.replace('creator="TrailStamp namespace test"', 'creator="Camera &amp; GPS"')
    locate("escaped-text", texts)
    foreign_only = content.replace('<gps:time>', '<time xmlns="urn:camera:extra">').replace('</gps:time>', '</time>')
    track = fixtures / "foreign-time-only.gpx"
    track.write_text(foreign_only, encoding="utf-8")
    rows = run("--track", track, "--offset", "-08:00", "--out", fixtures / "no-time", *photos, code=1)
    assert not rows
    assert not (fixtures / "no-time").exists()

    for name, invalid in {
        "wrong-root-namespace": content.replace(uri11, "urn:not-gpx"),
        "mismatched-version": content.replace('version="1.1"', 'version="1.0"'),
        "unbound-prefix": content.replace(f' xmlns:gps="{uri11}"', ''),
        "missing-namespace": content.replace(f' xmlns:gps="{uri11}"', '').replace('gps:', ''),
        "foreign-latitude": content.replace('lat="', 'xmlns:cam="urn:camera:extra" cam:lat="'),
    }.items():
        track = fixtures / (name + ".gpx")
        track.write_text(invalid, encoding="utf-8")
        out = fixtures / name
        run("--track", track, "--offset", "-08:00", "--out", out, *photos, code=1)
        assert not out.exists(), name
    first, second = fixtures / "prefix-1.0.gpx", fixtures / "mixed-prefix-1.1.gpx"
    rows = run("--track", first, "--track", second, "--offset", "-08:00",
               "--out", fixtures / "mixed-files", *photos)
    assert len(rows) == len(photos)
    for row, photo in zip(rows, photos):
        assert row["status"] == "located"
        assert {match["file"] for match in row["matches"]} == {str(first), str(second)}
        assert abs(row["lat"] - expected[photo.name][0]) < 2e-8
        assert abs(row["lon"] - expected[photo.name][1]) < 2e-8
    products.extend(rows)
    if exiftool:
        paths = [Path(row.get("jpeg", row.get("sidecar"))).as_posix() for row in products]
        proc = subprocess.run([*exiftool, "-json", "-n", "-GPSLatitude", "-GPSLongitude",
                               "-GPSAltitude", "-GPSDateTime", *paths], check=True,
                              capture_output=True, text=True, encoding="utf-8")
        readback = json.loads(proc.stdout)
        assert len(readback) == len(products)
        for actual, row in zip(readback, products):
            lat, lon, height, clock = expected[Path(row["photo"]).name]
            assert abs(actual["GPSLatitude"] - lat) < 2e-8
            assert abs(actual["GPSLongitude"] - lon) < 2e-8
            assert abs(actual["GPSAltitude"] - height) < .00051
            day, when = actual["GPSDateTime"].split(" ")
            instant = datetime.fromisoformat(day.replace(":", "-") + "T" + when.replace("Z", "+00:00"))
            assert instant.isoformat() == "2008-05-08T" + clock + "+00:00"
        print("ExifTool read back", len(products), "photo products from namespace-varied GPX inputs.")
    print("GPX 1.0/1.1 prefixes, local namespace scopes and foreign fields preserve real photo positions.")
    return products
