#!/usr/bin/env bash
set -euo pipefail

# Compiles Resources/AppIcon.icon (edit it in Icon Composer) into an app bundle:
# Assets.car for macOS 26 and later, AppIcon.icns for earlier versions.
# Usage: script/compile_icon.sh <App.app/Contents/Resources>

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:?usage: compile_icon.sh <Contents/Resources>}"
PARTIAL_PLIST="$(mktemp)"
trap 'rm -f "$PARTIAL_PLIST"' EXIT

mkdir -p "$OUT_DIR"
xcrun actool "$ROOT_DIR/Resources/AppIcon.icon" \
  --compile "$OUT_DIR" \
  --app-icon AppIcon \
  --platform macosx \
  --minimum-deployment-target 13.0 \
  --output-partial-info-plist "$PARTIAL_PLIST" \
  --errors --warnings --output-format human-readable-text

# actool can succeed without writing anything; do not ship a blank icon.
for file in Assets.car AppIcon.icns; do
  [[ -s "$OUT_DIR/$file" ]] || { echo "error: actool did not produce $file" >&2; exit 1; }
done
