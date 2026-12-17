#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./scripts/local-ci.sh [options]

Options:
  --version <ver>   Version passed when --build is used (default: 1.0.0)
  --build           Run Timbre/scripts/build-release.sh to build DMG locally
  --check-only      Run xcodebuild build check without packaging DMG (default)
  --dry-run         Print planned commands without executing
  -h, --help        Show this help
EOF
}

VERSION="1.0.0"
DO_BUILD=0
DRY_RUN=0

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --version)
      shift
      VERSION="${1:-}"
      [[ -z "$VERSION" ]] && { echo "--version requires a value" >&2; exit 1; }
      ;;
    --build)
      DO_BUILD=1
      ;;
    --check-only)
      DO_BUILD=0
      ;;
    --dry-run)
      DRY_RUN=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
  shift
done

VERSION="${VERSION#v}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_PATH="$ROOT_DIR/Timbre/Timbre.xcodeproj"
BUILD_SCRIPT="$ROOT_DIR/Timbre/scripts/build-release.sh"

if [[ "$DRY_RUN" -eq 1 ]]; then
  if [[ "$DO_BUILD" -eq 1 ]]; then
    echo "[Dry Run] chmod +x \"$BUILD_SCRIPT\" && \"$BUILD_SCRIPT\" \"$VERSION\""
  else
    echo "[Dry Run] xcodebuild -project \"$PROJECT_PATH\" -scheme Timbre -configuration Release CODE_SIGNING_ALLOWED=NO build"
  fi
  exit 0
fi

if [[ "$DO_BUILD" -eq 1 ]]; then
  [[ -f "$BUILD_SCRIPT" ]] || { echo "Missing $BUILD_SCRIPT" >&2; exit 1; }
  chmod +x "$BUILD_SCRIPT"
  "$BUILD_SCRIPT" "$VERSION"
else
  [[ -d "$PROJECT_PATH" ]] || { echo "Missing $PROJECT_PATH" >&2; exit 1; }
  xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme Timbre \
    -configuration Release \
    CODE_SIGNING_ALLOWED=NO \
    build
fi
