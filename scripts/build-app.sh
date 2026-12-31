#!/bin/bash
# 构建本地验证版 TongMD Dev.app（ad-hoc 签名，不做公证）
# 正式安装用的 TongMD.app 由 build-dmg.sh 以 --official 构建
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="release"
OFFICIAL=0
for arg in "$@"; do
    case "$arg" in
        debug|release) CONFIG="$arg" ;;
        --official) OFFICIAL=1 ;;
        *)
            echo "用法: $0 [debug|release] [--official]" >&2
            exit 2
            ;;
    esac
done

if [ "$OFFICIAL" = "1" ]; then
    APP="build/TongMD.app"
    APP_NAME="TongMD"
    BUNDLE_ID="dev.tong.TongMD"
else
    # 本地验证版用独立的名字和 Bundle ID，避免和 /Applications 里安装的正式版混淆
    APP="build/TongMD Dev.app"
    APP_NAME="TongMD Dev"
    BUNDLE_ID="dev.tong.TongMD.dev"
fi

# 这台机器只装了 Command Line Tools：把各种缓存重定向到工程内，
# 并关掉 SwiftPM 自带的 sandbox（嵌套 sandbox 会失败）。
mkdir -p .build/tmp .build/module-cache .build/spm-cache .build/spm-config
export TMPDIR="$PWD/.build/tmp"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
FLAGS=(--disable-sandbox --scratch-path .build --cache-path .build/spm-cache --config-path .build/spm-config)

echo "==> swift build -c $CONFIG"
swift build -c "$CONFIG" --product TongMD "${FLAGS[@]}"

BIN="$(swift build -c "$CONFIG" --show-bin-path "${FLAGS[@]}")/TongMD"
if [ ! -x "$BIN" ]; then
    echo "构建产物不存在: $BIN" >&2
    exit 1
fi

echo "==> 组装 $APP"
if [ ! -f Resources/TongMD.icns ] || [ Resources/TongMD.icns -ot scripts/make-icon.swift ]; then
    ./scripts/make-icns.sh >/dev/null
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/TongMD"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy \
    -c "Set :CFBundleDisplayName $APP_NAME" \
    -c "Set :CFBundleName $APP_NAME" \
    -c "Set :CFBundleIdentifier $BUNDLE_ID" \
    "$APP/Contents/Info.plist"
cp Resources/TongMD.icns "$APP/Contents/Resources/TongMD.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# ad-hoc 签名：本机运行足够，不需要开发者账号
codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1

echo "==> 完成: $(pwd)/$APP"
echo "    启动: open '$APP'"
