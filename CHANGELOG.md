# Changelog

Release notes are maintained per release tag. Add a section before creating a tag, using `## [version] - YYYY-MM-DD`. The release workflow checks that the heading matches the tag and app version, then uses that section as the release notes.

## [1.1.0-beta.14] - 2026-12-04

- Adds a Windows installer with Start Menu and desktop shortcuts, per-user installation, and an uninstall entry.
- Keeps the Windows install files together and outside the app's saved music library.
- Windows preview builds remain unsigned; SmartScreen may show an unrecognized-app warning until signed builds establish reputation.

## [1.1.0-beta.12] - 2026-12-04

- Adds Audius as a fallback after the existing Archive and Jamendo sources.
- Supports Audius streaming and license-qualified offline downloads.
- Improves Android package reliability with a Maven Central mirror.
- Publishes the same core app builds for Linux, Windows, Android, and iPhone.
