#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP_DIR="$ROOT/app-swiftui"
VARIANT="${METALSHARP_VARIANT:-regular}"
case "$VARIANT" in
  regular|fex) ;;
  *) echo "METALSHARP_VARIANT must be regular or fex" >&2; exit 1 ;;
esac

VERSION="$(sed -n 's/.*project(metalsharp VERSION \([0-9.]*\).*/\1/p' "$ROOT/CMakeLists.txt" | head -n 1)"
VERSION="${VERSION:-0.0.0}"
BUNDLE="$APP_DIR/target/MetalSharp-SwiftUI.app"
CONTENTS="$BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

if [ "$VARIANT" = "fex" ]; then
  BACKEND_BUILD="${METALSHARP_FEX_BACKEND_BUILD_DIR:-$ROOT/app/src-c/build-fex}"
  make -C "$ROOT/app/src-c" VARIANT=fex BUILD_DIR="$BACKEND_BUILD"
else
  BACKEND_BUILD="$ROOT/app/src-c/build"
  make -C "$ROOT/app/src-c"
fi
BACKEND="$BACKEND_BUILD/metalsharp-backend"
test -x "$BACKEND" || { echo "C backend missing: $BACKEND" >&2; exit 1; }

if [ ! -x "$ROOT/app/native/metalsharp-process-manager-helper" ]; then
  "$ROOT/scripts/tools/native/build-helper.sh"
fi

cd "$APP_DIR"
swift build -c release --product MetalSharp
BIN="$APP_DIR/.build/release/MetalSharp"
test -x "$BIN" || { echo "SwiftUI binary missing: $BIN" >&2; exit 1; }

rm -rf "$BUNDLE"
mkdir -p "$MACOS" "$RESOURCES/runtime" "$RESOURCES/scripts/tools/native" "$RESOURCES/configs" "$RESOURCES/LICENSES" "$RESOURCES/tools"

ASSET_DIR="$APP_DIR/target/assets"
"$APP_DIR/scripts/repack-assets.sh" "$ASSET_DIR"

ICON_TMP="$(mktemp -d "${TMPDIR:-/tmp}/metalsharp-swiftui-icon.XXXXXX")"
trap 'rm -rf "$ICON_TMP"' EXIT
ICON_NAME="metalsharp-swiftui"
ICON_SOURCE="$ASSET_DIR/$ICON_NAME.icon"
ICON_OUTPUT="$ICON_TMP/compiled"
mkdir -p "$ICON_OUTPUT"
if [ -n "${ACTOOL:-}" ]; then
  ACTOOL_BIN="$ACTOOL"
elif ACTOOL_BIN="$(xcrun --find actool 2>/dev/null)"; then
  :
else
  echo "Apple actool from full Xcode is required to compile the icon; set DEVELOPER_DIR or ACTOOL." >&2
  exit 1
fi
if [ -d "$ICON_SOURCE" ]; then
  "$ACTOOL_BIN" \
    --compile "$ICON_OUTPUT" \
    --platform macosx \
    --minimum-deployment-target "${MACOSX_DEPLOYMENT_TARGET:-27.0}" \
    --app-icon "$ICON_NAME" \
    --output-partial-info-plist "$ICON_OUTPUT/partial-Info.plist" \
    "$ICON_SOURCE"
  test -s "$ICON_OUTPUT/Assets.car" || { echo "actool did not produce Assets.car" >&2; exit 1; }
  test -s "$ICON_OUTPUT/$ICON_NAME.icns" || { echo "actool did not produce the legacy ICNS icon" >&2; exit 1; }
  install -m 0644 "$ICON_OUTPUT/Assets.car" "$RESOURCES/Assets.car"
  install -m 0644 "$ICON_OUTPUT/$ICON_NAME.icns" "$RESOURCES/$ICON_NAME.icns"
fi
if [ -f "$ASSET_DIR/metalsharp-logo.png" ]; then
  install -m 0644 "$ASSET_DIR/metalsharp-logo.png" "$RESOURCES/metalsharp-logo.png"
fi
if [ -f "$ASSET_DIR/settings-locales.json" ]; then
  install -m 0644 "$ASSET_DIR/settings-locales.json" "$RESOURCES/settings-locales.json"
fi
if [ -f "$ASSET_DIR/locales/en.json" ]; then
  mkdir -p "$RESOURCES/locales"
  install -m 0644 "$ASSET_DIR/locales/en.json" "$RESOURCES/locales/en.json"
fi

install -m 0755 "$BIN" "$MACOS/MetalSharp-SwiftUI"
install -m 0755 "$BACKEND" "$RESOURCES/runtime/metalsharp-backend"
install -m 0755 "$ROOT/app/native/metalsharp-process-manager-helper" "$RESOURCES/scripts/tools/native/metalsharp-process-manager-helper"

if [ "$VARIANT" = "fex" ]; then
  install -m 0644 "$ROOT/configs/mtsp-rules-fex.toml" "$RESOURCES/configs/mtsp-rules.toml"
else
  install -m 0644 "$ROOT/configs/mtsp-rules.toml" "$RESOURCES/configs/mtsp-rules.toml"
fi
cp -R "$ROOT/LICENSES/." "$RESOURCES/LICENSES/"

if [ -d "$ROOT/app/tools" ]; then
  for tool in zstd unzstd wrestool icotool unar lsar; do
    if [ -x "$ROOT/app/tools/$tool" ]; then
      install -m 0755 "$ROOT/app/tools/$tool" "$RESOURCES/tools/$tool"
    fi
  done
fi

cat > "$CONTENTS/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>MetalSharp</string>
  <key>CFBundleExecutable</key>
  <string>MetalSharp-SwiftUI</string>
  <key>CFBundleIconFile</key>
  <string>metalsharp-swiftui</string>
  <key>CFBundleIconName</key>
  <string>metalsharp-swiftui</string>
  <key>CFBundleIdentifier</key>
  <string>dev.metalsharp.swiftui</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>MetalSharp</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key>
  <string>27.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.games</string>
</dict>
</plist>
EOF

# Light launcher: no Wine app, Sparkle, or updater.
if find "$BUNDLE" \( -name 'MetalSharp-Wine.app' -o -name 'MetalSharp-Wine-x86_64.app' -o -name 'Sparkle.framework' -o -name 'update.sh' \) | grep -q .; then
  echo "Light bundle unexpectedly contains Wine, Sparkle, or the updater" >&2
  exit 1
fi

echo "Packaged $BUNDLE"
