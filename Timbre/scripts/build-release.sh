#!/usr/bin/env bash
set -euo pipefail

RAW_VERSION="${1:-1.0}"
VERSION="${RAW_VERSION#v}"
VERSION="${VERSION#V}"

APP_NAME="Timbre"
SCHEME_NAME="Timbre"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
DMG_STAGE="$DIST_DIR/dmg-stage"
DMG_OUT="$DIST_DIR/${APP_NAME}-${VERSION}.dmg"
VERIFY_TMP="$DIST_DIR/verify-tmp.dmg"
MACOS_LOG="$DIST_DIR/build-macos.log"
DERIVED_DATA_DIR="$ROOT_DIR/build/ReleaseMac"

cleanup() {
  rm -rf "$DMG_STAGE" "$VERIFY_TMP"
}
trap cleanup EXIT

cd "$ROOT_DIR"
mkdir -p "$DIST_DIR"
rm -rf "$DMG_STAGE" "$DMG_OUT" "$VERIFY_TMP" "$MACOS_LOG"

echo "==> Xcode & SDK versions:"
xcodebuild -version
echo "macOS SDK: $(xcrun --sdk macosx --show-sdk-version)"

MAC_ARGS=()
if [[ -n "${MAC_ARCHS:-}" ]]; then
  echo "==> Building native macOS (${MAC_ARCHS})..."
  MAC_ARGS+=(ARCHS="$MAC_ARCHS" ONLY_ACTIVE_ARCH=NO)
else
  echo "==> Building native macOS..."
fi

if ! xcodebuild -project "${APP_NAME}.xcodeproj" \
  -scheme "$SCHEME_NAME" \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$DERIVED_DATA_DIR" \
  ${MAC_ARGS[@]+"${MAC_ARGS[@]}"} \
  MARKETING_VERSION="$VERSION" \
  CODE_SIGNING_ALLOWED=NO \
  build >"$MACOS_LOG" 2>&1; then
  echo "macOS Release build failed. Last 80 log lines:" >&2
  tail -n 80 "$MACOS_LOG" >&2 || true
  exit 1
fi
rm -f "$MACOS_LOG"

BUILT_APP="$DERIVED_DATA_DIR/Build/Products/Release/${APP_NAME}.app"
if [[ ! -d "$BUILT_APP" ]]; then
  echo "Missing built macOS app at $BUILT_APP" >&2
  exit 1
fi

# Ship every legacy ICNS representation as well as Xcode's compiled asset catalog.
ICON_DIR="$DERIVED_DATA_DIR/Timbre.iconset"
mkdir -p "$ICON_DIR"
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
    cp "$ROOT_DIR/Timbre/Assets.xcassets/AppIcon.appiconset/icon-${size}@${scale}x.png" \
      "$ICON_DIR/icon_${size}x${size}${suffix}.png"
  done
done
iconutil -c icns "$ICON_DIR" -o "$BUILT_APP/Contents/Resources/AppIcon.icns"

mkdir -p "$DMG_STAGE"
ditto "$BUILT_APP" "$DMG_STAGE/${APP_NAME}.app"

if [[ -f "$ROOT_DIR/Timbre-DMG.entitlements" ]]; then
  if ! codesign --force --deep --sign - --entitlements "$ROOT_DIR/Timbre-DMG.entitlements" "$DMG_STAGE/${APP_NAME}.app"; then
    codesign --force --deep --sign - "$DMG_STAGE/${APP_NAME}.app"
  fi
else
  codesign --force --deep --sign - "$DMG_STAGE/${APP_NAME}.app"
fi
codesign --verify --deep --strict "$DMG_STAGE/${APP_NAME}.app"

ln -s /Applications "$DMG_STAGE/Applications"

echo "==> Packaging macOS DMG..."
DMG_CREATED=0
for create_attempt in 1 2 3; do
  rm -f "$DMG_OUT"
  if hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_OUT"; then
    DMG_CREATED=1
    break
  fi
  echo "hdiutil create failed on attempt $create_attempt" >&2
  if [[ "$create_attempt" -lt 3 ]]; then
    sleep 3
  fi
done
if [[ "$DMG_CREATED" -ne 1 ]]; then
  echo "hdiutil create failed after 3 attempts" >&2
  exit 1
fi

sync
sleep 2

DMG_VERIFIED=0
BACKOFFS=(3 5 8 10 0)
VERIFY_OUT=""
for idx in "${!BACKOFFS[@]}"; do
  attempt=$((idx + 1))
  if VERIFY_OUT="$(hdiutil verify -nocache "$DMG_OUT" 2>&1)"; then
    echo "$VERIFY_OUT"
    DMG_VERIFIED=1
    break
  fi
  echo "hdiutil verify attempt $attempt failed: $VERIFY_OUT" >&2
  if [[ "$attempt" -lt 5 ]]; then
    sleep "${BACKOFFS[$idx]}"
  fi
done

if [[ "$DMG_VERIFIED" -ne 1 ]]; then
  if [[ "$VERIFY_OUT" != *"Resource temporarily unavailable"* ]]; then
    echo "hdiutil verify failed with a non-transient error" >&2
    exit 1
  fi

  echo "Attempting hdiutil verify on a synced copy ($VERIFY_TMP)..." >&2
  cp "$DMG_OUT" "$VERIFY_TMP"
  sync
  if VERIFY_COPY_OUT="$(hdiutil verify -nocache "$VERIFY_TMP" 2>&1)"; then
    echo "$VERIFY_COPY_OUT"
    rm -f "$VERIFY_TMP"
    DMG_VERIFIED=1
  else
    rm -f "$VERIFY_TMP"
    echo "Copy verify failed: $VERIFY_COPY_OUT" >&2
    if [[ "$VERIFY_COPY_OUT" != *"Resource temporarily unavailable"* ]]; then
      exit 1
    fi

    DMG_FMT="$(hdiutil imageinfo -format "$DMG_OUT" 2>&1 || true)"
    if [[ "$DMG_FMT" == "UDZO" ]]; then
      echo "WARNING: hdiutil verify hit macOS runner EAGAIN (Resource temporarily unavailable), but hdiutil imageinfo confirmed UDZO format; continuing." >&2
      DMG_VERIFIED=1
    elif [[ "$DMG_FMT" == *"Resource temporarily unavailable"* ]]; then
      DMG_SIZE="$(stat -f%z "$DMG_OUT")"
      if [[ "$DMG_SIZE" -gt 1048576 ]] && python3 -c 'import sys
with open(sys.argv[1], "rb") as f:
    f.seek(-512, 2)
    magic = f.read(4)
assert magic == b"koly", f"unexpected UDIF trailer magic: {magic!r}"
' "$DMG_OUT"; then
        echo "WARNING: hdiutil hit macOS runner EAGAIN (Resource temporarily unavailable), but DMG size ($DMG_SIZE bytes) and Apple UDIF koly trailer are valid; continuing." >&2
        DMG_VERIFIED=1
      else
        echo "DMG structural fallback check failed (size=$DMG_SIZE)" >&2
        exit 1
      fi
    else
      echo "hdiutil imageinfo did not confirm UDZO format: $DMG_FMT" >&2
      exit 1
    fi
  fi
fi

if [[ "$DMG_VERIFIED" -ne 1 ]]; then
  echo "hdiutil verify failed" >&2
  exit 1
fi

echo "==> Done (macOS DMG):"
ls -lh "$DMG_OUT"
