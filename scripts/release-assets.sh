#!/usr/bin/env bash
# release-assets.sh — 从 npm-pack 产物收集 Release 附件、预编译 CLI 与校验和
#
# 用法：bash scripts/release-assets.sh <src-root> <version> <assets-dir> <notes-file>
#   <src-root>   已跑过 `bash scripts/npm-pack.sh` 的仓库/worktree 根
#   <version>    不带 v 的版本（如 2.4.9）
#   <assets-dir> 产物目录（脚本会重建；上传 GitHub Release / AtomGit 的只有这里）
#   <notes-file> Release 正文（从 CHANGELOG.md 的同版本段抽取；不放进资产目录）
#
# 产物：
#   cj-tauri-<ver>.tgz               npm 发布包（内含 prebuilt/linux-x64 + win32-x64）
#   cj-tauri-<ver>-linux-x64         tgz 里的 Linux 预编译 CLI（缺失时跳过）
#   cj-tauri-<ver>-win32-x64.exe     tgz 里的 Windows 预编译 CLI（缺失时跳过）
#   SHA256SUMS.txt                   上述文件的 sha256sum
#
# 为什么从 tgz 里提取而不是读 cli/target：Release 资产必须与 npm 实际发布包逐字节同源，
# 避免「本地/CI 构建目录残留」混进附件（2.4.8 前发布页没有自定义附件，这里是补齐入口）。
set -euo pipefail

if [ "$#" -ne 4 ]; then
    echo "用法: bash scripts/release-assets.sh <src-root> <version> <assets-dir> <notes-file>" >&2
    exit 1
fi

SRC="$1"
VER="$2"
OUT="$3"
NOTES="$4"
TGZ="$SRC/dist-npm/cj-tauri-${VER}.tgz"

[ -f "$TGZ" ] || { echo "[release-assets] 缺少 $TGZ（先在该源码树跑 bash scripts/npm-pack.sh）" >&2; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT"
cp "$TGZ" "$OUT/cj-tauri-${VER}.tgz"

# 不直接 `tar -tzf | grep -q`：pipefail 下 grep 命中后提前关闭管道，tar 收到 SIGPIPE(141)
# 会让整个 if 判成假（2.4.9 本地验证实测：明明有 prebuilt 却被「跳过」）。先落清单再查。
tar -tzf "$TGZ" > "$OUT/.tar-list"

extract_prebuilt() {  # $1=平台目录 $2=包内文件名 $3=附件名
    local plat="$1"
    local bin="$2"
    local name="$3"
    local member="package/prebuilt/${plat}/${bin}"
    if grep -Fxq "$member" "$OUT/.tar-list"; then
        tar -xOzf "$TGZ" "$member" > "$OUT/$name"
        chmod +x "$OUT/$name"
        echo "[release-assets] 提取 $member -> $name ($(du -h "$OUT/$name" | cut -f1))"
    else
        echo "[release-assets] 跳过 $member（tgz 未含预编译 CLI：构建时 SDK/stdx secret 未配置？）"
    fi
}

extract_prebuilt linux-x64 cj-tauri "cj-tauri-${VER}-linux-x64"
extract_prebuilt win32-x64 cj-tauri.exe "cj-tauri-${VER}-win32-x64.exe"
rm -f "$OUT/.tar-list"

# 校验和只覆盖资产目录内容（按文件名排序，便于人工复核）
( cd "$OUT" && sha256sum ./* > SHA256SUMS.txt )
echo "[release-assets] 附件清单："
( cd "$OUT" && ls -lh )
cat "$OUT/SHA256SUMS.txt"

# Release notes：按版本段精确抽取；找不到时至少给标题，避免 gh release 缺 notes
awk -v ver="$VER" '
    index($0, "## [" ver "]") == 1 { p = 1 }
    p && index($0, "## [") == 1 && index($0, "## [" ver "]") != 1 { exit }
    p { print }
' "$SRC/CHANGELOG.md" > "$NOTES"
if [ ! -s "$NOTES" ]; then
    printf '## cj-tauri %s\n\n详见仓库 CHANGELOG.md。\n' "$VER" > "$NOTES"
fi
echo "[release-assets] notes: $(wc -l < "$NOTES") 行 -> $NOTES"
