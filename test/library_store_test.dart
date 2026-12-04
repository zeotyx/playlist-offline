import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/library_store.dart';
import 'package:playlist_offline/provenance.dart';
import 'package:playlist_offline/services.dart';

class FaultFileSystem implements LibraryFileSystem {
  FaultFileSystem(this.delegate);
  final LibraryFileSystem delegate;
  String? failAt;
  bool failed = false;
  int failuresRemaining = 1;
  bool failAfterMutation = false;

  void maybeFail(String operation, File file) {
    final key = '$operation:${file.path.split('/').last}';
    if (failAt == key && failuresRemaining > 0) {
      failed = true;
      failuresRemaining--;
      throw FileSystemException(
        'Injected storage failure',
        file.path,
        OSError('No space left on device', 28),
      );
    }
  }

  @override
  Future<bool> exists(File file) => delegate.exists(file);
  @override
  Future<String> read(File file) async {
    maybeFail('read', file);
    return delegate.read(file);
  }

  @override
  Future<void> write(File file, String contents) async {
    maybeFail('write', file);
    return delegate.write(file, contents);
  }

  @override
  Future<void> copy(File source, File destination) async {
    maybeFail('copy', destination);
    return delegate.copy(source, destination);
  }

  @override
  Future<void> rename(File source, File destination) async {
    final key = 'rename:${destination.path.split('/').last}';
    if (failAt == key && failuresRemaining > 0 && !failAfterMutation) {
      maybeFail('rename', destination);
      return;
    }
    await delegate.rename(source, destination);
    if (failAt == key && failuresRemaining > 0 && failAfterMutation) {
      maybeFail('rename', destination);
    }
  }

  @override
  Future<void> delete(File file) => delegate.delete(file);
}

