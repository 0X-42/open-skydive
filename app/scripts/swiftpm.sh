#!/bin/sh
# 只处理命令行工具的 SDK 27 兼容问题，保留 Xcode 和用户显式选择的参数。
set -eu
action="$1"
shift
clt=/Library/Developer/CommandLineTools
if [ "$(xcrun --find swift)" = "$clt/usr/bin/swift" ] &&
   [ "$(xcrun --show-sdk-version | cut -d. -f1)" = 27 ]; then
  case " $* " in
    *" --build-system "*|*" --build-system="*) ;;
    *)
      # 部分版本的 Swift Build 会重复注册平台文件类型。
      if swift build --help | grep -q '^[[:space:]]*native[[:space:]]'; then
        set -- --build-system native "$@"
      fi ;;
  esac
  case " $* " in
    *" --sdk "*|*" --sdk="*) ;;
    *)
      # 缺少 SwiftUI 宏插件时，优先使用并存的 SDK 26。
      if [ -z "${SDKROOT:-}" ] && [ -d "$clt/SDKs/MacOSX26.sdk" ] &&
         [ ! -f "$clt/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]; then
        export SDKROOT="$clt/SDKs/MacOSX26.sdk"
        set -- --sdk "$SDKROOT" "$@"
      fi ;;
  esac
fi
exec swift "$action" "$@"
