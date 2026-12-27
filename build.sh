#!/bin/bash
# Builds Build/opennotch.app. Needs only Apple's Command Line Tools, not Xcode.
#   ./build.sh             for this Mac
#   ./build.sh release     for Intel and Apple silicon, plus Build/opennotch.dmg
set -euo pipefail
cd "$(dirname "$0")"
VERSION="1.0.1"; APP="Build/opennotch.app"; KIND="${1:-local}"
export SWIFTPM_ENABLE_PLUGINS=0
FLAGS=(-c release -Xswiftc -gnone -Xswiftc -file-prefix-map -Xswiftc "$PWD=.")
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [ "$KIND" = release ]; then
  parts=(); jobs=()
  for a in arm64 x86_64; do swift build "${FLAGS[@]}" -j 3 --triple "$a-apple-macosx26.0" --scratch-path ".build/$a" & jobs+=($!); parts+=(".build/$a/$a-apple-macosx/release/opennotch"); done
  for j in "${jobs[@]}"; do wait "$j"; done
  lipo -create "${parts[@]}" -output "$APP/Contents/MacOS/opennotch"
else
  swift build "${FLAGS[@]}"; cp .build/release/opennotch "$APP/Contents/MacOS/opennotch"
fi
strip -Sx "$APP/Contents/MacOS/opennotch"
python3 Resources/make.py "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
{
cat <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>opennotch</string>
<key>CFBundleIdentifier</key><string>app.opennotch.mac</string>
<key>CFBundleName</key><string>opennotch</string>
<key>CFBundleDisplayName</key><string>opennotch</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>ka</string><string>es</string><string>de</string><string>fr</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>app.opennotch.mac</string><key>CFBundleURLSchemes</key><array><string>opennotch</string></array></dict></array>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>app.opennotch.settings</string>
<key>UTTypeDescription</key><string>opennotch settings</string>
<key>UTTypeConformsTo</key><array><string>public.json</string></array>
<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>opennotch</string></array></dict>
</dict></array>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>opennotch settings</string>
<key>CFBundleTypeRole</key><string>Editor</string>
<key>LSHandlerRank</key><string>Owner</string>
<key>LSItemContentTypes</key><array><string>app.opennotch.settings</string></array>
</dict></array>
P
awk -F'|' 'NF { printf "<key>%s</key><string>%s</string>\n", $1, $2 }' Resources/permissions.txt
echo '</dict></plist>'
} > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
# Your own signature keeps macOS permissions across rebuilds. A release is signed without a name.
ID=""; [ "$KIND" = release ] || ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force -s "${ID:--}" "$APP"
# Keeps macOS from opening this copy instead of the one in Applications.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$APP" 2>/dev/null || true
echo "Built $APP"
if [ "$KIND" = release ]; then
  D=$(mktemp -d); cp -R "$APP" "$D/"; ln -s /Applications "$D/Applications"; rm -f Build/opennotch.dmg
  hdiutil create -volname opennotch -srcfolder "$D" -format UDZO -ov Build/opennotch.dmg >/dev/null; rm -rf "$D"
  echo "Built Build/opennotch.dmg"
fi
