# Velocear

A Flutter app for Linux and iPhone. Search Deezer playlists, import playlist metadata, find full-track downloads on Jamendo, and play saved audio offline. Tracks are matched by title, artist and duration within three seconds. The app also opens local MP3 files and copies them into its offline library.

## Linux

Extract the Linux archive and run `./playlist_offline` from its directory. Keep the bundled `lib` and `data` directories beside the executable. The x86-64 build uses GTK 3 and GStreamer. A GStreamer audio decoder and working audio output are required for playback.

To build from source, install Flutter 3.50 and its Linux desktop prerequisites, then run `flutter pub get` and `flutter build linux --release`.

On Windows, the published installer adds Velocear to the current user's Start Menu and Apps list, creates a desktop shortcut, and can be uninstalled from Windows Settings. Preview installers are currently unsigned, so SmartScreen may identify them as unrecognized until publisher signing and reputation are available.

## iPhone

The iOS project is included. On a Mac with Flutter 3.50 and Xcode, run `./build-altstore-ipa.sh` from the source directory. Transfer the resulting `build/PlaylistOffline.ipa` to Files on the iPhone and import it in AltStore Classic. The script builds an unsigned device app for AltStore to sign. The iOS build and on-device login need verification on Apple hardware.

## Service setup

1. Register a Spotify Web API development app and add `http://127.0.0.1:43821/callback` to its redirect allowlist. In the app, open **Service setup**, paste your Spotify client ID, then select **Connect Spotify**. Authorize in your browser and return to Playlist Offline after the browser confirms the connection. Where Spotify requires it, allowlist the account in the Spotify Developer Dashboard. Spotify requires Premium for Development Mode app owners, and limits playlist item access to playlists you own or collaborate on.
2. Add your Jamendo API client ID in **Service setup** to enable Jamendo searches. Deezer playlist search works without a key.
3. Pick a playlist or paste an `https://open.spotify.com/playlist/…` link. Choose **Download available tracks** or search for a single track. Catalogs may have sparse coverage. The app shows unmatched tracks and download errors in the playlist.
4. Tap a saved track to play it. Saved tracks and metadata are available after restarting the app. Spotify authorization is session-only.

[Spotify setup](https://developer.spotify.com/documentation/web-api/concepts/apps) · [Jamendo API](https://developer.jamendo.com/v3.0/tracks)

### Build the IPA with GitHub Actions

Put the source at the root of a GitHub repository with Actions enabled. In **Actions → Build AltStore IPA**, select **Run workflow**. When the build succeeds, download the **PlaylistOffline-IPA** artifact, unzip it, and send the IPA inside to your iPhone. This workflow uses a GitHub-hosted macOS runner and packages the device build for AltStore to sign. Usage on private repositories is subject to the account's Actions allowance.

The interface uses Flutter Animate for the staggered entrances and respects the system Reduce Motion setting.

### Preconfigure service IDs

Set GitHub repository Actions variables `SPOTIFY_CLIENT_ID` and `JAMENDO_CLIENT_ID` before running the workflow. They are embedded into the app so phone users only need to connect their Spotify account. The same names work as environment variables on a Mac with the build script, or as `--dart-define=NAME=value` arguments for Linux. Register the callback URL shown above with the Spotify app. Use the client ID, never the client secret.

### Search for public playlists

Choose Spotify or SoundCloud under **Import music**, enter a name, and tap **Search playlists**. Tap a result to import the track list or use the external-link button to open it on its service.

- Spotify search requires connecting Spotify. Public playlists appear in search, but Spotify only returns track listings for playlists you own or collaborate on.
- SoundCloud search and track imports require an API access token. Enter one in **Service setup** for the current session. Generate it using SoundCloud's developer API guide with a registered app. SoundCloud currently requires Artist Pro to register a new API app. Keep the client secret outside Playlist Offline.
- Audio downloads still come from matching Jamendo tracks.

[SoundCloud API guide](https://developers.soundcloud.com/docs/api/guide)

### Design

The interface uses DM Sans, selectable color themes, playlist artwork, a glass search bar, and a rounded navigation dock.

Design review followed unslop by [Damir Sokolovsky (@heydamir)](https://heydamir.design/unslop), licensed under CC BY 4.0. DM Sans is distributed under the SIL Open Font License included in assets/fonts/OFL.txt.

Banner photo: [Turntable spinning](https://commons.wikimedia.org/wiki/File:Turntable_spinning.jpg) by Tengilorg, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). The app crops the photo to fit the banner.

## Velocear downloads

The static download site lives in `website/`. It shows new Velocear releases as soon as the Linux archive, iPhone IPA, and checksums are all published. Tag a release with `velocear-v...` to start the packaging workflow. Preview builds are marked as such on the site.

## Open-source development

Velocear's original application code is offered under [GPL-3.0-only](LICENSE), subject to the separate licenses of bundled tools, packages, fonts, and images described in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). License and corresponding-source questions remain under review.

Contributions are welcome. [Report a bug or suggest a feature](https://github.com/zeotyx/playlist-offline/issues/new/choose), then follow [CONTRIBUTING.md](CONTRIBUTING.md) to submit a pull request. Read [GOVERNANCE.md](GOVERNANCE.md) for official project decisions, [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) for community expectations, and [SECURITY.md](SECURITY.md) for private vulnerability reporting. Official releases appear on the [repository Releases page](https://github.com/zeotyx/playlist-offline/releases) and are linked from the Velocear website; fork builds should identify themselves as unofficial under [TRADEMARKS.md](TRADEMARKS.md).
