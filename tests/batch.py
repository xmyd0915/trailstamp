"""Exercise whole-directory processing with real JPEGs and camera folder names."""
from hashlib import sha256
from pathlib import Path
import shutil


def check_batch(folder, work, run, jpeg_parts):
    root = work / "照片 & journey"
    files = {
        "相机 A/IMG_0001.JPG": "FurnaceCreekInn.jpg",
        "相机 B/IMG_0001.JPG": "FurnaceCreekInn2.jpg",
        "相机 B/第二天/位置 # 3%.jpeg": "FurnaceCreekInn3.jpg",
    }
    for relative, name in files.items():
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(folder / name, path)
    bad = root / "损坏.JPG"
    bad.write_bytes(b"interrupted camera transfer")
    (root / "notes.txt").write_text("trip notes", encoding="utf-8")
    original = {p: sha256(p.read_bytes()).hexdigest() for p in root.rglob("*") if p.is_file()}
    out = root / "已定位"
    out.mkdir()
    ignored = out / "prior-run.jpg"
    ignored.write_bytes(b"earlier output")
    track = folder / "FurnaceCreekInn.gpx"
    args = ["--track", track, "--offset", "-08:00", "--photos", root,
            "--out", out, "--format", "jpeg"]
    rows = run(*args, code=2)
    assert len(rows) == 4 and sum(r["status"] == "located" for r in rows) == 3
    for row in rows:
        photo = Path(row["photo"])
        if photo == bad:
            assert row["status"] == "skipped"
            continue
        relative = photo.relative_to(root)
        assert Path(row["jpeg"]) == out / relative
        assert jpeg_parts(photo.read_bytes())[0] == jpeg_parts((out / relative).read_bytes())[0]
    first_run = {p: p.read_bytes() for p in out.rglob("*") if p.is_file()}
    assert all(row["status"] == "skipped" for row in run(*args, code=2))
    assert all(p.read_bytes() == data for p, data in first_run.items())
    assert all(sha256(p.read_bytes()).hexdigest() == digest for p, digest in original.items())
    assert ignored.read_bytes() == b"earlier output"
    print("Nested camera folders: 3 JPEGs located, 1 damaged file skipped, duplicate basenames preserved.")
