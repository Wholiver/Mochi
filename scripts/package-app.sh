#!/bin/bash
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "📦 Building agent runtime bundle..."
(cd agent && npm install && npm run build)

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
mkdir -p "$RESOURCES_DIR/agent"
mkdir -p "$RESOURCES_DIR/skills"

cp .build/release/NotchAgent "$MACOS_DIR/NotchAgent"
chmod +x "$MACOS_DIR/NotchAgent"

cp .build/release/mac-control-mcp "$MACOS_DIR/mac-control-mcp"
chmod +x "$MACOS_DIR/mac-control-mcp"

# Keep ~/.local/bin in sync for mcp.json / external MCP clients.
mkdir -p "$HOME/.local/bin"
cp .build/release/mac-control-mcp "$HOME/.local/bin/mac-control-mcp"
chmod +x "$HOME/.local/bin/mac-control-mcp"

cp -R Sources/NotchAgent/Resources/bloub/* "$RESOURCES_DIR/bloub/"
cp -R Sources/NotchAgent/Resources/opencode-ui/* "$RESOURCES_DIR/opencode-ui/"
find .build -name "NotchAgent_NotchAgent.bundle" -exec cp -R {} "$RESOURCES_DIR/" \; 2>/dev/null || true
cp agent/dist/index.cjs "$RESOURCES_DIR/agent/index.cjs"
cp -R skills/* "$RESOURCES_DIR/skills/"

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
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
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
