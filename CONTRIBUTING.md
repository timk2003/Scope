# Contributing to Scope

Issues and pull requests are welcome in English and German. For a reproducible analysis issue, include the app version, macOS version, a public URL and the affected module. Keep API keys, private URLs, Keychain data and local reports out of issues and patches.

Open the checked-in Xcode project with Xcode 16 or newer. The Scope target builds the app. ScopeVerify runs deterministic tests and supports optional live website checks. Run the tests from the repository root as shown in the [README](README.md).

- Keep collection passive and bounded. Use existing analyzers and keep raw evidence, source URLs and timestamps.
- For a fingerprint, include a general signal with evidence and cover likely false positives. Document the origin and license of imported patterns or icons.
- Add English translations in `App/en.lproj/Localizable.strings`. German is the development language. `App/de.lproj/Localizable.strings` also contains the German labels for shared English terms and technical keys. Persisted field identifiers must remain compatible with existing reports.
- Regenerate the checked-in Xcode project with `xcodegen generate` after adding source files or changing `project.yml`.
