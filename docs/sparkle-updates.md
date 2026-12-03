# Sparkle release inputs

Rightly uses Sparkle in the Host App. It checks once per launch and also checks on request from the Rightly menu or General & Status. Scheduled checks are disabled. An unconfigured build leaves both update controls disabled.

## Build a release

Run `Scripts/release.sh --dry-run` on a Mac with Xcode and XcodeGen to build a Universal Release archive and check the unsigned DMG against the 10 MB limit. The script prints the output directory under `.build/release/`. The `-unsigned.dmg` is for local checks.

### Development-signed release with Sparkle updates

When distributing without a Developer ID Application certificate or Apple notarization, run:

```bash
MARKETING_VERSION=0.1.1 CURRENT_PROJECT_VERSION=2 Scripts/release.sh --development
```

This mode signs all embedded targets and the DMG with your `Apple Development` certificate (auto-detected if a single identity is installed, or set `APPLE_DEVELOPMENT_IDENTITY`), embeds the Sparkle feed URL (`https://github.com/Fan-Zhou/rightly/releases/latest/download/appcast.xml`) and `SUPublicEDKey` from `project.yml`, verifies the public key against your Keychain Sparkle key, and generates a signed `appcast.xml` plus `.sha256`.

Upload `Rightly-<version>-development.dmg`, `Rightly-<version>-development.dmg.sha256`, and `appcast.xml` to a **non-prerelease (Latest)** GitHub Release tagged `v<version>`. GitHub only resolves `/releases/latest/download/appcast.xml` for Latest releases (Pre-releases are ignored). Because the app is signed with the same `Apple Development` certificate and EdDSA key across versions, Sparkle in-app updates ("Check for Updates…") will detect, verify, and install newer releases automatically.

### Developer ID notarized release

For a full Developer ID distribution build, install the Developer ID Application certificate and its private key in an unlocked keychain and configure a `notarytool` keychain profile. Keep the three provisioning profile files and any Sparkle private key file outside the checkout. Export the following environment variables and run `Scripts/release.sh`.

| Environment variable | Release value |
| --- | --- |
| `GITHUB_RELEASE_REPO` | Public GitHub release repository as `owner/repo`. The script uses the `v<version>` tag for the DMG and `releases/latest/download/appcast.xml` for the feed. |
| `MARKETING_VERSION` | Three-part release version, for example `0.2.0`. |
| `CURRENT_PROJECT_VERSION` | Positive integer build number higher than the previous release. |
| `RIGHTLY_HOST_BUNDLE_ID` | Registered Host App bundle ID. Register the `.finder-extension` and `.action-helper` suffixes as distinct App IDs. |
| `RIGHTLY_APP_GROUP_ID` | Registered `group.<reverse-dns>` App Group granted to all three App IDs. |
| `DEVELOPER_ID_APPLICATION` | Full Developer ID Application identity name shown by `security find-identity -v -p codesigning`. |
| `HOST_PROFILE`, `FINDER_PROFILE`, `HELPER_PROFILE` | Paths to the corresponding Developer ID provisioning profile files with the matching App ID, App Group, and signing certificate. |
| `NOTARY_KEYCHAIN_PROFILE` | Profile name configured via `xcrun notarytool store-credentials`. |
| `RIGHTLY_SPARKLE_PUBLIC_ED_KEY` | The base64 Ed25519 public key from Sparkle’s `generate_keys`. The corresponding private key is used by the release signing job. |
| `SPARKLE_KEYCHAIN_ACCOUNT` or `SPARKLE_ED_KEY_FILE` | Keychain account name or path to a protected private key file. Omit both to use Sparkle's default Keychain account. |

The script signs the embedded code and Host App, submits the signed DMG to Apple, staples and validates the ticket, and checks Gatekeeper and the final size. It then creates a single-release, signed `appcast.xml` with the final DMG's EdDSA signature and byte length. It also writes the final DMG's SHA-256 digest. If you carry earlier entries forward, preserve their enclosure URLs and re-sign the edited feed with Sparkle's `sign_update`.

After the release verification in [issue 12](../.scratch/mvp-implementation/issues/12-signing-notarized-dmg-and-os-smoke-verification.md), publish the DMG and `appcast.xml` to the GitHub release. Copy `Casks/rightly.rb` into your Tap and fill its placeholders with the version, final DMG digest, repository, Host App bundle ID, and App Group ID. Verify `brew install --cask <owner>/<tap>/rightly` and `brew uninstall --cask rightly`. The optional `--zap` uninstall removes shared configuration and user files stored in the App Group.

## Check Sparkle locally

For a local check, serve a static `appcast.xml` from loopback with a temporary signing key. Sign the XML with `sign_update --ed-key-file <test-key-file> appcast.xml` and supply the test URL and its matching public key at build time. Launch Rightly and use Check for Updates to exercise both requests. Editing the signed XML should cause Sparkle to reject it. A Developer ID-signed older build, a newly signed release, and a disposable macOS session are needed to verify installation, Helper recovery, and the Finder refresh prompt end to end.
