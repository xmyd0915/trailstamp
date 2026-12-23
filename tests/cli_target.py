"""Use the exact transferred CLI for every invocation when testing another host."""
from functools import lru_cache
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def command():
    if os.environ.get("TRAILSTAMP_TEST_CLI"):
        return ["node", str(release_cli())]
    return ["moon", "run", "cmd/main", "--target", "js", "--"]


@lru_cache(maxsize=1)
def release_cli():
    external = os.environ.get("TRAILSTAMP_TEST_CLI")
    if external:
        return Path(external).resolve(strict=True)
    subprocess.run(["moon", "build", "--target", "js", "--release"],
                   cwd=ROOT, check=True, capture_output=True)
    return ROOT / "_build/js/release/build/cmd/main/main.js"
