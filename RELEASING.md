# Distributing MarkupMatic for Apple silicon

The two targets produce a DMG with an Applications shortcut, a ZIP containing the same app, and `SHA256SUMS.txt`. Both check the app signature, the embedded icon and license, and the architecture of the executables in the mounted DMG and unpacked ZIP. They leave your development app alone. Neither target publishes to GitHub.

## Local preview

Run `make test` and `make package` on a Mac with Xcode. The output is in `.build/dist/<version>-preview/`. The app has an ad hoc signature. Label these downloads as previews and disclose the absence of Apple notarization. [Gatekeeper can block downloaded previews](https://support.apple.com/en-us/102445).

## Set up a personal signing identity once

1. [Enroll in the Apple Developer Program](https://developer.apple.com/programs/enroll/) as an individual using your personal Apple Account with two-factor authentication. Complete Apple's identity checks, agreement and membership purchase. If you're already a member, use your existing individual membership.
2. In **Xcode → Settings → Accounts**, select your personal account and paid team. Under **Manage Certificates**, use **+** to create a [Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates) if you don't already have one. This signs Mac apps for direct downloads. You can reuse that identity across your Mac apps.
3. Run `security find-identity -v -p codesigning` to find the exact certificate name. Keep its private key in Keychain. Never commit certificate exports, API keys or passwords.
4. Run `xcrun notarytool store-credentials "personal-mac"` in Terminal. Follow the prompts to save a [notarization profile in Keychain](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow). For Apple Account authentication use the team ID and an [app-specific password](https://support.apple.com/en-us/102654). Enter the password only at the secure prompt.

## Signed direct download

Update `CFBundleShortVersionString` and increment `CFBundleVersion` in `Resources/Info.plist` for a new release. Run the following from the checkout you plan to tag. Replace the example identity with your exact certificate name.

```sh
make test
make notarize \
  DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" \
  NOTARY_PROFILE="personal-mac"
```

This target enables the hardened runtime, signs the app and disk image with secure timestamps, and submits the DMG to Apple. Apple issues tickets for the disk image and its app. The script staples the DMG and the app for the ZIP, validates both tickets and checks the app with `syspolicy_check`. It stops on failure. Use the submission ID from the output to inspect Apple's report with `xcrun notarytool log <submission-id> --keychain-profile personal-mac`.

After a successful run, check the packages in `.build/dist/<version>/` with `shasum -a 256 -c SHA256SUMS.txt`. Test a fresh download on a second Mac before promoting a release. Attach the DMG, ZIP and checksums to a GitHub release for the exact source commit. Keep preview and notarized releases separate.
