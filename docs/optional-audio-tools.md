# Optional desktop audio tools

Linux and Windows x64 release archives contain the core app. Velocear can start, play local music, and use direct audio and supported catalog downloads without installing desktop tools. Settings → Optional audio tools shows what is installed. Download fallback and alternate recording lookup can request yt-dlp, Deno, and FFmpeg. Beat analysis and volume leveling use FFmpeg. Android and iOS continue to use their existing catalog and playback paths.

| Upstream download | Linux x64 | Windows x64 |
| --- | ---: | ---: |
| FFmpeg and ffprobe | 62.4 MB | 197.5 MB |
| yt-dlp | 41.2 MB | 23.6 MB |
| Deno | 42.0 MB | 42.9 MB |
| All optional downloads | 145.5 MB | 264.1 MB |

These are decimal megabytes from the pinned upstream release assets. Installed tools are stored separately from app and library files. Linux needs `tar`, XZ support and `unzip`; Windows uses the system `tar.exe`. Existing bundled tools remain usable for legacy installs. Managed downloads use the release packaging SHA-256 pins, validate the executable versions, extract only named members to controlled paths, and stage installation before moving it into place.

When updating tool versions, update the runtime pins and sizes, the legacy packaging pins, and the notice inventory together. Recheck upstream URLs and SHA-256 digests, then exercise installation on both desktop platforms.

## Package measurements

| Platform | Published beta.7 | Core archive measured here | Reduction |
| --- | ---: | ---: | ---: |
| Linux | 232.16 MB | 11.10 MB (local release build) | 95.2% |
| Windows | 214.22 MB | 14.07 MB (beta.7 repacked without the tool directory) | 93.4% on the repack |
| Android | 55.37 MB | New package unmeasured | — |
| iOS | 8.34 MB | New package unmeasured | — |

The expanded Linux core occupies about 27.3 MB. The Windows repack expands to about 33.3 MB, and the four executables in the original Windows archive total 457.4 MB expanded. The optional download sizes are transfer sizes. Installing the tools expands the disk footprint again. The original Android APK includes ARM64, ARMv7, and x86-64 native libraries. The universal APK remains the default download.
