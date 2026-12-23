"""Check portable JPEG and XMP handoff without any camera inputs."""
import errno
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unicodedata

from project import make_project, write_project
from project_paths import link_directory


def signature(root):
    return {p: (p.stat().st_mtime_ns, hashlib.sha256(p.read_bytes()).hexdigest())
            for p in root.rglob("*") if p.is_file()}


def check_manifest(folder, work, run):
    root = work / "handoff 中文"
    card = root / "private-card"
    files = ["A & B/café # 01%.jpg", "B/海边 01.JPG", "B/旅程/final.jpeg"]
    for suffix, name in zip(("", "2", "3"), files):
        target = card / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(folder / ("FurnaceCreekInn" + suffix + ".jpg"), target)
    common = ["--track", folder / "FurnaceCreekInn.gpx", "--offset", "-08:00", "--photos", card]
    for fmt in ("jpeg", "xmp"):
        out = root / fmt
        manifest = out / "delivery.json"
        args = [*common, "--format", fmt, "--out", out]
        receipt = out / "check.html"
        rows = run(*args, "--manifest", manifest, "--receipt", receipt)
        assert len(rows) == 3 and all(r["status"] == "located" for r in rows)
        page = receipt.read_text(encoding="utf-8")
        assert "private-card" not in page and "FurnaceCreekInn" not in page and str(root) not in page
        assert "选择成品目录" in page and "webkitdirectory" in page
        text = manifest.read_text(encoding="utf-8")
        assert "private-card" not in text and "FurnaceCreekInn" not in text and str(root) not in text
        expected = []
        for name in sorted(files):
            relative = name if fmt == "jpeg" else name + ".xmp"
            data = (out / relative).read_bytes()
            expected.append({"path": relative, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
        assert json.loads(text) == {"version": 1, "algorithm": "sha256", "files": expected}
        before = signature(out)
        assert not run(*args, "--resume", "--manifest", manifest, code=1)
        assert signature(out) == before
        other = root / (fmt + ".json")
        run(*args, "--verify", "--manifest", other)
        assert manifest.read_bytes() == other.read_bytes()
        moved = root / ("received #" + fmt)
        out.rename(moved)
        (moved / "notes.txt").write_text("local", encoding="utf-8")
        source = moved / "delivery.json"
        check = ["--check-manifest", source]
        before = signature(moved)
        actual = run(*check)
        assert actual == [{"path": e["path"], "status": "verified"} for e in expected]
        assert run("--check-manifest", other, "--folder", moved) == actual
        assert signature(moved) == before
        # An NFD filename on disk still names the NFC entry.
        first, second, third = [moved / e["path"] for e in expected]
        alt = first.with_name(unicodedata.normalize("NFD", first.name))
        if not alt.exists():
            first.rename(alt)
            assert run(*check) == actual
            shutil.copyfile(alt, first)
            dup = run(*check, code=2)
            assert any(r["status"] == "ambiguous" for r in dup), dup
            first.unlink()
            alt.rename(first)
        second.unlink()
        original = third.read_bytes()
        third.write_bytes(original[:-1] + bytes([original[-1] ^ 1]))
        (moved / "extra.XMP").write_bytes(b"unexpected")
        partial = signature(moved)
        rejected = run(*check, code=2)
        assert [(r["path"], r["status"]) for r in rejected] == [
            (expected[0]["path"], "verified"), (expected[1]["path"], "missing"),
            (expected[2]["path"], "changed"), ("extra.XMP", "extra")], rejected
        assert signature(moved) == partial
        third.write_bytes(original[:3])
        assert run(*check, code=2)[2]["status"] == "changed"
        assert not run(*check, "--resume", code=1)

    invalid = root / "invalid.json"
    normal = json.loads(text)
    # A receiver can also consume an inventory from a separate tool.
    # This fixture spans several read buffers and needs no EXIF or GPX.
    large = root / "independent"
    large.mkdir()
    blob = bytes(range(256)) * 3073
    image = large / "frame.JPG"
    image.write_bytes(blob)
    foreign = large / "receipt.json"
    foreign.write_text(json.dumps(dict(normal, files=[{
        "path": image.name, "bytes": len(blob), "sha256": hashlib.sha256(blob).hexdigest()
    }])), encoding="utf-8-sig")
    assert run("--check-manifest", foreign) == [{"path": "frame.JPG", "status": "verified"}]
    # A second name outside the batch can change the underlying file.
    alias = root / "other-name.jpg"
    try:
        os.link(image, alias)
    except OSError as error:
        if error.errno not in (errno.EPERM, errno.ENOTSUP, errno.EOPNOTSUPP, errno.ENOSYS):
            raise
    else:
        assert run("--check-manifest", foreign, code=2) == [{"path": image.name, "status": "unsafe"}]
        alias.unlink()
    image.write_bytes(blob[:-1] + b"x")
    assert run("--check-manifest", foreign, code=2)[0]["status"] == "changed"
    for bad in ("../a.xmp", "/etc/test.jpg", "a//b.jpg", "a/./b.jpg", "\\\\share\\file.jpg",
                "C:/private/file.jpg", "A:x.jpg", "NUL.jpg", "x./y.jpg", "x/a.jpg ", "x/\n.jpg",
                "a.txt", "folder\\photo.jpg"):
        entry = dict(expected[0], path=bad)
        invalid.write_text(json.dumps(dict(normal, files=[entry])), encoding="utf-8")
        assert not run("--check-manifest", invalid, code=1), bad
    for bad in (dict(normal, version=2), dict(normal, files=[]), dict(normal, algorithm="md5"),
                dict(normal, files=[dict(expected[0], bytes=0.5)]), dict(normal, unexpected=True),
                dict(normal, files=[dict(expected[0], sha256="0"*63)]),
                dict(normal, files=[expected[0], dict(expected[0], path=unicodedata.normalize("NFD", expected[0]["path"]))])):
        invalid.write_text(json.dumps(bad), encoding="utf-8")
        assert not run("--check-manifest", invalid, code=1)
    invalid.write_text('{"version":1,' + text[1:], encoding="utf-8")
    assert not run("--check-manifest", invalid, code=1)
    out = root / "preflight"
    args = [*common, "--out", out]
    for flags in (("--dry-run", "--manifest", out / "a.json"),
                  ("--dry-run", "--receipt", out / "check.html"),
                  ("--receipt", out / "a.html", "--report", out / "a.html"),
                  ("--receipt", out / "a.html", "--receipt", out / "b.html"),
                  ("--receipt", out / "a.html", "--manifest", out / "a.html/files.json"),
                  ("--manifest", out / "a.json", "--report", out / "a.json"),
                  ("--manifest", out / "a.json", "--geojson", out / "a.json"),
                  ("--manifest", out / "a.json", "--manifest", out / "b.json"),
                  ("--manifest", out / "photo.xmp")):
        assert not run(*args, *flags, code=1)
        assert not out.exists()

    # Node can normalize these to a new media file after the inventory scan.
    invalid_targets = [("--manifest", out / "list.json", "--geojson", str(out / "ghost.jpg") + os.sep)]
    if os.name == "nt":
        invalid_targets.extend([
            ("--manifest", out / "ghost.jpg:check.json"),
            ("--receipt", out / "ghost.jpg:check.html"),
            ("--manifest", out / "list.json", "--report", out / "ghost.jpg::$DATA"),
            ("--manifest", out / "list.json", "--geojson", out / "ghost.jpg. "),
        ])
    for flags in invalid_targets:
        assert not run(*args, *flags, code=1)
        assert not out.exists(), flags

    # Never write photos through a redirected delivery root and only then
    # discover that the receiver cannot check it.
    outside = root / "other card"
    outside.mkdir()
    redirected = root / "redirected"
    if link_directory(redirected, outside):
        for mode in ([], ["--resume"]):
            assert not run(*common, "--out", redirected, *mode,
                           "--manifest", redirected / "check.json", code=1)
            assert not list(outside.iterdir())
        assert not run("--check-manifest", foreign, "--folder", redirected, code=1)
    linked_manifest = root / "link.json"
    try:
        linked_manifest.symlink_to(foreign)
    except OSError as error:
        if error.errno not in (errno.EPERM, errno.ENOTSUP, errno.EOPNOTSUPP) and getattr(error, "winerror", None) != 1314:
            raise
    else:
        assert not run("--check-manifest", linked_manifest, "--folder", large, code=1)

    # A partially successful project must not make a complete handoff.
    trip = root / "project"
    config = write_project(trip, make_project(folder, trip))
    manifest = trip / "tagged/check.json"
    receipt = trip / "tagged/check.html"
    options = ["--project", config, "--manifest", manifest, "--receipt", receipt]
    partial = run(*options, code=2)
    assert len(partial) == 7 and not manifest.exists() and not receipt.exists()
    (trip / "photos/B/broken.jpg").unlink()
    extra = trip / "tagged/unlisted.jpeg"
    extra.write_bytes(b"unexpected")
    run(*options, "--resume", code=2)
    assert not manifest.exists() and not receipt.exists()
    extra.unlink()
    run(*options, "--resume")
    assert len(run("--check-manifest", manifest)) == 6 and receipt.exists()
    archive = root / "new place"
    manifest.parent.rename(archive)
    before = signature(archive)
    repo = Path(__file__).resolve().parents[1]
    subprocess.run(["moon", "build", "--target", "js", "--release"], cwd=repo, check=True, capture_output=True)
    cli = repo / "_build/js/release/build/cmd/main/main.js"
    proc = subprocess.run(["node", "--permission", "--allow-fs-read=" + str(cli),
                           "--allow-fs-read=" + str(archive), str(cli), "--check-manifest", str(archive / "check.json")],
                          cwd=archive, text=True, encoding="utf-8", capture_output=True)
    assert proc.returncode == 0 and len(proc.stdout.splitlines()) == 6, (proc.stdout, proc.stderr)
    assert signature(archive) == before
    if link_directory(archive / "shortcut", card):
        rows = run("--check-manifest", archive / "check.json", code=2)
        assert {"path":"shortcut", "status":"unsafe"} in rows and len(rows) == 7, rows
    print("Moved JPEG/XMP manifests: independent hashes, absent/changed/extra/ambiguous paths and read-only receiver passed.")


if __name__ == "__main__":
    import argparse
    from reference import run, HASHES, download_samples
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="trailstamp-handoff-") as sandbox:
        work = Path(sandbox)
        samples = args.samples.resolve() if args.samples else work / "samples"
        if not args.samples:
            download_samples(samples)
        for name, digest in HASHES.items():
            assert hashlib.sha256((samples / name).read_bytes()).hexdigest() == digest
        check_manifest(samples, work, run)
