#!/bin/sh
set -eu
# Creates a local, unsigned acceptance app; no installation or publication.
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$RB_ROOT"
RB_REVIEW=false
RB_SELECTION=
while [ "$#" -gt 0 ]; do
    case "$1" in
        --review) RB_REVIEW=true; shift ;;
        --selection) [ "$#" -ge 2 ] || { printf '%s\n' 'Auswahldatei fehlt' >&2; exit 1; }; RB_SELECTION="$2"; shift 2 ;;
        *) printf '%s\n' "Unbekannte Option: $1" >&2; exit 1 ;;
    esac
done
if [ "$RB_REVIEW" = true ] && [ -n "$RB_SELECTION" ]; then
    printf '%s\n' 'Die Testversion muss alle Sets enthalten.' >&2
    exit 1
fi
# The accepted set selection is the default for the main app. Review builds
# deliberately retain the complete source library for auditioning/export.
if [ "$RB_REVIEW" = false ] && [ -z "$RB_SELECTION" ]; then
    RB_SELECTION="$RB_ROOT/Redbird-Set-Auswahl.json"
fi
swift build -c release
RB_PRODUCTS=$(swift build -c release --show-bin-path)
RB_NAME=Redbird
RB_IDENTIFIER=local.redbird.app
if [ "$RB_REVIEW" = true ]; then
    RB_NAME=Redbird-Klangset-Test
    RB_IDENTIFIER=local.redbird.kitreview
fi
RB_STAGE=$(mktemp -d "$RB_ROOT/.build/redbird-package.XXXXXX")
trap 'rm -rf "$RB_STAGE"' EXIT HUP INT TERM
RB_APP="$RB_STAGE/$RB_NAME.app"
mkdir -p "$RB_APP/Contents/MacOS" "$RB_APP/Contents/Resources"
cp "$RB_PRODUCTS/Redbird" "$RB_APP/Contents/MacOS/Redbird"
ditto "$RB_PRODUCTS/Redbird_Redbird.bundle" "$RB_APP/Contents/Resources/Redbird_Redbird.bundle"
RB_CORE="$RB_APP/Contents/Resources/Redbird_RedbirdCore.bundle/Contents"
mkdir -p "$RB_CORE/Resources"
cp "$RB_PRODUCTS/Redbird_RedbirdCore.bundle/Contents/Info.plist" "$RB_CORE/Info.plist"
ditto "$RB_ROOT/Sources/RedbirdCore/Resources/FactorySongs" "$RB_CORE/Resources/FactorySongs"
if [ -n "$RB_SELECTION" ]; then
    "$RB_PRODUCTS/RedbirdSamplePack" "$RB_ROOT/Sources/RedbirdCore/Resources/BuiltinMods" "$RB_CORE/Resources/BuiltinMods" "$RB_SELECTION"
else
    "$RB_PRODUCTS/RedbirdSamplePack" "$RB_ROOT/Sources/RedbirdCore/Resources/BuiltinMods" "$RB_CORE/Resources/BuiltinMods"
fi
cat > "$RB_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Redbird</string>
<key>CFBundleIdentifier</key><string>local.redbird.app</string>
<key>CFBundleName</key><string>Redbird</string>
<key>CFBundleDisplayName</key><string>Redbird</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.9.4</string>
<key>CFBundleVersion</key><string>14</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
if [ -f "$RB_ROOT/Assets/AppIcon.icns" ]; then
    cp "$RB_ROOT/Assets/AppIcon.icns" "$RB_APP/Contents/Resources/AppIcon.icns"
fi
plutil -replace CFBundleIdentifier -string "$RB_IDENTIFIER" "$RB_APP/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "$RB_NAME" "$RB_APP/Contents/Info.plist"
if [ "$RB_REVIEW" = true ]; then
    plutil -insert RB338KitReview -bool true "$RB_APP/Contents/Info.plist"
fi
sh "$RB_ROOT/Tools/package-audio-unit.sh" "$RB_APP" "$RB_PRODUCTS" "$RB_IDENTIFIER"
"$RB_APP/Contents/MacOS/Redbird" --verify-builtin-kits
RB_DESTINATION="$RB_ROOT/.build/$RB_NAME.app"
if [ -e "$RB_DESTINATION" ]; then mv "$RB_DESTINATION" "$RB_STAGE/previous.app"; fi
mv "$RB_APP" "$RB_DESTINATION"
RB_VERSION="0.9.4"
sh "$RB_ROOT/Tools/package-installer.sh" "$RB_DESTINATION" "$RB_ROOT/.build/$RB_NAME-Installer.pkg" "$RB_IDENTIFIER" "$RB_VERSION"
cp "$RB_ROOT/.build/$RB_NAME-Installer.pkg" "$RB_ROOT/.build/$RB_NAME-v$RB_VERSION-Installer.pkg"
du -sh "$RB_DESTINATION" "$RB_ROOT/.build/$RB_NAME-Installer.pkg" "$RB_ROOT/.build/$RB_NAME-v$RB_VERSION-Installer.pkg"
printf '%s\n' "$RB_DESTINATION"
printf '%s\n' "$RB_ROOT/.build/$RB_NAME-Installer.pkg"
printf '%s\n' "$RB_ROOT/.build/$RB_NAME-v$RB_VERSION-Installer.pkg"
