# Distributing MarkupMatic for Apple silicon

The direct download targets produce a DMG with an Applications shortcut, a ZIP containing the same app, and `SHA256SUMS.txt`. A notarized release also includes a signed `appcast.xml`. Both targets check the signature, icon, licenses and arm64 executables in the mounted DMG and unpacked ZIP. They leave your development app alone. Neither target publishes to GitHub.

## Update channels

Only direct downloads link [Sparkle](https://sparkle-project.org/documentation/). The build verifies the pinned distribution checksum and embeds the Apple silicon framework and helpers. The ad hoc preview keeps update checks disabled. A Developer ID release adds the feed URL and public key before code signing. The Mac App Store target compiles separately and sends users to the App Store for updates.

Publish `appcast.xml` alongside the two packages and checksum manifest on every stable GitHub release. GitHub's [latest asset URL](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases) serves the feed. The signed feed names the exact versioned DMG. Sparkle verifies the feed, app identifier and archive signature before extraction. Keep the signed XML bytes unchanged. A new build must have a higher `CFBundleVersion`, which Sparkle uses to compare versions.

The pinned public key lives in `Resources/SparklePublicKey.txt`. Keep its private counterpart in Keychain under the account matching the bundle identifier and in the protected release environment. Keep a secure backup. This configuration rejects unsigned feeds even after prolonged failures. Losing the key can require a manual reinstall. For a fork, set your own bundle identifier and release URLs, generate a new [Sparkle key pair](https://sparkle-project.org/documentation/#3-segue-for-security-concerns), and replace only the public key in source.

## GitHub Actions

A push to `main` or a pull request runs the release guard tests, optimized Swift tests and `make package` on a GitHub-hosted Apple silicon Mac. These runs use read-only repository permissions and need no signing credentials.

### Stage a draft

1. Merge the intended release into `main`. For a new version, change `CFBundleShortVersionString` and increment `CFBundleVersion` in `Resources/Info.plist`. Use a new three-part version for every published release.
2. In **Actions → Build and release → Run workflow**, choose `main` and enter the exact version without a `v` prefix. The equivalent CLI command is `gh workflow run ci.yml --ref main -f version=1.2.3` with the version replaced.
3. Review the run's commit and workflow changes before approving the **release** deployment. The build transfers only its ad hoc ZIP as an Actions artifact. Anyone with access to workflow artifacts can download that preview for seven days.
4. After approval a separate Mac verifies the artifact, assembles the tested executable and icon with a fresh copy of the pinned framework, signs the app and DMG, and submits the DMG to Apple. It validates the tickets and Gatekeeper assessments and deletes its temporary signing Keychain. A separate step signs the stapled DMG and feed with Sparkle. The workflow stages a **draft** and verifies all four uploaded digests.
5. Open **Releases**, review the draft and test a fresh download before choosing **Publish release**. Publishing makes the downloads and the public identity in their signatures visible to everyone.

The release job checks the tip of `main` before signing and again before uploading. It stops if the commit changed, or if the version already has a tag or release. A partial upload may leave a draft. Inspect it before retrying. The workflow never replaces existing assets or publishes a release automatically.

### If GitHub cannot assign a Mac

When GitHub cancels a queued job before the first step, re-run the failed job. For a new manual run, choose another Apple silicon image in **Run workflow** or pass `-f image=xcode-27` or `-f image=macos-15`. Pushes and pull requests use `macos-26` by default. Set the repository variable `CI_MACOS_IMAGE` to one of those alternate labels to switch the default for CI. Only these three standard hosted images are allowed.

### Configure a repository

In **Settings → Environments**, create `release`, require a trusted reviewer, disable administrator bypass, and allow deployments only from the branch `main`. A solo maintainer who starts and reviews releases must allow self-review. Keep these values in **environment secrets**. Pull requests must never have access to them.

| Secret | Value |
| --- | --- |
| `SIGNING_P12_BASE64` | Base64 of a password-protected PKCS#12 containing the single Developer ID Application identity and its Apple intermediate |
| `SIGNING_P12_PASSWORD` | Password for that export |
| `NOTARY_KEY_BASE64` | Base64 of an App Store Connect Team API key file with Developer access |
| `NOTARY_KEY_ID` | API key ID |
| `NOTARY_ISSUER_ID` | Issuer ID for the Team key |
| `SPARKLE_PRIVATE_KEY` | Sparkle’s Base64 signing key matching the pinned public key. Supply the value directly, without a second Base64 encoding. |

Keep the originals in secure storage. Use the [GitHub environment settings](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments) or `gh secret set --env release` with values on standard input. Update the matching environment secrets when rotating credentials. Use the local steps below if the environment is unavailable.

## Local preview

Run `make test` and `make package` on a Mac with Xcode. The output is in `.build/dist/<version>-preview/`. The app has an ad hoc signature. Label these downloads as previews and disclose the absence of Apple notarization. [Gatekeeper can block downloaded previews](https://support.apple.com/en-us/102445).

After packaging, run `bash Scripts/TestUpdates.sh` with Xcode selected. A temporary key signs the preview and a test feed. A disposable older client checks the signed feed on localhost and rejects a modified copy. This check uses separate preferences and never installs the sample update.

## Local signed direct download

Update `CFBundleShortVersionString` and increment `CFBundleVersion` in `Resources/Info.plist` for a new release. Keep signing keys and [notarization credentials](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) in the local Keychain. Set `DEVELOPER_ID` and `NOTARY_PROFILE` in the local shell environment. Keep their values out of tracked files, public logs and release notes.

```sh
make test
make notarize
```

This target enables the hardened runtime, signs the app and disk image with secure timestamps, and submits the DMG to Apple. The script staples the DMG and the app for the ZIP, validates both tickets and checks the app with `syspolicy_check`. It stops on failure.

Before publishing, inspect the [public signing identity embedded in the app](https://developer.apple.com/documentation/technotes/tn3161-inside-code-signing-certificates) with `codesign --display -vvv MarkupMatic.app`. Anyone who downloads a signed app can inspect this information.

After a successful run, check the files in `.build/dist/<version>/` with `shasum -a 256 -c SHA256SUMS.txt`. Test a fresh download on a second Mac before promoting a release. Attach the DMG, ZIP, `appcast.xml` and checksums to a GitHub release for the exact source commit. Keep preview and notarized releases separate.

## Local Mac App Store build

Use a current Xcode installation and an explicit App ID matching `CFBundleIdentifier`. You need an Apple Distribution identity, a Mac Installer Distribution identity, and a [Mac App Store Connect profile](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/) authorizing the app and signing certificate. Keep the profile outside the repository. Set `APP_STORE_TEAM_ID` and `APP_STORE_PROFILE` (the path to that profile) in your local shell.

1. For each new upload, increment `CFBundleVersion` in `Resources/Info.plist`. Match `CFBundleShortVersionString` to the draft macOS version in App Store Connect.
2. Run `make test` and `make appstore`. The build compiles the icon catalog, signs the sandboxed app, creates a signed installer, and checks the installer payload and symbol UUID. It does not install, upload, or submit anything.
3. Keep the installer, matching dSYM archive and checksums in `.build/appstore/<version>/<build>/` together. Copy them to private storage before cleaning the build directory. These files are for Apple distribution and crash diagnosis. Keep them out of GitHub releases.
4. Validate the installer and [upload it to App Store Connect](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/) using Apple’s tools. Check the build after processing and select it in the version draft. Review the screenshots, support and privacy links, App Privacy answers, pricing, storefront availability and release setting before submitting for App Review.

The GitHub release workflow uses Developer ID signing. It has no access to the Mac App Store distribution identities or provisioning profile.
