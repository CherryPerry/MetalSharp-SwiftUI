#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEST="${1:-$ROOT/app-swiftui/target/assets}"
ASSETS="$ROOT/app-gpui/assets"
ICON_SOURCE="$ROOT/app-swiftui/assets/metalsharp-swiftui.icon"

mkdir -p "$DEST"
if [ -d "$ICON_SOURCE" ]; then
  rm -rf "$DEST/metalsharp-swiftui.icon"
  cp -R "$ICON_SOURCE" "$DEST/metalsharp-swiftui.icon"
fi
if [ -f "$ASSETS/metalsharp-logo.png" ]; then
  cp "$ASSETS/metalsharp-logo.png" "$DEST/metalsharp-logo.png"
fi
if [ -f "$ASSETS/icon-windows.svg" ]; then
  cp "$ASSETS/icon-windows.svg" "$DEST/icon-windows.svg"
fi
if [ -f "$ASSETS/icon-logs.svg" ]; then
  cp "$ASSETS/icon-logs.svg" "$DEST/icon-logs.svg"
fi
if [ -f "$ASSETS/settings-locales.json" ]; then
  cp "$ASSETS/settings-locales.json" "$DEST/settings-locales.json"
fi
if [ -f "$ASSETS/locales/en.json" ]; then
  mkdir -p "$DEST/locales"
  cp "$ASSETS/locales/en.json" "$DEST/locales/en.json"
fi
echo "Repacked assets into $DEST"
