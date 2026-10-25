#!/bin/sh
set -eu
# Builds a native macOS .pkg installer for the app and its embedded AUv3 plugin.
RB_APP=$1
RB_OUTPUT_PKG=$2
RB_IDENTIFIER=${3:-local.redbird.app}
RB_VERSION=${4:-0.9.10}
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RB_APP_NAME=$(basename "$RB_APP")
RB_EXE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$RB_APP/Contents/Info.plist")
RB_ARCHS=$(lipo -archs "$RB_APP/Contents/MacOS/$RB_EXE" | tr ' ' ',')

RB_STAGE=$(mktemp -d "/private/tmp/redbird-installer.XXXXXX")
trap 'rm -rf "$RB_STAGE"' EXIT HUP INT TERM

mkdir -p "$RB_STAGE/root/Applications" "$RB_STAGE/scripts" "$RB_STAGE/resources"
cp -R "$RB_APP" "$RB_STAGE/root/Applications/$RB_APP_NAME"

cat > "$RB_STAGE/scripts/postinstall" <<EOF
#!/bin/sh
APP_PATH="/Applications/$RB_APP_NAME"
if [ ! -d "\$APP_PATH" ] && [ -d "\$2/$RB_APP_NAME" ]; then
    APP_PATH="\$2/$RB_APP_NAME"
fi
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [ -x "\$LSREGISTER" ] && [ -d "\$APP_PATH" ]; then
    "\$LSREGISTER" -f "\$APP_PATH" >/dev/null 2>&1 || true
fi
APPEX_PATH="\$APP_PATH/Contents/PlugIns/RedbirdAU.appex"
if [ -d "\$APPEX_PATH" ]; then
    CONSOLE_USER=\$(stat -f '%Su' /dev/console 2>/dev/null || true)
    if [ -n "\$CONSOLE_USER" ] && [ "\$CONSOLE_USER" != "root" ]; then
        su -l "\$CONSOLE_USER" -c "/usr/bin/pluginkit -a '\$APPEX_PATH'" >/dev/null 2>&1 || true
        su -l "\$CONSOLE_USER" -c "/usr/bin/pluginkit -e use -i $RB_IDENTIFIER.audio-unit" >/dev/null 2>&1 || true
    else
        /usr/bin/pluginkit -a "\$APPEX_PATH" >/dev/null 2>&1 || true
        /usr/bin/pluginkit -e use -i "$RB_IDENTIFIER.audio-unit" >/dev/null 2>&1 || true
    fi
fi
exit 0
EOF
chmod 755 "$RB_STAGE/scripts/postinstall"

cat > "$RB_STAGE/resources/welcome.html" <<EOF
<!DOCTYPE html>
<html lang="de">
<head><meta charset="utf-8"><style>
body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; font-size: 13px; line-height: 1.5; margin: 16px; }
h2 { margin-top: 0; }
code { font-family: ui-monospace, Menlo, monospace; }
</style></head>
<body>
<h2>Redbird &amp; AUv3-Instrument v${RB_VERSION}</h2>
<p>Dieses Installationspaket installiert:</p>
<ul>
  <li><strong>Redbird.app</strong> (v${RB_VERSION}) nach <code>/Applications/Redbird.app</code></li>
  <li><strong>Redbird: Rack (AUv3)</strong> v${RB_VERSION} (<code>Contents/PlugIns/RedbirdAU.appex</code>, Typ <code>aumu</code>, Subtyp <code>rb38</code>, Hersteller <code>RBrd</code>) mit 13 Stereo-Ausgangsbussen (Multi-Output) und Multitimbral-Routing (MIDI-Kanäle 1–4)</li>
</ul>
<p>Nach der Installation wird die Audio-Unit-Erweiterung automatisch über LaunchServices und PluginKit für Hosts wie Logic Pro und GarageBand registriert.</p>
</body>
</html>
EOF

cat > "$RB_STAGE/resources/conclusion.html" <<EOF
<!DOCTYPE html>
<html lang="de">
<head><meta charset="utf-8"><style>
body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; font-size: 13px; line-height: 1.5; margin: 16px; }
h2 { margin-top: 0; }
code { font-family: ui-monospace, Menlo, monospace; }
</style></head>
<body>
<h2>Installation abgeschlossen (v${RB_VERSION})</h2>
<p><strong>Redbird.app</strong> v${RB_VERSION} wurde unter <code>/Applications/Redbird.app</code> installiert und das AUv3-Instrument <strong>Redbird: Rack</strong> wurde registriert.</p>
<p>In Logic Pro finden Sie das Plugin als Software-Instrument unter <strong>AU-Instrumente → Redbird → Rack</strong> sowohl als <strong>Stereo</strong> als auch als <strong>Multi-Output (13xStereo)</strong>.</p>
</body>
</html>
EOF

cat > "$RB_STAGE/component.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<array/>
</plist>
PLIST

pkgbuild \
    --root "$RB_STAGE/root" \
    --component-plist "$RB_STAGE/component.plist" \
    --scripts "$RB_STAGE/scripts" \
    --identifier "$RB_IDENTIFIER.pkg" \
    --version "$RB_VERSION" \
    --install-location "/" \
    "$RB_STAGE/component.pkg" >/dev/null

cat > "$RB_STAGE/Distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Redbird &amp; AUv3</title>
    <welcome file="welcome.html" mime-type="text/html"/>
    <conclusion file="conclusion.html" mime-type="text/html"/>
    <options customize="never" require-scripts="true" hostArchitectures="$RB_ARCHS"/>
    <domains enable_Anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
    <choices-outline>
        <line choice="default">
            <line choice="$RB_IDENTIFIER.pkg"/>
        </line>
    </choices-outline>
    <choice id="default"/>
    <choice id="$RB_IDENTIFIER.pkg" visible="false">
        <pkg-ref id="$RB_IDENTIFIER.pkg"/>
    </choice>
    <pkg-ref id="$RB_IDENTIFIER.pkg" version="$RB_VERSION" onConclusion="none">component.pkg</pkg-ref>
</installer-gui-script>
XML

rm -f "$RB_OUTPUT_PKG"
productbuild \
    --distribution "$RB_STAGE/Distribution.xml" \
    --resources "$RB_STAGE/resources" \
    --package-path "$RB_STAGE" \
    "$RB_OUTPUT_PKG" >/dev/null

printf '%s\n' "Installer: $RB_OUTPUT_PKG"
