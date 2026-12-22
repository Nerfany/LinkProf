#!/usr/bin/env bash
# Build a distributable LinkProf zip.
# Usage: tools/build-zip.sh [version]
# Output: dist/LinkProf-<version>.zip containing a single LinkProf/ root folder.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version="${1:-$(sed -n 's/^## Version: *//p' "$root/LinkProf/LinkProf.toc" | tr -d '\r')}"
[ -n "$version" ] || { echo "no version found in LinkProf/LinkProf.toc" >&2; exit 1; }

out="$root/dist/LinkProf-$version.zip"
mkdir -p "$root/dist"
rm -f "$out"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -R "$root/LinkProf" "$stage/LinkProf"
# WowAddons reads README.md and CHANGELOG.md from the addon folder itself.
cp "$root/README.md" "$root/CHANGELOG.md" "$root/LICENSE" "$stage/LinkProf/"
cd "$stage"
# Zip only what the client needs: the LinkProf folder, no hidden or editor files.
if command -v zip >/dev/null 2>&1; then
  zip -q -r -X "$out" LinkProf \
    -x '*.DS_Store' -x '*/.*' -x '*/__pycache__/*' -x '*.zip'
else
  python3 - "$out" <<'PY'
import sys, zipfile
from pathlib import Path
out = Path(sys.argv[1])
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for p in sorted(Path("LinkProf").rglob("*")):
        if p.is_file() and not any(part.startswith(".") for part in p.parts):
            z.write(p, p.as_posix())
PY
fi

echo "built $out"
python3 - "$out" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    for info in z.infolist():
        print(f"{info.file_size:>8}  {info.filename}")
PY
