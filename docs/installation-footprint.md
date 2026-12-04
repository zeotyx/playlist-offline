# Installation footprint

Baseline measured from the public beta 14 assets. All four SHA-256 values matched the release manifest. Expanded sizes are archive entry totals, before storage allocation, app data, or caches. The Windows NSIS listing excludes the generated uninstaller, and the Android total describes the universal archive rather than the footprint reported by Android Settings.

| Platform | Download bytes | Expanded payload bytes |
| --- | ---: | ---: |
| Linux x64 | 11,110,156 | 27,327,123 |
| Windows x64 | 14,198,482 | 33,714,497 |
| Android universal | 55,882,056 | 56,464,184 |
| iPhone | 8,430,957 | 19,882,007 |

Flutter and compiled app code dominate every package. In the universal APK, the three architecture copies of these two libraries account for 54,507,484 expanded bytes. Desktop optional tools were already outside the beta 14 installer. Their pinned downloads total 145,534,780 bytes on Linux and 264,092,678 bytes on Windows. Those are transfer sizes. The current expanded footprint of the pinned tools has not been measured.

The ARM64 APK is an alternative for compatible Android devices. The universal APK remains available for existing devices and emulators. Device storage and the size of the new artifact must be measured from a build before making a savings claim.
