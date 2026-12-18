#!/bin/sh
# Xcode Cloud：clone 完成後執行。
# 雲端沒有人能按「Trust & Enable」，所以略過 SPM plugin（SwiftLint）與 macro 的信任確認。
# 注意：Apple 的設定鍵名稱本身就拼成 "Validatation"，不是筆誤。
set -e

defaults write com.apple.dt.Xcode IDESkipPackagePluginFingerprintValidatation -bool YES
defaults write com.apple.dt.Xcode IDESkipMacroFingerprintValidation -bool YES
