#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
build_dir="${SCOPE_BUILD_DIR:-$PWD/.build/release}"
identity="${SCOPE_SIGN_IDENTITY:--}"
notary_profile="${SCOPE_NOTARY_PROFILE:-}"

if [[ -n "$notary_profile" && "$identity" == "-" ]]; then
    echo "SCOPE_NOTARY_PROFILE requires a Developer ID Application identity." >&2
    exit 1
fi

if [[ "${1:-}" != "--skip-build" ]]; then
    xcodebuild -project Scope.xcodeproj -scheme Scope -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$build_dir" \
        ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build
fi

app="$build_dir/Build/Products/Release/Scope.app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
mkdir -p "$staging/volume" dist

ditto "$app" "$staging/volume/Scope.app"
app="$staging/volume/Scope.app"
if [[ "$identity" != "-" ]]; then
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
codesign --verify --strict --verbose=2 "$app"
for architecture in arm64 x86_64; do
    lipo "$app/Contents/MacOS/Scope" -verify_arch "$architecture"
done

ln -s /Applications "$staging/volume/Applications"
name="Scope-$version.dmg"
if ! hdiutil create -fs HFS+ -volname Scope -srcfolder "$staging/volume" \
    -format UDZO "$staging/$name"; then
    # Use the offline writer on build hosts without disk image device support.
    mkdir "$staging/offline"
    hdiutil makehybrid -hfs -hfs-volume-name Scope -o "$staging/offline/Scope.dmg" "$staging/volume"
    hdiutil convert "$staging/offline/Scope.dmg" -format UDZO -o "$staging/$name" -ov
fi
if [[ "$identity" != "-" ]]; then
    codesign --timestamp --sign "$identity" "$staging/$name"
fi
if [[ -n "$notary_profile" ]]; then
    xcrun notarytool submit "$staging/$name" --keychain-profile "$notary_profile" --wait
    xcrun stapler staple "$staging/$name"
    xcrun stapler validate "$staging/$name"
fi
hdiutil verify "$staging/$name"
mv "$staging/$name" "dist/$name"
(cd dist && shasum -a 256 "$name" > "$name.sha256")
printf '%s\n' "$PWD/dist/$name"
