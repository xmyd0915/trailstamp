"""Use the MoonCakes source archive from a second MoonBit project."""
import json
from pathlib import Path
import re
import subprocess
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]


def verify():
    subprocess.run(["moon", "package", "--frozen"], cwd=ROOT, check=True)
    manifest = (ROOT / "moon.mod").read_text(encoding="utf-8")
    version = re.search(r'^version\s*=\s*"([^"]+)"', manifest, re.MULTILINE).group(1)
    archive = ROOT / "_build" / "publish" / f"xmyd0915-trailstamp-{version}.zip"
    with tempfile.TemporaryDirectory(prefix="trailstamp-consumer-") as temp:
        workspace = Path(temp)
        library = workspace / "trailstamp"
        app = workspace / "consumer"
        app.mkdir()
        with ZipFile(archive) as package:
            assert package.read("LICENSE") == (ROOT / "LICENSE").read_bytes()
            for name in package.namelist():
                assert not Path(name).is_absolute() and ".." not in Path(name).parts
                assert Path(name).suffix.lower() not in {".jpg", ".xmp", ".exe", ".js", ".wasm"}
            example = package.read("examples/library/main.mbt")
            package.extractall(library)
        (app / "moon.mod").write_text(
            'name = "example/photo-index"\nversion = "0.1.0"\n'
            f'import {{ "xmyd0915/trailstamp@{version}" }}\n', encoding="utf-8")
        (app / "moon.pkg").write_bytes((library / "examples/library/moon.pkg").read_bytes())
        (app / "main.mbt").write_bytes(example)
        subprocess.run(["moon", "work", "init", "consumer", "trailstamp"], cwd=workspace, check=True)
        for target in ("js", "wasm-gc"):
            result = subprocess.run(["moon", "run", ".", "--target", target], cwd=app,
                                    check=True, capture_output=True, text=True, encoding="utf-8")
            row = json.loads(result.stdout)
            assert row["segment"] == 0 and row["window_ms"] == 11000, (target, row)
            assert abs(row["latitude"] - 36.44857532866836) < 2e-8
            assert abs(row["longitude"] + 116.85524490381854) < 2e-8
        cli = subprocess.run(["moon", "run", "cmd/main", "--target", "js", "--", "--help"],
                             cwd=library, check=True, capture_output=True, text=True, encoding="utf-8")
        assert "--photos DIR" in cli.stdout and "--report FILE.html" in cli.stdout
        assert "--dry-run" in cli.stdout and "--geojson FILE" in cli.stdout
        assert "--resume" in cli.stdout and "--verify" in cli.stdout
        assert "--manifest" in cli.stdout and "--check-manifest" in cli.stdout and "--receipt" in cli.stdout
        for handoff in ("tests/manifest.py", "cmd/main/manifest.mbt", "cmd/main/receipt.mbt",
                        "docs/handoff.md", "examples/handoff/manifest.json", "tools/portable.py",
                        "tests/portable.py", "tests/cli_target.py"):
            assert (library / handoff).is_file(), handoff
        assert (library / "tests/delivery.py").is_file()
        assert (library / f"docs/release-notes-{version}.md").is_file()
    print("A separate JS and Wasm GC application located the Furnace Creek exposure using the packaged module.")
    print("The packaged CLI compiled with directory input and offline report support.")


if __name__ == "__main__":
    verify()
