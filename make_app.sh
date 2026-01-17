#!/bin/bash
# 创建 macOS app bundle

set -e

APP_NAME="iQuick"
APP_PATH="${APP_NAME}.app"
CONTENTS_PATH="${APP_PATH}/Contents"
MACOS_PATH="${CONTENTS_PATH}/MacOS"
RESOURCES_PATH="${CONTENTS_PATH}/Resources"

# 清理旧的 app
rm -rf "${APP_PATH}"

# 创建目录结构
mkdir -p "${MACOS_PATH}"
mkdir -p "${RESOURCES_PATH}"

# 复制可执行文件
cp .build/release/${APP_NAME} "${MACOS_PATH}/"

# 复制图标（如果存在）
if [ -f "${APP_NAME}.icns" ]; then
    cp "${APP_NAME}.icns" "${RESOURCES_PATH}/AppIcon.icns"
fi

# 创建 Info.plist
cat > "${CONTENTS_PATH}/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>iQuick</string>
    <key>CFBundleIdentifier</key>
    <string>com.iquick.app</string>
    <key>CFBundleName</key>
    <string>iQuick</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSSupportsAutomaticTermination</key>
    <true/>
    <key>NSSupportsSuddenTermination</key>
    <true/>
</dict>
</plist>
EOF

echo "✓ App bundle 创建完成: ${APP_PATH}"
echo "  可以双击运行或使用 open ${APP_PATH}"