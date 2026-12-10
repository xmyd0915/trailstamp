"""Exercise whole-directory processing with real JPEGs and camera folder names."""
from hashlib import sha256
from html.parser import HTMLParser
from pathlib import Path
import shutil
from urllib.parse import unquote, urlsplit
from urllib.request import url2pathname


class Report(HTMLParser):
    def __init__(self, html):
        super().__init__()
        self.rows = []
        self.links = []
        self.ids = set()
        self.feed(html)

    def handle_starttag(self, tag, attributes):
        attributes = dict(attributes)
        if "id" in attributes:
            self.ids.add(attributes["id"])
        if tag == "tr" and "data-status" in attributes:
            self.rows.append(attributes["data-status"])
        if tag in ("a", "img"):
            self.links.append(attributes.get("href", attributes.get("src")))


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
    report = out / "行程 # 结果.html"
    rows = run(*args, "--report", report, code=2)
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
    html = report.read_text(encoding="utf-8")
    page = Report(html)
    assert sorted(page.rows) == ["located", "located", "located", "skipped"]
    assert "损坏.JPG" in html and "照片 &amp; journey" in html
    for link in page.links:
        url = urlsplit(link)
        assert url.scheme not in ("http", "https"), link
        if url.fragment:
            assert not url.path and url.fragment in page.ids, link
            continue
        target = Path(url2pathname(url.path)) if url.scheme == "file" else report.parent / unquote(url.path)
        assert target.is_file(), link
    assert any("%23" in link and "%25" in link for link in page.links)
    assert run(*args, "--report", report, code=1) == []
    assert all(row["status"] == "skipped" for row in run(*args, code=2))
    assert all(p.read_bytes() == data for p, data in first_run.items())
    assert all(sha256(p.read_bytes()).hexdigest() == digest for p, digest in original.items())
    assert ignored.read_bytes() == b"earlier output"
    alternate = root.with_name(root.name.swapcase())
    if alternate.is_dir():
        rows = run("--track", track, "--offset", "-08:00", "--photos", alternate,
                   "--out", out, "--format", "jpeg", code=2)
        assert len(rows) == 4 and all(row["status"] == "skipped" for row in rows)
        print("The same camera directory opened with different casing retained the same four inputs.")
    loop = root / "loop"
    try:
        loop.symlink_to(root, target_is_directory=True)
    except OSError:
        pass
    else:
        assert len(run(*args, code=2)) == 4
        loop.unlink()
        print("A directory symlink back to the photo root was excluded from traversal.")
    print("Nested camera folders: 3 JPEGs located, 1 damaged file skipped, duplicate basenames preserved.")
