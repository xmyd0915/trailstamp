"""Check camera-time and output identity on the actual host filesystem."""
import multiprocessing
import os
import plistlib
import re
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import shutil
import time


def check_platforms(folder, work, run):
    track, photo = folder / "FurnaceCreekInn.gpx", folder / "FurnaceCreekInn.jpg"
    base = ["--track", track, "--offset", "-08:00"]
    previous = os.environ.get("TZ")
    rows, products = [], []
    try:
        for i, zone in enumerate(("UTC", "America/Los_Angeles", "Pacific/Auckland")):
            os.environ["TZ"] = zone
            row = run(*base, "--out", work / f"zone-{i}", photo)[0]
            rows.append((row["utc"], row["lat"], row["lon"], row["matches"]))
            products.append(Path(row["sidecar"]).read_bytes())
    finally:
        if previous is None:
            os.environ.pop("TZ", None)
        else:
            os.environ["TZ"] = previous
    assert rows[0] == rows[1] == rows[2]
    assert products[0] == products[1] == products[2]

    probe = work / "unicode-probe"
    probe.mkdir()
    canonical = probe / "caf\u00e9"
    alternate = probe / "cafe\u0301"
    canonical.write_bytes(b"original name")
    equivalent = alternate.exists() and alternate.samefile(canonical)
    report, geojson = work / "caf\u00e9.out", work / "cafe\u0301.out"
    out = work / "unicode-planned"
    result = run(*base, "--out", out, "--report", report, "--geojson", geojson,
                 "--dry-run", photo, code=1 if equivalent else 0)
    assert not out.exists()
    if equivalent:
        assert result == [] and not report.exists() and not geojson.exists()
    else:
        assert result[0]["status"] == "planned" and report.exists() and geojson.exists()
        assert not report.samefile(geojson)
    assert canonical.read_bytes() == b"original name"
    print(f"Host timezones preserve identical XMP; Unicode filename aliases: {equivalent}.")
    for i, (left, right) in enumerate((("K", "\u212a"), ("\u0130", "i\u0307"),
                                      ("\u1c90", "\u10d0"), ("\u13a0", "\uab70"))):
        case = work / f"unicode-case-{i}"
        case.mkdir()
        original, alternate = case / left, case / right
        original.write_bytes(b"keep")
        alias = alternate.exists() and alternate.samefile(original)
        report, geojson = case / (left + ".out"), case / (right + ".out")
        out = case / "planned"
        rows = run(*base, "--out", out, "--report", report, "--geojson", geojson,
                   "--dry-run", photo, code=1 if alias else 0)
        assert not out.exists() and original.read_bytes() == b"keep"
        if alias:
            assert not rows and not report.exists() and not geojson.exists()
        else:
            assert rows[0]["status"] == "planned" and not report.samefile(geojson)
            photos = case / "photos"
            photos.mkdir()
            shutil.copyfile(photo, photos / (left + ".jpg"))
            shutil.copyfile(folder / "FurnaceCreekInn2.jpg", photos / (right + ".jpg"))
            args = [*base, "--photos", photos, "--out", out, "--format", "jpeg"]
            preview = run(*args, "--dry-run")
            assert [row["status"] for row in preview] == ["planned", "planned"]
            assert not out.exists()
            delivered = run(*args)
            assert [row["status"] for row in delivered] == ["located", "located"]
            assert [row["planned_jpeg"] for row in preview] == [row["jpeg"] for row in delivered]
            assert not Path(delivered[0]["jpeg"]).samefile(delivered[1]["jpeg"])
            # An interrupted two-camera job may have exactly one existing
            # output directory. Its spelling must not shadow the missing one.
            for name in ("first", "second"):
                (case / name).mkdir()
                shutil.copyfile(photo, case / name / "img.jpg")
            project = case / "trip.json"
            project.write_text(json.dumps({
                "version": 1, "tracks": [str(track)], "out": "partial",
                "cameras": [{"name": left, "photos": "first", "offset": "-08:00"},
                            {"name": right, "photos": "second", "offset": "-08:00"}]
            }), encoding="utf-8")
            run(*base, "--out", case / "partial" / left, case / "first/img.jpg")
            present, missing = run("--project", project, "--verify", code=2)
            assert present["delivery"] == "verified" and "missing" in missing["reason"]
            assert not (case / "partial" / right).exists()
            assert [r["delivery"] for r in run("--project", project, "--resume")] == ["reused", "written"]
    assert not list(work.rglob(".trailstamp-names-*")), "filename probes must be cleaned up"
    print("Unicode case identities match the volume; preview and delivery preserve distinct photos.")


def attached_images():
    info = subprocess.check_output(["hdiutil", "info", "-plist"])
    return plistlib.loads(info)["images"]


