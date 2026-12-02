import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/main.dart';

void main() {
  testWidgets('phone and desktop navigation fit without overflow', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('playlist-layout');
    addTearDown(() => folder.deleteSync(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'create') {
          messenger.setMockMethodCallHandler(
            MethodChannel(
              'xyz.luan/audioplayers/events/${call.arguments['playerId']}',
            ),
            (_) async => null,
          );
        }
        return 1;
      });
    }
    await tester.runAsync(() async {
      final loader = FontLoader('DM Sans')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('assets/fonts/DMSans.ttf').readAsBytesSync(),
            ),
          ),
        );
      await loader.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('build/unit_test_assets/fonts/MaterialIcons-Regular.otf')
                  .readAsBytesSync(),
            ),
          ),
        );
      await icons.load();
    });
    for (final size in [const Size(1280, 900), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(),
            home: Library(folder: folder),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/record-deck.jpg'),
          boundary.currentContext!,
        );
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final captureDir = Platform.environment['VELOCEAR_SCREENSHOTS'];
      if (captureDir != null) {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await render.toImage();
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await File('$captureDir/home-${size.width.toInt()}.png')
              .writeAsBytes(png.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(find.text('Saved tracks'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
