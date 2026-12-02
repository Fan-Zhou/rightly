# Sparkle release inputs

Rightly uses Sparkle in the Host App. It checks once per launch and also checks on request from the Rightly menu or General & Status. Scheduled checks are disabled. An unconfigured build leaves both update controls disabled.

Supply these settings when archiving a release, before signing the app:

| Build setting | Release value |
| --- | --- |
| `RIGHTLY_SPARKLE_FEED_URL` | `https://github.com/<owner>/<repo>/releases/latest/download/appcast.xml` for the public release repository. |
| `RIGHTLY_SPARKLE_PUBLIC_ED_KEY` | The base64 Ed25519 public key from Sparkle’s `generate_keys`. The corresponding private key is used by the release signing job. |
| `MARKETING_VERSION` | The version displayed to users, for example `0.2.0`. |
| `CURRENT_PROJECT_VERSION` | A build number higher than the previous release. All three targets inherit the same version and build settings. |

Pass the settings as command-line `KEY=value` arguments to `xcodebuild archive` or set them in the release build configuration. Use matching Developer ID Application signing and App Group profiles for the Host App, Finder Extension, and Action Helper. Export the signed Universal build and finish notarizing and stapling the DMG before generating its Sparkle signature. Sparkle signs and verifies the published bytes.

With Sparkle 2.10.1's `generate_appcast`, supply the final DMG directory, the EdDSA signing key via Keychain (`--account`) or a protected CI file (`--ed-key-file`), and `--download-url-prefix https://github.com/<owner>/<repo>/releases/download/<tag>/` for the new release's DMG. Preserve earlier enclosure URLs if carrying entries forward. Keep `--maximum-deltas 0` for full DMG updates. `generate_appcast` signs the feed and any external release notes as required by the Host App and adds the archive signatures and byte lengths. Regenerate signatures after any edit. Upload the DMG, `appcast.xml`, and any external release-note assets at their feed URLs.

For a local check, serve a static `appcast.xml` from loopback with a temporary signing key. Sign the XML with `sign_update --ed-key-file <test-key-file> appcast.xml` and supply the test URL and its matching public key at build time. Launch Rightly and use Check for Updates to exercise both requests. Editing the signed XML should cause Sparkle to reject it. A Developer ID-signed older build, a newly signed release, and a disposable macOS session are needed to verify installation, Helper recovery, and the Finder refresh prompt end to end.
