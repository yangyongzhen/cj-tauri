#!/usr/bin/env bash
# atomgit-release.sh — 把已生成的 Release 资产镜像到 AtomGit Releases（可选步骤）
#
# 用法：
#   ATOMGIT_TOKEN=<有 release 写权限的用户令牌> \
#     bash scripts/atomgit-release.sh <tag> <version> <assets-dir> <notes-file>
#
# 环境变量：
#   ATOMGIT_TOKEN     必需（为空时打印跳过并 exit 0，方便本地/未配置 secret 的 CI 复用）
#   ATOMGIT_REPOSITORY 默认 qq8864/cj-tauri（不要改 GitHub 仓库 owner；AtomGit 仓主是 qq8864）
#   ATOMGIT_API_BASE   默认 https://atomgit.com/api/v5
#
# 接口依据 AtomGit OpenAPI v5：
#   1. GET  /repos/{owner}/{repo}/releases?per_page=100&access_token=...  查是否已有该 tag
#   2. POST /repos/{owner}/{repo}/releases?access_token=...              没有则创建
#   3. GET  /repos/{owner}/{repo}/releases/{tag}/upload_url?file_name=...&access_token=...
#      返回 { url, headers }，再 PUT 文件内容到 url（带返回的 headers；签名地址不要打印）
#
# 为什么需要显式 token：AtomGit Release 附件上传要求用户令牌且有 release 写权限；
# GitHub Actions 默认的 GITHUB_TOKEN 管不到 AtomGit。对应仓库 secret 名：ATOMGIT_TOKEN。
# 当前仓库未配置该 secret（或令牌只有读权限）时工作流会跳过并在日志给出 notice，
# 不会把「没上传」伪装成成功；上传失败（非 2xx）则退出非 0，让问题可见。
#
# 依赖：curl、jq（ubuntu-latest / 本地均已装）。
set -euo pipefail

if [ "$#" -ne 4 ]; then
    echo "用法: bash scripts/atomgit-release.sh <tag> <version> <assets-dir> <notes-file>" >&2
    exit 1
fi

TAG="$1"
VER="$2"
ASSETS="$3"
NOTES="$4"

if [ -z "${ATOMGIT_TOKEN:-}" ]; then
    echo "[atomgit-release] ATOMGIT_TOKEN 未设置，跳过 AtomGit Release 镜像（不视为失败）"
    exit 0
fi

command -v curl >/dev/null 2>&1 || { echo "[atomgit-release] 缺少 curl" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "[atomgit-release] 缺少 jq（解析 AtomGit API JSON）" >&2; exit 1; }
[ -d "$ASSETS" ] || { echo "[atomgit-release] 资产目录不存在: $ASSETS" >&2; exit 1; }
[ -f "$NOTES" ] || { echo "[atomgit-release] notes 文件不存在: $NOTES" >&2; exit 1; }

