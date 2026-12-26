# openPod feature guide

Open **Settings** on the cover display or **Gear** on the inside display. Server settings appear after you connect to Navidrome.

On first launch, watch the click wheel select a song and open Track tools. Unfold iPhone Duo when prompted to continue on the inside display, or tap Skip to connect directly. Use Settings → Support → Show demo to see it again. The demo uses a separate public library. Its favorites, playlists and ratings reset when it closes. Under Settings → Theme → Appearance choose System (the default), Light or Dark. Settings → Support → Rate openPod opens the review page on App Store installations. Version, privacy and license details are at the bottom of Settings.

## Play and discover

Tap the playing song title or long-press a song on the front screen (or long-press the center wheel button on a song or while it plays), or long-press a song inside. Each action opens **Track tools**. Tap a rating from one to five stars. Tap the same rating to clear it. Hearts still control favorites.

Choose **Lyrics**, then **Show lyrics**. Timed lines follow playback and tapping a timed line seeks within the current song. Untimed text is static. Artist details, artwork, related songs, and similar artists depend on server metadata and plugins. Opening artist details can request the supplied HTTPS artwork URL. Tap a similar artist to search your library.

**Radio** and **Settings → Sync & playlists** group stations by two-letter country prefixes. For example, DE_Deutschlandfunk [Culture, News] appears under Germany as Deutschlandfunk with separate Culture and News tags. Stations without a country prefix stay on the main list. Both HTTPS and HTTP streams play; HTTP radio streams are unencrypted and cannot be verified. Radio is excluded from track history and ratings. Stations that send ICY metadata show the current song or program on the front screen, inside the radio list, and on the lock screen. Long-press a station on the front screen or tap its heart inside to mark it as a favorite; all saved stations appear in **Radio → Favorites** above the country list. Favorites are saved separately for each server account. Tap the heart on the radio now-playing screen to toggle the current station.

Long-press the wheel **Previous** or **Next** buttons (or the inside round buttons) to seek backward or forward through the current track.

## Shortcuts

Connect openPod to your Navidrome server, then open the Shortcuts app on your iPhone.

1. Create a shortcut and search for **openPod** in the action picker.
2. Choose **Play Song** or **Play Radio Station**. Select a song or station from your library. Station names omit country prefixes and tags, and favorites appear first.
3. Save the shortcut and tap it to test playback. If you change servers or accounts, select the item again. For songs, also check the selected music library.

The [website examples](https://open-pod.de/#shortcuts) play items from the public demo library in your browser. They do not invoke Siri. Direct Siri voice commands have not been verified on a physical iPhone.

To start radio after an alarm, use Shortcuts → Automation → Alarm → Is Stopped. Pick the alarm, choose Run Immediately and add the saved shortcut. Keep a normal alarm sound in Clock. Radio playback depends on the network, the station and media volume. Unlock the iPhone once after restarting it so openPod can read the saved login.

## Playback and sync

- **Wi-Fi** defaults to 320 kbps MP3 and **Cellular / other** to 160 kbps MP3. Choose Original for untranscoded audio. Lossless playback needs a lossless source and a supported codec. Compatible tracks can stream directly. For a converted stream, openPod buffers the complete track in a temporary file before playback so the player can seek reliably. This can delay the start of longer tracks.
- **ReplayGain** uses track gain when available and limits the player volume to its maximum. It cannot boost beyond that limit.
- **Preload next song** queues the next file in advance for gapless playback. Network delays, codecs, repeat boundaries and encoder padding can still produce gaps.
- **Repeat** lets you repeat a single song or the whole queue. With repeat off, playback stops at the end of the last song. The sleep timer pauses playback after the chosen interval.
- **Sync play history** is off by default. When enabled it submits a play at half the song or four minutes, whichever is earlier. Offline submissions are not retried. The most recent local track and approximate position can be resumed from Settings after relaunch.
- **Save queue to Navidrome** asks before replacing the server queue. On a second device, select **Resume saved queue** to start at the stored position. Sync is manual. Duplicate copies of a song can resume at the first matching ID.
- **Bookmark current position** saves a position to Navidrome. Load bookmarks, tap a title to resume, or swipe to delete.

## Offline use

Long-press a song inside or use Track tools to download the original file. Long-press an album or artist on the front screen and choose **Download locally**, or long-press an album or artist name in the inside browser and choose **Download album locally** / **Download artist locally**, to download all of its songs. The same long-press menus can add every song from an album or artist to an existing playlist or create a new playlist for them. Downloads require Wi-Fi by default. Open **Browse → Downloads** or the inside **Downloads** source to play. Swipe a download in Settings to remove it. Downloads are account-specific, persist across sign-out, and are separate from the temporary cache. Delete unwanted files before disconnecting. Original files need a device-compatible format.

Optional caching requests a 320 kbps MP3 copy on Wi-Fi once a streamed track reaches the play threshold. This adds network traffic. Cached copies can be evicted. Original quality bypasses the MP3 cache. Clear the cache in Settings without removing downloads.

## Library and appearance

Use the server section to select a library for supported browsing requests. Playlists and queues are account-wide. Automatic refresh applies while the inside Navidrome source is open. Pick a default table sort, cover size, LCD color, wheel sensitivity and haptic intensity. Enable Vibration under iPhone Settings → Accessibility → Touch.

Use **+** beside Playlists to create one and long-press a song, album or artist to add them. An empty playlist shows a hint to browse a track, album or artist and add it. In **Settings → Sync & playlists → Manage playlists**, open a list to rename, reorder, remove entries or delete it. Save changes explicitly. Editing requires server permission. Test edits on a disposable playlist before editing a shared list.
