#!/bin/zsh
# Builds Overpin.app. Needs the Xcode Command Line Tools.
#
#   ./build.sh            build for this Mac: build/Overpin.app
#   ./build.sh install    build for this Mac and install to ~/Applications
#   ./build.sh release    universal build (Apple silicon + Intel), no install:
#                         dist/Overpin-<version>.zip, its .sha256 and .sig
#   ./build.sh test       run the unit tests
#   ./build.sh snapshot   render the real views with demo data to docs/snapshots (offscreen)
#
# Signed with the self-signed "runtuck Overpin" certificate when it is on this Mac (tools/make_codesign_identity.sh),
# else ad-hoc. Not notarized.
set -euo pipefail
cd "$(dirname "$0")"

VERSION=1.0.0
BUILD=1
MIN_MACOS=14.0
MODE=${1:-build}
CORE=(Source/Core.swift Source/ReleaseCheck.swift Source/Store.swift)
SOURCES=($CORE Source/Windows.swift Source/Sources.swift Source/Capture.swift Source/PinView.swift Source/Pins.swift
         Source/Hotkey.swift Source/Updater.swift Source/Settings.swift Source/main.swift)
FRAMEWORKS=(-framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework CryptoKit
            -framework ScreenCaptureKit -framework CoreMedia -framework IOSurface)

run_tests() {
    mkdir -p build
    swiftc -swift-version 6 -o build/tests "${CORE[@]}" Tests/main.swift
    ./build/tests
}

compile() { # $1 = arch, $2 = output
    swiftc -swift-version 6 -O -target "$1-apple-macos$MIN_MACOS" -o "$2" "${SOURCES[@]}" "${FRAMEWORKS[@]}"
}

make_app() { # $@ = arches
    local app=build/Overpin.app
    rm -rf "$app" build/AppIcon.iconset
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset

    local bins=()
    for arch in "$@"; do
        compile "$arch" "build/Overpin-$arch"
        bins+=("build/Overpin-$arch")
    done
    lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Overpin"

    # App icon from Source/icon.png (regenerate it with: swift tools/make_icon.swift Source/icon.png)
    for s in 16 32 128 256 512; do
        sips -z $s $s Source/icon.png --out build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
        sips -z $((s*2)) $((s*2)) Source/icon.png --out build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
    done
    iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"

    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Overpin</string>
    <key>CFBundleDisplayName</key><string>Overpin</string>
    <key>CFBundleIdentifier</key><string>io.github.runtuck.overpin</string>
    <key>CFBundleExecutable</key><string>Overpin</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>NSHumanReadableCopyright</key><string>MIT License</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
    plutil -lint "$app/Contents/Info.plist" >/dev/null

    # Hardened runtime, no entitlements (Screen Recording and Accessibility are user permissions, not entitlements).
    # Signed with the stable runtuck identity when it is on this Mac, so macOS keeps the Screen Recording permission
    # across versions.
    local kc="${OVERPIN_SIGN_KEYCHAIN:-$HOME/.config/runtuck/overpin-codesign/signing.keychain-db}"
    local id="${OVERPIN_SIGN_IDENTITY:-51F215345F66631C04FF2561AC58E9C728194A81}"
    if [[ -f "$kc" && -f "$(dirname "$kc")/keychain.pass" ]]; then
        old=(${(f)"$(security list-keychains -d user | tr -d '"' | sed 's/^ *//')"})
        # Whatever happens (error, Ctrl-C), put the search list back and lock the signing keychain again.
        trap 'security list-keychains -d user -s "${old[@]}"; security lock-keychain "$kc" 2>/dev/null' EXIT INT TERM
        security unlock-keychain -p "$(cat "$(dirname "$kc")/keychain.pass")" "$kc"
        security list-keychains -d user -s "${old[@]}" "$kc"
        codesign --force --options runtime --keychain "$kc" --sign "$id" "$app"
        security list-keychains -d user -s "${old[@]}"
        security lock-keychain "$kc"
        trap - EXIT INT TERM
    else
        echo "note: signing ad-hoc (no runtuck signing identity found)"
        codesign --force --options runtime --sign - "$app"
    fi
    codesign --verify --strict "$app"
}

case "$MODE" in
    test)
        run_tests
        ;;
    release)
        run_tests
        make_app arm64 x86_64
        mkdir -p dist
        zip="dist/Overpin-$VERSION.zip"
        rm -f "$zip" "$zip.sha256"
        ditto -c -k --keepParent build/Overpin.app "$zip"
        (cd dist && shasum -a 256 "Overpin-$VERSION.zip" > "Overpin-$VERSION.zip.sha256")
        # Sign the hash for the in-app updater (key: $OVERPIN_SIGNING_KEY or ~/.config/runtuck/overpin-signing.key).
        rm -f "$zip.sig"
        if [ -n "${OVERPIN_SIGNING_KEY:-}" ] || [ -f ~/.config/runtuck/overpin-signing.key ]; then
            swift tools/sign_release.swift sign "$zip" "$(cut -d' ' -f1 "$zip.sha256")"
        else
            echo "No signing key: built without $zip.sig (the in-app updater will refuse this release)." >&2
        fi
        lipo -archs build/Overpin.app/Contents/MacOS/Overpin
        cat "$zip.sha256"
        ;;
    snapshot)
        # Demo-data renders of the real views for docs and the video. Offscreen; never shipped.
        mkdir -p build
        swiftc -swift-version 6 -D SNAPSHOT -target "$(uname -m)-apple-macos$MIN_MACOS" -o build/overpin-snapshot \
            "${SOURCES[@]}" Source/Snapshot.swift "${FRAMEWORKS[@]}"
        OVERPIN_SNAPSHOT_DIR="${2:-docs/snapshots}" ./build/overpin-snapshot
        ;;
    build)
        make_app "$(uname -m)"
        echo "Built build/Overpin.app"
        ;;
    install)
        make_app "$(uname -m)"
        mkdir -p ~/Applications
        rm -rf ~/Applications/Overpin.app
        cp -R build/Overpin.app ~/Applications/
        echo "Installed ~/Applications/Overpin.app"
        ;;
    *)
        echo "usage: ./build.sh [build|install|release|test|snapshot [dir]]" >&2
        exit 2
        ;;
esac
