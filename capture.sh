#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL to capture.}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence output directory.}"
: "${RUNTIME_DIR:?RUNTIME_DIR must point to the installed preview runtime.}"

case "$CAPTURE_DIR" in
  "$PROJECT_DIR"|"$PROJECT_DIR"/*)
    echo "Capture evidence must be outside the source project: $CAPTURE_DIR" >&2
    exit 1
    ;;
esac

run_timed() {
  /usr/bin/time -p "$@"
}

if ! run_timed node -e 'const u=new URL(process.argv[1]); if(!["http:","https:"].includes(u.protocol)) process.exit(1)' "$CAPTURE_URL"; then
  echo "CAPTURE_URL must be an absolute HTTP(S) URL." >&2
  exit 1
fi

run_timed mkdir -p "$CAPTURE_DIR"
export CAPTURE_STRICT=1
run_timed node "$RUNTIME_DIR/scripts/default-capture.mjs"
run_timed test -s "$CAPTURE_DIR/final-desktop.png"
run_timed test -s "$CAPTURE_DIR/final-mobile.png"
echo "Desktop and mobile screenshots saved in $CAPTURE_DIR"
