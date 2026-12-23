#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  --release)
    python3 -B - <<'PY'
from pathlib import Path
import os, plistlib, re
info = plistlib.loads(Path("Sources/Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
    raise SystemExit("Expected a three-part version")
release = None
for filename in ("CHANGELOG.md", "CHANGELOG.zh-CN.md"):
    notes = Path(filename).read_text(encoding="utf-8")
    heading = re.search(r"^##\s+(\S+)", notes, re.M)
    if not heading or not re.fullmatch(re.escape(version) + r"(?:-rc\.[1-9][0-9]*)?", heading[1]):
        raise SystemExit(f"{filename} must start with {version} or its release candidate")
    if release and release != heading[1]:
        raise SystemExit("Localized release versions disagree")
    release = heading[1]
if os.getenv("GITHUB_REF_TYPE") == "tag" and os.getenv("GITHUB_REF_NAME") != "v" + release:
    raise SystemExit("Tag and release notes disagree")
print("Version and release notes agree", release)
PY
    ;;
  "") ;;
  *) echo 'Usage: bash Tests/verify.sh [--release]' >&2; exit 2 ;;
esac
git diff --check
python3 -B -m unittest discover -s Tests -v
bash Tests/run-swift.sh
