#!/bin/sh
set -eu

RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$RB_ROOT"

CLEAN_ALL=false
while [ "$#" -gt 0 ]; do
    case "$1" in
        --all) CLEAN_ALL=true; shift ;;
        *) printf '%s\n' "Unbekannte Option: $1" >&2; exit 1 ;;
    esac
done

printf '%s\n' "Bereinige temporäre Dateien in Redbird..."

# 1. Clean macOS .DS_Store files
find "$RB_ROOT" -name ".DS_Store" -delete 2>/dev/null || true

# 2. Clean temporary staging and entitlement files in .build
if [ -d "$RB_ROOT/.build" ]; then
    find "$RB_ROOT/.build" -maxdepth 2 -name "redbird-package.*" -exec rm -rf {} + 2>/dev/null || true
    rm -f "$RB_ROOT/.build"/*.plist 2>/dev/null || true
fi

# 3. Clean temporary files in system tmp
find /private/tmp /tmp -maxdepth 2 -name "*redbird*" -exec rm -rf {} + 2>/dev/null || true

# 4. Clean stale previous version packages, keeping only current
CURRENT_VERSION=$(sed -n 's/.*<key>CFBundleShortVersionString<\/key><string>\(.*\)<\/string>.*/\1/p' "$RB_ROOT/Tools/package-app.sh" | head -n 1)
if [ -n "$CURRENT_VERSION" ] && [ -d "$RB_ROOT/.build" ]; then
    for pkg in "$RB_ROOT/.build/Redbird-v"*-Installer.pkg; do
        [ -f "$pkg" ] || continue
        case "$pkg" in
            "$RB_ROOT/.build/Redbird-v$CURRENT_VERSION-Installer.pkg"|\
            "$RB_ROOT/.build/Redbird-v$CURRENT_VERSION-arm64-Installer.pkg"|\
            "$RB_ROOT/.build/Redbird-v$CURRENT_VERSION-x86_64-Installer.pkg"|\
            "$RB_ROOT/.build/Redbird-v$CURRENT_VERSION-universal-Installer.pkg") ;;
            *)
                rm -f "$pkg"
                printf 'Veraltetes Paket entfernt: %s\n' "$(basename "$pkg")"
                ;;
        esac
    done
fi

# 5. Full clean if --all specified
if [ "$CLEAN_ALL" = true ]; then
    printf '%s\n' "Führe swift package clean aus..."
    swift package clean
fi

printf '%s\n' "Bereinigung abgeschlossen."
