import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';

const _pins = {
  'linux': [
    (
      'https://github.com/BtbN/FFmpeg-Builds/releases/download/autobuild-2026-12-03-12-48/ffmpeg-n8.1.4-linux64-gpl-8.1.tar.xz',
      'e832b4561680cc0980dbeac8f02c6dcdb5a1a5f97ae8f9ea689df280603bc826',
    ),
    (
      'https://github.com/yt-dlp/yt-dlp/releases/download/2026.11.23/yt-dlp_linux',
      '249ddb058234276bc449b9cd9492aad9f133bda5923c61a9e39983ae114ef17d',
    ),
    (
      'https://github.com/denoland/deno/releases/download/v2.9.8/deno-x86_64-unknown-linux-gnu.zip',
      'e890975bc2549807bbcc0b584ffafda72cc7c93349dd99c80483dd784f6c4609',
    ),
  ],
  'windows': [
    (
      'https://github.com/BtbN/FFmpeg-Builds/releases/download/autobuild-2026-12-03-12-48/ffmpeg-n8.1.4-win64-gpl-8.1.zip',
      'c20a76695d3f14e1a2fb5923782522d58ebda1937ec97c077ae39a5b388aa517',
    ),
    (
      'https://github.com/yt-dlp/yt-dlp/releases/download/2026.11.23/yt-dlp.exe',
      '622ed48023cac1daa52a3bf3a6ac38f03514de214b5f0fa069389fd0f6d17e5c',
    ),
    (
      'https://github.com/denoland/deno/releases/download/v2.9.8/deno-x86_64-pc-windows-msvc.zip',
      'cba84b26e0df5ae7f74fc66b86a95b866872a86292ebd84fa1e959927edd93bf',
    ),
  ],
};

class ToolInstallControl {
  ToolInstallControl({this.onProgress});

  final void Function(int received, int? total)? onProgress;
  bool _cancelled = false;
  void Function()? _abort;

  void cancel() {
    _cancelled = true;
    _abort?.call();
  }

  void _check() {
    if (_cancelled) throw const ToolInstallCancelled();
  }
}

class ToolInstallCancelled implements Exception {
  const ToolInstallCancelled();
}

class ToolManager {
  ToolManager(this.root);
  final Directory root;
  final _pending = <int, Future<void>>{};
  static const tools = [
    ['ffmpeg', 'ffprobe'],
    ['yt-dlp'],
    ['deno'],
  ];
  static const versions = ['8.1.4', '2026.11.23', '2.9.8'];
  static const _downloadBytes = {
    'linux': [62387652, 41184064, 41963064],
    'windows': [197547341, 23627865, 42917472],
  };
  static int downloadBytes(int group) =>
      _downloadBytes[Platform.operatingSystem]?[group] ?? 0;
  static bool get supported =>
      Abi.current() == Abi.linuxX64 || Abi.current() == Abi.windowsX64;
  String get suffix => Platform.isWindows ? '.exe' : '';
  Directory directory(int group) =>
      Directory('${root.path}/${tools[group].first}-${versions[group]}');
  String? locate(String name) {
    final group = tools.indexWhere((items) => items.contains(name));
    if (group < 0) return null;
    final managed = File('${directory(group).path}/$name$suffix');
    if (managed.existsSync()) return managed.path;
    final legacy = File(
      '${File(Platform.resolvedExecutable).parent.path}/audio-tools/$name$suffix',
    );
    return legacy.existsSync() ? legacy.path : null;
  }

  bool ready(int group) => tools[group].every((name) => locate(name) != null);

  static Future<void> verifyChecksum(File archive, String expected) async {
    final actual = await sha256.bind(archive.openRead()).first;
    if (actual.toString() != expected) {
      throw const FormatException(
        'Tool checksum does not match the pinned release.',
      );
    }
  }

  Future<void> install(int group, {ToolInstallControl? control}) =>
      _pending.putIfAbsent(
        group,
        () => _install(group, control).whenComplete(() {
          _pending.remove(group);
        }),
      );

