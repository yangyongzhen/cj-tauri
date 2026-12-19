#!/usr/bin/env bash
# check-docs.sh — 公开文档的版本/前置/计数一致性门禁（不需要 SDK）
#
# 为什么单独一条：npm 包页正文来自 npm/README.md，曾长期停在 2.1.3；根 README / 中文 README /
# 使用文档 / 官网也出现过 SDK 1.2.0 + stdx 1.2.0.1、349 项测试、19 项 CLI 测试等过期口径。
# 这些都不需要跑仓颉编译器才能查，但必须能「红」——否则发完版才发现 npm 页在讲上一年的功能。
#
# 权威来源：
#   - 版本：CHANGELOG.md 顶部第一个 `## [x.y.z]` 段（与 check-version.sh 同源）
#   - 框架测试数：src/ 下 `@Test` 数量；CLI 测试数：cli/src/ 下 `@Test` 数量
#   - 官方插件数：src/plugins/ 下子包目录数量
#   - 前置版本：SDK 1.2.1 及以上、stdx 1.2.1.1（1.2.0 打包的 exe 到其他系统会崩溃）
#
# 用法：bash scripts/check-docs.sh   # 退出码 0=一致，1=有 FAIL
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1

fails=0
ok() { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fails=$((fails + 1)); }
need() {  # $1=file $2=literal
    if grep -Fq -- "$2" "$1"; then
        ok "$1 含「$2」"
    else
        bad "$1 缺少「$2」"
    fi
}
forbid() {  # $1=file $2=literal（禁止作为当前口径残留；历史说明另写）
    if grep -Fq -- "$2" "$1"; then
        bad "$1 残留过时口径「$2」"
    else
        ok "$1 无过时口径「$2」"
    fi
}

# ------------------------------------------------ 权威值计算
VER="$(grep -m1 -oE '^## \[[0-9]+\.[0-9]+\.[0-9]+\]' CHANGELOG.md | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
[ -n "$VER" ] || { echo "[docs] 无法从 CHANGELOG 顶部解析已发版版本" >&2; exit 1; }

FW_TESTS="$(grep -Rh '^@Test' src --include='*.cj' | wc -l | tr -d ' ')"
CLI_TESTS="$(grep -Rh '^@Test' cli/src --include='*.cj' | wc -l | tr -d ' ')"
PLUGINS="$(find src/plugins -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
[ "$FW_TESTS" -gt 0 ] || { bad "src/ 下数不到 @Test（测试写法变了就同步改本脚本）"; }
[ "$CLI_TESTS" -gt 0 ] || { bad "cli/src/ 下数不到 @Test（测试写法变了就同步改本脚本）"; }
[ "$PLUGINS" -gt 0 ] || { bad "src/plugins/ 下数不到插件子包"; }

# ------------------------------------------------ 1. 版本（npm 包页正文 + 官网 README 记录）
echo "== 文档版本（权威 $VER）=="
need npm/README.md "Current package version: **${VER}**"
need website/README.md "当前发布版本：**${VER}**"

# ------------------------------------------------ 2. SDK/stdx 前置口径
echo "== SDK 1.2.1+ / stdx 1.2.1.1 前置口径 =="
need README.md "SDK-1.2.1%2B"
need README.md "Cangjie SDK **1.2.1 or later**"
need README.md "stdx **1.2.1.1**"
need README.zh-CN.md "SDK%201.2.1%2B"
need README.zh-CN.md "**1.2.1 及以上**"
need README.zh-CN.md "stdx **1.2.1.1**"
need npm/README.md "1.2.1 or later is required"
need npm/README.md "stdx 1.2.1.1"
need docs/使用文档.md "仓颉 SDK **1.2.1 及以上**"
need docs/使用文档.md "stdx **1.2.1.1**"
need website/index.html "仓颉 SDK    1.2.1"
need website/index.html "仓颉 SDK     1.2.1"
forbid docs/使用文档.md "仓颉 SDK **1.2.0**"
forbid docs/使用文档.md "stdx **1.2.0.1**"
forbid README.zh-CN.md "SDK%201.2.0"
forbid website/index.html "仓颉 SDK    1.2.0"
forbid website/index.html "仓颉 SDK     1.2.0"

# ------------------------------------------------ 3. 测试计数（实际 @Test 数）
echo "== 测试计数（框架 $FW_TESTS / CLI $CLI_TESTS）=="
need README.md "**${FW_TESTS} tests, all green**"
need README.md "${FW_TESTS} unit tests"
need README.md "${CLI_TESTS} CLI tests"
need README.zh-CN.md "**${FW_TESTS} 条全绿**"
need README.zh-CN.md "${FW_TESTS} 个单元测试"
need README.zh-CN.md "${CLI_TESTS} 个 CLI 测试"
need npm/README.md "${FW_TESTS} framework unit tests, ${CLI_TESTS} CLI tests"

# ------------------------------------------------ 4. 插件/示例数量与入口文档
echo "== 插件数（$PLUGINS）与入口文档 =="
need README.md "${PLUGINS} official plugins"
need README.zh-CN.md "${PLUGINS} 个官方插件"
need npm/README.md "${PLUGINS} official plugins"
need docs/使用文档.md "doctor --fix"
need npm/README.md "doctor --fix"
need AGENTS.md "scripts/check-docs.sh"
need AGENTS.md "ATOMGIT_TOKEN"
need AGENTS.md "docs/ohos-device-regression.md"

echo ""
if [ "$fails" -eq 0 ]; then
    echo "[docs] 公开文档版本/前置/计数口径全部一致（版本 $VER，框架 $FW_TESTS，CLI $CLI_TESTS，插件 $PLUGINS）"
    exit 0
fi
echo "[docs] 文档一致性失败 $fails 项（按上面 FAIL 修正；不要把过期文案带进发布包）" >&2
exit 1
