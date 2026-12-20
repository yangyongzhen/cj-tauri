#!/usr/bin/env bash
# 小学英语打字练习 —— 鸿蒙发布 App Pack（.app）构建入口
#
# 用法：bash tools/build-ohos-app.sh
#
# 本应用只面向鸿蒙 PC（2in1）：构建前临时把 module.json5 的 deviceTypes 收窄为 ["2in1"]，
# 并确保不带 requestPermissions，构建后无论成败都还原——module.json5 是 sync 派生文件，不能手改。
#
# 签名：本脚本不负责配签名；targets/ohos/build-profile.json5 里没有 signingConfigs 时
# 产物是未签名包，只能用来验证打包链路，不能上架。
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OHOS="$ROOT_DIR/targets/ohos"
for arg in "$@"; do
    case "$arg" in
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) echo "[app] 未知参数：$arg（仅支持 --help）" >&2; exit 2 ;;
    esac
done

pick_deveco_path() {
    local cand="$1" fb="$2"
    if [ -n "$cand" ] && [ -d "$(cygpath -u "$cand")" ]; then
        printf '%s' "$cand"
        return 0
    fi
    [ -n "$cand" ] && echo "[app] 忽略无效路径：$cand，改用 $fb" >&2
    printf '%s' "$fb"
}

find_deveco() {
    if [ -n "${DEVECO_WIN:-}" ]; then
        printf '%s' "$DEVECO_WIN"
        return 0
    fi
    local cand
    for cand in \
        "D:\\oh\\DevEcoStudio" \
        "C:\\Program Files\\Huawei\\DevEco Studio" \
        "D:\\Program Files\\Huawei\\DevEco Studio" \
        "C:\\Program Files (x86)\\Huawei\\DevEco Studio"; do
        if [ -d "$(cygpath -u "$cand")/tools/hvigor" ]; then
            printf '%s' "$cand"
            return 0
        fi
    done
    return 1
}

if ! DEVECO_WIN="$(find_deveco)"; then
    echo "[app] 找不到 DevEco Studio。请 export DEVECO_WIN=<安装根，Windows 形式>" >&2
    exit 1
fi
export DEVECO_WIN
export DEVECO_SDK_HOME="$(pick_deveco_path "${DEVECO_SDK_HOME:-}" "$DEVECO_WIN\\sdk")"
export NODE_HOME="$(pick_deveco_path "${NODE_HOME:-}" "$DEVECO_WIN\\tools\\node")"

if [ -z "${CANGJIE_STDX_OHOS:-}" ]; then
    for cand in \
        "/d/cangjie-stdx-ohos/linux_ohos_aarch64_cjnative/dynamic/stdx" \
        "D:\\cangjie-stdx-ohos\\linux_ohos_aarch64_cjnative\\dynamic\\stdx"; do
        if [ -d "$(cygpath -u "$cand")" ]; then
            CANGJIE_STDX_OHOS="$cand"
            break
        fi
    done
fi
: "${CANGJIE_STDX_OHOS:?请先 export CANGJIE_STDX_OHOS=<鸿蒙版 stdx>/linux_ohos_aarch64_cjnative/dynamic/stdx}"

dev_posix="$(cygpath -u "$DEVECO_WIN")"
node_exe="$dev_posix/tools/node/node.exe"
hvigor_js="$dev_posix/tools/hvigor/bin/hvigorw.js"
if [ ! -f "$hvigor_js" ]; then
    echo "[app] $hvigor_js 不存在——DEVECO_WIN 指对了没？" >&2
    exit 1
fi

if [ -z "${DEVECO_HVIGOR_CANGJIE_PLUGIN:-}" ]; then
    appdata_posix="$(cygpath -u "${APPDATA:-$USERPROFILE\\AppData\\Roaming}")"
    cjb="$(ls -d "$appdata_posix"/Huawei/DevEcoStudio*/plugins/devecostudio-cangjie-plugin-*/lib/hvigor/cangjie-build-support 2>/dev/null | head -1)"
    if [ -n "$cjb" ]; then
        export DEVECO_HVIGOR_CANGJIE_PLUGIN="$(cygpath -w "$cjb")"
    else
        echo "[app] 找不到仓颉构建插件（DevEco 用户目录 plugins/devecostudio-cangjie-plugin-*/lib/hvigor/cangjie-build-support）" >&2
        exit 1
    fi
fi
export DEVECO_CANGJIE_PLUGIN_ENABLED=true
export NODE_PATH="$(cygpath -w "$OHOS/node_modules")"

