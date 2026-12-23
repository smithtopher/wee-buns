#!/bin/sh
# Builds "Wee Buns.app" (Intel + Apple Silicon). Needs only the Xcode command-line tools.
set -e
cd "$(dirname "$0")"; mkdir -p build/shots
[ -s Resources/tex/asphalt_04_diff.jpg ] || sh tools/fetch_textures.sh || echo "No textures: surfaces will be plain"
APP="Wee Buns.app"
J="-j 4"   # compile files in parallel
swiftc -O $J -swift-version 5 -target x86_64-apple-macos13.0 Sources/*.swift -o build/wb_x86 & A=$!
swiftc -O $J -swift-version 5 -target arm64-apple-macos13.0 Sources/*.swift -o build/wb_arm & B=$!
wait $A; wait $B
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create build/wb_x86 build/wb_arm -output "$APP/Contents/MacOS/WeeBuns"
[ -f build/AppIcon.icns ] || { swiftc -O tools/icon.swift -o build/icon && build/icon build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns; }
cp -R build/AppIcon.icns Resources/belfast.dat Resources/tex "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Wee Buns</string><key>CFBundleDisplayName</key><string>Wee Buns</string>
<key>CFBundleIdentifier</key><string>game.weebuns.belfast</string><key>CFBundleExecutable</key><string>WeeBuns</string>
<key>CFBundleIconFile</key><string>AppIcon</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION:-1.0}</string><key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string><key>NSHighResolutionCapable</key><true/>
<key>NSSupportsAutomaticGraphicsSwitching</key><true/><key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>
<key>NSHumanReadableCopyright</key><string>Map data © OpenStreetMap contributors (ODbL). Terrain Tiles on AWS. Materials: Poly Haven (CC0).</string>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "Built $APP"
