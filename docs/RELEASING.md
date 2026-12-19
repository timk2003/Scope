# Releasing Scope

1. Update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`, regenerate the project with `xcodegen generate` and update the changelog.
2. Run the verifier and build the DMG on macOS. By default, the script builds an ad hoc signed universal binary with arm64 and x86_64.
3. For public distribution, run the build with an Apple Developer ID Application certificate installed in your Keychain. Set up a notarytool Keychain profile using your Apple notarization credentials and pass the profile name to the script.

```sh
SCOPE_SIGN_IDENTITY="Developer ID Application: NAME (TEAMID)" \
SCOPE_NOTARY_PROFILE="scope-notary" ./scripts/build_dmg.sh
```

The script verifies the app signature and both architectures, creates a read-only DMG with an Applications link, and writes its SHA-256 checksum. With a notarization profile it also submits the DMG, staples the accepted ticket and validates it.

Mount the DMG on a Mac and verify installation and launch. Before publishing a notarized build, check `xcrun stapler validate dist/Scope-VERSION.dmg` and launch the app from a fresh download. Publish the DMG and matching `.sha256` file with the version tag in GitHub Releases. CI produces a build artifact without signing credentials.

See [Apple's notarization documentation](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
