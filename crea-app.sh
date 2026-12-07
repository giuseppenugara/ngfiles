#!/bin/bash
# Costruisce Ngfiles.app (Swift nativo + interfaccia HTML, nessuna dipendenza) e Ngfiles.dmg da copiare su altri Mac.
# Da rilanciare dopo ogni modifica.
set -euo pipefail
cd "$(dirname "$0")"
APP="Ngfiles.app"
DMG="Ngfiles.dmg"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/static"
cp risorse/icona.svg static/icona.svg
cp static/index.html static/font-dm.css static/OFL.txt static/icona.svg "$APP/Contents/Resources/static/"

# icona: PNG con sfondo trasparente, poi .icns
xcrun swift risorse/svg2png.swift risorse/icona.svg risorse/icona.png
SET="$(mktemp -d)/Ngfiles.iconset"; mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s risorse/icona.png --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) risorse/icona.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$APP/Contents/Resources/Ngfiles.icns"

VERSIONE="$(date +%Y.%m.%d)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Ngfiles</string>
  <key>CFBundleDisplayName</key><string>Ngfiles</string>
  <key>CFBundleIdentifier</key><string>it.nglab.ngfiles</string>
  <key>CFBundleVersion</key><string>${VERSIONE}</string>
  <key>CFBundleShortVersionString</key><string>${VERSIONE}</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>Ngfiles</string>
  <key>CFBundleIconFile</key><string>Ngfiles</string>
  <key>CFBundleDevelopmentRegion</key><string>it</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHumanReadableCopyright</key><string>NgLab</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>Ngfiles mostra e gestisce i file della Scrivania.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>Ngfiles mostra e gestisce i file dei Documenti.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Ngfiles mostra e gestisce i file dei Download.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>Ngfiles mostra e gestisce i file dei dischi esterni.</string>
  <key>NSNetworkVolumesUsageDescription</key><string>Ngfiles mostra e gestisce i file dei dischi di rete.</string>
</dict>
</plist>
PLIST

# universale: gira sia sui Mac Apple Silicon sia sugli Intel
xcrun swiftc -O -target arm64-apple-macos13 -o /tmp/ngfiles-arm64 mac/main.swift -framework Cocoa -framework WebKit
xcrun swiftc -O -target x86_64-apple-macos13 -o /tmp/ngfiles-x86 mac/main.swift -framework Cocoa -framework WebKit
lipo -create /tmp/ngfiles-arm64 /tmp/ngfiles-x86 -output "$APP/Contents/MacOS/Ngfiles"
rm -f /tmp/ngfiles-arm64 /tmp/ngfiles-x86
# firma ad hoc: senza account sviluppatore Apple non si può notarizzare
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

# immagine disco: dentro l'app e il collegamento ad Applicazioni
rm -f "$DMG"
TMP="$(mktemp -d)"
cp -R "$APP" "$TMP/"
ln -s /Applications "$TMP/Applicazioni"
hdiutil create -quiet -volname "Ngfiles" -srcfolder "$TMP" -ov -format UDZO "$DMG"
rm -rf "$TMP"

echo "Creata $(pwd)/$APP ($(du -sh "$APP" | cut -f1)) e $(pwd)/$DMG ($(du -sh "$DMG" | cut -f1))"
