#!/usr/bin/env bash
# ============================================================
# cj-tauri dicing-simulator example (examples/dicing-simulator) -- Linux PC.
#
# Usage:
#   ./run.sh            normal use: a window opens, jog the axes, watch interference
#   ./run.sh selfcheck  unattended self check: the page drives every axis once,
#                       reports each assertion back into stderr, then quits
#                       (exit code 2 if any FAIL)
#
# What this run does:
#   1) builds the app (cjpm build);
#   2) starts it from the project root -- the app reads capabilities/ and
#      ui/index.html by RELATIVE path (same convention as every example);
#   3) keeps the app's stderr in a log file (stderr is the record here:
#      Cangjie's stdout is buffered and would be lost on a hard kill).
#
# Evidence to look for in the log (the app's own log lines are Chinese; the
# ASCII tags below are what grep keys on):
#   [dicing] main start                     -- assembly reached main()
#   [dicing] three.js ...                   -- addInitScript channel armed
#   [dicing] machine:config -> ...          -- the machine model reached the page
#   [dicing] axis:move ...                  -- authoritative axis state changes
#   [cj-bridge] ... window ...              -- the host window came up
#   [frontend] PASS/FAIL ...                -- page-side self check lines
#
# Override CANGJIE_HOME / CANGJIE_STDX if your install paths differ.
# ============================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NATIVE="$REPO_ROOT/native"

# SDK / stdx discovery: honour overrides, else probe the usual locations.
if [ -z "${CANGJIE_HOME:-}" ]; then
  for c in "$HOME/.cangjie/cangjie" /opt/cangjie-1.2.1/cangjie /opt/cangjie/cangjie \
           "/mnt/d/Program Files (x86)/Cangjie" "/d/Program Files (x86)/Cangjie"; do
    if [ -x "$c/bin/cjc" ]; then CANGJIE_HOME="$c"; break; fi
  done
fi
if [ -z "${CANGJIE_HOME:-}" ]; then
  echo "[run] ERROR: CANGJIE_HOME not found (no cjc). Set it or install the Cangjie SDK." >&2
  exit 1
fi
export CANGJIE_HOME

if [ -z "${CANGJIE_STDX:-}" ]; then
  for s in "$HOME/.cangjie/stdx"/*/dynamic/stdx /opt/cangjie-stdx/*/dynamic/stdx; do
    if [ -d "$s" ]; then CANGJIE_STDX="$s"; break; fi
  done
fi
if [ -z "${CANGJIE_STDX:-}" ]; then
  echo "[run] ERROR: CANGJIE_STDX not found. Set it to the stdx dynamic/stdx directory." >&2
  exit 1
fi
export CANGJIE_STDX

# Cangjie runtime libs are NOT on PATH by default on Linux (AGENTS §4): the
# runtime/lib/<triple> dir must be in LD_LIBRARY_PATH or the app exits 127.
RT_DIR="$(find "$CANGJIE_HOME/runtime/lib" -maxdepth 1 -type d -name 'linux_*' | head -1)"
export LD_LIBRARY_PATH="$RT_DIR:$CANGJIE_HOME/third_party/llvm/lib:${LD_LIBRARY_PATH:-}"
export PATH="$CANGJIE_HOME/bin:$CANGJIE_HOME/tools/bin:$NATIVE:$PATH"

APP="$SCRIPT_DIR/target/release/bin/main"
LOG="${TMPDIR:-/tmp}/cj-tauri-dicing-simulator.log"
MODE="${1:-play}"

# Relative-path reads (capabilities/, ui/) mean the cwd must be the project root.
cd "$SCRIPT_DIR"

echo "[run] building: cjpm build ..."
cjpm build

if [ -f "$LOG" ]; then rm -f "$LOG"; fi

echo "[run] mode = $MODE"
if [ "$MODE" = "selfcheck" ]; then
  export CJ_DICING_SELFCHECK=1
  echo "[run] unattended: the page jogs every axis once, then quits"
else
  echo "[run] play: close the window to exit"
fi
echo "[run] app = $APP"
echo "[run] log = $LOG"

# xvfb-run merges child stderr into stdout (AGENTS §4) -- put the redirect INSIDE.
if [ -n "${DISPLAY:-}" ] && command -v xdpyinfo >/dev/null 2>&1 && xdpyinfo >/dev/null 2>&1; then
  "$APP" 2>"$LOG" &
else
  echo "[run] no usable DISPLAY; falling back to xvfb-run"
  xvfb-run -a bash -c "\"$APP\" 2>\"\$0\"" "$LOG" &
fi
APP_PID=$!

# Wait for the window (or the app to exit on its own in selfcheck mode).
wait "$APP_PID" || true
RC=$?

echo "[run] exited with code $RC"
echo "[run] --- framework / command log ---"
grep -C0 "\[dicing\]" "$LOG" || true
echo "[run] --- host log ---"
grep -C0 "\[cj-bridge\]" "$LOG" || true
echo "[run] --- page-side self check ---"
grep -C0 "\[frontend\]" "$LOG" || true
echo "[run] full stderr log: $LOG"

if [ "$MODE" = "selfcheck" ]; then
  if grep -q "FAIL " "$LOG"; then
    echo "[run] SELF CHECK HAS FAILURES -- see the FAIL lines above"
    exit 2
  fi
  echo "[run] self check: no FAIL lines"
fi
exit "$RC"
