# Distributing MarkupMatic for Apple silicon

The two targets produce a DMG with an Applications shortcut, a ZIP containing the same app, and `SHA256SUMS.txt`. Both check the app signature, the embedded icon and license, and the architecture of the executables in the mounted DMG and unpacked ZIP. They leave your development app alone. Neither target publishes to GitHub.

## Local preview

Run `make test` and `make package` on a Mac with Xcode. The output is in `.build/dist/<version>-preview/`. The app has an ad hoc signature. Label these downloads as previews and disclose the absence of Apple notarization. [Gatekeeper can block downloaded previews](https://support.apple.com/en-us/102445).

## Signed direct download

Update `CFBundleShortVersionString` and increment `CFBundleVersion` in `Resources/Info.plist` for a new release. Keep signing keys and [notarization credentials](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) in the local Keychain. Set `DEVELOPER_ID` and `NOTARY_PROFILE` in the local shell environment. Keep their values out of tracked files, public logs and release notes.

```sh
make test
make notarize
```

This target enables the hardened runtime, signs the app and disk image with secure timestamps, and submits the DMG to Apple. The script staples the DMG and the app for the ZIP, validates both tickets and checks the app with `syspolicy_check`. It stops on failure.

Before publishing, inspect the [public signing identity embedded in the app](https://developer.apple.com/documentation/technotes/tn3161-inside-code-signing-certificates) with `codesign --display -vvv MarkupMatic.app`. Anyone who downloads a signed app can inspect this information.

After a successful run, check the packages in `.build/dist/<version>/` with `shasum -a 256 -c SHA256SUMS.txt`. Test a fresh download on a second Mac before promoting a release. Attach the DMG, ZIP and checksums to a GitHub release for the exact source commit. Keep preview and notarized releases separate.
