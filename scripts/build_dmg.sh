#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
build_dir="${SCOPE_BUILD_DIR:-$PWD/.build/release}"
identity="${SCOPE_SIGN_IDENTITY:--}"
notary_profile="${SCOPE_NOTARY_PROFILE:-}"

require_notarization=false
skip_build=false
publish=false
while [[ "$#" -gt 0 ]]; do
    case "$1" in
        --release) require_notarization=true ;;
        --skip-build) skip_build=true ;;
        --publish) require_notarization=true; publish=true ;;
        --build-dir)
            shift
            if [[ "$#" -eq 0 ]]; then
                echo "--build-dir requires a path." >&2
                exit 2
            fi
            build_dir="$1"
            ;;
        *) printf 'Unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
    shift
done

if [[ "$publish" == true && -n "$(git status --porcelain)" ]]; then
    echo "Publish from a clean checkout of the commit being released." >&2
    exit 1
fi

if [[ "$require_notarization" == true ]]; then
    notary_profile="${SCOPE_NOTARY_PROFILE:-scope-notary}"
fi
if [[ -n "$notary_profile" && "$identity" == "-" ]]; then
    identities="$(security find-identity -v -p codesigning)"
    identities="$(printf '%s\n' "$identities" | awk '/"Developer ID Application: / { print $2 }')"
    if [[ -z "$identities" || "$identities" == *$'\n'* ]]; then
        echo "Install a Developer ID Application certificate with its private key, or select one with SCOPE_SIGN_IDENTITY." >&2
        exit 1
    fi
    identity="$identities"
fi

if [[ "$identity" != "-" ]]; then
    if ! security find-identity -v -p codesigning |
        awk '/"Developer ID Application: /' | grep -F -- "$identity" >/dev/null; then
        echo "SCOPE_SIGN_IDENTITY must select a valid Developer ID Application certificate and private key." >&2
        exit 1
    fi
fi

if [[ "$skip_build" == false ]]; then
    xcodebuild -project Scope.xcodeproj -scheme Scope -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$build_dir" \
        ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build
fi

app="$build_dir/Build/Products/Release/Scope.app"
if [[ ! -f "$app/Contents/Info.plist" ]]; then
    echo "No Release app found at $app. Run a build first or supply --build-dir." >&2
    exit 1
fi
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
mkdir -p "$staging/volume" dist

ditto "$app" "$staging/volume/Scope.app"
app="$staging/volume/Scope.app"
if [[ "$identity" != "-" ]]; then
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
codesign --verify --deep --strict --verbose=2 "$app"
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
    codesign --verify --verbose=2 "$staging/$name"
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

if [[ "$publish" == true ]]; then
    ./scripts/publish_release.sh
fi
