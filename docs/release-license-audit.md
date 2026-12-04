# Release license audit: velocear-v1.1.0-beta.7

Audit date: 2026-12-04. This records observed files and open obligations; it is not legal certification.

## Archive inspection

All four release assets passed `sha256sum -c SHA256SUMS.txt`. Linux, Windows, Android, and iOS each contain Flutter's compressed `NOTICES.Z` (about 1.43 MB uncompressed). Every direct runtime Dart package in `pubspec.lock` appears by name in each notice file. This name check does not verify each notice's completeness or native transitive dependencies.

The Linux and Windows archives contain `audio-tools/licenses/LICENSE.txt` (GPL v3), `yt-dlp-LICENSE`, `deno-LICENSE.md`, and `Sources.txt`. They do **not** contain yt-dlp's `THIRD_PARTY_LICENSES.txt`. The source was changed after beta.7 to include that document in future packages. None of the four beta.7 archives contains DM Sans's `OFL.txt`; the source now includes it as a Flutter asset and in future desktop bundles. The archives do not include Velocear's newly adopted root GPL notice or third-party inventory because they predate those files.

The Linux FFmpeg binary reports n8.1.4-20261203, `--enable-gpl`, `--enable-version3`, and a large set of statically linked external libraries. Its complete `-buildconf` output is obtainable from the binary. `Sources.txt` links BtbN's pinned build tag (build-script commit `451e14d68f79cb7aa7916ff7f50961fc306ffb1f`) and FFmpeg n8.1.4 but does not itself supply complete corresponding source, exact dependency revisions, and build instructions. The Windows build has not been executed to compare its configuration.

The upstream [build run](https://github.com/BtbN/FFmpeg-Builds/actions/runs/47103299388) exposes a `download-cache` artifact (ID `15715654979`, about 2.26 GB) containing dependency source downloads. The artifact is currently available but GitHub Actions artifacts expire; it is not a durable source distribution for Velocear's releases. Its contents have not been independently checked against both shipped FFmpeg binaries.

## Package inventory

`pubspec.lock` at beta.7 lists 107 packages: 102 hosted package directories in the local pub cache have a top-level license file, and five are Flutter SDK packages. Linux uses `dbus` 0.7.15 under MPL-2.0 through both `file_picker_linux` and `audio_service_mpris`. The notice file states that the dbus source remains separately governed by MPL-2.0 and is not relicensed as Velocear GPL code. Exact source is available from the pinned [pub.dev package archive](https://pub.dev/api/archives/dbus-0.7.15.tar.gz); the source package includes its MPL notice. Flutter's generated `NOTICES.Z` also carries the package notice in the inspected release archives. This supports attribution and source identification, but this repository audit does not make a legal determination about distribution of the combined Linux executable. Full review of package licenses and native Gradle, CocoaPods, Windows, and Linux components remains open.

## Release blockers before a compliance claim

1. Provide complete corresponding source and build instructions for the exact GPL FFmpeg and yt-dlp executable builds, including relevant bundled components, through a distribution method that satisfies their licenses. A link to upstream repositories alone has not been assessed as sufficient.
2. Verify the pinned Deno binary's third-party notices and redistribute any required notices.
3. Rebuild and inspect new release archives containing Velocear's GPL text, the font's OFL text, yt-dlp's third-party notice, and generated Flutter notices on every platform.
4. Review the origin and license of bundled images and any copied code. The current README attribution for the turntable image does not establish provenance of every shipped image.
5. Verify the individual package and native dependency licenses and resolve any incompatibilities before asserting complete distribution compliance.

Do not silently replace published beta.7 assets. Publish a new, versioned release after these checks are resolved.
