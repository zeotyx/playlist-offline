import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:audioplayers/audioplayers.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/main.dart';
import 'package:playlist_offline/services.dart';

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
    final captureDir = Platform.environment['VELOCEAR_SCREENSHOTS'];
    const first = Track('demo-one', 'Night Drive', 'Sample album', 192, '');
    const next = Track('demo-two', 'Open Road', 'Sample album', 220, '');
    File('${folder.path}/library.json').writeAsStringSync(
      jsonEncode({
        'title': 'Offline library',
        'saved': {},
        'tracks': [],
        'availablePlaylists': {
          'demo': {
            'name': 'Late night drive',
            'tracks': [first.toJson(), next.toJson()],
          },
          'demo2': {
            'name': 'Sunday records',
            'tracks': [next.toJson()],
          },
        },
      }),
    );
    File('${folder.path}/demo-one.mp3').createSync();

    Future<void> capture(GlobalKey boundary, String name) async {
      if (captureDir == null) return;
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await render.toImage();
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File('$captureDir/$name.png')
            .writeAsBytes(png.buffer.asUint8List());
        image.dispose();
      });
    }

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
      await capture(boundary, 'home-${size.width.toInt()}');
      if (size.width == 1280) {
        await tester.tap(find.byTooltip('Sleep timer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('15 minutes'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Sleep timer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Turn off timer'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Remix & transitions'));
        await tester.pumpAndSettle();
        expect(find.text('Remix the queue'), findsOneWidget);
        expect(find.text('Transition duration'), findsOneWidget);
        Navigator.of(tester.element(find.text('Remix the queue'))).pop();
        await tester.pumpAndSettle();
        final filter = find.widgetWithText(TextField, 'Filter playlists');
        await tester.enterText(filter, 'sunday');
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(ListTile),
            matching: find.text('Late night drive'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(ListTile),
            matching: find.text('Sunday records'),
          ),
          findsOneWidget,
        );
        await tester.enterText(filter, '');
        await tester.drag(
          find.byTooltip('Resize library'),
          const Offset(70, 0),
        );
        await tester.pumpAndSettle();
        final snapshot = File('${folder.path}/playback.json');
        final data = jsonDecode(snapshot.readAsStringSync()) as Map;
        expect(data['desktopLibraryWidth'] as num, greaterThan(256));
        await tester.tap(find.byTooltip('Sort playlists'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Most offline tracks'));
        await tester.pumpAndSettle();
        expect(
          (jsonDecode(snapshot.readAsStringSync()) as Map)['librarySort'],
          'offline',
        );
        await tester.tap(find.byTooltip('Collapse library'));
        await tester.pumpAndSettle();
        expect(filter, findsNothing);
        await tester.tap(find.byTooltip('Expand library'));
        await tester.pumpAndSettle();
        expect(filter, findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(ListTile),
            matching: find.text('Late night drive'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Download missing (1)'), findsOneWidget);
        expect(find.byTooltip('Export playlist'), findsOneWidget);
        expect(find.byTooltip('Open playlist in browser'), findsNothing);
        await tester.tap(find.byTooltip('Missing tracks (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Night Drive'), findsNothing);
        expect(find.text('Open Road'), findsOneWidget);
      }
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(find.text('Available playlists'), findsOneWidget);
      if (size.width == 390) await capture(boundary, 'library-390');
      await tester.tap(find.text('Offline'));
      await tester.pumpAndSettle();
      expect(find.text('Saved tracks'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
    if (captureDir != null) {
      final player = AudioPlayer();
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(),
            home: NowPlaying(
              track: first,
              player: player,
              position: const Duration(seconds: 48),
              duration: const Duration(seconds: 192),
              artwork: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: Image.asset(
                  'assets/record-deck.jpg',
                  width: 220,
                  height: 220,
                  fit: BoxFit.cover,
                ),
              ),
              replay: () async {},
              seek: (_) async {},
              queue: const [first, next],
              playQueued: (_) {},
              reorderQueue: (_) {},
              initialLyrics: (scale: 1, offset: 0, follow: true),
              updateLyrics: (_) {},
              initiallyLiked: false,
              like: (_) {},
              bookmark: () {},
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/record-deck.jpg'),
          boundary.currentContext!,
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Queue'));
      await tester.pumpAndSettle();
      expect(find.text('Open Road'), findsOneWidget);
      await capture(boundary, 'now-playing-390');
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(player.dispose);
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