def detach_image(image, inspect_images, detach, sleep):
    for delay in (0, 1, 2, 4, 8, 12, 15, 18):
        if delay:
            sleep(delay)
        current = [entry for entry in inspect_images()
                   if entry.get("image-path") and Path(entry["image-path"]).resolve() == image]
        if not current:
            if not delay:
                raise RuntimeError(f"Cannot identify the attached test image {image}")
            return  # The previous detach completed asynchronously.
        device = next((e["dev-entry"] for e in current[0]["system-entities"]
                       if re.fullmatch(r"/dev/disk[0-9]+", e.get("dev-entry", ""))), None)
        if not device or len(current) != 1:
            raise RuntimeError(f"Cannot identify the device for {image}")
        result = detach(device)
        if result.returncode == 0:
            return
        if result.returncode not in (2, 16):  # Device gone or temporarily busy.
            result.check_returncode()
    result.check_returncode()


def check_volume_retry():
    # macOS can remove the mount point on the first attempt and still say
    # "resource busy". The original image, not the mount, identifies a retry.
    image = Path("photos.sparseimage").resolve()
    entries = [{"image-path": str(image), "system-entities": [
        {"dev-entry": "/dev/disk14"}, {"dev-entry": "/dev/disk14s1"}]}]
    attempts = []

    def detach(device):
        attempts.append(device)
        return subprocess.CompletedProcess([], 16 if len(attempts) <= 5 else 0)

    delays = []
    detach_image(image, lambda: entries, detach, delays.append)
    assert attempts == ["/dev/disk14"] * 6
    assert 15 < sum(delays) <= 60
    attempts.clear()
    snapshots = iter([entries, [{"image-path": str(image.parent / "other.sparseimage"),
                                "system-entities": [{"dev-entry": "/dev/disk14"}]}]])
    detach_image(image, lambda: next(snapshots), detach, lambda _: None)
    assert attempts == ["/dev/disk14"]
    attempts.clear()

    def busy(device):
        attempts.append(device)
        return subprocess.CompletedProcess(["hdiutil", "detach", device], 16)

    delays.clear()
    try:
        detach_image(image, lambda: entries, busy, delays.append)
    except subprocess.CalledProcessError as error:
        assert error.returncode == 16
    else:
        raise AssertionError("A persistently busy volume must fail the test")
    assert 6 <= len(attempts) <= 10 and sum(delays) <= 60


def verify_in_worker(samples, work):
    # Exit the process using the mounted filesystem before trying to detach it.
    # This also releases handles retained by native image and GIS libraries.
    from reference import verify
    worker = multiprocessing.get_context("spawn").Process(
        target=verify, args=(samples, work), kwargs={"pixels": True, "gis": True})
    worker.start()
    worker.join()
    if worker.exitcode != 0:
        raise RuntimeError(f"Photo verification on {work} exited with {worker.exitcode}")


def verify_mac_volumes(samples=None):
    if sys.platform != "darwin":
        raise SystemExit("macOS volume verification requires macOS")
    from reference import download_samples
    check_volume_retry()
    # All images and mount points belong to this one scratch directory.
    scratch = Path(tempfile.mkdtemp(prefix="trailstamp-volumes-")).resolve()
    if samples is None:
        samples = scratch / "samples"
        download_samples(samples)
    else:
        samples = samples.resolve()
    for name, filesystem, case_sensitive in (("apfs", "APFS", False),
                                              ("apfs-case", "Case-sensitive APFS", True),
                                              ("exfat", "ExFAT", False)):
        image, mount = scratch / (name + ".sparseimage"), scratch / name
        assert image.parent == scratch and mount.parent == scratch
        subprocess.run(["hdiutil", "create", "-size", "256m", "-type", "SPARSE",
                        "-fs", filesystem, "-volname", "TSVolume", str(image)], check=True)
        attached = False
        try:
            subprocess.run(["hdiutil", "attach", "-nobrowse", "-mountpoint", str(mount),
                            str(image)], check=True)
            attached = True
            case_probe = mount / "CaseProbe"
            case_probe.write_bytes(b"case")
            assert (mount / "caseprobe").exists() != case_sensitive, filesystem
            subprocess.run(["diskutil", "info", str(mount)], check=True)
            print("Verifying full photo delivery on " + filesystem, flush=True)
            work = Path(tempfile.mkdtemp(prefix="photos-", dir=mount))
            verify_in_worker(samples, work)
        finally:
            if attached:
                # If detach fails, keep the image and mount intact for diagnosis.
                detach_image(image, attached_images,
                             lambda device: subprocess.run(["hdiutil", "detach", device]), time.sleep)
        # Discard the owned image after detaching. macOS may still create
        # metadata on exFAT; recursively emptying a mounted volume races it.
        image.unlink()
    # No recursive removal of mount points; the runner cleans this small scratch
    # directory after the job. Retained sample files are outside the repository.


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples", type=Path, help="reuse previously downloaded upstream inputs")
    verify_mac_volumes(parser.parse_args().samples)
