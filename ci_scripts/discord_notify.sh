#!/bin/bash
#
# discord_notify.sh
# 由 ci_post_xcodebuild.sh 呼叫，把 Xcode Cloud 建置結果推送到 Discord。
#
# 設計原則：通知失敗「絕不」影響 build 結果，所以本腳本永遠 exit 0。
#
# ── Workflow Environment 可設定的變數 ──────────────────────────────
#   DISCORD_WEBHOOK_URL         (必填，請勾 Secret) Discord webhook 網址
#   DISCORD_NOTIFY_ACTIONS      要通知的 action，空白或逗號分隔，或 "all"
#                               可用值：build, build-for-testing,
#                                       test-without-building, analyze, archive
#                               預設：archive
#   DISCORD_NOTIFY_ON           all | failure | success，預設 all
#   DISCORD_MENTION_ON_FAILURE  失敗時附加的提及，例如 @here 或 <@&角色ID>
#   DISCORD_DRY_RUN             設為 1 時只印出 JSON，不送出（本機測試用）
# ────────────────────────────────────────────────────────────────

NOTIFY_ACTIONS="${DISCORD_NOTIFY_ACTIONS:-archive}"
NOTIFY_ON="${DISCORD_NOTIFY_ON:-all}"
ACTION="${CI_XCODEBUILD_ACTION:-unknown}"
EXIT_CODE="${CI_XCODEBUILD_EXIT_CODE:-1}"

log() { echo "[discord_notify] $*"; }

# ---------- 1. 判斷這次要不要通知 ----------

if [ -z "$DISCORD_WEBHOOK_URL" ] && [ "$DISCORD_DRY_RUN" != "1" ]; then
  log "未設定 DISCORD_WEBHOOK_URL，略過通知。"
  exit 0
fi

action_matched=0
if [ "$NOTIFY_ACTIONS" = "all" ]; then
  action_matched=1
else
  for a in $(echo "$NOTIFY_ACTIONS" | tr ',' ' '); do
    [ "$a" = "$ACTION" ] && action_matched=1
  done
fi
if [ "$action_matched" != "1" ]; then
  log "action=${ACTION} 不在通知清單（${NOTIFY_ACTIONS}），略過。"
  exit 0
fi

if [ "$EXIT_CODE" = "0" ]; then SUCCEEDED=1; else SUCCEEDED=0; fi

case "$NOTIFY_ON" in
  failure) [ "$SUCCEEDED" = "1" ] && { log "建置成功且設定只通知失敗，略過。"; exit 0; } ;;
  success) [ "$SUCCEEDED" = "0" ] && { log "建置失敗且設定只通知成功，略過。"; exit 0; } ;;
esac

# ---------- 2. 工具函式 ----------

# 轉成 JSON 字串內容：移除控制字元、跳脫 \ 與 "、換行轉 \n
# 只用 tr / sed / awk 的可攜語法，macOS (BSD) 與 Linux (GNU) 皆可用
json_escape() {
  printf '%s' "$1" \
    | tr '\t' ' ' \
    | tr -d '\000-\010\013-\037' \
    | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' \
    | awk 'BEGIN { ORS = "" } NR > 1 { print "\\n" } { print }'
}

# 產生一個 embed field；值為空時不輸出
FIELDS=""
add_field() {
  local name="$1" value="$2" inline="${3:-true}"
  [ -z "$value" ] && return
  local item="{\"name\":\"$(json_escape "$name")\",\"value\":\"$(json_escape "$value")\",\"inline\":$inline}"
  if [ -z "$FIELDS" ]; then FIELDS="$item"; else FIELDS="$FIELDS,$item"; fi
}

# ---------- 3. 整理要顯示的資訊 ----------

if [ "$SUCCEEDED" = "1" ]; then
  TITLE="✅ 建置成功｜${CI_PRODUCT:-App}"
  COLOR=3066993     # 綠
else
  TITLE="❌ 建置失敗｜${CI_PRODUCT:-App}"
  COLOR=15158332    # 紅
fi

# 來源：PR > Tag > Branch
if [ -n "$CI_PULL_REQUEST_NUMBER" ]; then
  SOURCE="PR #${CI_PULL_REQUEST_NUMBER}（${CI_PULL_REQUEST_SOURCE_BRANCH} → ${CI_PULL_REQUEST_TARGET_BRANCH}）"
