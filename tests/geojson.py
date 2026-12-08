"""Read photo exports as GIS point features, including previews and empty results."""
import json
from pathlib import Path
import shutil
import xml.etree.ElementTree as ET


def check_geojson(folder, work, run, expected, gis=False):
    track = folder / "FurnaceCreekInn.gpx"
    photos = [folder / name for name in expected]
    renamed = work / "照片 # α%.jpg"
    shutil.copyfile(photos[1], renamed)
    expected = dict(expected)
    expected[renamed.name] = expected.pop(photos[1].name)
    photos[1] = renamed
    bad = work / "geojson-broken.jpg"
    bad.write_bytes(b"broken")
    out = work / "gis-photos"
    args = ["--track", track, "--offset", "-08:00", "--out", out,
            "--format", "jpeg", *photos, bad]
    export = work / "位置 # 轨迹.geojson"
    preview = run(*args, "--dry-run", "--geojson", export, code=2)
    assert not out.exists()
    data = json.loads(export.read_text(encoding="utf-8"))
    assert data["type"] == "FeatureCollection" and "crs" not in data
    assert len(data["features"]) == 3
    for feature, row in zip(data["features"], preview):
        assert feature["type"] == "Feature" and feature["geometry"]["type"] == "Point"
        assert feature["geometry"]["coordinates"] == [row["lon"], row["lat"]]
        props = feature["properties"]
        assert props["photo"] == row["photo"] and props["name"] == row["relative"]
        assert props["status"] == "planned" and props["output"] == row["planned_jpeg"]
        assert props["utc"] == row["utc"] and props["matches"] == row["matches"]
        assert abs(props["elevation_m"] - expected[Path(row["photo"]).name][2]) < 0.00051
    actual_export = work / "delivered.geojson"
    actual = run(*args, "--geojson", actual_export, code=2)
    delivery = json.loads(actual_export.read_text(encoding="utf-8"))
    for before, after, row in zip(data["features"], delivery["features"], actual):
        assert before["geometry"] == after["geometry"]
        assert after["properties"]["status"] == "located"
        assert after["properties"]["output"] == row["jpeg"]
    assert run(*args, "--geojson", export, code=1) == []
    # Aliased and ancestor paths must fail before any photo writes.
    fresh = work / "collision-photos"
    common = ["--track", track, "--offset", "-08:00", "--out", fresh, "--format", "jpeg", photos[0]]
    assert run(*common, "--geojson", fresh / photos[0].name, code=1) == []
    assert run(*common, "--geojson", fresh, code=1) == []
    assert run(*common, "--report", work / "same.json", "--geojson", work / "." / "same.json", code=1) == []
    assert run(*common, "--report", work / "nested.json", "--geojson", work / "nested.json" / "child.json", code=1) == []
    assert not fresh.exists() and not (work / "same.json").exists()
    docs = work / "Alias-Docs"
    docs.mkdir()
    alternate = docs.with_name(docs.name.swapcase())
    if alternate.is_dir():
        assert run(*common, "--report", docs / "map.json", "--geojson", alternate / "map.json", code=1) == []
    alias = work / "alias-link"
    try:
        alias.symlink_to(docs, target_is_directory=True)
    except OSError:
        pass
    else:
        assert run(*common, "--report", docs / "map.json", "--geojson", alias / "map.json", code=1) == []
        alias.unlink()
    assert not fresh.exists() and not list(docs.iterdir())
    empty = work / "empty.geojson"
    report = work / "empty-preview.html"
    run(*args, "--dry-run", "--geojson", empty, "--report", report, code=2)
    assert json.loads(empty.read_text(encoding="utf-8"))["features"] == []
    assert "0 张可定位" in report.read_text(encoding="utf-8")
    no_height_track = work / "without-elevation.gpx"
    tree = ET.parse(track)
    # Preserve the source file's default GPX namespace while removing elevations.
    ET.register_namespace("", tree.getroot().tag[1:].split("}", 1)[0])
    for parent in tree.iter():
        for child in list(parent):
            if child.tag.rsplit("}", 1)[-1] == "ele":
                parent.remove(child)
    tree.write(no_height_track, encoding="utf-8")
    no_height_export = work / "without-elevation.geojson"
    run("--track", no_height_track, "--offset", "-08:00", "--out", fresh,
        "--dry-run", "--geojson", no_height_export, photos[0])
    feature, = json.loads(no_height_export.read_text(encoding="utf-8"))["features"]
    assert feature["properties"]["elevation_m"] is None
    assert feature["properties"]["output_format"] == "xmp"
    assert len(feature["geometry"]["coordinates"]) == 2 and not fresh.exists()
    if gis:
        import fiona
        for path in (export, actual_export):
            with fiona.open(path) as layer:
                assert layer.driver == "GeoJSON" and layer.crs.to_epsg() == 4326
                assert layer.schema["geometry"] == "Point" and len(layer) == 3
                for feature in layer:
                    name = feature["properties"]["name"]
                    lat, lon, height, _ = expected[name]
                    x, y = feature["geometry"]["coordinates"]
                    assert abs(x - lon) < 2e-8 and abs(y - lat) < 2e-8
                    assert abs(feature["properties"]["elevation_m"] - height) < 0.00051
        with fiona.open(empty) as layer:
            assert len(layer) == 0
        print("Fiona", fiona.__version__, "with GDAL", fiona.__gdal_version__,
              "read preview, delivered and empty GeoJSON; WGS84, lon/lat order and elevation attributes match the reference.")
    print("GeoJSON preserved three photo identities, UTC times, source windows and 2D positions; conflicts failed before writing photos.")
