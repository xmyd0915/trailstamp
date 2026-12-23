"""Verify the actual single-file CLI, including the notices that travel with it."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def verify():
    target = ROOT / "_build/portable/trailstamp.cjs"
    raw = target.read_bytes()
    core = Path(os.environ.get("MOON_HOME", Path.home() / ".moon")) / "lib/core"
    program = (ROOT / "_build/js/release/build/cmd/main/main.js").read_bytes()
    assert raw.endswith(program)
    notice = raw[:-len(program)]
    for source in (ROOT / "LICENSE", core / "LICENSE", core / "NOTICE"):
        assert source.read_bytes() in notice, source
    for package in ("2973181701/moongpx", "Milky2018/xml", "shencangsheng513/moonmeta", "moonbitlang/x"):
        assert package.encode() in notice, package
        for name in ("LICENSE", "NOTICE"):
            source = ROOT / ".mooncakes" / package / name
            if source.is_file():
                assert source.read_bytes() in notice, source
    assert b"Apache License" in notice and b"Copyright 2025 International Digital Economy Academy" in notice
    assert str(ROOT).encode() not in raw
    with tempfile.TemporaryDirectory() as temp:
        exe = Path(temp) / "trailstamp.cjs"
        shutil.copyfile(target, exe)
        result = subprocess.run(["node", "--permission", "--allow-fs-read=" + str(exe),
                                 str(exe), "--help"], cwd=temp, check=True, capture_output=True)
        assert b"--check-manifest" in result.stdout and b"--track" in result.stdout
    print("Moved CLI runs alone with Node. MIT, Apache-2.0 and original notices travel in the same file.")


if __name__ == "__main__":
    verify()
