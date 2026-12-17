#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./scripts/local-release.sh <version> [options]

Options:
  --bump            Bump MARKETING_VERSION & CURRENT_PROJECT_VERSION in project.pbxproj,
                    commit to current branch, create tag v<version>, and push branch + tag
  --build-local     Run Timbre/scripts/build-release.sh <version> locally
  --no-ci-trigger   Do not dispatch GitHub Actions release.yml via gh CLI
  --no-watch        Do not wait for dispatched GitHub Actions run to complete
  --dry-run         Preview version bump and commands without changing files or git/GitHub
  -h, --help        Show this help
EOF
}

if [[ "$#" -lt 1 ]]; then
  usage >&2
  exit 1
fi

RAW_VERSION=""
DO_BUMP=0
BUILD_LOCAL=0
NO_CI_TRIGGER=0
WATCH_CI=1
DRY_RUN=0

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --bump)          DO_BUMP=1 ;;
    --build-local)   BUILD_LOCAL=1 ;;
    --no-ci-trigger) NO_CI_TRIGGER=1 ;;
    --no-watch)      WATCH_CI=0 ;;
    --dry-run)       DRY_RUN=1 ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      if [[ -z "$RAW_VERSION" ]]; then
        RAW_VERSION="$1"
      else
        echo "Unexpected argument: $1" >&2
        usage >&2
        exit 1
      fi
      ;;
  esac
  shift
done

VERSION="${RAW_VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid version '$RAW_VERSION' (expected MAJOR.MINOR.PATCH, e.g. 1.0.0)" >&2
  exit 1
fi
TAG="v${VERSION}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PBXPROJ_FILE="$ROOT_DIR/Timbre/Timbre.xcodeproj/project.pbxproj"
BUILD_SCRIPT="$ROOT_DIR/Timbre/scripts/build-release.sh"

bump_pbxproj() {
  local dry="$1"
  [[ -f "$PBXPROJ_FILE" ]] || { echo "Missing $PBXPROJ_FILE" >&2; exit 1; }
  python3 - "$VERSION" "$dry" "$PBXPROJ_FILE" <<'PY'
import re, sys

new_ver = sys.argv[1]
dry_run = sys.argv[2] == "1"
path = sys.argv[3]

with open(path, "r", encoding="utf-8") as f:
    src = f.read()

cpv = re.findall(r'\bCURRENT_PROJECT_VERSION\s*=\s*(\d+);', src)
mv = re.findall(r'\bMARKETING_VERSION\s*=\s*([^;]+);', src)
if not cpv or not mv:
    sys.exit("Could not find CURRENT_PROJECT_VERSION or MARKETING_VERSION in project.pbxproj")

old_cpv = int(cpv[0])
new_cpv = old_cpv + 1
old_mv = mv[0]

new_src = re.sub(r'(\bCURRENT_PROJECT_VERSION\s*=\s*)\d+;', rf'\g<1>{new_cpv};', src)
new_src = re.sub(r'(\bMARKETING_VERSION\s*=\s*)[^;]+;', rf'\g<1>{new_ver};', new_src)

print(f"  CURRENT_PROJECT_VERSION: {old_cpv} -> {new_cpv}")
print(f"  MARKETING_VERSION      : {old_mv} -> {new_ver}")

if not dry_run:
    with open(path, "w", encoding="utf-8") as f:
        f.write(new_src)
PY
}

BRANCH="$(git -C "$ROOT_DIR" rev-parse --abbrev-ref HEAD)"

if [[ "$DO_BUMP" -eq 1 ]]; then
  if [[ "$DRY_RUN" -eq 0 ]]; then
    if [[ "$BRANCH" == "HEAD" ]]; then
      echo "Detached HEAD; checkout a branch before --bump." >&2
      exit 1
    fi
    if [[ -n "$(git -C "$ROOT_DIR" status --porcelain)" ]]; then
      echo "Working tree has uncommitted changes. Commit or stash them first." >&2
      exit 1
    fi
  fi

  if git -C "$ROOT_DIR" rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
    echo "Tag ${TAG} already exists locally." >&2
    exit 1
  fi
  if git -C "$ROOT_DIR" ls-remote --tags origin "refs/tags/${TAG}" | grep -q "$TAG"; then
    echo "Tag ${TAG} already exists on origin." >&2
    exit 1
  fi

  echo "==> Version bump plan for ${TAG}:"
  bump_pbxproj "$DRY_RUN"
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "==> [Dry Run] Planned actions:"
  [[ "$BUILD_LOCAL" -eq 1 ]] && echo "  - chmod +x \"$BUILD_SCRIPT\" && \"$BUILD_SCRIPT\" \"$VERSION\""
  [[ "$DO_BUMP" -eq 1 ]] && echo "  - git add \"$PBXPROJ_FILE\" && git commit -m \"chore(release): bump version to ${VERSION}\" && git tag -a \"${TAG}\" -m \"Release ${TAG}\" && git push origin \"${BRANCH}\" \"${TAG}\""
  [[ "$NO_CI_TRIGGER" -eq 0 ]] && echo "  - gh workflow run release.yml --ref \"${BRANCH}\" -f tag=\"${TAG}\""
  exit 0
fi

if [[ "$BUILD_LOCAL" -eq 1 ]]; then
  [[ -f "$BUILD_SCRIPT" ]] || { echo "Missing $BUILD_SCRIPT" >&2; exit 1; }
  chmod +x "$BUILD_SCRIPT"
  "$BUILD_SCRIPT" "$VERSION"
fi

if [[ "$DO_BUMP" -eq 1 ]]; then
  git -C "$ROOT_DIR" add "$PBXPROJ_FILE"
  git -C "$ROOT_DIR" commit -m "chore(release): bump version to ${VERSION}"
  git -C "$ROOT_DIR" tag -a "$TAG" -m "Release ${TAG}"
  git -C "$ROOT_DIR" push origin "$BRANCH" "$TAG"
fi

if [[ "$NO_CI_TRIGGER" -eq 0 ]]; then
  REPO_SLUG="$(cd "$ROOT_DIR" && gh repo view --json nameWithOwner -q .nameWithOwner)"
  DISPATCH_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  (cd "$ROOT_DIR" && gh workflow run release.yml --ref "$BRANCH" -f tag="$TAG")

  if [[ "$WATCH_CI" -eq 1 ]]; then
    RUN_ID=""
    for _ in 1 2 3 4 5; do
      RUN_ID="$(gh run list -R "$REPO_SLUG" --workflow=release.yml --limit 5 --json databaseId,event,createdAt \
        --jq ".[] | select(.event==\"workflow_dispatch\" and .createdAt >= \"${DISPATCH_UTC}\") | .databaseId" | head -n1 || true)"
      [[ -n "$RUN_ID" ]] && break
      sleep 3
    done
    if [[ -n "$RUN_ID" ]]; then
      gh run watch "$RUN_ID" --exit-status
    fi
  fi
fi

echo "==> Done (${TAG})."
