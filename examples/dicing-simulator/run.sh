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

# DISPLAY 存在 ≠ 显示器可用：SSH X11 转发失效时变量还在（本机实测 localhost:12.0 连不上、
# 真正可用的是 ssh 监听的 :10），只看变量非空会让应用死在 `cannot open display` 而秒退。
# 所以真去连一下（xdpyinfo / xdotool / xset 谁在就用谁，都没有就当不可用）；连不上且不在
# Xvfb 内时，摘掉失效 DISPLAY 重起进 xvfb-run（口径同 scripts/e2e/lib.sh 的 e2e_ensure_display）。
_display_ok() {
  [ -n "${DISPLAY:-}" ] || return 1
  if command -v xdpyinfo >/dev/null 2>&1; then xdpyinfo >/dev/null 2>&1 && return 0; fi
  if command -v xdotool >/dev/null 2>&1; then xdotool getdisplaygeometry >/dev/null 2>&1 && return 0; fi
  if command -v xset >/dev/null 2>&1; then xset q >/dev/null 2>&1 && return 0; fi
  return 1
}

if [ -n "${CJ_DICING_IN_XVFB:-}" ]; then
  # 已在 Xvfb 内重跑过：直接起，不再套层
  "$APP" 2>"$LOG" &
elif _display_ok; then
  "$APP" 2>"$LOG" &
else
  if [ -n "${DISPLAY:-}" ]; then echo "[run] DISPLAY=$DISPLAY 连不上（探测失败），改用 Xvfb"; fi
  if ! command -v xvfb-run >/dev/null 2>&1; then
    echo "[run] ERROR: 无可用显示器且没有 xvfb-run，无法起窗。装 xvfb 或接上 X server。" >&2
    exit 1
  fi
  # xvfb-run 会把子进程 stderr 并进 stdout（AGENTS §4）——重定向放进里层；env -u DISPLAY 摘掉失效值。
  echo "[run] 改在 Xvfb 下重跑（1280x820x24）"
  export CJ_DICING_IN_XVFB=1
  exec env -u DISPLAY xvfb-run -a --server-args="-screen 0 1280x820x24" bash "$0" "$MODE"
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
