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

// Executable hashes derived from the verified release archives. These also
// preserve existing beta 14 installs without copying or trusting an old folder.
const _previousToolHashes = {
  'linux': {
    'ffmpeg':
        '3a5e15415eb9968db621b7575f8ad8b808f4734ab583b1ede6d9aa553223e1a6',
    'ffprobe':
        '8346bda3169f36a1e7b00ba68b291ed0b5673087789b3e33d71942f24c88f6bc',
    'yt-dlp':
        '249ddb058234276bc449b9cd9492aad9f133bda5923c61a9e39983ae114ef17d',
    'deno': '368bca08999e02c6911b8f248167b582276b1f547db5712b6e736d7eda1dbda7',
  },
  'windows': {
    'ffmpeg':
        '3bd364dd830beeeb8e3f296ef67103af0caa47f4769d432ad518280095216d4e',
    'ffprobe':
        'e3095215cdc7f6300f59114be35a731a1977bf7db911b21466257cb837325a48',
    'yt-dlp':
        '622ed48023cac1daa52a3bf3a6ac38f03514de214b5f0fa069389fd0f6d17e5c',
    'deno': '924397800533d3eb0ed0c889b20ad70e18b970d93acd8135bc043f425e528266',
  },
};
const _previousVersions = ['8.1.4', '2026.11.23', '2.9.8'];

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
  ToolManager(this.root) : _fixture = null;

  ToolManager.withTestArchive(this.root, this._fixture);
  final ({String checksum, Future<void> Function(File) copy})? _fixture;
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
  Directory get store => Directory('${root.path}/managed-v1');
  Directory get stagingRoot => Directory('${store.path}/staging');
  final _inUse = <int, int>{};
  final _useLocks = <int, RandomAccessFile>{};
  final _pathsKey = Object();

  bool get _safeStore => [root.path, store.path].every(
    (path) =>
        FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.directory,
  );

  Directory directory(int group) =>
      Directory('${store.path}/${tools[group].first}-${versions[group]}');

  File _manifest(Directory folder) => File('${folder.path}/manifest.json');

  Map<String, String>? _manifestHashes(
    Directory folder,
    int group,
    String version,
  ) {
    try {
      if (FileSystemEntity.typeSync(folder.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(
                _manifest(folder).path,
                followLinks: false,
              ) !=
              FileSystemEntityType.file ||
          _manifest(folder).lengthSync() > 4096)
        return null;
      final data = jsonDecode(_manifest(folder).readAsStringSync());
      if (data is! Map ||
          data['version'] != version ||
          data['tool'] != tools[group].first)
        return null;
      final hashes = data['sha256'];
      if (hashes is! Map || hashes.length != tools[group].length) return null;
      final result = <String, String>{};
      for (final name in tools[group]) {
        final hash = hashes[name];
        if (hash is! String ||
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
            FileSystemEntity.typeSync(
                  '${folder.path}/$name$suffix',
                  followLinks: false,
                ) !=
                FileSystemEntityType.file)
          return null;
        result[name] = hash;
      }
      return result;
    } catch (_) {
      return null;
    }
  }

  Iterable<({Directory folder, String version, Map<String, String> hashes})>
  _managedVersions(int group) sync* {
    try {
      if (!_safeStore) return;
      final prefix = '${tools[group].first}-';
      final candidates = store
          .listSync(followLinks: false)
          .whereType<Directory>();
      final ordered = candidates
          .where(
            (folder) => folder.uri.pathSegments.reversed
                .skip(1)
                .first
                .startsWith(prefix),
          )
          .toList();
      ordered.sort((left, right) {
        final a = left.path == directory(group).path;
        final b = right.path == directory(group).path;
        return a == b ? right.path.compareTo(left.path) : (a ? -1 : 1);
      });
      for (final folder in ordered) {
        final version = folder.uri.pathSegments.reversed
            .skip(1)
            .first
            .substring(prefix.length);
        if (!RegExp(r'^\d+(?:\.\d+){1,3}$').hasMatch(version)) continue;
        final hashes = _manifestHashes(folder, group, version);
        if (hashes != null)
          yield (folder: folder, version: version, hashes: hashes);
      }
    } on FileSystemException {
      return;
    }
    return;
  }

  ({Directory folder, String version, Map<String, String> hashes})? _managed(
    int group,
  ) => _managedVersions(group).firstOrNull;

  String? installedVersion(int group) => _managed(group)?.version;
  bool updateAvailable(int group) =>
      installedVersion(group) != null &&
      installedVersion(group) != versions[group];

  String? _previousPath(String name, int group) {
    final folder =
        '${root.path}/${tools[group].first}-${_previousVersions[group]}';
    final path = '$folder/$name$suffix';
    if (!supported ||
        FileSystemEntity.typeSync(root.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        FileSystemEntity.typeSync(folder, followLinks: false) !=
            FileSystemEntityType.directory ||
        FileSystemEntity.typeSync(path, followLinks: false) !=
            FileSystemEntityType.file)
      return null;
    return path;
  }

  String? locate(String name) {
    final leased = Zone.current[_pathsKey] as Map<String, String?>?;
    if (leased?.containsKey(name) == true) return leased![name];
    final group = tools.indexWhere((items) => items.contains(name));
    if (group < 0) return null;
    final managed = _managed(group);
    if (managed != null) return '${managed.folder.path}/$name$suffix';
    final previous = _previousPath(name, group);
    if (previous != null) return previous;
    final legacy = File(
      '${File(Platform.resolvedExecutable).parent.path}/audio-tools/$name$suffix',
    );
    return legacy.existsSync() ? legacy.path : null;
  }

  bool ready(int group) => tools[group].every((name) => locate(name) != null);

  Future<T> use<T>(List<int> groups, Future<T> Function() work) async {
    final acquired = <int>[];
    try {
      for (final group in groups.toSet()) {
        if (!_inUse.containsKey(group) && _safeStore) {
          _useLocks[group] = _lockGroup(group, FileLock.shared);
        }
        _inUse.update(group, (count) => count + 1, ifAbsent: () => 1);
        acquired.add(group);
      }
      final paths = <String, String?>{};
      for (final group in groups) {
        for (final name in tools[group]) {
          paths[name] = locate(name);
        }
        final managed = _managed(group);
        if (managed == null) {
          for (final name in tools[group]) {
            final previous = _previousPath(name, group);
            if (previous != null && previous == paths[name]) {
              await verifyChecksum(
                File(previous),
                _previousToolHashes[Platform.operatingSystem]![name]!,
              );
            }
          }
          continue;
        }
        for (final entry in managed.hashes.entries) {
          await verifyChecksum(
            File('${managed.folder.path}/${entry.key}$suffix'),
            entry.value,
          );
        }
      }
      return await runZoned(work, zoneValues: {_pathsKey: paths});
    } finally {
      for (final group in acquired) {
        if (_inUse[group] == 1) {
          _inUse.remove(group);
          _useLocks.remove(group)?.closeSync();
        } else {
          _inUse[group] = _inUse[group]! - 1;
        }
      }
    }
  }

  RandomAccessFile _lockGroup(int group, FileLock type) {
    final path = '${store.path}/group-$group.lock';
    if (FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const FileSystemException('Invalid tool lock.');
    }
    final lock = File(path).openSync(mode: FileMode.append);
    try {
      lock.lockSync(type);
      return lock;
    } catch (_) {
      lock.closeSync();
      rethrow;
    }
  }

  void remove(int group) {
    if (_inUse.containsKey(group) || _pending.containsKey(group)) {
      throw StateError(
        'This tool is in use. Try again when the operation finishes.',
      );
    }
    if (!_safeStore) return;
    final lock = _lockGroup(group, FileLock.exclusive);
    try {
      final removals = <Directory, List<File>>{};
      for (final managed in _managedVersions(group)) {
        final owned = [
          for (final name in tools[group])
            File('${managed.folder.path}/$name$suffix'),
          _manifest(managed.folder),
        ];
        if (managed.folder.listSync(followLinks: false).length !=
            owned.length) {
          throw StateError(
            'The tool folder contains other files. Nothing was removed.',
          );
        }
        removals[managed.folder] = owned;
      }
      for (final entry in removals.entries) {
        for (final file in entry.value) {
          file.deleteSync();
        }
        entry.key.deleteSync();
      }
    } finally {
      lock.closeSync();
    }
  }

  Future<void> recoverInterruptedInstalls() async {
    if (!_safeStore ||
        FileSystemEntity.typeSync(stagingRoot.path, followLinks: false) !=
            FileSystemEntityType.directory)
      return;
    final lock = await File('${store.path}/install.lock')
        .open(mode: FileMode.append);
    try {
      try {
        await lock.lock(FileLock.exclusive);
      } on FileSystemException {
        return; // Another process is installing tools.
      }
      await for (final entry in stagingRoot.list(followLinks: false)) {
        if (entry is! Directory ||
            !entry.uri.pathSegments.reversed
                .skip(1)
                .first
                .startsWith('install-'))
          continue;
        try {
          await entry.delete(recursive: true);
        } on FileSystemException {
          // A later startup can retry cleanup.
        }
      }
    } finally {
      await lock.close();
    }
  }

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
    if (installedVersion(group) == versions[group] ||
        (ready(group) && !updateAvailable(group)))
      return;
    await store.create(recursive: true);
    if (!_safeStore)
      throw const FileSystemException('Invalid managed tool directory.');
    if (FileSystemEntity.typeSync(stagingRoot.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const FileSystemException('Invalid tool staging directory.');
    }
    await stagingRoot.create();
    final lock = await File('${store.path}/install.lock')
        .open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.exclusive);
      await _stageInstall(group, control);
    } finally {
      await lock.close();
    }
  }

  Future<void> _stageInstall(int group, ToolInstallControl? control) async {
    control?._check();
    final staging = await stagingRoot.createTemp('install-');
    final payload = await Directory('${staging.path}/payload').create();
    final archive = File('${staging.path}/download');
    final (url, expected) = _pins[Platform.operatingSystem]![group];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      control?._abort = () => client.close(force: true);
      control?._check();
      final fixture = _fixture;
      if (fixture != null) {
        await fixture.copy(archive);
      } else {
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
      }
      control?._check();
      await verifyChecksum(archive, fixture?.checksum ?? expected);
      final hashes = <String, String>{};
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
        hashes[name] = (await sha256.bind(target.openRead()).first).toString();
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
      await _manifest(payload).writeAsString(
        jsonEncode({
          'tool': tools[group].first,
          'version': versions[group],
          'sha256': hashes,
        }),
        flush: true,
      );
      control?._check();
      final destination = directory(group);
      if (FileSystemEntity.typeSync(destination.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const FileSystemException(
          'An existing tool folder needs attention.',
        );
      }
      await payload.rename(destination.path);
    } catch (_) {
      control?._check();
      rethrow;
    } finally {
      control?._abort = null;
      client.close(force: true);
      try {
        await staging.delete(recursive: true);
      } on FileSystemException {
        // Keep the original result. Startup recovery can retry cleanup.
      }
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
