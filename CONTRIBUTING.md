# Contributing to Velocear

Thanks for helping improve Velocear. Contributions are reviewed by the project lead; submitting a pull request does not guarantee acceptance.

## Start here

1. Search existing [issues](https://github.com/zeotyx/playlist-offline/issues). Open an issue before a significant change so the approach can be discussed.
2. Fork [the repository](https://github.com/zeotyx/playlist-offline), then clone your fork: `git clone https://github.com/YOUR_NAME/playlist-offline.git`.
3. Create a branch: `git switch -c fix/short-description`.
4. Install Flutter 3.50.0 and the platform prerequisites. On Linux, install GTK 3, CMake, Ninja, Clang, pkg-config, and GStreamer development packages. Run `flutter pub get --enforce-lockfile` in the repository root.
5. Run locally with `flutter run -d linux` (or an available Flutter device). For release builds, see [README.md](README.md).
6. Run `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-fatal-infos`, and `flutter test --reporter expanded` before submitting. See [`docs/ci-and-release.md`](docs/ci-and-release.md) for all CI checks, reproducible build commands, release steps, and recommended repository settings.
7. Commit with a DCO sign-off: `git commit -s -m "Describe the change"`. This adds a `Signed-off-by: Name <email>` line. Use an email associated with your GitHub account or its no-reply address. The sign-off certifies that you have the right to submit your contribution under this project's license; see the [Developer Certificate of Origin 1.1](https://developercertificate.org/).
8. Push your branch and open a pull request against the official repository. Explain the problem, your changes, and checks performed. Respond to review feedback.

Keep pull requests focused and avoid unrelated refactoring. Add tests where appropriate and screenshots for UI changes. Document new dependencies and their licenses. Do not submit copyrighted material without authorization. Do not add tracking, advertising, or hidden data collection.

Changes to playback, downloading, packaging, security, and service integrations need particular care. Maintainers may ask for revisions or decline changes. For security reports, use [SECURITY.md](SECURITY.md) rather than a public issue. Follow the [Code of Conduct](CODE_OF_CONDUCT.md).
