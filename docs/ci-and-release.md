# CI, releases, and repository settings

## CI checks

`Contribution checks` runs for pushes to `main`, pull requests targeting `main`, and manual runs. The release workflow calls the same reusable checks before it builds packages.

- **Quality:** Flutter and its bundled Dart SDK are pinned to Flutter 3.50.0. CI enforces the committed `pubspec.lock`, checks formatting for every tracked Dart file, runs static analysis, and runs all Flutter tests. Analyzer errors and warnings fail the job; informational lints are reported without failing it.
- **Security:** Gitleaks scans the checked-out source tree. Its one narrow allowlist entry is the Supabase publishable key, which is intentionally embedded in the client and is not an authentication secret. OSV-Scanner checks versions in `pubspec.lock` against its public vulnerability database.
- **Dependency license inventory:** CI uploads a 30-day Markdown artifact listing locked Dart packages and top-level license/notice filenames. Missing files are reported for review; the inventory does not guess a license from filenames and is not a legal compliance determination.
- **Builds:** Linux desktop, Windows installer, and Android APK builds run for every checked push and pull request. iPhone packages are built by the tagged release workflow after the shared checks pass. Windows requires the hosted Visual Studio toolchain; iPhone requires macOS and Xcode.

The OSV check sends package identifiers and locked versions to OSV.dev; it does not upload project files or user libraries. The secret scan examines the current checkout rather than the entire Git history. Configure GitHub secret scanning or periodically run a separately reviewed history scan if historical detection is required.

Dependabot proposes GitHub Actions, Dart Pub, and Android Gradle updates as pull requests. It does not merge them. Review each dependency update, its lockfile diff, license implications, and CI results before merging. Flutter's native plugin, CocoaPods, Windows, and Linux dependency inventories are not fully represented by the Pub license artifact; review each shipped platform archive separately.

## Release process

1. Update `pubspec.yaml` and add a `CHANGELOG.md` section with `## [version] - YYYY-MM-DD`.
2. Create and push a tag such as `velocear-v1.2.0-beta.1`. Its `major.minor.patch` portion must match the app version in `pubspec.yaml`, and the changelog section must match the complete tag version.
3. A tag push validates the metadata, runs the shared CI checks, builds Linux, Windows, Android, and iPhone packages, and attaches build artifacts to the workflow run. It does **not** create a public GitHub release.
4. To publish, open **Actions → Publish Velocear**, select the release tag as the workflow ref, and explicitly set `publish` to `true`. The workflow uses the matching changelog section and generates `SHA256SUMS.txt` before creating the release. A run from a branch cannot publish.

The iPhone IPA is an unsigned SideStore preview, the Android APK is debug-signed, and the Windows installer is currently unsigned. SmartScreen can still warn about a new unsigned installer; packaging as an installer does not establish publisher reputation. Spotify and Jamendo client IDs are optional public app identifiers provided through repository variables for release builds. Never configure a Spotify client secret or other private credential as a Dart define: values embedded in a client app are public. The Audius client key is likewise treated as public client configuration.

### Reproducing CI locally

Install Flutter 3.50.0, which supplies the Dart SDK version used in CI. On Linux, install `clang`, `cmake`, `ninja-build`, `pkg-config`, GTK 3 development files, and GStreamer development packages. Windows installer builds need Visual Studio's C++ tools and NSIS 3.13. Android builds need Java 21 and an Android SDK; Apple builds need macOS, Xcode, and the required signing/import workflow.

```sh
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-fatal-infos
flutter test --reporter expanded
flutter build linux --release
flutter build windows --release
flutter build apk --release
```

For builds using Spotify or Jamendo, pass only the public client IDs as `--dart-define=SPOTIFY_CLIENT_ID=...` and `--dart-define=JAMENDO_CLIENT_ID=...`. If a CI build fails, first compare `flutter --version` and `dart --version`, then run the same failing command with the committed lockfile.

## Recommended GitHub repository settings

These settings are intentionally not changed by CI code. The repository owner should configure them in GitHub:

- Protect `main`: require pull requests, block force pushes and deletion, and require the checks **Quality (format, analyze, tests)**, **Security (secrets and known vulnerabilities)**, **Dependency license inventory**, **Build (linux)**, **Build (android)**, and **Build (windows)** before merge.
- Require at least one approval for outside contributions, dismiss stale approvals after new commits, require conversation resolution, and decide whether maintainers may bypass checks. Keep release permissions limited to maintainers.
- The existing contribution policy uses DCO `Signed-off-by` lines (`git commit -s`). The checks do not yet enforce a DCO status; if enforcement is wanted, add a dedicated required DCO check before making it a branch-protection requirement.
- Add an `official-release` GitHub Environment and configure required reviewers if a second approval is desired before the manual release job runs. The workflow already requires a maintainer to dispatch it on a tag with `publish=true`.
- Keep private vulnerability reporting enabled as described in [`SECURITY.md`](../SECURITY.md). Do not put vulnerability details in public issues.
- Enable Dependabot alerts and dependency graph where available. These settings are separate from the workflow files and must be confirmed by the repository owner.

## Licensing review limits

`tools/license_inventory.py` reports Pub package versions and the names of top-level license/notice files. It does not identify SPDX expressions, verify notice completeness, inspect every native dependency, or determine distribution compatibility. FFmpeg/ffprobe, yt-dlp, and Deno are optional runtime downloads on Linux and Windows. `packaging/bundle-audio-tools.py` contains a separate bundling path and license-copying logic; it is not called by the four-platform release workflow. The NSIS Windows installer uses zlib compression and carries the NSIS notice. The known open questions are recorded in [`release-license-audit.md`](release-license-audit.md). Do not describe the project as fully license-compliant based only on the generated inventory.
