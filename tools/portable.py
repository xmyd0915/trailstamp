"""Build a portable Node CLI with the project's and dependencies' notices."""
from pathlib import Path
import os
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PACKAGES = ("2973181701/moongpx", "Milky2018/xml", "shencangsheng513/moonmeta", "moonbitlang/x")


def notices(core):
    sections = [b"TrailStamp | https://github.com/xmyd0915/trailstamp | MIT",
                (ROOT / "LICENSE").read_bytes(),
                b"MoonBit core | https://github.com/moonbitlang/core | Apache-2.0\n"
                b"Copyright 2026 International Digital Economy Academy",
                (core / "LICENSE").read_bytes(), (core / "NOTICE").read_bytes()]
    for package in PACKAGES:
        directory = ROOT / ".mooncakes" / package
        metadata = (directory / "moon.mod").read_text(encoding="utf-8")
        version = re.search(r'^version\s*=\s*"([^"]+)"', metadata, re.MULTILINE)
        if not version or not re.search(r'^license\s*=\s*"Apache-2.0"', metadata, re.MULTILINE):
            raise ValueError("Review the installed license for " + package)
        sections.append((package + "@" + version[1] + " | Apache-2.0").encode())
        if package in ("Milky2018/xml", "moonbitlang/x"):
            sections.append(b"Copyright 2025 International Digital Economy Academy")
        # The installed moonbitlang/x module declares Apache-2.0 in moon.mod
        # but has no separate top-level license file. Include the full text.
        license_file = directory / "LICENSE"
        if package == "moonbitlang/x" and not license_file.exists():
            license_file = ROOT / ".mooncakes/Milky2018/xml/LICENSE"
        license_text = license_file.read_bytes()
        if license_text not in sections:
            sections.append(license_text)
        for name in ("NOTICE", "NOTICE.txt", "NOTICE.md"):
            path = directory / name
            if path.is_file():
                sections.append(path.read_bytes())
    if any(not section.strip() or b"*/" in section for section in sections):
        raise ValueError("A required notice is empty or cannot be embedded safely")
    return b"/*\n" + b"\n\n".join(sections) + b"\n*/\n"


def main():
    subprocess.run(["moon", "build", "--target", "js", "--release"], cwd=ROOT, check=True)
    core = Path(os.environ.get("MOON_HOME", Path.home() / ".moon")) / "lib/core"
    program = (ROOT / "_build/js/release/build/cmd/main/main.js").read_bytes()
    combined = notices(core) + program
    target = ROOT / "_build/portable/trailstamp.cjs"
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as temp:
        staging = Path(temp) / target.name
        staging.write_bytes(combined)
        subprocess.run(["node", "--check", str(staging)], check=True)
        staging.replace(target)
    print("Built _build/portable/trailstamp.cjs")


if __name__ == "__main__":
    main()
