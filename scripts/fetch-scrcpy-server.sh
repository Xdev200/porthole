#!/usr/bin/env bash
# Downloads the scrcpy server jar that matches ScrcpyVersion.server into Resources/ and verifies its checksum.
set -euo pipefail
VERSION="5.0.1"
DIR="$(cd "$(dirname "$0")/.." && pwd)/Resources"
BASE="https://github.com/Genymobile/scrcpy/releases/download/v${VERSION}"
mkdir -p "$DIR"
curl -fL "$BASE/scrcpy-server-v${VERSION}" -o "$DIR/scrcpy-server-v${VERSION}"
curl -fL "$BASE/SHA256SUMS.txt" -o /tmp/scrcpy-SHA256SUMS.txt
EXPECTED="$(grep "scrcpy-server-v${VERSION}" /tmp/scrcpy-SHA256SUMS.txt | awk '{print $1}')"
ACTUAL="$(shasum -a 256 "$DIR/scrcpy-server-v${VERSION}" | awk '{print $1}')"
if [ -z "$EXPECTED" ] || [ "$EXPECTED" != "$ACTUAL" ]; then
  echo "Checksum mismatch (expected '$EXPECTED', got '$ACTUAL')" >&2
  rm -f "$DIR/scrcpy-server-v${VERSION}"
  exit 1
fi
echo "OK: $DIR/scrcpy-server-v${VERSION}"
