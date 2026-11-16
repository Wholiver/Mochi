#!/bin/bash
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "📦 Building gateway daemon bundle..."
(cd gateway && npm run build)

echo "📦 Building NotchAgent release binary..."
swift build -c release

APP_NAME="NotchAgent.app"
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

cp .build/release/NotchAgent "$MACOS_DIR/NotchAgent"
chmod +x "$MACOS_DIR/NotchAgent"

cp -R Sources/NotchAgent/Resources/bloub/* "$RESOURCES_DIR/bloub/"
cp -R Sources/NotchAgent/Resources/opencode-ui/* "$RESOURCES_DIR/opencode-ui/"
cp -R Sources/NotchAgent/Resources/agent-icons/* "$RESOURCES_DIR/agent-icons/"
cp -R Sources/NotchAgent/Resources/terminal/* "$RESOURCES_DIR/terminal/"
find .build -name "NotchAgent_NotchAgent.bundle" -exec cp -R {} "$RESOURCES_DIR/" \; 2>/dev/null || true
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
    <string>NotchAgent</string>
    <key>CFBundleIdentifier</key>
    <string>com.notchagent.app</string>
    <key>CFBundleName</key>
    <string>NotchAgent</string>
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
</dict>
</plist>
EOF

echo "✅ App bundle created at $APP_DIR"
echo "👉 You can run it with: open $APP_DIR"
