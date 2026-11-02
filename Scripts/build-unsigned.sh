#!/bin/bash
# 在 Mac 上生成未签名 IPA，用于 Sideloadly / 爱思助手侧载。
# 用法：./Scripts/build-unsigned.sh
set -euo pipefail

SCHEME="Pea"
CONFIG="Release"
BUILD_DIR="build"
APP_PATH="$BUILD_DIR/Build/Products/$CONFIG-iphoneos/$SCHEME.app"
OUTPUT="Pea-unsigned.ipa"

echo "==> 编译（不签名）"
xcodebuild \
  -project Pea.xcodeproj \
  -scheme "$SCHEME" \
  -configuration "$CONFIG" \
  -sdk iphoneos \
  -derivedDataPath "$BUILD_DIR" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

if [ ! -d "$APP_PATH" ]; then
  echo "编译产物不存在：$APP_PATH"
  exit 1
fi

echo "==> 打包 Payload"
rm -rf build/Payload "$OUTPUT"
mkdir -p build/Payload
cp -R "$APP_PATH" build/Payload/
(cd build && zip -r -X -q "../$OUTPUT" Payload)

echo "==> 完成：$OUTPUT"
ls -lh "$OUTPUT"
