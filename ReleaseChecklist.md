# openPod build 15 review

The design targets iPhone Duo. The project still declares iPhone as its device family. Check the [processed build](https://developer.apple.com/help/app-store-connect/manage-builds/view-builds-and-metadata) before release. If strict Duo exclusivity is required, hold distribution until Apple confirms a supported filter. See [required device capabilities](https://developer.apple.com/support/required-device-capabilities/).

## Before submission

- Confirm BBC authorization for third-party streaming and available territories. Keep evidence for review alongside licenses for the three demo tracks. The only demo radio entry is United Kingdom → BBC World Service. It streams directly from the provider. See [BBC partners](https://wspartners.bbc.com/faq).
- Review the player wheel, device-shaped icon and store artwork for similarity to Apple products under [guideline 5.2](https://developer.apple.com/app-store/review/guidelines/#intellectual-property).
- Test live audio on device over cellular and Wi-Fi, screen lock, interruptions, background audio, track endings, station failures, fold transitions, VoiceOver and offline launch. Test all eligible devices before distribution.
- Verify retention and deletion practices with hosting providers. Match privacy disclosures and translations to actual logging, the first-run demo, direct streams and optional history sync. Check the Xcode privacy report.
- Validate the archive in Xcode. Check signing, supported devices, age rating, export compliance, content rights, contact details, localized metadata and [screenshot sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications). Supply working review credentials privately in App Store Connect and recheck availability before review.
