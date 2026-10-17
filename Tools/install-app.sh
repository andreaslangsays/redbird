#!/bin/sh
set -eu
# Validate and stage the complete signed app before replacing an installation.
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RB_APP="${1:-$RB_ROOT/.build/Redbird.app}"
RB_TARGET_DIR="${RB_INSTALL_DIR:-/Applications}"
if [ ! -d "$RB_APP" ]; then
    if [ "$#" -gt 0 ]; then printf 'App nicht gefunden: %s\n' "$RB_APP" >&2; exit 1; fi
    sh "$RB_ROOT/Tools/package-app.sh"
fi
[ -d "$RB_APP" ] || { printf 'App nicht gefunden: %s\n' "$RB_APP" >&2; exit 1; }
RB_SOURCE=$(CDPATH= cd -- "$RB_APP" && pwd -P)
if [ ! -w "$RB_TARGET_DIR" ]; then RB_TARGET_DIR="$HOME/Applications"; mkdir -p "$RB_TARGET_DIR"; fi
RB_TARGET_DIR=$(CDPATH= cd -- "$RB_TARGET_DIR" && pwd -P)
RB_DEST="$RB_TARGET_DIR/$(basename "$RB_APP")"
if [ -d "$RB_DEST" ] && [ "$(CDPATH= cd -- "$RB_DEST" && pwd -P)" = "$RB_SOURCE" ]; then
    printf '%s\n' 'Quelle und Installationsziel sind identisch.' >&2; exit 1
fi
codesign --verify --deep --strict "$RB_SOURCE"
RB_STAGE=$(mktemp -d "$RB_TARGET_DIR/.redbird-install.XXXXXX")
trap 'rm -rf "$RB_STAGE"' EXIT HUP INT TERM
ditto "$RB_SOURCE" "$RB_STAGE/new.app"
codesign --verify --deep --strict "$RB_STAGE/new.app"
if [ -e "$RB_DEST" ]; then mv "$RB_DEST" "$RB_STAGE/previous.app"; fi
if ! mv "$RB_STAGE/new.app" "$RB_DEST"; then
    if [ -e "$RB_STAGE/previous.app" ]; then mv "$RB_STAGE/previous.app" "$RB_DEST"; fi
    exit 1
fi
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$RB_DEST"
for RB_APPEX in "$RB_DEST"/Contents/PlugIns/*.appex; do
    [ -d "$RB_APPEX" ] || continue
    /usr/bin/pluginkit -a "$RB_APPEX"
    RB_AU_ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$RB_APPEX/Contents/Info.plist")
    /usr/bin/pluginkit -e use -i "$RB_AU_ID"
done
printf 'Installiert und registriert: %s\n' "$RB_DEST"
