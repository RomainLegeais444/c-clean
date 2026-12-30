#!/bin/bash
# Compile C Clean et assemble l'application dans "./C Clean.app"
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="C Clean.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Eclat" "$APP/Contents/MacOS/Eclat"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Icône au format Apple (claire et sombre), refaite depuis Resources/AppIcon.icon avec Xcode :
# xcrun actool Resources/AppIcon.icon --compile Resources --platform macosx --minimum-deployment-target 26.0 --app-icon AppIcon --output-partial-info-plist /dev/null
cp Resources/Assets.car "$APP/Contents/Resources/Assets.car"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>C Clean</string>
    <key>CFBundleDisplayName</key><string>C Clean</string>
    <key>CFBundleIdentifier</key><string>studio.liberum.eclat</string>
    <key>CFBundleExecutable</key><string>Eclat</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundleDevelopmentRegion</key><string>fr</string>
    <key>CFBundleLocalizations</key><array><string>fr</string></array>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.1.0</string>
    <key>CFBundleVersion</key><string>4</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>C Clean demande ton mot de passe administrateur pour les tâches de maintenance que tu lances.</string>
</dict>
</plist>
PLIST
xattr -cr "$APP"
# Signature stable si le certificat local « Eclat Dev » existe, sinon signature ad hoc.
# Sans -v : un certificat local n'est jamais « valide » pour macOS, -v le cachait et la signature retombait en ad hoc.
if security find-identity -p codesigning 2>/dev/null | grep -q "Eclat Dev"; then
    codesign --force --deep --sign "Eclat Dev" "$APP"
else
    codesign --force --deep --sign - "$APP"
fi
echo "OK : $(pwd)/$APP"
