#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="$ROOT/dist/UsageBar.app"
DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/UsageBar.app"

# Always rebuild from current source so installs never ship a stale binary.
"$ROOT/Scripts/build-app.sh"

PROCESS_PATH="$DEST/Contents/MacOS/UsageBar"
matching_pids() {
  local pid executable
  while IFS= read -r pid; do
    executable="$(ps -p "$pid" -o comm= 2>/dev/null || true)"
    if [[ "$executable" == "$PROCESS_PATH" ]]; then
      printf '%s\n' "$pid"
    fi
  done < <(pgrep -x UsageBar || true)
}

pids="$(matching_pids)"
if [[ -n "$pids" ]]; then
  while IFS= read -r pid; do
    kill "$pid"
  done <<< "$pids"
  for ((attempt = 0; attempt < 50; attempt++)); do
    if [[ -z "$(matching_pids)" ]]; then
      break
    fi
    sleep 0.1
  done
  if [[ -n "$(matching_pids)" ]]; then
    printf 'Installed UsageBar did not terminate before reinstall\n' >&2
    exit 1
  fi
fi
mkdir -p "$DEST_DIR"
rm -rf "$DEST"
cp -R "$SOURCE" "$DEST"
open "$DEST"
printf 'Installed and launched %s\n' "$DEST"
