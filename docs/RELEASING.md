# Releasing Scope

Scope is distributed outside the Mac App Store as a universal DMG for Apple Silicon and Intel. Public releases use Developer ID signing, the hardened runtime and Apple notarization. GitHub Actions builds ad hoc CI artifacts for testing.

## One-time setup on the release Mac

1. Install a **Developer ID Application** certificate and its private key in your macOS Keychain. Verify the pair is available with `security find-identity -v -p codesigning`. With exactly one Developer ID Application identity available, the release script selects it automatically. Set `SCOPE_SIGN_IDENTITY` to the certificate name or hash to choose among several.
2. Store a notarization profile once. Use your Apple Account and Developer Team ID. Enter an app-specific password when prompted. The command keeps it in Keychain.

```sh
xcrun notarytool store-credentials scope-notary --apple-id APPLE_ID --team-id TEAM_ID
```

3. Authenticate GitHub CLI with access to `timk2003/Scope`.

[Apple Developer ID certificates](https://developer.apple.com/help/account/certificates/create-developer-id-certificates) · [Apple notarytool credentials](https://developer.apple.com/documentation/technotes/tn3147-migrating-to-the-latest-notarization-tool) · [GitHub CLI authentication](https://cli.github.com/manual/gh_auth_login)

## Build and publish

Set `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`, run `xcodegen generate`, update `CHANGELOG.md` and push the release commit. Use a clean checkout of that commit and Xcode 27.2.

To build and inspect the signed DMG before publishing:

```sh
./scripts/build_dmg.sh --release
```

This signs the universal app and the disk image, submits the DMG to Apple and validates the stapled ticket before writing the file and SHA-256 checksum in `dist/`. Use `SCOPE_NOTARY_PROFILE` if your profile has a different name. Mount the DMG and launch the installed app on macOS to test the distribution flow.

To publish the existing DMG and checksum:

```sh
./scripts/publish_release.sh
```

The publisher verifies the checksum, Apple ticket, Gatekeeper assessment, app identifier, hardened runtime, version and both architectures. It creates a draft for the pushed commit, uploads the files, downloads them again to check their bytes and then publishes the release with the matching version's changelog entry. If an upload is interrupted, rerun with the same signed files. An existing published release or a draft with different assets is left for review.

Use `./scripts/build_dmg.sh --publish` to run both steps in a clean checkout. Keep private keys and Apple credentials in Keychain.

[Apple packaging and notarization](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) · [GitHub release management](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository)
