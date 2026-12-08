#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="小八鼠标指针.app"
INSTALL_DIR="$HOME/Applications"
APP_PATH="$INSTALL_DIR/$APP_NAME"
DESKTOP_LINK="$HOME/Desktop/$APP_NAME"
BUILD_DIR="$ROOT_DIR/build"
BIN_PATH="$BUILD_DIR/NaiwaCursor"

if [[ "${1:-}" == "--restore" ]]; then
  if [[ -x "$APP_PATH/Contents/MacOS/NaiwaCursor" ]]; then
    pkill -x NaiwaCursor 2>/dev/null || true
    "$APP_PATH/Contents/MacOS/NaiwaCursor" --restore
    echo "已恢复 macOS 系统默认鼠标指针。"
  else
    echo "未找到已安装的 $APP_PATH。"
  fi
  exit 0
fi

if ! command -v clang >/dev/null 2>&1; then
  echo "错误：未检测到 clang，请先运行 xcode-select --install 安装命令行工具。" >&2
  exit 1
fi

echo "[1/4] 正在编译原生 macOS 鼠标指针引擎..."
mkdir -p "$BUILD_DIR"
clang -fobjc-arc -O2 \
  -framework Cocoa \
  -framework ApplicationServices \
  -framework SystemConfiguration \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  "$ROOT_DIR/src/NaiwaCursor.m" \
  -o "$BIN_PATH"

echo "[2/4] 正在打包 $APP_NAME ..."
STAGE_APP="$BUILD_DIR/$APP_NAME"
rm -rf "$STAGE_APP"
mkdir -p "$STAGE_APP/Contents/MacOS" "$STAGE_APP/Contents/Resources"

cp "$BIN_PATH" "$STAGE_APP/Contents/MacOS/NaiwaCursor"
chmod +x "$STAGE_APP/Contents/MacOS/NaiwaCursor"
cp "$ROOT_DIR/assets/HachiwareIcon.icns" "$STAGE_APP/Contents/Resources/AppIcon.icns"
cp -R "$ROOT_DIR/hachiware-cursor" "$STAGE_APP/Contents/Resources/hachiware-cursor"

if [[ -f "$ROOT_DIR/naiwa-cursor/manifest.json" ]]; then
  echo "    检测到本地 naiwa-cursor 目录，已一并打包双主题支持。"
  cp -R "$ROOT_DIR/naiwa-cursor" "$STAGE_APP/Contents/Resources/naiwa-cursor"
fi

cat > "$STAGE_APP/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleDisplayName</key>
  <string>小八鼠标指针</string>
  <key>CFBundleExecutable</key>
  <string>NaiwaCursor</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.hachiware.cursor.studio</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>小八鼠标指针</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.1.0</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$STAGE_APP"

echo "[3/4] 正在安装到 $INSTALL_DIR 并创建桌面快捷方式..."
pkill -x NaiwaCursor 2>/dev/null || true
sleep 0.2
mkdir -p "$INSTALL_DIR"
rm -rf "$APP_PATH"
cp -R "$STAGE_APP" "$APP_PATH"
ln -sfn "$APP_PATH" "$DESKTOP_LINK"

echo "[4/4] 正在启用小八指针并启动顶部菜单栏自动守护..."
"$APP_PATH/Contents/MacOS/NaiwaCursor" --apply --theme hachiware --size 44
open -g "$APP_PATH" --args --menubar
sleep 1
"$APP_PATH/Contents/MacOS/NaiwaCursor" --status

echo "安装完成！桌面已生成「$APP_NAME」快捷方式，右上角菜单栏可随时切换或恢复默认。"
