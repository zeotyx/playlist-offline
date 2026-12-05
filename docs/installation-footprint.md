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

## Tool lifecycle verification

The installer keeps each approved tool version in its own folder. Settings shows the installed version and offers an explicit update when the app has a different pinned version. The installer verifies the release archive and executable versions, then writes a manifest and atomically promotes the staged folder. A cancelled or failed update preserves the previous version. The app verifies the selected managed executables against the manifest before using them. Existing beta 14 tool files use hashes derived from the verified upstream archives and remain outside the new removal controls.

Removal is limited to complete, recognized managed folders. The app checks for unexpected files and holds a tool lock while a process uses the selected binaries. Startup retries cleanup of interrupted downloads in the managed staging directory. A missing executable or malformed manifest invalidates that version, and an older valid version can still be selected. If an invalid folder occupies the pinned destination, it is retained for inspection and the installer reports the conflict. Mobile builds do not run these desktop utilities.

| Tool group | Linux installed bytes, including manifest | Windows executable bytes |
| --- | ---: | ---: |
| FFmpeg and ffprobe | 350,911,655 | 335,648,256 |
| yt-dlp | 41,184,191 | 23,627,865 |
| Deno | 96,056,110 | 98,081,568 |
| Total | 488,151,956 | 457,357,689 |

Linux sizes come from the live install test. Windows sizes come from the named entries inside the checksum-verified archives and do not include manifests or the filesystem allocation overhead. The tools do not add to the initial download. Retaining a previous installed version during an update adds to the on-disk footprint until it is removed.

## Measured draft artifacts

[Verification build](https://github.com/zeotyx/playlist-offline/actions/runs/47466382480) at `72c70fc` produced all five assets without publishing a release. None contains FFmpeg, ffprobe, yt-dlp, or Deno.

| Artifact | Download bytes | Expanded payload bytes | Expanded bytes with all desktop tools | Main native binaries |
| --- | ---: | ---: | ---: | --- |
| Linux x64 | 11,143,439 | 27,409,043 | 515,560,999 | Flutter GTK engine, compiled Dart app, GStreamer player plugin |
| Windows x64 | 14,231,571 | 33,763,649 | 491,121,338 plus manifests and generated uninstaller | Flutter engine, compiled Dart app, Visual C++ runtime, player plugin |
| Android universal | 55,882,056 | 56,464,184 | 56,464,184 | Flutter engine, compiled Dart app and JNI libraries for ARM64, ARMv7 and x86-64 |
| Android ARM64 | 19,535,293 | 20,183,840 | 20,183,840 | Same native components for ARM64 only |
| iPhone IPA | 8,432,330 | 19,898,519 | 19,898,519 | Flutter and App frameworks |

The ARM64 APK saves 36,346,763 bytes (65.0%) in transfer size versus the universal APK. The universal APK remains available. Linux, Windows and iOS grew slightly compared with beta 14. Expanded footprints are payload sums, excluding filesystem allocation, app data and caches. Windows tool binaries were inspected but were not executed as part of this measurement.

The pull request's Linux, Windows and Android builds passed. The verification run built all packages and skipped publication. The local suite passed 54 tests with the opt-in live test skipped, and a separate Linux run passed all 10 tool tests with live installation enabled. Flutter analysis reported informational findings only. The Windows app installer passed its install/uninstall smoke check; no physical mobile device was used.
