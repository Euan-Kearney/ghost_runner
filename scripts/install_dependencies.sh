#!/usr/bin/env bash
# Installs the project's dependencies: backend npm packages and the Flutter app's packages.
# Needs Node.js (with npm) and Flutter installed first; this script checks for them.
#   bash scripts/install_dependencies.sh      (on Windows use Git Bash)
set -e
root="$(cd "$(dirname "$0")/.." && pwd)"

missing=0
need() {
  command -v "$1" >/dev/null 2>&1 || { echo "Missing $1: install it from $2" >&2; missing=1; }
}
need node    https://nodejs.org
need npm     https://nodejs.org
need flutter https://docs.flutter.dev/get-started/install
[ "$missing" = 0 ] || exit 1

echo "== Backend (npm ci)"
npm --prefix "$root/back-end" ci

echo "== Flutter app (flutter pub get)"
cd "$root/front-end/ghost_runner"
flutter pub get

# Only the audio tools in front-end/ghost_runner/tool/ need ffmpeg; the app itself doesn't.
command -v ffmpeg >/dev/null 2>&1 || echo "Note: ffmpeg not found. Only needed for the tool/ scripts (https://ffmpeg.org)."

echo "Done. Run the app with: bash scripts/dev.sh"
