#!/bin/sh
set -eu
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RB_BUILD="$RB_ROOT/.build/openrb"
if [ "$#" -eq 0 ]; then set -- "$(uname -m)"; fi
RB_ARCHIVES=
for RB_ARCH do
    case "$RB_ARCH" in
        arm64) RB_TARGET=aarch64-apple-darwin ;;
        x86_64) RB_TARGET=x86_64-apple-darwin ;;
        *) printf '%s\n' "Unsupported macOS architecture: $RB_ARCH" >&2; exit 1 ;;
    esac
    MACOSX_DEPLOYMENT_TARGET=13.0 cargo build --release --locked --target "$RB_TARGET" \
        --manifest-path "$RB_ROOT/Vendor/OpenRB/Cargo.toml" --target-dir "$RB_BUILD"
    RB_ARCHIVES="$RB_ARCHIVES $RB_TARGET"
done
# Build into a temporary directory on the same volume so a simultaneous linker
# always sees an intact archive.
RB_TEMP=$(mktemp -d "$RB_BUILD/archive.XXXXXX")
trap 'rm -rf "$RB_TEMP"' EXIT HUP INT TERM
set --
for RB_TARGET in $RB_ARCHIVES; do
    set -- "$@" "$RB_BUILD/$RB_TARGET/release/libredbird_openrb.a"
done
if [ "$#" -eq 1 ]; then
    cp "$1" "$RB_TEMP/libredbird_openrb.a"
else
    xcrun lipo -create "$@" -output "$RB_TEMP/libredbird_openrb.a"
fi
RB_FRAMEWORK="$RB_BUILD/RedbirdOpenRB.xcframework"
if ! cmp -s "$RB_TEMP/libredbird_openrb.a" "$RB_BUILD/libredbird_openrb.a" ||
    [ ! -f "$RB_FRAMEWORK/Info.plist" ]; then
    xcodebuild -create-xcframework -library "$RB_TEMP/libredbird_openrb.a" \
        -output "$RB_TEMP/RedbirdOpenRB.xcframework"
    set -- "$RB_TEMP/RedbirdOpenRB.xcframework/"*/libredbird_openrb.a
    RB_SLICE=$(basename "$(dirname "$1")")
    RB_SLICE_CHANGED=false
    for RB_OLD_SLICE in "$RB_FRAMEWORK"/macos-*; do
        [ -d "$RB_OLD_SLICE" ] || continue
        if [ "$(basename "$RB_OLD_SLICE")" != "$RB_SLICE" ]; then
            rm -rf "$RB_OLD_SLICE"
            RB_SLICE_CHANGED=true
        fi
    done
    mkdir -p "$RB_FRAMEWORK/$RB_SLICE"
    mv "$1" "$RB_FRAMEWORK/$RB_SLICE/libredbird_openrb.a"
    if ! cmp -s "$RB_TEMP/RedbirdOpenRB.xcframework/Info.plist" "$RB_FRAMEWORK/Info.plist"; then
        mv "$RB_TEMP/RedbirdOpenRB.xcframework/Info.plist" "$RB_FRAMEWORK/Info.plist"
    fi
    mv "$RB_TEMP/libredbird_openrb.a" "$RB_BUILD/libredbird_openrb.a"
    if [ "$RB_SLICE_CHANGED" = true ]; then
        rm -rf "$RB_ROOT/.build/build.db" "$RB_ROOT/.build/workspace-state.json"
    fi
fi