void main() {
  late Directory directory;
  late File index;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('velocear-library-');
    index = File('${directory.path}/library.json');
  });
  tearDown(() async => directory.delete(recursive: true));

  const oldData = {'title': 'Existing', 'schemaVersion': 2, 'tracks': []};
  const newData = {'title': 'New', 'schemaVersion': 2, 'tracks': []};

  test(
    'write survives recreation and retains track id, path and provenance',
    () async {
      final track = Track(
        'catalog-42',
        'Song',
        'Artist',
        120,
        '',
        album: 'Record',
      );
      final evidence = TrackProvenance(
        provider: 'Jamendo',
        id: '42',
        source: 'https://www.jamendo.com/track/42',
        title: 'Song',
        creator: 'Artist',
        seconds: 120,
        retrievedAt: DateTime.utc(2026),
        licenseUrl: 'https://creativecommons.org/licenses/by/4.0/',
        audio: 'https://example.org/song.mp3',
        downloadAllowed: true,
      );
      final audio = File('${directory.path}/catalog-42.mp3')
        ..writeAsStringSync('ID3song');
      await LibraryStore(index).write({
        ...newData,
        'tracks': [track.toJson()],
        'saved': {'catalog-42': 'Jamendo'},
        'provenance': {'catalog-42': evidence.toJson()},
      });
      final restored = await LibraryStore(index).read();
      final restoredTrack = Track.fromJson(
        (restored!['tracks'] as List).single,
      );
      final restoredEvidence = TrackProvenance.fromJson(
        (restored['provenance'] as Map)['catalog-42'],
      );
      expect(restoredTrack.id, 'catalog-42');
      expect(
        File('${directory.path}/${restoredTrack.id}.mp3').existsSync(),
        isTrue,
      );
      expect(audio.readAsStringSync(), 'ID3song');
      expect(restoredEvidence.licenseUrl, evidence.licenseUrl);
      expect(restored['saved']['catalog-42'], 'Jamendo');
    },
  );

  test('valid primary wins over a malformed backup', () async {
    await index.writeAsString(jsonEncode(oldData));
    await File('${index.path}.bak').writeAsString('{broken');
    expect((await LibraryStore(index).read())!['title'], 'Existing');
    expect(await File('${index.path}.bak').readAsString(), '{broken');
  });

  test('valid primary wins over a valid backup', () async {
    await index.writeAsString(jsonEncode(newData));
    await File('${index.path}.bak').writeAsString(jsonEncode(oldData));
    expect(LibraryStore(index).readSync()!['title'], 'New');
  });

  test(
    'malformed primary reads valid backup without changing either file',
    () async {
      await index.writeAsString('{broken');
      await File('${index.path}.bak').writeAsString(jsonEncode(oldData));
      expect((await LibraryStore(index).read())!['title'], 'Existing');
      expect(await index.readAsString(), '{broken');
      expect(
        jsonDecode(await File('${index.path}.bak').readAsString()),
        oldData,
      );
    },
  );

  test('missing primary restores from a valid backup', () async {
    await File('${index.path}.bak').writeAsString(jsonEncode(oldData));
    expect(LibraryStore(index).readSync()!['title'], 'Existing');
    expect(await index.exists(), isFalse);
    expect(jsonDecode(await File('${index.path}.bak').readAsString()), oldData);
  });

  test('both malformed copies fail safely and are never overwritten', () async {
    await index.writeAsString('{broken-primary');
    await File('${index.path}.bak').writeAsString('{broken-backup');
    final store = LibraryStore(index);
    await expectLater(store.read(), throwsA(isA<LibraryRecoveryException>()));
    expect(() => store.readSync(), throwsA(isA<LibraryRecoveryException>()));
    await expectLater(
      store.write(newData),
      throwsA(isA<LibraryRecoveryException>()),
    );
    expect(await index.readAsString(), '{broken-primary');
    expect(await File('${index.path}.bak').readAsString(), '{broken-backup');
  });

  test('missing primary and backup means a genuinely empty library', () async {
    expect(await LibraryStore(index).read(), isNull);
  });

  test('pre-replacement failures preserve the old index', () async {
    for (final fault in [
      'write:library.json.tmp',
      'copy:library.json.bak.tmp',
      'read:library.json.bak.tmp',
    ]) {
      await index.writeAsString(jsonEncode(oldData));
      final fs = FaultFileSystem(const IoLibraryFileSystem())..failAt = fault;
      await expectLater(
        LibraryStore(index, fileSystem: fs).write(newData),
        throwsA(isA<FileSystemException>()),
      );
      expect(jsonDecode(await index.readAsString()), oldData);
    }
  });

  test('backup rename failures preserve valid current index', () async {
    await index.writeAsString(jsonEncode(oldData));
    final fs = FaultFileSystem(const IoLibraryFileSystem())
      ..failAt = 'rename:library.json.bak'
      ..failuresRemaining = 2;
    await expectLater(
      LibraryStore(index, fileSystem: fs).write(newData),
      throwsA(isA<FileSystemException>()),
    );
    expect(jsonDecode(await index.readAsString()), oldData);
  });

  test('one transient replacement rename failure is retried safely', () async {
    await index.writeAsString(jsonEncode(oldData));
    final fs = FaultFileSystem(const IoLibraryFileSystem())
      ..failAt = 'rename:library.json';
    await LibraryStore(index, fileSystem: fs).write(newData);
    expect(jsonDecode(await index.readAsString()), newData);
    expect(jsonDecode(await File('${index.path}.bak').readAsString()), oldData);
  });

  test(
    'persistent index rename failure leaves backup for next startup',
    () async {
      await index.writeAsString(jsonEncode(oldData));
      final audio = File('${directory.path}/existing.mp3')
        ..writeAsStringSync('audio');
      final fs = FaultFileSystem(const IoLibraryFileSystem())
        ..failAt = 'rename:library.json'
        ..failuresRemaining = 2;
      await expectLater(
        LibraryStore(index, fileSystem: fs).write(newData),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        jsonDecode(await File('${index.path}.bak').readAsString()),
        oldData,
      );
      expect(audio.readAsStringSync(), 'audio');
      expect((await LibraryStore(index).read())!['title'], 'Existing');
    },
  );

  test(
    'failed rollback rename leaves backup as the next startup source',
    () async {
      await index.writeAsString(jsonEncode(oldData));
      final fs = FaultFileSystem(const IoLibraryFileSystem())
        ..failAt = 'rename:library.json'
        ..failuresRemaining = 2;
      await expectLater(
        LibraryStore(index, fileSystem: fs).write(newData),
        throwsA(isA<FileSystemException>()),
      );
      expect(LibraryStore(index).readSync()!['title'], 'Existing');
    },
  );

  test(
    'rename that moves then reports failure still leaves recoverable copy',
    () async {
      await index.writeAsString(jsonEncode(oldData));
      final fs = FaultFileSystem(const IoLibraryFileSystem())
        ..failAt = 'rename:library.json'
        ..failAfterMutation = true;
      await expectLater(
        LibraryStore(index, fileSystem: fs).write(newData),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        jsonDecode(await File('${index.path}.bak').readAsString()),
        oldData,
      );
      expect((await LibraryStore(index).read())!['title'], 'Existing');
    },
  );

  test('malformed primary restores validated backup', () async {
    await index.writeAsString('{broken');
    await File('${index.path}.bak').writeAsString(jsonEncode(oldData));
    await LibraryStore(index).recover();
    expect(jsonDecode(await index.readAsString()), oldData);
  });

  test(
    'recovered library remains readable after another service recreation',
    () async {
      await index.writeAsString('{invalid');
      await File('${index.path}.bak').writeAsString(jsonEncode(oldData));
      await LibraryStore(index).recover();
      final freshStore = LibraryStore(File(index.path));
      expect((await freshStore.read())!['title'], 'Existing');
    },
  );

  test('malformed backup is reported and does not replace primary', () async {
    await index.writeAsString('{broken');
    await File('${index.path}.bak').writeAsString('{also broken');
    await expectLater(
      LibraryStore(index).recover(),
      throwsA(isA<LibraryRecoveryException>()),
    );
    expect(await index.readAsString(), '{broken');
  });
}