elif [ -n "$CI_TAG" ]; then
  SOURCE="Tag ${CI_TAG}"
elif [ -n "$CI_BRANCH" ]; then
  SOURCE="${CI_BRANCH}"
fi

case "$CI_START_CONDITION" in
  manual)         TRIGGER="手動" ;;
  manual_rebuild) TRIGGER="手動重跑" ;;
  push)           TRIGGER="Push" ;;
  pr_open)        TRIGGER="PR 開啟" ;;
  pr_update)      TRIGGER="PR 更新" ;;
  schedule)       TRIGGER="排程" ;;
  *)              TRIGGER="$CI_START_CONDITION" ;;
esac

# Commit 資訊：test-without-building 等 action 的環境可能沒有原始碼，取不到就只顯示 hash
SHORT_SHA="$(printf '%s' "$CI_COMMIT" | cut -c1-7)"
COMMIT_TEXT="$SHORT_SHA"
REPO="$CI_PRIMARY_REPOSITORY_PATH"
if [ -n "$CI_COMMIT" ] && [ -n "$REPO" ] && [ -d "$REPO/.git" ] && command -v git >/dev/null 2>&1; then
  SUBJECT="$(git -C "$REPO" log -1 --format='%s' "$CI_COMMIT" 2>/dev/null)"
  AUTHOR="$(git -C "$REPO" log -1 --format='%an' "$CI_COMMIT" 2>/dev/null)"
  [ -n "$SUBJECT" ] && COMMIT_TEXT="$SHORT_SHA $SUBJECT"
fi

add_field "Workflow" "$CI_WORKFLOW"
add_field "Build" "#${CI_BUILD_NUMBER}"
add_field "Action" "$ACTION"
add_field "來源" "$SOURCE"
add_field "觸發方式" "$TRIGGER"
add_field "作者" "$AUTHOR"
if [ -n "$CI_TEST_DESTINATION_DEVICE_TYPE" ]; then
  add_field "測試裝置" "$CI_TEST_DESTINATION_DEVICE_TYPE ($CI_TEST_DESTINATION_RUNTIME)"
fi
[ "$SUCCEEDED" = "0" ] && add_field "Exit Code" "$EXIT_CODE"
add_field "Commit" "$COMMIT_TEXT" false
[ -n "$CI_PULL_REQUEST_HTML_URL" ] && add_field "Pull Request" "$CI_PULL_REQUEST_HTML_URL" false

CONTENT=""
if [ "$SUCCEEDED" = "0" ] && [ -n "$DISCORD_MENTION_ON_FAILURE" ]; then
  CONTENT="$DISCORD_MENTION_ON_FAILURE"
fi

URL_PART=""
[ -n "$CI_BUILD_URL" ] && URL_PART="\"url\":\"$(json_escape "$CI_BUILD_URL")\","

TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

PAYLOAD="{\"username\":\"Xcode Cloud\",\"content\":\"$(json_escape "$CONTENT")\",\"embeds\":[{\"title\":\"$(json_escape "$TITLE")\",${URL_PART}\"color\":$COLOR,\"fields\":[$FIELDS],\"footer\":{\"text\":\"$(json_escape "${CI_PRODUCT_PLATFORM:-Xcode Cloud} · ${CI_XCODE_SCHEME}")\"},\"timestamp\":\"$TIMESTAMP\"}]}"

# ---------- 4. 送出 ----------

if [ "$DISCORD_DRY_RUN" = "1" ]; then
  printf '%s\n' "$PAYLOAD"
  exit 0
fi

# 注意：絕不 echo webhook 網址
RESP_FILE="$(mktemp 2>/dev/null || echo /tmp/discord_resp.$$)"
HTTP_CODE="$(curl -sS -m 15 --retry 2 --retry-delay 3 \
  -o "$RESP_FILE" -w '%{http_code}' \
  -H 'Content-Type: application/json' \
  -d "$PAYLOAD" \
  "$DISCORD_WEBHOOK_URL" 2>/dev/null)"

case "$HTTP_CODE" in
  2??) log "已送出通知（HTTP ${HTTP_CODE}）。" ;;
  *)   log "通知送出失敗（HTTP ${HTTP_CODE:-無回應}）：$(head -c 300 "$RESP_FILE" 2>/dev/null)" ;;
esac
rm -f "$RESP_FILE"

exit 0
