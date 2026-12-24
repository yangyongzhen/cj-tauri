#!/usr/bin/env bash
# 仓颉 SDK 环境配置（tauri_cj 开发环境）
# 用法: source cj-env.sh
export CANGJIE_HOME="${CANGJIE_HOME:-/opt/cangjie/cangjie}"
# stdx 1.2.0.1 与 SDK 1.2.0 配套；框架的 cjpm.toml 按 ${CANGJIE_STDX} 引用（指 dynamic/stdx，非包根）
export CANGJIE_STDX="${CANGJIE_STDX:-/opt/cangjie-stdx/linux_x86_64_cjnative/dynamic/stdx}"
export PATH="$CANGJIE_HOME/bin:$CANGJIE_HOME/tools/bin:$PATH"
export LD_LIBRARY_PATH="$CANGJIE_HOME/runtime/lib/linux_x86_64_cjnative:$CANGJIE_HOME/third_party/llvm/lib:${LD_LIBRARY_PATH:-}"
