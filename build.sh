#!/bin/bash
# Builds Mira PDF to CSV.app next to this script. Requires the Xcode command line tools.
set -euo pipefail
cd "$(dirname "$0")"

APP="Mira PDF to CSV.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>Mira PDF to CSV</string>
    <key>CFBundleDisplayName</key>     <string>Mira PDF to CSV</string>
    <key>CFBundleExecutable</key>      <string>MiraExtract</string>
    <key>CFBundleIdentifier</key>      <string>com.github.tmhastings.miraextract</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>1.0</string>
    <key>CFBundleVersion</key>         <string>1</string>
    <key>LSMinimumSystemVersion</key>  <string>13.0</string>
    <key>NSHighResolutionCapable</key> <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>PDF</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSItemContentTypes</key><array><string>com.adobe.pdf</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

ARCH="$(uname -m)"
swiftc -O -target "${ARCH}-apple-macos13.0" \
    -framework SwiftUI -framework AppKit -framework PDFKit \
    Sources/MiraParser.swift Sources/MiraExtractApp.swift \
    -o "$APP/Contents/MacOS/MiraExtract"

# The Desktop is iCloud-managed here, so Finder/provider metadata lands on the
# freshly created bundle and codesign refuses to sign over it.
xattr -cr "$APP" 2>/dev/null || true
# -cr misses com.apple.FinderInfo on the bundle root itself; clear it separately.
xattr -c "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP"
echo "Built $APP"
