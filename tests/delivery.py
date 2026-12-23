"""Recover interrupted deliveries without replacing a user's files."""
import errno
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from project import make_project, write_project
from project_paths import link_directory


def fingerprint(path):
    stat = path.stat()
    return stat.st_ino, stat.st_mtime_ns, hashlib.sha256(path.read_bytes()).digest()


def snapshot(root):
    return {p: fingerprint(p) for p in root.rglob("*") if p.is_file()}


def check_mode_arguments(cli, config, root):
    # Run in disposable folders so an accidentally accepted switch cannot
    # create a "--verify" file in the checkout or touch any user's delivery.
    for index, option in enumerate(("--report", "--geojson", "--out")):
        cwd = root / ("option-" + str(index))
        cwd.mkdir()
        args = ["--project", str(config)] if option != "--out" else [
            "--track", str(root / "walk.gpx"), "--offset", "+08:00", str(root / "photos/A/IMG_0001.JPG")]
        for mode in ("--verify", "--resume", "--dry-run", "--"):
            proc = subprocess.run(["node", str(cli), *args, option, mode], cwd=cwd, capture_output=True)
            assert proc.returncode == 1 and not proc.stdout and b"missing value" in proc.stderr, (option, mode, proc)
            assert not list(cwd.iterdir())
    proc = subprocess.run(["node", str(cli), "--project", str(config), "--verify", "--report", "./--verify"],
                          cwd=cwd, capture_output=True)
    assert proc.returncode == 0 and (cwd / "--verify").is_file()


def check_document_paths(folder, root, run):
    root.mkdir()
    output, sources = root / "delivery", root / "originals"
    output.mkdir()
    sources.mkdir()
    photo = sources / "one.jpg"
    shutil.copyfile(folder / "FurnaceCreekInn.jpg", photo)
    args = ["--track", folder / "FurnaceCreekInn.gpx", "--offset", "-08:00", "--format", "jpeg", "--out", output]
    missing = sources / "unavailable.jpg"
    for option in ("--report", "--geojson"):
        assert not run(*args, "--verify", option, missing, missing, code=1)
        assert not missing.exists()
    assert not run(*args, "--resume", photo, output / "one.jpg", code=1)
    assert not (output / "one.jpg").exists()
    alias = output / "redirect"
    if link_directory(alias, sources):
        for option in ("--report", "--geojson"):
            for mode in ("--verify", "--resume"):
                assert not run(*args, mode, option, alias / "index", photo, code=1)
                assert not (sources / "index").exists() and not (output / "one.jpg").exists()


def delivery_demo(folder, root, run):
    """Start with one delivered photo. Save three offline reports in a new directory."""
    root.mkdir(parents=True)
    photos = root / "photos"
    photos.mkdir()
    shutil.copyfile(folder / "FurnaceCreekInn.gpx", root / "walk.gpx")
    for suffix in ("", "2", "3"):
        name = "FurnaceCreekInn" + suffix + ".jpg"
        shutil.copyfile(folder / name, photos / name)
    config = write_project(root, {
        "version": 1, "tracks": ["walk.gpx"], "format": "jpeg", "out": "tagged",
        "cameras": [{"name": "Camera", "photos": "photos", "offset": "-08:00"}],
    })
    first, = run("--track", root / "walk.gpx", "--offset", "-08:00", "--format", "jpeg",
                 "--out", root / "tagged/Camera", photos / "FurnaceCreekInn.jpg")
    kept = Path(first["jpeg"])
    original = fingerprint(kept)
    handoff = ["--receipt", root / "tagged/check.html", "--manifest", root / "tagged/manifest.json"]
    for step, mode, counts in (("before", "--verify", {"verified": 1, "skipped": 2}),
                               ("resumed", "--resume", {"reused": 1, "written": 2}),
                               ("verified", "--verify", {"verified": 3})):
        page = root / (step + ".html")
        rows = run("--project", config, mode, "--report", page, "--geojson", root / (step + ".geojson"),
                   *(handoff if step == "verified" else []),
                   code=2 if step == "before" else 0)
        actions = [row.get("delivery", row["status"]) for row in rows]
        assert len(rows) == 3 and {a: actions.count(a) for a in actions} == counts, rows
        assert fingerprint(kept) == original
        # A redirected Windows console may not encode the parent folder.
        print(page.name, counts)
    # Construct a separate, intentionally incomplete copy. The delivered
    # originals and the first two reporting stages stay intact.
    damaged = root / "incomplete/Camera"
    damaged.mkdir(parents=True)
    shutil.copyfile(kept, damaged / kept.name)
    changed = kept.with_name("FurnaceCreekInn2.jpg")
    raw = changed.read_bytes()
    (damaged / changed.name).write_bytes(raw[:-1] + bytes([raw[-1] ^ 1]))
    shutil.copyfile(kept, damaged / "extra.jpg")
    print("Open tagged/check.html and select tagged, then incomplete.")


