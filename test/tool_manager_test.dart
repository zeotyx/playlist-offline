import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/tool_manager.dart';

void main() {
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
      }
    },
    skip: !const bool.fromEnvironment('LIVE_TOOL_TEST') || !Platform.isLinux,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('detects missing and installed versioned tools', () async {
    final root = await Directory.systemTemp.createTemp('velocear-tools-test-');
    addTearDown(() => root.delete(recursive: true));
    final manager = ToolManager(root);
    expect(manager.locate('unknown'), isNull);
    if (manager.locate('yt-dlp') != null) return;
    expect(manager.ready(1), isFalse);
    final folder = await manager.directory(1).create();
    final tool = await File('${folder.path}/yt-dlp${manager.suffix}').create();
    expect(manager.locate('yt-dlp'), tool.path);
    expect(manager.ready(1), isTrue);
  });
}
