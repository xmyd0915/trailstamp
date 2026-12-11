"""Project-wide path preflight: never import outputs as another camera's input."""
import hashlib
import errno
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys


def check_project_paths(folder, work, run):
    failures = []
    for scenario in ("out-equals-input", "out-touches-other-input", "blocked-output", "nested-output-symlink"):
        root = work / scenario
        root.mkdir()
        for name in ("A", "B"):
            (root / name).mkdir()
            shutil.copyfile(folder / "FurnaceCreekInn.jpg", root / name / (name + ".jpg"))
        data = {"version": 1, "tracks": [str(folder / "FurnaceCreekInn.gpx")],
                "format": "jpeg", "out": "delivery", "cameras": [
                    {"name": "A", "photos": "A", "offset": "-08:00"},
                    {"name": "B", "photos": "B", "offset": "-08:00"}]}
        if scenario == "out-equals-input":
            data["out"] = "A"
        elif scenario == "out-touches-other-input":
            data["out"] = "."
            data["cameras"][0]["name"] = "B"
            data["cameras"][1]["name"] = "C"
        elif scenario == "blocked-output":
            (root / "delivery").mkdir()
            (root / "delivery/B").write_bytes(b"existing ordinary file")
        else:
            data["out"] = "A/delivery"
            (root / "A/delivery").mkdir()
            (root / "A/borrowed").mkdir()
            try:
                (root / "A/delivery/B").symlink_to(root / "A/borrowed", target_is_directory=True)
            except OSError as error:
                if sys.platform != "win32":
                    if error.errno not in (errno.EPERM, errno.ENOTSUP, errno.EOPNOTSUPP):
                        raise
                    print("This test filesystem does not allow directory symlinks; other project path cases still run.")
                    continue
                # Junctions do not require Windows' symbolic-link privilege.
                # Paths are data in environment variables, never shell code.
                subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
                                "$ErrorActionPreference='Stop'; New-Item -ItemType Junction -Path $env:TRAILSTAMP_LINK -Target $env:TRAILSTAMP_LINK_TARGET | Out-Null"],
                               env={**os.environ, "TRAILSTAMP_LINK": str(root / "A/delivery/B"),
                                    "TRAILSTAMP_LINK_TARGET": str(root / "A/borrowed")}, check=True)
            assert (root / "A/delivery/B").samefile(root / "A/borrowed")
        config = root / "trip.json"
        config.write_text(json.dumps(data), encoding="utf-8")
        def snapshot():
            return {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
                    for p in root.rglob("*") if p.is_file()}
        before = snapshot()
        try:
            for mode in (("--dry-run",), ()):
                assert run("--project", config, *mode, "--report", root / "must-not-exist.html", code=1) == []
                assert snapshot() == before
        except AssertionError as error:
            failures.append((scenario, str(error)))
    if sys.platform == "win32":
        root = work / "read-only-camera"
        root.mkdir()
        for name in ("Card-É", "Card-B", "delivery"):
            (root / name).mkdir()
        for name in ("Card-É", "Card-B"):
            shutil.copyfile(folder / "FurnaceCreekInn.jpg", root / name / "photo.jpg")
        data = {"version": 1, "tracks": [str(folder / "FurnaceCreekInn.gpx")], "out": "delivery", "cameras": [
            {"name": "A", "photos": "Card-É", "offset": "-08:00"},
            {"name": "B", "photos": "Card-B", "offset": "-08:00"}]}
        config = root / "trip.json"
        config.write_text(json.dumps(data), encoding="utf-8")
        repo = Path(__file__).resolve().parents[1]
        subprocess.run(["moon", "build", "--target", "js", "--release"], cwd=repo, check=True, capture_output=True)
        command = ["node", "--permission", "--allow-fs-read=*", "--allow-fs-write=" + str(root / "delivery"),
                   str(repo / "_build/js/release/build/cmd/main/main.js"), "--project", str(config)]
        try:
            for mode in (["--dry-run"], []):
                proc = subprocess.run([*command, *mode], capture_output=True, text=True, encoding="utf-8")
                assert proc.returncode == 0, proc.stderr
                assert len([json.loads(line) for line in proc.stdout.splitlines()]) == 2
            assert sorted(p.name for p in (root / "Card-É").iterdir()) == ["photo.jpg"]
            assert sorted(p.name for p in (root / "Card-B").iterdir()) == ["photo.jpg"]
        except AssertionError as error:
            failures.append(("read-only-unicode-card", str(error)))
    assert not failures, failures
    print("Project preflight rejects self-ingestion, cross-camera outputs and blocked directories before writing; source cards need no write permission.")


if __name__ == "__main__":
    import tempfile
    from reference import ROOT, run
    with tempfile.TemporaryDirectory(prefix="trailstamp-project-paths-") as temporary:
        check_project_paths(ROOT / "_build/reference", Path(temporary), run)
