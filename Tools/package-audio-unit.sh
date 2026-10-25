#!/bin/sh
set -eu
# Called after the app resources and metadata exist. Local developer signing only.
RB_APP=$1
RB_PRODUCTS=$2
RB_IDENTIFIER=$3
RB_EXTENSION="$RB_APP/Contents/PlugIns/RedbirdAU.appex"
mkdir -p "$RB_EXTENSION/Contents/MacOS" "$RB_EXTENSION/Contents/Resources"
cp "$RB_PRODUCTS/RedbirdAU" "$RB_EXTENSION/Contents/MacOS/RedbirdAU"
# Each sandboxed extension resolves its own resource bundles. Both copies contain
# only the selected kits; the complete source catalog is never copied here.
for RB_BUNDLE in Redbird_Redbird Redbird_RedbirdCore; do
    ditto "$RB_APP/Contents/Resources/$RB_BUNDLE.bundle" "$RB_EXTENSION/Contents/Resources/$RB_BUNDLE.bundle"
done
cat > "$RB_EXTENSION/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>RedbirdAU</string>
<key>CFBundleIdentifier</key><string>$RB_IDENTIFIER.audio-unit</string>
<key>CFBundleName</key><string>Redbird AU</string>
<key>CFBundleDisplayName</key><string>Redbird AU</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleShortVersionString</key><string>0.9.11</string>
<key>CFBundleVersion</key><string>21</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.AudioUnit-UI</string>
<key>NSExtensionPrincipalClass</key><string>RedbirdAUViewController</string>
<key>NSExtensionAttributes</key><dict><key>AudioComponents</key><array><dict>
<key>name</key><string>Redbird: Rack</string>
<key>description</key><string>Redbird four-instrument rack</string>
<key>manufacturer</key><string>RBrd</string>
<key>type</key><string>aumu</string>
<key>subtype</key><string>rb38</string>
<!-- Keep the existing component revision monotonic for AU host caches. -->
<key>version</key><integer>589831</integer>
<key>sandboxSafe</key><true/>
<key>tags</key><array><string>Synthesizer</string></array>
</dict></array></dict></dict>
</dict></plist>
PLIST
cat > "$RB_APP/../au-entitlements.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.files.user-selected.read-write</key><true/>
</dict></plist>
PLIST
# RB_CODESIGN_IDENTITY may select a particular identity. An ad-hoc bundle remains
# useful for direct tests; macOS extension registration needs a developer identity.
RB_SIGN_ID=${RB_CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development:/ { print $2; exit }')}
if [ -z "$RB_SIGN_ID" ]; then RB_SIGN_ID=-; fi
codesign --force --sign "$RB_SIGN_ID" --timestamp=none --entitlements "$RB_APP/../au-entitlements.plist" "$RB_EXTENSION"
codesign --force --sign "$RB_SIGN_ID" --timestamp=none "$RB_APP"
codesign --verify --deep --strict "$RB_APP"
rm -f "$RB_APP/../au-entitlements.plist"
printf '%s\n' "AUv3 bundle: $RB_EXTENSION"
