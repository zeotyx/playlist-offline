import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/capability_manager.dart';
import 'package:playlist_offline/tool_manager.dart';

void main() {
  test('core audio features remain available without desktop tools', () {
    const capabilities = CapabilityManager(null);
    for (final feature in [
      AudioCapability.localPlayback,
      AudioCapability.catalogDownloads,
      AudioCapability.playlistImport,
      AudioCapability.crossfade,
    ]) {
      expect(capabilities.available(feature), isTrue);
    }
    expect(capabilities.available(AudioCapability.tempoAnalysis), isFalse);
    expect(capabilities.available(AudioCapability.volumeLeveling), isFalse);
  });

  test('a cancelled tool installation does not create staging files', () async {
    final root = await Directory.systemTemp.createTemp('velocear-cancel-');
    addTearDown(() => root.delete(recursive: true));
    final control = ToolInstallControl()..cancel();
    await expectLater(
      ToolManager(root).install(0, control: control),
      throwsA(isA<ToolInstallCancelled>()),
    );
    expect(await root.list().isEmpty, isTrue);
  });

  test('rejects a truncated or substituted tool download', () async {
    final root = await Directory.systemTemp.createTemp('velocear-checksum-');
    addTearDown(() => root.delete(recursive: true));
    final archive = await File('${root.path}/download').writeAsString('abc');
    const expected =
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    await ToolManager.verifyChecksum(archive, expected);
    await archive.writeAsString('ab');
    await expectLater(
      ToolManager.verifyChecksum(archive, expected),
      throwsFormatException,
    );
  });

  test(
    'installs and verifies the upstream Linux tools',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'velocear-tools-live-',
      );
      addTearDown(() => root.delete(recursive: true));
      final manager = ToolManager(root);
      for (var group = 0; group < ToolManager.tools.length; group++) {
        final install = manager.install(group);
        expect(identical(install, manager.install(group)), isTrue);
        await install;
        expect(manager.ready(group), isTrue);
        final installed = await manager
            .directory(group)
            .list()
            .where((entry) => entry is File)
            .cast<File>()
            .fold<int>(0, (total, file) => total + file.lengthSync());
        print('${ToolManager.tools[group].first}: $installed installed bytes');
      }
    },
    skip: !const bool.fromEnvironment('LIVE_TOOL_TEST') || !Platform.isLinux,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  Future<ToolManager> oldTool({
    bool invalidChecksum = false,
    ToolInstallControl? cancel,
  }) async {
    final root = await Directory.systemTemp.createTemp('velocear-lifecycle-');
    addTearDown(() => root.delete(recursive: true));
    final script = '#!/bin/sh\nprintf "%s\\n" "${ToolManager.versions[1]}"\n';
    final manager = ToolManager.withTestArchive(root, (
      checksum: sha256
          .convert(utf8.encode(invalidChecksum ? 'different' : script))
          .toString(),
      copy: (file) async {
        await file.writeAsString(script);
        cancel?.cancel();
      },
    ));
    final old = await Directory('${manager.store.path}/yt-dlp-2025.01.01')
        .create(recursive: true);
    await File('${old.path}/yt-dlp${manager.suffix}').writeAsString('old');
    await File('${old.path}/manifest.json').writeAsString(
      jsonEncode({
        'version': '2025.01.01',
        'tool': 'yt-dlp',
        'sha256': {'yt-dlp': sha256.convert(utf8.encode('old')).toString()},
      }),
    );
    return manager;
  }

  test('a pinned update switches versions after verification and retains rollback files', () async {
    final manager = await oldTool();
    final previous = manager.locate('yt-dlp')!;
    expect(manager.updateAvailable(1), isTrue);
    await manager.install(1);
    expect(manager.installedVersion(1), ToolManager.versions[1]);
    expect(await File(previous).readAsString(), 'old');
    expect(manager.updateAvailable(1), isFalse);
    manager.remove(1);
    expect(manager.installedVersion(1), isNull);
  }, skip: !Platform.isLinux || !ToolManager.supported);

  test('rejected update leaves the old installation selected', () async {
    final manager = await oldTool(invalidChecksum: true);
    await expectLater(manager.install(1), throwsFormatException);
    expect(manager.installedVersion(1), '2025.01.01');
    expect(await manager.stagingRoot.list().isEmpty, isTrue);
  }, skip: !ToolManager.supported);

  test('cancellation during an update leaves the previous version', () async {
    final control = ToolInstallControl();
    final manager = await oldTool(cancel: control);
    await expectLater(
      manager.install(1, control: control),
      throwsA(isA<ToolInstallCancelled>()),
    );
    expect(manager.installedVersion(1), '2025.01.01');
    expect(await manager.stagingRoot.list().isEmpty, isTrue);
  }, skip: !ToolManager.supported);

  test('refuses removal during use and leaves unowned copies alone', () async {
    final manager = await oldTool();
    final outside = await File('${manager.root.path}/yt-dlp${manager.suffix}')
        .writeAsString('unowned');
    final finish = Completer<void>();
    final running = manager.use([1], () => finish.future);
    expect(() => manager.remove(1), throwsStateError);
    finish.complete();
    await running;
    manager.remove(1);
    expect(manager.installedVersion(1), isNull);
    expect(await outside.readAsString(), 'unowned');
  });

  test(
    'startup cleans abandoned staging and ignores an invalid manifest',
    () async {
      final manager = await oldTool();
      final abandoned = await Directory(
        '${manager.stagingRoot.path}/install-orphan',
      ).create(recursive: true);
      await File('${abandoned.path}/download').writeAsString('partial');
      final invalid = await manager.directory(1).create();
      await File('${invalid.path}/manifest.json').writeAsString('{broken');
      await manager.recoverInterruptedInstalls();
      expect(await abandoned.exists(), isFalse);
      expect(await invalid.exists(), isTrue);
      expect(manager.installedVersion(1), '2025.01.01');
    },
  );

  test('managed executable changes are detected before work runs', () async {
    final manager = await oldTool();
    await File(manager.locate('yt-dlp')!).writeAsString('substituted');
    await expectLater(
      manager.use([1], () async => fail('unverified tool reached execution')),
      throwsFormatException,
    );
  });
}