CANGJIE_SDK="${CANGJIE_SDK:-$(ls -d "$HOME"/.cangjie-sdk/*/cangjie 2>/dev/null | sort -V | tail -1)}"
cjsdk_rt="$CANGJIE_SDK/build-tools/runtime/lib/windows_x86_64_cjnative"
cjsdk_bin="$CANGJIE_SDK/build-tools/bin"
cjsdk_tools_bin="$CANGJIE_SDK/build-tools/tools/bin"
if [ -d "$cjsdk_rt" ]; then
    export PATH="$cjsdk_rt:$PATH"
else
    echo "[app] 找不到仓颉运行库目录（$cjsdk_rt）" >&2
    exit 1
fi
if [ -d "$cjsdk_bin" ]; then
    export PATH="$cjsdk_bin:$cjsdk_tools_bin:$PATH"
    export CANGJIE_HOME="$(cygpath -w "$CANGJIE_SDK/build-tools")"
fi

stdx_link="$OHOS/stdx"
if [ ! -e "$stdx_link" ]; then
    stdx_src="$(cygpath -u "$CANGJIE_STDX_OHOS")"
    if [ ! -d "$stdx_src" ]; then
        echo "[app] CANGJIE_STDX_OHOS 指向的目录不存在：$CANGJIE_STDX_OHOS" >&2
        exit 1
    fi
    cmd //c mklink //J "$(cygpath -w "$stdx_link")" "$(cygpath -w "$stdx_src")" >/dev/null
fi

# 页面与能力清单：唯一真相在工程根 assets/，构建前拷进 rawfile（只改 assets 不拷会装出旧页）
RAWFILE="$OHOS/entry/src/main/resources/rawfile"
mkdir -p "$RAWFILE/ui" "$RAWFILE/capabilities"
rm -rf "$RAWFILE/ui" "$RAWFILE/capabilities"
cp -r "$ROOT_DIR/assets/ui" "$RAWFILE/ui"
cp -r "$ROOT_DIR/assets/capabilities" "$RAWFILE/capabilities"

# 只面向鸿蒙 PC：构建前临时把 deviceTypes 收窄为 ["2in1"] 并移除权限声明，退出时还原
MOD="$OHOS/entry/src/main/module.json5"
MOD_BAK="$(mktemp)"
cp "$MOD" "$MOD_BAK"
restore_mod() { cp "$MOD_BAK" "$MOD"; rm -f "$MOD_BAK"; }
trap restore_mod EXIT

node -e '
const fs = require("fs");
const p = process.argv[1];
let s = fs.readFileSync(p, "utf8");
s = s.replace(/"requestPermissions"\s*:\s*\[[\s\S]*?\],\s*/, "");
s = s.replace(/"deviceTypes"\s*:\s*\[[\s\S]*?\]/, "\"deviceTypes\": [\n      \"2in1\"\n    ]");
if (s.indexOf("ohos.permission.INTERNET") !== -1) {
  console.error("[app] 未能从 module.json5 移除 INTERNET 权限");
  process.exit(1);
}
const dt = s.match(/"deviceTypes"\s*:\s*\[[\s\S]*?\]/);
if (!dt || dt[0].indexOf("\"2in1\"") === -1 || dt[0].indexOf("\"tablet\"") !== -1 || dt[0].indexOf("\"phone\"") !== -1) {
  console.error("[app] deviceTypes 未收窄为仅 2in1");
  process.exit(1);
}
fs.writeFileSync(p, s);
' "$MOD"
echo "[app] 已临时收窄 deviceTypes 为仅 2in1 并移除权限声明（构建后还原）"

mkdir -p "$OHOS/.buildlog"
# assembleApp 是工程级任务：不能带 --mode module（带上会报 Task 'assembleApp' was not found）
( cd "$OHOS" && "$node_exe" "$hvigor_js" --no-daemon -p product=default assembleApp ) 2>&1 | tee "$OHOS/.buildlog/last-app-build.log"

APP="$(ls -t "$OHOS"/entry/build/default/outputs/default/*.app "$OHOS"/build/default/outputs/default/*.app "$OHOS"/build/outputs/default/*.app 2>/dev/null | head -1 || true)"
if [ -z "$APP" ]; then
    echo "[app] 构建结束但没有 .app 产物，请查 $OHOS/.buildlog/last-app-build.log" >&2
    exit 1
fi
echo "[app] APP = $APP ($(wc -c < "$APP") 字节)"
case "$APP" in
    *unsigned*)
        echo "[app] 注意：这是未签名包，不能上架。需先配置发布签名再重编。" >&2
        ;;
esac
