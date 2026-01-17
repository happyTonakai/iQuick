#!/bin/bash
set -e

# Determine build configuration
# Defaults to 'release' if no argument is provided. Use 'debug' for a debug build.
CONFIG=${1:-release}
if [ "$CONFIG" != "release" ] && [ "$CONFIG" != "debug" ]; then
    echo "Invalid configuration: $CONFIG. Use 'release' or 'debug'."
    exit 1
fi

APP_NAME="iQuick"
ARCH=$(uname -m)
BUILD_PATH=".build/$ARCH-apple-macosx/$CONFIG"

# Announce build type
echo "Building $APP_NAME for $CONFIG on $ARCH..."

# Build the Swift package
swift build -c $CONFIG --arch $ARCH

# Check if the .app bundle already exists and remove it to ensure a clean copy
if [ -d "$APP_NAME.app" ]; then
    echo "Removing existing $APP_NAME.app bundle."
    rm -rf "$APP_NAME.app"
fi

# Create the .app directory structure
echo "Creating .app structure..."
mkdir -p "$APP_NAME.app/Contents/MacOS"
mkdir -p "$APP_NAME.app/Contents/Resources"

# Copy the executable to the .app bundle
echo "Copying executable..."
cp "$BUILD_PATH/$APP_NAME" "$APP_NAME.app/Contents/MacOS/"

# Create and add the Info.plist
echo "Creating Info.plist..."
echo '<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>iQuick</string>
    <key>CFBundleIconFile</key>
    <string>iQuick.icns</string>
    <key>CFBundleIdentifier</key>
    <string>com.yourcompany.iQuick</string>
    <key>CFBundleName</key>
    <string>iQuick</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>' > "$APP_NAME.app/Contents/Info.plist"

# Copy the icon file
echo "Copying icon..."
cp "iQuick.icns" "$APP_NAME.app/Contents/Resources/"

echo "$APP_NAME.app built successfully for $CONFIG."
