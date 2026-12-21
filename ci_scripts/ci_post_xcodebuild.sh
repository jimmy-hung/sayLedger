#!/bin/bash
#
# Xcode Cloud 會在每個 action 的 xcodebuild 結束後執行此腳本（xcodebuild 失敗也會執行）。
# 通知邏輯放在 discord_notify.sh，之後要加其他 post 步驟寫在這裡即可。

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

"$SCRIPT_DIR/discord_notify.sh" || true

exit 0
