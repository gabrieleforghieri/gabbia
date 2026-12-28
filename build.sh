#!/bin/zsh
# Compila Gabbia.app (arm64) e la installa in ~/Applications. Con --dmg crea invece build/Gabbia.dmg da distribuire.
set -e
cd "${0:A:h}"
OUT=${OUT:-build}  # altrove se l'app di build/ è in uso
B=$OUT/Gabbia.app/Contents
rm -rf $OUT/Gabbia.app; mkdir -p $B/MacOS $B/Resources
swiftc -O -parse-as-library -swift-version 6 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
  -target arm64-apple-macosx15.0 -import-objc-header shim.h App.swift Cage.swift Proxy.swift Store.swift Look.swift -lz -o $B/MacOS/Gabbia
$B/MacOS/Gabbia --self-check
cp gabbia.sb fonts/* $B/Resources/
[[ -f icon.icns ]] && cp icon.icns $B/Resources/
cat > $B/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.gabbia</string>
<key>CFBundleName</key><string>Gabbia</string>
<key>CFBundleExecutable</key><string>Gabbia</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>it</string></array>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>ATSApplicationFontsPath</key><string>.</string>
<key>NSRemovableVolumesUsageDescription</key><string>Gabbia keeps the Android images you download on this disk.</string>
</dict></plist>
P
codesign --force --options runtime -s - $OUT/Gabbia.app
case "$1" in
  --no-install) ;;
  --dmg)
    T=$(mktemp -d); trap 'rm -rf $T' EXIT
    ditto $OUT/Gabbia.app $T/Gabbia.app; ln -s /Applications $T/Applications
    hdiutil create -quiet -ov -volname Gabbia -srcfolder $T -format ULFO $OUT/Gabbia.dmg
    du -h $OUT/Gabbia.dmg ;;
  *) rm -rf ~/Applications/Gabbia.app; ditto $OUT/Gabbia.app ~/Applications/Gabbia.app; echo "Installata in ~/Applications/Gabbia.app" ;;
esac
