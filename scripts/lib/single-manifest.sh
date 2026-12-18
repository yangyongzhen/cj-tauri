#!/usr/bin/env bash
# 单文件打包器共用的小函数（由 scripts/pack-win-single.sh 与 scripts/winbuild.sh source，不单独执行）。
#
# 为什么单独放：两份打包器（Windows 原生 MSYS / Linux 交叉）在 --manifest 模式下必须产出同一种
# launcher 与内嵌资源；Cangjie 源码拼接放一处，避免两边各写一份、改一边漏一边。
# 清单只读 cli/src/manifest.cj 已校验过的受控子集（无嵌套表、引号值取引号内）。

# 取 cj-tauri.toml 某个段下的标量值；缺失返回空串（调用方给默认）。
manifest_value() {  # $1=工程根目录 $2=段名 $3=键名
    awk -v want_sec="$2" -v want_key="$3" '
        function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
        /^[[:space:]]*#/ { next }
        /^[[:space:]]*\[/ {
            s = $0
            sub(/^[[:space:]]*\[+/, "", s)
            sub(/\]+[[:space:]]*(#.*)?$/, "", s)
            sec = trim(s)
            next
        }
        {
            line = $0
            sub(/^[[:space:]]+/, "", line)
            if (line == "") next
            eq = index(line, "=")
            if (eq == 0) next
            key = trim(substr(line, 1, eq - 1))
            if (sec != want_sec || key != want_key) next
            val = substr(line, eq + 1)
            sub(/^[[:space:]]+/, "", val)
            if (substr(val, 1, 1) == "\"") {
                val = substr(val, 2)
                q = index(val, "\"")
                if (q > 0) val = substr(val, 1, q - 1)
            } else {
                sub(/[[:space:]]*#.*$/, "", val)
                val = trim(val)
            }
            print val
            exit
        }
    ' "$1/cj-tauri.toml"
}

# 相对清单字段转工程根绝对路径（POSIX 绝对路径 / Windows 盘符路径原样保留）。
manifest_abs() {  # $1=工程根目录 $2=清单里的相对路径
    case "$2" in
        /*|[A-Za-z]:[\\/]*) printf '%s' "$2" ;;
        *) printf '%s/%s' "$1" "$2" ;;
    esac
}

# Cangjie 字符串字面量转义（只处理反斜杠与双引号；清单值不含换行）。
_cj_escape() {
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

# 链接输入里若有 GCC-LTO 静态库（issue #17）：先让 gcc 完成 LTO 编译，产出纯机器码
# relocatable `.o` 再交给 ld.lld（ld.lld 读不了 GIMPLE IR，直链会「链接成功、运行挂死」）。
# 用法：lto_rewrite_link_options <项目根> <输出目录> <gcc> "<链接选项>"；stdout 输出替换后的选项，
# 转换发生时创建 <输出目录>/converted（打包器据此决定是否跑 PE .pdata 后处理）。
# 注意：只认已存在的 `.a` 项（绝对或相对项目根）；常规非 LTO 归档原样保留。
lto_rewrite_link_options() {
    local project="$1" outdir="$2" gcc="$3" raw="$4"
    local out="" tok abs base obj nmcmd
    mkdir -p "$outdir"
    local -a toks=()
    read -r -a toks <<< "$raw"
    for tok in "${toks[@]}"; do
        if [[ "$tok" == *.a ]]; then
            case "$tok" in
                /*|[A-Za-z]:[\\/]*) abs="$tok" ;;
                *) if [ -f "$project/$tok" ]; then abs="$project/$tok"; elif [ -f "$tok" ]; then abs="$tok"; else abs="$project/$tok"; fi ;;
            esac
            if [ -f "$abs" ] && grep -aq '__gnu_lto_slim' "$abs" 2>/dev/null; then
                base="$(basename "$abs" .a)"
                obj="$outdir/$base.o"
                if [ ! -f "$obj" ]; then
                    echo "[lto] GCC-LTO 归档转纯机器码：$abs -> $obj" >&2
                    if ! "$gcc" -O2 -r -nostdlib -o "$obj" -Wl,--whole-archive "$abs" -Wl,--no-whole-archive; then
                        echo "[lto] gcc -r 转换失败：$abs" >&2
                        return 1
                    fi
                    nmcmd="${gcc%gcc}nm"
                    if command -v "$nmcmd" >/dev/null 2>&1 && "$nmcmd" "$obj" 2>/dev/null | grep -q '__gnu_lto_slim'; then
                        echo "[lto] 转换后仍含 LTO 中间码：$obj" >&2
                        return 1
                    fi
                fi
                : > "$outdir/converted"
                if command -v cygpath >/dev/null 2>&1; then
                    obj="$(cygpath -m "$obj")"
                else
                    obj="$(printf '%s' "$obj" | sed -e 's|^/\([A-Za-z]\)/|\U\1:/|')"
                fi
                out="$out${out:+ }$obj"
                continue
            fi
        fi
        out="$out${out:+ }$tok"
    done
    printf '%s' "$out"
}

# 编译/定位 PE .pdata 后处理工具（host 可执行文件）；失败返回非 0。
build_pe_pdata_fixer() {  # $1=框架根 $2=work 目录 $3=host cc（可选，默认 gcc/cc）
    local root="$1" work="$2" cc="${3:-}"
    local src="$root/scripts/lib/fix_pe_pdata.c" bin="$work/fix-pe-pdata"
    local s
    s="$(uname -s 2>/dev/null || echo unknown)"
    case "$s" in MINGW*|MSYS*|CYGWIN*) bin="$bin.exe" ;; esac
    if [ -z "$cc" ]; then
        if command -v gcc >/dev/null 2>&1; then cc=gcc
        elif command -v cc >/dev/null 2>&1; then cc=cc
        else echo "[lto] 找不到 host C 编译器（gcc/cc），无法编译 PE .pdata 后处理器" >&2; return 1
        fi
    fi
    "$cc" -O2 -Wall -o "$bin" "$src" || return 1
    printf '%s' "$bin"
}

# 生成新形态工程 `--manifest` 模式的全部源码：src/packed_assets.cj + src/main.cj。
# 参数：$1=src 目录 $2=launcher 包名 $3=业务包名 $4=窗口标题 $5=宽 $6=高 $7=UI base64 $8=CAPS base64
#       $9=是否包含桥内嵌资源预载（winbuild 嵌入 OpenSSL DLL 时为 1；pack-win-single 为 0）
emit_single_manifest_sources() {
    local srcdir="$1" build_pkg="$2" biz_pkg="$3" title="$4" win_w="$5" win_h="$6"
    local ui_b64="$7" caps_b64="$8" with_preload="${9:-0}"
    local title_esc
    title_esc="$(_cj_escape "$title")"
    mkdir -p "$srcdir"

    {
        printf 'package %s\n\n' "$build_pkg"
        printf '/* 由单文件打包器（--manifest 模式）生成：内嵌资源（标准 base64，无换行）。**不要手工编辑**。\n'
        printf '   页面与能力清单随二进制走，运行期不依赖磁盘上的 assets/ 与 capabilities/。 */\n'
        printf 'public let PACKED_UI_B64: String = "%s"\n' "$ui_b64"
        printf 'public let PACKED_CAPS_B64: String = "%s"\n' "$caps_b64"
    } > "$srcdir/packed_assets.cj"

    {
        printf 'package %s\n\n' "$build_pkg"
        printf '/* 由单文件打包器（--manifest 模式）生成：新形态单文件 launcher。**不要手工编辑**。\n'
        printf '   页面与能力清单全部内嵌，业务逻辑复用 %s.build()（清单 package = %s）。 */\n' "$biz_pkg" "$biz_pkg"
        printf 'import cjTauri.*\n'
        printf 'import cjTauri.platform.*\n'
        printf 'import %s.*\n' "$biz_pkg"
        printf 'import std.collection.*\n'
        printf 'import std.env.*\n'
        printf 'import std.fs.*\n\n'
        printf '/** 取 base64 字符的值；`=` 与空白返回 -1，由 decodeBase64 跳过 */\n'
        printf 'func base64Value(b: UInt8): Int64 {\n'
        printf '    if (b >= 65u8 && b <= 90u8) {\n'
        printf '        return Int64(b - 65u8)\n'
        printf '    }\n'
        printf '    if (b >= 97u8 && b <= 122u8) {\n'
        printf '        return Int64(b - 97u8) + 26\n'
        printf '    }\n'
        printf '    if (b >= 48u8 && b <= 57u8) {\n'
        printf '        return Int64(b - 48u8) + 52\n'
        printf '    }\n'
        printf '    if (b == 43u8) {\n'
        printf '        return 62\n'
        printf '    }\n'
        printf '    if (b == 47u8) {\n'
        printf '        return 63\n'
        printf '    }\n'
        printf '    return -1\n'
        printf '}\n\n'
        printf '/** 标准 base64 解码为 UTF-8 文本（内嵌页面与能力清单都由本仓打包器生成） */\n'
        printf 'func decodeBase64(s: String): String {\n'
        printf '    let out = ArrayList<Byte>()\n'
        printf '    var acc: Int64 = 0\n'
        printf '    var bits: Int64 = 0\n'
        printf '    for (b in s) {\n'
        printf '        let v = base64Value(b)\n'
        printf '        if (v < 0) {\n'
        printf '            continue\n'
        printf '        }\n'
        printf '        acc = (acc << 6) | v\n'
        printf '        bits += 6\n'
        printf '        if (bits >= 8) {\n'
        printf '            bits -= 8\n'
        printf '            out.add(UInt8((acc >> bits) & 255))\n'
        printf '        }\n'
        printf '    }\n'
        printf '    return String.fromUtf8(out.toArray())\n'
        printf '}\n\n'
        printf '/** 按单字节分隔符切分文本（打包器用逗号拼接多份 base64 清单） */\n'
        printf 'func splitBy(s: String, sep: UInt8): ArrayList<String> {\n'
        printf '    let out = ArrayList<String>()\n'
        printf '    var buf = ArrayList<Byte>()\n'
        printf '    for (b in s) {\n'
        printf '        if (b == sep) {\n'
        printf '            out.add(String.fromUtf8(buf.toArray()))\n'
        printf '            buf = ArrayList<Byte>()\n'
        printf '            continue\n'
        printf '        }\n'
        printf '        buf.add(b)\n'
        printf '    }\n'
        printf '    out.add(String.fromUtf8(buf.toArray()))\n'
        printf '    return out\n'
        printf '}\n\n'
        printf 'main(): Int64 {\n'
        printf '    let html = decodeBase64(PACKED_UI_B64)\n'
        if [ "$with_preload" = "1" ]; then
            printf '    /* 桥内嵌的 OpenSSL DLL 先释放到 %%TEMP%% 再按全路径预载（crypto 先于 ssl） */\n'
            printf '    let relDir = getVariable("TEMP") ?? "."\n'
            printf '    extractEmbeddedAssets(relDir)\n'
            printf '    preloadEmbeddedLibrary(relDir + "\\\\libcrypto-3-x64.dll")\n'
            printf '    preloadEmbeddedLibrary(relDir + "\\\\libssl-3-x64.dll")\n'
        fi
        printf '    var spec: AppSpec = build().window(WindowConfig("%s", %s, %s))\n' "$title_esc" "$win_w" "$win_h"
        printf '    /* WebView2 NavigateToString 对超大页面有上限：超 1.5MB 落盘走 file:// 导航 */\n'
        printf '    if (html.size > 1500000) {\n'
        printf '        let temp = getVariable("TEMP") ?? "."\n'
        printf '        let pagePath = temp + "\\\\cj-tauri-page-%s.html"\n' "$build_pkg"
        printf '        File.writeTo(pagePath, html.toArray())\n'
        printf '        let url = "file:///" + pagePath.replace("\\\\", "/")\n'
        printf '        eprintln("[app] 页面 ${html.size} 字节超内联上限，落盘走 file:// 导航：${url}")\n'
        printf '        spec = spec.page(PageSource.Url(url))\n'
        printf '    } else {\n'
        printf '        spec = spec.page(PageSource.Inline(html))\n'
        printf '    }\n'
        printf '    for (part in splitBy(PACKED_CAPS_B64, 44u8)) {\n'
        printf '        if (part.size > 0) {\n'
        printf '            spec = spec.capabilityJson(decodeBase64(part))\n'
        printf '        }\n'
        printf '    }\n'
        printf '    launch(spec)\n'
        printf '    return 0\n'
        printf '}\n'
    } > "$srcdir/main.cj"
}
