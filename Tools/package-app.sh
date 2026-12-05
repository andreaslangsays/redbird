#!/bin/sh
set -eu
# Creates a local, unsigned acceptance app; no installation or publication.
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$RB_ROOT"
RB_REVIEW=false
RB_SELECTION=
RB_ARCH=$(uname -m)
RB_SKIP_BUILD=false
while [ "$#" -gt 0 ]; do
    case "$1" in
        --review) RB_REVIEW=true; shift ;;
        --selection) [ "$#" -ge 2 ] || { printf '%s\n' 'Auswahldatei fehlt' >&2; exit 1; }; RB_SELECTION="$2"; shift 2 ;;
        --universal) RB_ARCH=universal; shift ;;
        --arch) [ "$#" -ge 2 ] || { printf '%s\n' 'Architektur fehlt' >&2; exit 1; }; RB_ARCH="$2"; shift 2 ;;
        --skip-build) RB_SKIP_BUILD=true; shift ;;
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
RB_SWIFT_JOBS_FLAG=
if [ -n "${RB_SWIFT_JOBS:-}" ]; then
    RB_SWIFT_JOBS_FLAG="-j $RB_SWIFT_JOBS"
fi
case "$RB_ARCH" in
    arm64)
        if [ "$RB_SKIP_BUILD" = false ]; then
            "$RB_ROOT/Tools/build-openrb.sh" arm64
            swift build -c release --arch arm64 $RB_SWIFT_JOBS_FLAG --product Redbird
            swift build -c release --arch arm64 $RB_SWIFT_JOBS_FLAG --product RedbirdAU
            swift build -c release --arch arm64 $RB_SWIFT_JOBS_FLAG --target RedbirdSamplePack
        fi
        RB_PRODUCTS=$(swift build -c release --arch arm64 --show-bin-path)
        ;;
    x86_64)
        if [ "$RB_SKIP_BUILD" = false ]; then
            "$RB_ROOT/Tools/build-openrb.sh" x86_64
            swift build -c release --arch x86_64 $RB_SWIFT_JOBS_FLAG --product Redbird
            swift build -c release --arch x86_64 $RB_SWIFT_JOBS_FLAG --product RedbirdAU
            swift build -c release --arch x86_64 $RB_SWIFT_JOBS_FLAG --target RedbirdSamplePack
        fi
        RB_PRODUCTS=$(swift build -c release --arch x86_64 --show-bin-path)
        ;;
    universal)
        if [ "$RB_SKIP_BUILD" = false ]; then
            "$RB_ROOT/Tools/build-openrb.sh" arm64 x86_64
            swift build -c release --arch arm64 --arch x86_64 $RB_SWIFT_JOBS_FLAG --product Redbird
            swift build -c release --arch arm64 --arch x86_64 $RB_SWIFT_JOBS_FLAG --product RedbirdAU
            swift build -c release --arch arm64 --arch x86_64 $RB_SWIFT_JOBS_FLAG --target RedbirdSamplePack
        fi
        RB_PRODUCTS=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
        ;;
    *)
        printf '%s\n' "Nicht unterstützte Architektur: $RB_ARCH (erlaubt: arm64, x86_64, universal)" >&2
        exit 1
        ;;
esac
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
cp "$RB_ROOT/LICENSE" "$RB_APP/Contents/Resources/GPL-3.0.txt"
cp "$RB_ROOT/LICENSE-MIT" "$RB_APP/Contents/Resources/LICENSE-MIT.txt"
cp "$RB_ROOT/Vendor/OpenRB/LICENSE-libm.txt" "$RB_APP/Contents/Resources/LICENSE-libm.txt"
cp "$RB_ROOT/Vendor/OpenRB/README.md" "$RB_APP/Contents/Resources/OpenRB-338.txt"
cp "$RB_ROOT/Sources/RedbirdNativeEngine/src/LinnDrum/README.md" "$RB_APP/Contents/Resources/LinnDrum-Engine.txt"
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
<key>CFBundleShortVersionString</key><string>2.0.3</string>
<key>CFBundleVersion</key><string>42</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
<key>UTExportedTypeDeclarations</key><array><dict>
  <key>UTTypeIdentifier</key><string>local.redbird.drumkit</string>
  <key>UTTypeDescription</key><string>Redbird Drumkit</string>
  <key>UTTypeConformsTo</key><array><string>com.apple.package</string></array>
  <key>UTTypeTagSpecification</key><dict>
    <key>public.filename-extension</key><array><string>redbirdkit</string></array>
  </dict>
</dict></array>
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
RB_VERSION="2.0.3"
RB_ARCH_PKG="$RB_ROOT/.build/$RB_NAME-v$RB_VERSION-$RB_ARCH-Installer.pkg"
sh "$RB_ROOT/Tools/package-installer.sh" "$RB_DESTINATION" "$RB_ROOT/.build/$RB_NAME-Installer.pkg" "$RB_IDENTIFIER" "$RB_VERSION"
cp "$RB_ROOT/.build/$RB_NAME-Installer.pkg" "$RB_ARCH_PKG"
# Post-build cleanup of temporary files and stale artifacts
rm -rf "$RB_STAGE" 2>/dev/null || true
rm -f "$RB_ROOT/.build"/*.plist 2>/dev/null || true
for old_pkg in "$RB_ROOT/.build/$RB_NAME-v"*-Installer.pkg; do
    [ -f "$old_pkg" ] || continue
    case "$old_pkg" in
        "$RB_ROOT/.build/$RB_NAME-v$RB_VERSION-arm64-Installer.pkg"|\
        "$RB_ROOT/.build/$RB_NAME-v$RB_VERSION-x86_64-Installer.pkg"|\
        "$RB_ROOT/.build/$RB_NAME-v$RB_VERSION-universal-Installer.pkg") ;;
        *) rm -f "$old_pkg" ;;
    esac
done
find "$RB_ROOT/.build" -maxdepth 2 -name "redbird-package.*" -exec rm -rf {} + 2>/dev/null || true
find /private/tmp /tmp -maxdepth 1 -name "redbird-installer.*" -exec rm -rf {} + 2>/dev/null || true
find "$RB_ROOT/.build" -name ".DS_Store" -delete 2>/dev/null || true

du -sh "$RB_DESTINATION" "$RB_ROOT/.build/$RB_NAME-Installer.pkg" "$RB_ARCH_PKG"
printf '%s\n' "$RB_DESTINATION"
printf '%s\n' "$RB_ROOT/.build/$RB_NAME-Installer.pkg"
printf '%s\n' "$RB_ARCH_PKG"
