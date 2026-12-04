# Third-party notices and distribution review

Velocear's GPL-3.0-only declaration covers original application code only. Third-party works retain their own licenses. This is an inventory based on the source tree and packaging script, not a legal compliance certification.

| Component | Version / source | Distribution | License and obligations |
| --- | --- | --- | --- |
| Flutter and Dart | Flutter 3.50.0 in CI; [Flutter](https://github.com/flutter/flutter) | Toolchain; Flutter engine/runtime included in builds | BSD-style licenses and bundled third-party notices. Generated `NOTICES.Z` is present in all four beta.7 archives. Engine and native dependency notices still need review. |
| Flutter/Dart packages | Versions pinned in [pubspec.lock](pubspec.lock), from [pub.dev](https://pub.dev/) | Resolved during build; compiled into apps | Each package has its own license. Flutter-generated `NOTICES.Z` was found in all four beta.7 archives; every direct runtime package appeared by name. Linux includes `dbus` 0.7.15 under MPL-2.0, used by file selection and MPRIS media controls. Its own license and source remain those of the upstream package; the lockfile pins its version and hash. This third-party code is not relicensed under Velocear's GPL. |
| FFmpeg/ffprobe | FFmpeg n8.1.4, BtbN GPL build 8.1; [FFmpeg](https://ffmpeg.org/) and [BtbN builds](https://github.com/BtbN/FFmpeg-Builds) | Bundled in Linux and Windows packages by [bundle-audio-tools.py](packaging/bundle-audio-tools.py) | GPL build; script extracts `LICENSE.txt`, `COPYING.GPLv3`, `COPYING.LGPLv3` when present. Verify exact configure flags, component licenses, complete corresponding source, build scripts and source offer in each published archive. |
| yt-dlp | 2026.11.23; [yt-dlp](https://github.com/yt-dlp/yt-dlp) | Bundled Linux/Windows executable | The project source is Unlicense, but the bundled Linux and Windows executables are PyInstaller builds containing GPLv3-or-later code and other components. The packaging script now includes `yt-dlp-LICENSE` and `yt-dlp-THIRD_PARTY_LICENSES.txt` for future releases. Existing release archives must be checked separately; component source availability still needs verification. |
| Deno | 2.9.8; [Deno](https://github.com/denoland/deno) | Bundled Linux/Windows executable | MIT with third-party notices. Script downloads `deno-LICENSE.md`; verify whether additional component notices and source/build material are needed. |
| DM Sans font | Version not recorded; [DM Sans](https://github.com/googlefonts/dm-fonts) | Bundled in `assets/fonts/` | SIL Open Font License; `assets/fonts/OFL.txt` is preserved. |
| Banner photo | Version not applicable; [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Turntable_spinning.jpg) | Bundled image | CC BY 3.0, credited in README. Verify that shipped image matches cited source and attribution requirements. |
| Design review attribution | [unslop](https://heydamir.design/unslop) | Attribution in README | CC BY 4.0 attribution preserved; verify any copied design assets or source separately. |
| NSIS installer runtime | NSIS 3.13; [NSIS](https://nsis.sourceforge.io/) | Compiled into the Windows setup executable; notice is also installed under `licenses/NSIS-NOTICE.txt` | zlib/libpng license. Velocear's NSIS script selects the zlib compressor, not bzip2 or LZMA. |

The packaging script records binary and source URLs in `audio-tools/licenses/Sources.txt`. Those URLs alone may not satisfy corresponding-source obligations. Before declaring releases compliant, inspect every distributed archive, its license files, source/build availability, package/plugin notices, and any externally sourced artwork or code. Files whose authorship cannot be established should not be assumed to be relicensable.

## Flutter/Dart package inventory

The lockfile contains the following resolved packages. In the local package cache, 102 hosted packages had a top-level license file; the other five are Flutter SDK packages, which are outside that cache. Presence of a file does not establish that release notices are complete. License names and shipped notice text remain **unverified** for each package; this inventory must be audited before a compliance claim. Packages are obtained through pub.dev during the build and can be compiled into release artifacts.

| Package | Locked version | Declared role | License | Project URL |
| --- | --- | --- | --- | --- |
| android_file_picker | 2.1.6 | transitive | Requires verification | https://pub.dev/packages/android_file_picker |
| args | 2.7.0 | transitive | Requires verification | https://pub.dev/packages/args |
| async | 2.13.1 | transitive | Requires verification | https://pub.dev/packages/async |
| audio_service | 0.18.19 | direct main | Requires verification | https://pub.dev/packages/audio_service |
| audio_service_mpris | 0.2.1 | direct main | Requires verification | https://pub.dev/packages/audio_service_mpris |
| audio_service_platform_interface | 0.1.3 | transitive | Requires verification | https://pub.dev/packages/audio_service_platform_interface |
| audio_service_web | 0.1.4 | transitive | Requires verification | https://pub.dev/packages/audio_service_web |
| audio_session | 0.2.4 | transitive | Requires verification | https://pub.dev/packages/audio_session |
| audioplayers | 6.8.1 | direct main | Requires verification | https://pub.dev/packages/audioplayers |
| audioplayers_android | 5.3.0 | transitive | Requires verification | https://pub.dev/packages/audioplayers_android |
| audioplayers_darwin | 6.5.0 | transitive | Requires verification | https://pub.dev/packages/audioplayers_darwin |
| audioplayers_linux | 4.3.0 | transitive | Requires verification | https://pub.dev/packages/audioplayers_linux |
| audioplayers_platform_interface | 7.2.0 | transitive | Requires verification | https://pub.dev/packages/audioplayers_platform_interface |
| audioplayers_web | 5.3.0 | transitive | Requires verification | https://pub.dev/packages/audioplayers_web |
| audioplayers_windows | 4.4.1 | transitive | Requires verification | https://pub.dev/packages/audioplayers_windows |
| boolean_selector | 2.1.2 | transitive | Requires verification | https://pub.dev/packages/boolean_selector |
| characters | 1.4.1 | transitive | Requires verification | https://pub.dev/packages/characters |
| clock | 1.1.3 | transitive | Requires verification | https://pub.dev/packages/clock |
| code_assets | 2.2.0 | transitive | Requires verification | https://pub.dev/packages/code_assets |
| collection | 1.19.1 | transitive | Requires verification | https://pub.dev/packages/collection |
| cross_file | 0.3.5+5 | transitive | Requires verification | https://pub.dev/packages/cross_file |
| crypto | 3.0.8 | direct main | Requires verification | https://pub.dev/packages/crypto |
| cupertino_icons | 1.0.9 | direct main | Requires verification | https://pub.dev/packages/cupertino_icons |
| cupertino_ui | 1.1.6 | transitive | Requires verification | https://pub.dev/packages/cupertino_ui |
| dbus | 0.7.15 | transitive | Requires verification | https://pub.dev/packages/dbus |
| fake_async | 1.3.3 | transitive | Requires verification | https://pub.dev/packages/fake_async |
| ffi | 2.2.0 | transitive | Requires verification | https://pub.dev/packages/ffi |
| ffi_leak_tracker | 0.1.2 | transitive | Requires verification | https://pub.dev/packages/ffi_leak_tracker |
| file | 7.0.1 | transitive | Requires verification | https://pub.dev/packages/file |
| file_picker | 13.3.3 | direct main | Requires verification | https://pub.dev/packages/file_picker |
| file_picker_darwin | 2.5.1 | transitive | Requires verification | https://pub.dev/packages/file_picker_darwin |
| file_picker_linux | 2.0.4 | transitive | Requires verification | https://pub.dev/packages/file_picker_linux |
| file_picker_platform_interface | 4.2.0 | transitive | Requires verification | https://pub.dev/packages/file_picker_platform_interface |
| file_picker_web | 4.2.1 | transitive | Requires verification | https://pub.dev/packages/file_picker_web |
| fixnum | 1.1.1 | transitive | Requires verification | https://pub.dev/packages/fixnum |
| flutter | 0.0.0 | direct main | Requires verification | https://pub.dev/packages/flutter |
| flutter_animate | 4.5.2 | direct main | Requires verification | https://pub.dev/packages/flutter_animate |
| flutter_cache_manager | 3.5.0 | transitive | Requires verification | https://pub.dev/packages/flutter_cache_manager |
| flutter_lints | 6.0.0 | direct dev | Requires verification | https://pub.dev/packages/flutter_lints |
| flutter_localizations | 0.0.0 | transitive | Requires verification | https://pub.dev/packages/flutter_localizations |
| flutter_shaders | 0.1.5 | transitive | Requires verification | https://pub.dev/packages/flutter_shaders |
| flutter_test | 0.0.0 | direct dev | Requires verification | https://pub.dev/packages/flutter_test |
| flutter_web_plugins | 0.0.0 | transitive | Requires verification | https://pub.dev/packages/flutter_web_plugins |
| hooks | 2.2.0 | transitive | Requires verification | https://pub.dev/packages/hooks |
| http | 1.6.0 | direct main | Requires verification | https://pub.dev/packages/http |
| http_parser | 4.1.2 | transitive | Requires verification | https://pub.dev/packages/http_parser |
| intl | 0.20.3 | transitive | Requires verification | https://pub.dev/packages/intl |
| jni | 1.1.2 | transitive | Requires verification | https://pub.dev/packages/jni |
| jni_flutter | 1.0.4+1 | transitive | Requires verification | https://pub.dev/packages/jni_flutter |
| jni_util | 1.0.0 | transitive | Requires verification | https://pub.dev/packages/jni_util |
| js | 0.7.2 | transitive | Requires verification | https://pub.dev/packages/js |
| leak_tracker | 11.0.2 | transitive | Requires verification | https://pub.dev/packages/leak_tracker |
| leak_tracker_flutter_testing | 3.0.10 | transitive | Requires verification | https://pub.dev/packages/leak_tracker_flutter_testing |
| leak_tracker_testing | 3.0.2 | transitive | Requires verification | https://pub.dev/packages/leak_tracker_testing |
| lints | 6.1.0 | transitive | Requires verification | https://pub.dev/packages/lints |
| listen | 1.0.1 | transitive | Requires verification | https://pub.dev/packages/listen |
| logging | 1.3.0 | transitive | Requires verification | https://pub.dev/packages/logging |
| matcher | 0.12.20 | transitive | Requires verification | https://pub.dev/packages/matcher |
| material_color_utilities | 0.13.0 | transitive | Requires verification | https://pub.dev/packages/material_color_utilities |
| material_ui | 1.11.0 | direct main | Requires verification | https://pub.dev/packages/material_ui |
| meta | 1.19.0 | transitive | Requires verification | https://pub.dev/packages/meta |
| objective_c | 9.6.4 | transitive | Requires verification | https://pub.dev/packages/objective_c |
| package_config | 3.0.0 | transitive | Requires verification | https://pub.dev/packages/package_config |
| path | 1.9.1 | transitive | Requires verification | https://pub.dev/packages/path |
| path_provider | 2.1.6 | direct main | Requires verification | https://pub.dev/packages/path_provider |
| path_provider_android | 2.3.1 | transitive | Requires verification | https://pub.dev/packages/path_provider_android |
| path_provider_foundation | 2.6.0 | transitive | Requires verification | https://pub.dev/packages/path_provider_foundation |
| path_provider_linux | 2.2.2 | transitive | Requires verification | https://pub.dev/packages/path_provider_linux |
| path_provider_platform_interface | 2.1.3 | transitive | Requires verification | https://pub.dev/packages/path_provider_platform_interface |
| path_provider_windows | 2.3.0 | transitive | Requires verification | https://pub.dev/packages/path_provider_windows |
| petitparser | 7.1.0 | transitive | Requires verification | https://pub.dev/packages/petitparser |
| platform | 3.2.0 | transitive | Requires verification | https://pub.dev/packages/platform |
| plugin_platform_interface | 2.1.8 | transitive | Requires verification | https://pub.dev/packages/plugin_platform_interface |
| pub_semver | 2.2.1 | transitive | Requires verification | https://pub.dev/packages/pub_semver |
| record_use | 1.1.1 | transitive | Requires verification | https://pub.dev/packages/record_use |
| rxdart | 0.28.0 | transitive | Requires verification | https://pub.dev/packages/rxdart |
| sky_engine | 0.0.0 | transitive | Requires verification | https://pub.dev/packages/sky_engine |
| source_span | 1.10.2 | transitive | Requires verification | https://pub.dev/packages/source_span |
| sqflite | 2.4.6 | transitive | Requires verification | https://pub.dev/packages/sqflite |
| sqflite_android | 2.4.6 | transitive | Requires verification | https://pub.dev/packages/sqflite_android |
| sqflite_common | 2.5.17 | transitive | Requires verification | https://pub.dev/packages/sqflite_common |
| sqflite_darwin | 2.4.6 | transitive | Requires verification | https://pub.dev/packages/sqflite_darwin |
| sqflite_platform_interface | 2.4.4 | transitive | Requires verification | https://pub.dev/packages/sqflite_platform_interface |
| stack_trace | 1.12.2 | transitive | Requires verification | https://pub.dev/packages/stack_trace |
| stream_channel | 2.1.4 | transitive | Requires verification | https://pub.dev/packages/stream_channel |
| string_scanner | 1.4.1 | transitive | Requires verification | https://pub.dev/packages/string_scanner |
| synchronized | 3.6.1+1 | transitive | Requires verification | https://pub.dev/packages/synchronized |
| term_glyph | 1.2.2 | transitive | Requires verification | https://pub.dev/packages/term_glyph |
| test_api | 0.7.14 | transitive | Requires verification | https://pub.dev/packages/test_api |
| typed_data | 1.4.0 | transitive | Requires verification | https://pub.dev/packages/typed_data |
| url_launcher | 6.3.3 | direct main | Requires verification | https://pub.dev/packages/url_launcher |
| url_launcher_android | 6.3.33 | transitive | Requires verification | https://pub.dev/packages/url_launcher_android |
| url_launcher_ios | 6.4.2 | transitive | Requires verification | https://pub.dev/packages/url_launcher_ios |
| url_launcher_linux | 3.2.3 | transitive | Requires verification | https://pub.dev/packages/url_launcher_linux |
| url_launcher_macos | 3.2.6 | transitive | Requires verification | https://pub.dev/packages/url_launcher_macos |
| url_launcher_platform_interface | 2.3.2 | transitive | Requires verification | https://pub.dev/packages/url_launcher_platform_interface |
| url_launcher_web | 2.4.3 | transitive | Requires verification | https://pub.dev/packages/url_launcher_web |
| url_launcher_windows | 3.1.6 | transitive | Requires verification | https://pub.dev/packages/url_launcher_windows |
| uuid | 4.6.0 | transitive | Requires verification | https://pub.dev/packages/uuid |
| vector_math | 2.4.3 | transitive | Requires verification | https://pub.dev/packages/vector_math |
| vm_service | 15.4.0 | transitive | Requires verification | https://pub.dev/packages/vm_service |
| web | 1.1.2 | transitive | Requires verification | https://pub.dev/packages/web |
| win32 | 6.4.0 | transitive | Requires verification | https://pub.dev/packages/win32 |
| windows_file_picker | 2.0.2 | transitive | Requires verification | https://pub.dev/packages/windows_file_picker |
| xdg_directories | 1.1.0 | transitive | Requires verification | https://pub.dev/packages/xdg_directories |
| xml | 7.1.0 | transitive | Requires verification | https://pub.dev/packages/xml |
| yaml | 3.1.4 | transitive | Requires verification | https://pub.dev/packages/yaml |

## Release audit status

The published beta.7 assets passed their published SHA-256 checksums and were inspected as recorded in [the release audit](docs/release-license-audit.md). They lack yt-dlp third-party notices and the DM Sans OFL file. Future builds now include those files and Velocear license notices. The Linux FFmpeg configuration was extracted, but complete corresponding source/build instructions remain unresolved. The Linux `dbus` MPL notice and bundled artwork provenance also require review. Do not treat this inventory as a compliance determination.