REPO="${ATOMGIT_REPOSITORY:-qq8864/cj-tauri}"
API="${ATOMGIT_API_BASE:-https://atomgit.com/api/v5}"
OWNER="${REPO%%/*}"
NAME="${REPO#*/}"
[ -n "$OWNER" ] && [ -n "$NAME" ] && [ "$OWNER" != "$REPO" ] || { echo "[atomgit-release] ATOMGIT_REPOSITORY 应为 owner/repo: $REPO" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 用文件/环境变量承载 token，避免在日志里出现；curl 的 --get --data-urlencode 把参数放 query。
api_get() {  # $1=path（不含 query），其余为 --data-urlencode 参数
    local path="$1"; shift
    curl -sS --get "$API$path" \
        --data-urlencode "access_token=$ATOMGIT_TOKEN" \
        "$@"
}

echo "[atomgit-release] 检查 $REPO 是否已有 Release $TAG ..."
GET_HTTP="$(api_get "/repos/$OWNER/$NAME/releases" --data-urlencode "per_page=100" -o "$TMP/releases.json" -w '%{http_code}')"
if [ "$GET_HTTP" -lt 200 ] || [ "$GET_HTTP" -ge 300 ]; then
    echo "[atomgit-release] 查询 Release 列表失败: HTTP $GET_HTTP" >&2
    head -c 800 "$TMP/releases.json" >&2 || true
    echo >&2
    exit 1
fi
EXISTS="$(jq -r --arg tag "$TAG" '[.[]? | select(.tag_name == $tag)] | length' "$TMP/releases.json")"
if [ "$EXISTS" = "0" ]; then
    echo "[atomgit-release] 创建 Release $TAG ..."
    jq -n --arg tag "$TAG" --arg name "cj-tauri $VER" --arg target "main" --rawfile body "$NOTES" \
        '{tag_name: $tag, name: $name, target_commitish: $target, body: $body, draft: false, prerelease: false, release_status: "latest"}' \
        > "$TMP/create.json"
    TOKEN_Q="$(jq -rn --arg t "$ATOMGIT_TOKEN" '$t|@uri')"
    CREATE_HTTP="$(curl -sS -X POST "$API/repos/$OWNER/$NAME/releases?access_token=$TOKEN_Q" \
        -H 'Content-Type: application/json' --data-binary @"$TMP/create.json" \
        -o "$TMP/create-resp.json" -w '%{http_code}')"
    if [ "$CREATE_HTTP" -lt 200 ] || [ "$CREATE_HTTP" -ge 300 ]; then
        echo "[atomgit-release] 创建 Release 失败: HTTP $CREATE_HTTP（需要带 release 写权限的 ATOMGIT_TOKEN）" >&2
        head -c 800 "$TMP/create-resp.json" >&2 || true
        echo >&2
        exit 1
    fi
    echo "[atomgit-release] Release $TAG 已创建"
else
    echo "[atomgit-release] Release $TAG 已存在，继续补传/覆盖附件"
fi

upload_one() {
    local f="$1"
    local fname
    fname="$(basename "$f")"
    echo "[atomgit-release] 上传 $fname ($(du -h "$f" | cut -f1)) ..."
    UPLOAD_HTTP="$(api_get "/repos/$OWNER/$NAME/releases/$TAG/upload_url" \
        --data-urlencode "file_name=$fname" \
        -o "$TMP/upload.json" -w '%{http_code}')"
    if [ "$UPLOAD_HTTP" -lt 200 ] || [ "$UPLOAD_HTTP" -ge 300 ]; then
        echo "[atomgit-release] 获取上传地址失败（$fname）: HTTP $UPLOAD_HTTP" >&2
        head -c 800 "$TMP/upload.json" >&2 || true
        echo >&2
        exit 1
    fi
    local url
    url="$(jq -r '.url // empty' "$TMP/upload.json")"
    if [ -z "$url" ]; then
        echo "[atomgit-release] 上传地址响应缺少 url（$fname）" >&2
        head -c 800 "$TMP/upload.json" >&2 || true
        echo >&2
        exit 1
    fi
    # 组装返回的 headers（key: value），不要把签名 url/token 打到日志
    local -a hdrs=()
    while IFS=$'\t' read -r k v; do
        [ -n "$k" ] && hdrs+=(-H "$k: $v")
    done < <(jq -r '.headers // {} | to_entries[] | [.key, (.value | tostring)] | @tsv' "$TMP/upload.json")
    local PUT_HTTP
    PUT_HTTP="$(curl -sS -X PUT "${hdrs[@]}" --upload-file "$f" "$url" -o "$TMP/put-resp.txt" -w '%{http_code}')"
    if [ "$PUT_HTTP" -lt 200 ] || [ "$PUT_HTTP" -ge 300 ]; then
        echo "[atomgit-release] 上传失败（$fname）: HTTP $PUT_HTTP" >&2
        head -c 800 "$TMP/put-resp.txt" >&2 || true
        echo >&2
        exit 1
    fi
    echo "[atomgit-release] 上传成功: $fname"
}

for f in "$ASSETS"/*; do
    [ -f "$f" ] || continue
    upload_one "$f"
done
echo "[atomgit-release] 完成：$TAG 附件已镜像到 AtomGit（$REPO）"
