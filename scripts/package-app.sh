#!/bin/bash
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "📦 Building gateway daemon bundle..."
(cd gateway && npm run build)

echo "📦 Building Mochi release binary..."
swift build -c release

APP_NAME="Mochi.app"
APP_DIR="./build/$APP_NAME"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "🛠️ Creating macOS App Bundle layout at $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR/bloub"
mkdir -p "$RESOURCES_DIR/opencode-ui"
mkdir -p "$RESOURCES_DIR/agent-icons"
mkdir -p "$RESOURCES_DIR/terminal"
mkdir -p "$RESOURCES_DIR/gateway"
mkdir -p "$RESOURCES_DIR/skills"

cp .build/release/Mochi "$MACOS_DIR/Mochi"
chmod +x "$MACOS_DIR/Mochi"

if [ -f "Sources/Mochi/Resources/AppIcon.icns" ]; then
  cp "Sources/Mochi/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
cp -R Sources/Mochi/Resources/bloub/* "$RESOURCES_DIR/bloub/"
cp -R Sources/Mochi/Resources/opencode-ui/* "$RESOURCES_DIR/opencode-ui/"
cp -R Sources/Mochi/Resources/agent-icons/* "$RESOURCES_DIR/agent-icons/"
cp -R Sources/Mochi/Resources/terminal/* "$RESOURCES_DIR/terminal/"
find .build -name "Mochi_Mochi.bundle" -exec cp -R {} "$RESOURCES_DIR/" \; 2>/dev/null || true
# Keep SPM-flattened assets in sync with the canonical opencode-ui source.
if [ -d "$RESOURCES_DIR/Mochi_Mochi.bundle" ]; then
  cp "$RESOURCES_DIR/opencode-ui/prompt-input.html" "$RESOURCES_DIR/Mochi_Mochi.bundle/prompt-input.html" 2>/dev/null || true
  cp "$RESOURCES_DIR/opencode-ui/autosize.min.js" "$RESOURCES_DIR/Mochi_Mochi.bundle/autosize.min.js" 2>/dev/null || true
fi
cp gateway/dist/index.cjs "$RESOURCES_DIR/gateway/index.cjs"
cp -R gateway/node_modules "$RESOURCES_DIR/gateway/node_modules"
if [ -d skills ] && [ -n "$(ls -A skills 2>/dev/null)" ]; then
  cp -R skills/* "$RESOURCES_DIR/skills/"
fi

cat <<EOF > "$CONTENTS_DIR/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Mochi</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.mochi.app</string>
    <key>CFBundleName</key>
    <string>Mochi</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.0.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSUserNotificationAlertStyle</key>
    <string>banner</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>zh_CN</string>
    </array>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DIR" >/dev/null 2>&1 || true

echo "✅ App bundle created at $APP_DIR"
echo "👉 You can run it with: open $APP_DIR"