def check_delivery(folder, work, run):
    work = work / "delivery É & 恢复"
    work.mkdir()
    check_document_paths(folder, work / "protected", run)
    originals = [folder / ("FurnaceCreekInn" + suffix + ".jpg") for suffix in ("", "2", "3")]
    track = folder / "FurnaceCreekInn.gpx"
    original_state = [fingerprint(p) for p in originals]
    demo = work / "recovery demo"
    delivery_demo(folder, demo, run)
    assert (demo / "before.html").is_file() and (demo / "resumed.html").is_file()
    assert (demo / "verified.html").is_file()
    assert (demo / "tagged/check.html").is_file()
    manifest = demo / "tagged/manifest.json"
    # Compare against a separate Windows delivery, not only the inventory
    # produced by this host. Moving the reference must not change the paths.
    reference = Path(__file__).resolve().parents[1] / "examples/handoff/manifest.json"
    assert json.loads(manifest.read_bytes()) == json.loads(reference.read_bytes())
    intact = run("--check-manifest", manifest)
    assert [row["status"] for row in intact] == ["verified"] * 3
    assert run("--check-manifest", reference, "--folder", demo / "tagged") == intact
    changes = run("--check-manifest", manifest, "--folder", demo / "incomplete", code=2)
    assert [row["status"] for row in changes] == ["verified", "changed", "missing", "extra"]
    assert all(row["delivery"] == "verified" for row in run("--project", demo / "trip.json", "--verify"))
    try:
        delivery_demo(folder, demo, run)
    except FileExistsError:
        pass
    else:
        raise AssertionError("an existing demo directory must be left alone")
    for fmt, field in (("jpeg", "jpeg"), ("xmp", "sidecar")):
        output = work / fmt
        args = ["--track", track, "--offset", "-08:00", "--format", fmt, "--out", output]
        for modes in (("--dry-run", "--resume"), ("--verify", "--resume"), ("--verify", "--dry-run")):
            assert not run(*args, *modes, *originals, code=1)
        empty = work / (fmt + "-empty.html")
        missing = run(*args, "--verify", "--report", empty, *originals, code=2)
        assert all("missing" in row["reason"] for row in missing) and len(missing) == 3
        assert "成品核验" in empty.read_text(encoding="utf-8") and "成品缺失" in empty.read_text(encoding="utf-8")
        assert not output.exists()
        first, = run(*args, originals[0])
        kept = Path(first[field])
        before = fingerprint(kept)
        rows = run(*args, "--resume", *originals)
        assert [r["delivery"] for r in rows] == ["reused", "written", "written"]
        assert all(r["status"] == "located" for r in rows)
        assert {k: v for k, v in rows[0].items() if k != "delivery"} == first
        assert fingerprint(kept) == before
        assert all(r["status"] == "skipped" for r in run(*args, *originals, code=2))
        complete = snapshot(output)
        checked = run(*args, "--verify", *originals)
        assert [r["delivery"] for r in checked] == ["verified"] * 3
        assert all(r["delivery"] == "reused" for r in run(*args, "--resume", *originals))
        again = work / "other card" / originals[0].name
        again.parent.mkdir(exist_ok=True)
        shutil.copyfile(originals[0], again)
        for mode in ("--resume", "--verify"):
            same, duplicate = run(*args, mode, originals[0], again, code=2)
            assert same["status"] == "located" and "another photo" in duplicate["reason"]
            changed, = run(*args, mode, "--sync", "2008-05-08T17:54:28Z=2008-05-08T17:54:34Z",
                           originals[0], code=2)
            assert "differs" in changed["reason"]
        assert snapshot(output) == complete

        # Same length, last byte changed. A size check or a header check alone would miss it.
        damaged = Path(rows[1][field])
        data = damaged.read_bytes()
        damaged.write_bytes(data[:-1] + bytes([data[-1] ^ 1]))
        absent = Path(rows[2][field])
        absent.unlink()
        partial = snapshot(output)
        layer = work / (fmt + "-check.geojson")
        check = run(*args, "--verify", "--geojson", layer, *originals, code=2)
        assert check[0]["delivery"] == "verified"
        assert "differs" in check[1]["reason"] and "missing" in check[2]["reason"]
        assert snapshot(output) == partial
        point, = json.loads(layer.read_text(encoding="utf-8"))["features"]
        assert point["properties"]["delivery"] == "verified" and point["properties"]["output"] == str(kept)
        page = work / (fmt + "-resume.html")
        layer = work / (fmt + "-resume.geojson")
        resume = run(*args, "--resume", "--report", page, "--geojson", layer, *originals, code=2)
        points = json.loads(layer.read_text(encoding="utf-8"))["features"]
        assert [p["properties"]["delivery"] for p in points] == ["reused", "written"]
        assert [p["properties"]["output"] for p in points] == [str(kept), str(absent)]
        html = page.read_text(encoding="utf-8")
        assert "1 张已复用 · 1 张已补齐 · 1 张待处理" in html and "成品内容不符" in html
        assert html.count('class="preview"') == 2
        assert resume[0]["delivery"] == "reused" and resume[2]["delivery"] == "written"
        assert "differs" in resume[1]["reason"] and field not in resume[1]
        assert fingerprint(absent)[2] == complete[absent][2]
        assert all(fingerprint(p) == prior for p, prior in partial.items())
        damaged.write_bytes(data[:13])
        for mode in ("--resume", "--verify"):
            row, = run(*args, mode, originals[1], code=2)
            assert "differs" in row["reason"] and damaged.read_bytes() == data[:13]
        damaged.unlink()
        damaged.mkdir()
        blocked, = run(*args, "--resume", originals[1], code=2)
        assert "regular file" in blocked["reason"] and damaged.is_dir()
        damaged.rmdir()
        try:
            damaged.symlink_to(kept)
        except OSError as error:
            if error.errno not in (errno.EPERM, errno.ENOTSUP, errno.EOPNOTSUPP) and getattr(error, "winerror", None) != 1314:
                raise
        else:
            for mode in ("--resume", "--verify"):
                row, = run(*args, mode, originals[1], code=2)
                assert "link" in row["reason"]
            damaged.unlink()
        try:
            os.link(kept, damaged)
        except OSError as error:
            if error.errno not in (errno.EPERM, errno.ENOTSUP, errno.EOPNOTSUPP):
                raise
        else:
            _, row = run(*args, "--verify", *originals[:2], code=2)
            assert "another photo" in row["reason"]
        assert fingerprint(kept) == before

    assert original_state == [fingerprint(p) for p in originals]
    same, = run("--track", track, "--offset", "-08:00", "--format", "jpeg", "--out", again.parent,
                "--resume", again, code=2)
    assert "input photo" in same["reason"]
    root = work / "双机"
    data = make_project(folder, root)
    data["cameras"][0]["name"] = "Équipe A"
    config = write_project(root, data)
    project = ["--project", config]
    before = snapshot(root / "photos")
    rows = run(*project, "--resume", code=2)
    assert [r.get("delivery") for r in rows].count("written") == 6
    broken, = [r for r in rows if r["status"] == "skipped"]
    assert broken["camera"] == "相机 B"
    (root / "photos/B/broken.jpg").unlink()
    before.pop(root / "photos/B/broken.jpg")
    output = root / "tagged"
    full = snapshot(output)
    # exFAT on macOS can list the accented camera name with a different
    # Unicode composition. Bind the missing slot to its file and source.
    expected_camera = data["cameras"][0]["name"]
    removed = next(p for p in full if "day 2" in p.parts and p.parent.parent.samefile(output / expected_camera))
    source, = [Path(r["photo"]) for r in rows if r.get("jpeg") and Path(r["jpeg"]).samefile(removed)]
    assert source.parent.parent.samefile(root / data["cameras"][0]["photos"])
    removed.unlink()
    previous_report = root / "existing.html"
    previous_report.write_text("keep", encoding="utf-8")
    assert not run(*project, "--resume", "--report", previous_report, code=1)
    assert previous_report.read_bytes() == b"keep" and not removed.exists()
    rows = run(*project, "--resume")
    assert [r["delivery"] for r in rows].count("reused") == 5
    written, = [r for r in rows if r["delivery"] == "written"]
    assert written["camera"] == expected_camera and Path(written["photo"]).samefile(source)
    assert Path(written["jpeg"]).samefile(removed)
    assert fingerprint(removed)[2] == full[removed][2]
    assert all(fingerprint(p) == state for p, state in full.items() if p != removed)
    assert snapshot(root / "photos") == before

    # Give the built CLI read access only, including for Unicode name comparisons.
    repo = Path(__file__).resolve().parents[1]
    subprocess.run(["moon", "build", "--target", "js", "--release"], cwd=repo, check=True, capture_output=True)
    cli = repo / "_build/js/release/build/cmd/main/main.js"
    check_mode_arguments(cli, config, root)
    command = ["node", "--permission", "--allow-fs-read=*", str(cli), *map(str, project), "--verify"]
    proc = subprocess.run(command, text=True, encoding="utf-8", capture_output=True)
    assert proc.returncode == 0, (proc.stdout, proc.stderr)
    assert [json.loads(line)["delivery"] for line in proc.stdout.splitlines()] == ["verified"] * 6
    reports = root / "reports"
    reports.mkdir()
    with_report = [*command[:3], "--allow-fs-write=" + str(reports), *command[3:],
                   "--report", reports / "交片.html", "--geojson", reports / "位置.geojson"]
    proc = subprocess.run(with_report, text=True, encoding="utf-8", capture_output=True)
    assert proc.returncode == 0, (proc.stdout, proc.stderr)
    assert "6 张核验通过" in (reports / "交片.html").read_text(encoding="utf-8")
    points = json.loads((reports / "位置.geojson").read_text(encoding="utf-8"))["features"]
    assert [p["properties"]["delivery"] for p in points] == ["verified"] * 6
    assert all(p["properties"]["clock_anchors"] == r["clock_anchors"] for p, r in zip(points, rows))

    # A redirected subfolder could send a newly written photo into a different card.
    nested = removed.parent
    outside = root / "outside"
    nested.rename(outside)
    if link_directory(nested, outside):
        (outside / removed.name).unlink()
        protected = snapshot(outside)
        for mode in ("--verify", "--resume"):
            rejected = run(*project, mode, code=2)
            assert sum("link" in r.get("reason", "") for r in rejected) == 2
            assert snapshot(outside) == protected and not removed.exists()
    print("Resume and read-only verification checked JPEG/XMP, altered and missing files, duplicate names and two cameras.")


if __name__ == "__main__":
    import argparse
    from reference import HASHES, download_samples, run
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--demo", type=Path, help="create a new folder with three offline reports")
    parser.add_argument("--samples", type=Path, help="local folder with the fixed Exiv2 samples")
    options = parser.parse_args()
    if options.demo and options.demo.exists():
        parser.error("Choose a new demo folder. Existing results are preserved.")
    with tempfile.TemporaryDirectory(prefix="trailstamp-delivery-") as tmp:
        folder = options.samples.resolve() if options.samples else Path(tmp) / "samples"
        if not options.samples:
            download_samples(folder)
        for name, digest in HASHES.items():
            assert hashlib.sha256((folder / name).read_bytes()).hexdigest() == digest, name
        if options.demo:
            delivery_demo(folder, options.demo.resolve(), run)
        else:
            check_delivery(folder, Path(tmp), run)