  Future<void> _install(int group, ToolInstallControl? control) async {
    control?._check();
    if (!supported)
      throw UnsupportedError('Tool downloads require x64 Linux or Windows.');
    if (ready(group)) return;
    await root.create(recursive: true);
    final staging = await root.createTemp('install-');
    final payload = await Directory('${staging.path}/payload').create();
    final archive = File('${staging.path}/download');
    final (url, expected) = _pins[Platform.operatingSystem]![group];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      control?._abort = () => client.close(force: true);
      control?._check();
      var uri = Uri.parse(url);
      HttpClientResponse? response;
      for (var hop = 0; hop < 6; hop++) {
        if (uri.scheme != 'https' ||
            ![
              'github.com',
              'release-assets.githubusercontent.com',
              'objects.githubusercontent.com',
            ].contains(uri.host)) {
          throw const FormatException('Unexpected tool download host.');
        }
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        response = await request.close().timeout(const Duration(seconds: 30));
        if (!response.isRedirect) break;
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>().timeout(const Duration(seconds: 30));
        if (location == null)
          throw const FormatException('Invalid download redirect.');
        uri = uri.resolve(location);
      }
      if (response?.statusCode != 200) {
        throw HttpException(
          'Tool download returned HTTP ${response?.statusCode}.',
        );
      }
      var received = 0;
      final stream = response!;
      final total = stream.contentLength;
      control?.onProgress?.call(0, total < 0 ? null : total);
      final sink = archive.openWrite();
      try {
        await sink.addStream(
          stream.timeout(const Duration(seconds: 30)).map((bytes) {
            control?._check();
            received += bytes.length;
            if (received > 350 * 1024 * 1024)
              throw const FormatException(
                'Tool archive exceeds the download limit.',
              );
            control?.onProgress?.call(received, total < 0 ? null : total);
            return bytes;
          }),
        );
      } finally {
        await sink.close();
      }
      await verifyChecksum(archive, expected);
      for (final name in tools[group]) {
        control?._check();
        final target = File('${payload.path}/$name$suffix');
        if (group == 1) {
          await archive.copy(target.path);
        } else {
          await _extract(archive, target, '$name$suffix', zip: group == 2);
        }
        if (Platform.isLinux) {
          final chmod = await Process.run('chmod', ['700', target.path]);
          if (chmod.exitCode != 0)
            throw const FileSystemException('Could not make tool executable.');
        }
        control?._check();
        final check = await Process.start(target.path, [
          group == 0 ? '-version' : '--version',
        ]);
        final output = check.stdout.transform(utf8.decoder).join();
        final errors = check.stderr.drain<void>();
        final code = await check.exitCode.timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            check.kill();
            throw TimeoutException('Tool version check timed out.');
          },
        );
        await errors;
        if (code != 0 || !(await output).contains(versions[group])) {
          throw FormatException('Unexpected version for $name.');
        }
      }
      control?._check();
      try {
        await payload.rename(directory(group).path);
      } on FileSystemException {
        if (!ready(group)) rethrow;
      }
    } catch (_) {
      control?._check();
      rethrow;
    } finally {
      control?._abort = null;
      client.close(force: true);
      await staging.delete(recursive: true);
    }
  }

  Future<void> _extract(
    File archive,
    File target,
    String name, {
    required bool zip,
  }) async {
    final useUnzip = Platform.isLinux && zip;
    final command = useUnzip ? 'unzip' : 'tar';
    final listing = await Process.run(command, [
      useUnzip ? '-Z1' : '-tf',
      archive.path,
    ]);
    if (listing.exitCode != 0)
      throw const FormatException('Invalid tool archive or tar unavailable.');
    final members = (listing.stdout as String).split(RegExp(r'\r?\n')).where((
      entry,
    ) {
      final parts = entry.split('/');
      return parts.last == name &&
          parts.every(
            (part) =>
                RegExp(r'^[A-Za-z0-9._+-]+$').hasMatch(part) && part != '..',
          );
    }).toList();
    if (members.length != 1)
      throw FormatException('Invalid archive member for $name.');
    // Read only the selected entry to stdout. Archive paths never become output paths.
    final extract = await Process.start(command, [
      useUnzip ? '-p' : '-xOf',
      archive.path,
      if (!useUnzip) '--',
      members.single,
    ]);
    final errors = extract.stderr.drain<void>();
    final sink = target.openWrite();
    try {
      await sink.addStream(extract.stdout);
    } finally {
      await sink.close();
      await errors;
    }
    if (await extract.exitCode != 0 || await target.length() == 0) {
      throw FormatException('Could not extract $name.');
    }
  }
}
