#!/bin/sh
# Xcode Cloud：clone 完成後執行。
# 雲端沒有人能按「Trust & Enable」，所以略過 SPM plugin（SwiftLint）與 macro 的信任確認。
# 注意：Apple 的設定鍵名稱本身就拼成 "Validatation"，不是筆誤。
set -e

defaults write com.apple.dt.Xcode IDESkipPackagePluginFingerprintValidatation -bool YES
defaults write com.apple.dt.Xcode IDESkipMacroFingerprintValidation -bool YES

# Firebase 設定檔不進版控：從 Xcode Cloud 的 Secret 環境變數 GOOGLE_SERVICE_INFO_PLIST_BASE64 寫出。
# 沒設定時只印警告，App 仍可 build，只是 Analytics／Crashlytics／Remote Config 不會啟動。
PLIST_PATH="${CI_PRIMARY_REPOSITORY_PATH}/SayLedger/Resources/GoogleService-Info.plist"
if [ -n "${GOOGLE_SERVICE_INFO_PLIST_BASE64}" ]; then
  echo "${GOOGLE_SERVICE_INFO_PLIST_BASE64}" | base64 --decode > "${PLIST_PATH}"
  echo "已寫入 GoogleService-Info.plist"
else
  echo "warning: 沒有設定 GOOGLE_SERVICE_INFO_PLIST_BASE64，這次 build 不含 Firebase 設定"
fi
