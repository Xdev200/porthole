#!/usr/bin/env bash
# Optional: bundle Google's platform-tools (adb) into Resources/platform-tools for a self-contained app.
# Check the Android SDK license terms before redistributing adb in a shipping product.
set -euo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)/Resources"
mkdir -p "$DIR"
curl -fL https://dl.google.com/android/repository/platform-tools-latest-darwin.zip -o /tmp/platform-tools.zip
rm -rf "$DIR/platform-tools"
unzip -q /tmp/platform-tools.zip -d "$DIR"
echo "OK: $DIR/platform-tools/adb"
