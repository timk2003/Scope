#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
repo="timk2003/Scope"
version="$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*//p' project.yml)"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Expected a release version in project.yml." >&2
    exit 1
fi
tag="v$version"
commit="$(git rev-parse HEAD)"
name="Scope-$version.dmg"
image="$PWD/dist/$name"
checksum="$image.sha256"

if [[ -n "$(git status --porcelain)" ]]; then
    echo "Publish from a clean checkout of the commit being released." >&2
    exit 1
fi
if [[ ! -f "$image" || ! -f "$checksum" ]]; then
    echo "Run ./scripts/build_dmg.sh --release in this checkout first." >&2
    exit 1
fi

(
    cd dist
    shasum -a 256 -c "$name.sha256"
)
codesign --verify --verbose=2 "$image"
xcrun stapler validate "$image"
spctl --assess --type open --context context:primary-signature --verbose=2 "$image"

stage="$(mktemp -d)"
mount="$stage/mount"
mounted=false
cleanup() {
    if [[ "$mounted" == true ]]; then
        hdiutil detach "$mount" >/dev/null || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
mkdir "$mount" "$stage/download"
hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$image" >/dev/null
mounted=true
app="$mount/Scope.app"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -d --verbose=4 "$app" 2>&1 | awk '
    /^Authority=Developer ID Application: / { developer = 1 }
    /^.*flags=.*\(.*runtime.*\)/ { runtime = 1 }
    END { exit !(developer && runtime) }'
spctl --assess --type execute --verbose=2 "$app"
for architecture in arm64 x86_64; do
    lipo "$app/Contents/MacOS/Scope" -verify_arch "$architecture"
done
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist")" = "de.scope.intelligence"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")" = "$version"
hdiutil detach "$mount" >/dev/null
mounted=false

if [[ "$(gh api "repos/$repo/commits/$commit" --jq .sha)" != "$commit" ]]; then
    echo "Push the release commit to GitHub before publishing." >&2
    exit 1
fi
awk -v version="$version" '
    $0 == "## " version { found = 1; next }
    found && /^## / { exit }
    found { print }
' CHANGELOG.md > "$stage/notes.md"
if ! grep -q '[^[:space:]]' "$stage/notes.md"; then
    echo "Add release notes for $version to CHANGELOG.md." >&2
    exit 1
fi

draft="$(gh release view "$tag" --repo "$repo" --json isDraft,targetCommitish     --jq '[.isDraft,.targetCommitish] | @tsv' 2>/dev/null || true)"
if [[ -z "$draft" ]]; then
    gh release create "$tag" --repo "$repo" --target "$commit" --draft         --title "Scope $version" --notes-file "$stage/notes.md"
elif [[ "$draft" != $'true\t'"$commit" ]]; then
    echo "The existing release is published or points to a different commit." >&2
    exit 1
fi

assets="$(gh release view "$tag" --repo "$repo" --json assets --jq '.assets[].name')"
for asset in "$image" "$checksum"; do
    filename="$(basename "$asset")"
    if ! grep -Fxq -- "$filename" <<< "$assets"; then
        gh release upload "$tag" "$asset" --repo "$repo"
    fi
    gh release download "$tag" --repo "$repo" --pattern "$filename" --dir "$stage/download"
    if ! cmp -s "$asset" "$stage/download/$filename"; then
        echo "The draft has a different $filename. Review that draft before retrying." >&2
        exit 1
    fi
done
gh release edit "$tag" --repo "$repo" --draft=false
