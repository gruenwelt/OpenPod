# openPod

A SwiftUI player for iPhone Duo and Navidrome. Use the click wheel on the cover, then unfold the phone to browse artists, albums and songs side by side. The two screens share a queue, volume, favorites and Track tools.

[Website and demo](https://open-pod.de/#demo) · [Guide](Guide.md) · [Privacy](https://open-pod.de/privacy.html) · [Support](https://open-pod.de/support.html)

## Build

Open `OpenPod.xcodeproj` in Xcode and run the OpenPod scheme on an iPhone simulator. The project targets iOS 17 and later and uses Apple frameworks without package dependencies. For a device build, select your signing team. Use your own registered bundle identifier for a fork.

## Listen

The first launch offers a guided preview using openPod’s public sample library. Skip it at any time or replay it from Settings → Support → Show demo. The preview does not use your personal library or credentials.

Connect to Navidrome with your server URL, username and password. Include any base path in the URL. Use HTTPS with a trusted certificate. Plain HTTP is supported for private IPv4 addresses and local hosts on trusted networks. Use HTTPS for internet radio. Plain HTTP is unencrypted and can be blocked by iOS. Keep authentication tokens and signed URLs out of shared logs.

Turn the wheel to scroll. Press the center to select or MENU to go back. On Now playing the wheel adjusts playback volume. Hold a song on either screen for Track tools. Browse → Downloads shows local copies. Settings → Disconnect removes your saved login.

The app follows the system appearance and language by default. It includes Arabic, Danish, Dutch, English, French, German, Indonesian, Italian, Japanese, Korean, Malay, Norwegian Bokmål, Brazilian Portuguese, Russian, Simplified Chinese, Spanish, Swedish, Ukrainian and Vietnamese.
