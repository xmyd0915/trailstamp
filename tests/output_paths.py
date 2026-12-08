"""Ensure a preview reserves the same files/directories that delivery needs."""
import os
from pathlib import Path
import shutil


def check_output_paths(folder, work, run):
    track = folder / "FurnaceCreekInn.gpx"
    photo = folder / "FurnaceCreekInn.jpg"
    base = ["--track", track, "--offset", "-08:00", "--format", "jpeg"]
    block = work / "file-instead-of-directory"
    block.write_bytes(b"original file")
    blocked = run(*base, "--out", block / "absent" / "out", "--dry-run", photo, code=2)
    assert blocked[0]["status"] == "skipped"
    fresh = work / "pathcheck-output"
    for option in ("--report", "--geojson"):
        assert run(*base, "--out", fresh, option, block / "absent" / "result", photo, code=1) == []
        assert not fresh.exists()
    assert block.read_bytes() == b"original file"
    if os.name == "nt":
        document = work / "alias-document.json"
        extended = "\\\\?\\" + str(document.resolve())
        assert run(*base, "--out", fresh, "--report", document, "--geojson", extended, photo, code=1) == []
        assert not fresh.exists() and not document.exists()
    # Test new leaf names using the real volume's sensitivity.
    probe = work / "Case-Probe"
    probe.write_bytes(b"case")
    insensitive = probe.with_name(probe.name.swapcase()).exists()
    upper, lower = work / "MAP.geojson", work / "map.geojson"
    rows = run(*base, "--out", fresh, "--dry-run", "--report", upper, "--geojson", lower,
               photo, code=1 if insensitive else 0)
    assert not fresh.exists()
    assert (not rows and not upper.exists()) if insensitive else rows[0]["status"] == "planned"
    root = work / "parent-collision-input"
    (root / "a.jpg").mkdir(parents=True)
    shutil.copyfile(photo, root / "a.jpg" / "b.jpg")
    explicit = work / "a.jpg"
    shutil.copyfile(photo, explicit)
    out = work / "parent-collision-output"
    args = [*base, "--photos", root, "--out", out, explicit]
    rows = run(*args, "--dry-run", code=2)
    assert [r["status"] for r in rows] == ["planned", "skipped"]
    assert not out.exists()
    actual = run(*args, code=2)
    assert [r["status"] for r in actual] == ["located", "skipped"]
    assert Path(rows[0]["planned_jpeg"]) == Path(actual[0]["jpeg"])
    print("Output paths: namespace/case aliases, file ancestors and planned file/directory conflicts handled before writing.")
