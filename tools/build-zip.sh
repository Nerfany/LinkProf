#!/usr/bin/env bash
# Build a distributable ProfLink zip.
# Usage: tools/build-zip.sh [version]
# Output: dist/ProfLink-<version>.zip containing a single ProfLink/ root folder.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version="${1:-$(sed -n 's/^## Version: *//p' "$root/ProfLink/ProfLink.toc" | tr -d '\r')}"
[ -n "$version" ] || { echo "no version found in ProfLink/ProfLink.toc" >&2; exit 1; }

out="$root/dist/ProfLink-$version.zip"
mkdir -p "$root/dist"
rm -f "$out"

cd "$root"
# Zip only what the client needs: the ProfLink folder, no hidden or editor files.
if command -v zip >/dev/null 2>&1; then
  zip -q -r -X "$out" ProfLink \
    -x '*.DS_Store' -x '*/.*' -x '*/__pycache__/*' -x '*.zip'
else
  python3 - "$out" <<'PY'
import sys, zipfile
from pathlib import Path
out = Path(sys.argv[1])
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for p in sorted(Path("ProfLink").rglob("*")):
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
