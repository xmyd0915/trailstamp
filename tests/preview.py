"""Preview the real trip before creating photographs, then compare the delivery."""
from hashlib import sha256
from pathlib import Path
import shutil
from urllib.parse import unquote, urlsplit
from urllib.request import url2pathname
from batch import Report


def check_preview(folder, work, run):
    root = work / "preview-photos"
    root.mkdir()
    for i, name in enumerate(("FurnaceCreekInn.jpg", "FurnaceCreekInn2.jpg", "FurnaceCreekInn3.jpg")):
        camera = root / ("相机 A" if i == 0 else "相机 B")
        camera.mkdir(exist_ok=True)
        shutil.copyfile(folder / name, camera / ("IMG_0001.JPG" if i < 2 else "位置 #3%.jpg"))
    (root / "broken.jpg").write_bytes(b"incomplete image")
    hashes = {p: sha256(p.read_bytes()).hexdigest() for p in root.rglob("*") if p.is_file()}
    out = work / "preview-output"
    args = ["--track", folder / "FurnaceCreekInn.gpx", "--photos", root,
            "--out", out, "--offset", "-08:00", "--format", "jpeg"]
    rows = run(*args, "--dry-run", code=2)
    assert not out.exists(), "preview created the photo output directory"
    assert sorted(r["status"] for r in rows) == ["planned"] * 3 + ["skipped"]
    report = work / "preview.html"
    preview = run(*args, "--dry-run", "--report", report, code=2)
    assert rows == preview and not out.exists()
    html = report.read_text(encoding="utf-8")
    page = Report(html)
    assert sorted(page.rows) == ["planned"] * 3 + ["skipped"]
    assert "照片定位预览" in html and "3 张可定位" in html
    assert "打开定位副本" not in html and "尚未写出照片" in html
    for link in page.links:
        url = urlsplit(link)
        if url.fragment:
            assert not url.path and url.fragment in page.ids, link
            continue
        target = Path(url2pathname(url.path)) if url.scheme == "file" else report.parent / unquote(url.path)
        assert target.is_file(), link
    delivered = run(*args, code=2)
    for planned, actual in zip(preview, delivered):
        if planned["status"] == "skipped":
            assert actual == planned
            continue
        assert "jpeg" not in planned and "sidecar" not in planned
        assert planned["planned_jpeg"] == actual["jpeg"]
        for key in ("photo", "relative", "utc", "lat", "lon", "matches"):
            assert planned[key] == actual[key], key
    assert all(r["status"] == "skipped" for r in run(*args, "--dry-run", code=2))
    xmp_out = work / "preview-xmp"
    same_names = sorted(root.glob("*/IMG_0001.JPG"))
    xmp = run("--track", folder / "FurnaceCreekInn.gpx", "--offset", "-08:00",
              "--out", xmp_out, "--dry-run", *same_names, code=2)
    assert [r["status"] for r in xmp] == ["planned", "skipped"]
    assert xmp[0]["planned_sidecar"].endswith("IMG_0001.JPG.xmp")
    assert not xmp_out.exists()
    assert all(sha256(p.read_bytes()).hexdigest() == h for p, h in hashes.items())
    print("Dry-run preview created no photo outputs; planned coordinates and paths matched delivery, existing and duplicate destinations skipped.")
