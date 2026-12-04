import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:playlist_offline/services.dart';

const track = Track('old-id', 'mañana será tarde', 'fankel', 272, '');
const license = 'http://creativecommons.org/licenses/by-nc-nd/3.0/';

http.Response jsonResponse(Object value) => http.Response(
  jsonEncode(value),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

// Field names and example values from Jamendo's v3 tracks documentation.
Map<String, Object?> jamendoTrack(bool allowed) => {
  'id': '1848357',
  'name': track.title,
  'artist_name': track.artist,
  'album_name': track.title,
  'duration': track.seconds,
  'shareurl': 'https://www.jamendo.com/track/1848357',
  'license_ccurl': license,
  'audio': 'https://prod-1.storage.jamendo.com/?trackid=1848357&format=mp31',
  'audiodownload': allowed
      ? 'https://prod-1.storage.jamendo.com/download/track/1848357/mp32/'
      : '',
  'audiodownload_allowed': allowed,
};

void main() {
  test(
    'direct transfer retries temporary server errors before writing',
    () async {
      final root = await Directory.systemTemp.createTemp('velocear-retry-');
      addTearDown(() => root.delete(recursive: true));
      var requests = 0;
      final client = MockClient((_) async {
        if (++requests == 1) {
          return http.Response('', 503, headers: {'retry-after': '0'});
        }
        return http.Response(
          'ID3audio',
          200,
          headers: {'content-type': 'audio/mpeg'},
        );
      });
      addTearDown(client.close);
      final audio = File('${root.path}/audio.mp3');
      await Catalogs.saveAudio(
        Uri.https('example.org', '/audio.mp3'),
        (_) => audio,
        client: client,
      );
      expect(requests, 2);
      expect(await audio.readAsString(), 'ID3audio');
      expect(await root.list().map((entry) => entry.path).toList(), [
        audio.path,
      ]);
    },
  );

  test('Archive searches then reads item and file metadata', () async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      if (request.url.path == '/advancedsearch.php') {
        return jsonResponse({
          'response': {
            'docs': [
              {'identifier': 'example-item'},
            ],
          },
        });
      }
      return jsonResponse({
        'metadata': {
          'creator': track.artist,
          'title': track.title,
          'licenseurl': license,
          'collection': ['opensource_audio'],
        },
        'files': [
          {'name': 'recording.mp3', 'length': '4:32'},
          {'name': 'private.mp3', 'length': '4:32', 'private': 'true'},
        ],
      });
    });
    final result = await ArchiveAudioProvider(
      readJson: (uri) => getJson(uri, client: client),
    ).search(track);
    expect(requests.map((uri) => uri.path), [
      '/advancedsearch.php',
      '/metadata/example-item',
    ]);
    expect(result.single.provenance!.collections, ['opensource_audio']);
    expect(result.single.provenance!.fileName, 'recording.mp3');
  });

  test('Jamendo separates streaming from artist download opt-in', () async {
    final client = MockClient(
      (request) async => jsonResponse({
        'headers': {'status': 'success'},
        'results': [jamendoTrack(false), {}],
      }),
    );
    final provider = JamendoAudioProvider(
      'fixture',
      readJson: (uri) => getJson(uri, client: client),
    );
    expect(await provider.search(track), isEmpty);
    final stream = (await provider.search(track, streaming: true)).single;
    expect(stream.url.queryParameters['format'], 'mp31');
    expect(stream.provenance!.canDownload, isFalse);
  });

  test(
    'Audius provides searchable streaming and downloadable matches',
    () async {
      final requests = <Uri>[];
      final provider = AudiusAudioProvider(
        'fixture-key',
        readJson: (uri) async {
          requests.add(uri);
          return {
            'data': [
              {
                'id': 'audius-42',
                'title': track.title,
                'user': {'name': track.artist},
                'duration': track.seconds,
                'downloadable': true,
                'license': 'cc-by',
              },
            ],
          };
        },
      );

      final results = await provider.search(track);
      expect(requests.single.host, 'api.audius.co');
      expect(requests.single.path, '/v1/tracks/search');
      expect(
        requests.single.queryParameters['query'],
        '${track.title} ${track.artist}',
      );
      expect(results.single.provider, 'Audius');
      expect(results.single.url.path, '/v1/tracks/audius-42/download');
      expect(results.single.provenance!.canDownload, isTrue);
      expect(
        results.single.provenance!.licenseUrl,
        'https://creativecommons.org/licenses/by/4.0/',
      );

      final streams = await provider.search(track, streaming: true);
      expect(streams.single.url.path, '/v1/tracks/audius-42/stream');
      expect(streams.single.provenance!.provider, 'Audius');
    },
  );

  test('Audius fallback is appended after Archive and Jamendo', () {
    final providers = Catalogs('', audiusApiKey: 'fixture-key').providers;
    expect(providers.map((provider) => provider.runtimeType), [
      ArchiveAudioProvider,
      AudiusAudioProvider,
    ]);
  });

  test('provider HTTP errors and rate limiting remain visible', () async {
    for (final status in [429, 503]) {
      final client = MockClient((_) async => http.Response('', status));
      final provider = ArchiveAudioProvider(
        readJson: (uri) => getJson(uri, client: client),
      );
      await expectLater(
        provider.search(track),
        throwsA(predicate((e) => e.toString().contains('HTTP $status'))),
      );
    }
  });

  test(
    'malformed provider JSON and network failures surface at the boundary',
    () async {
      final invalid = MockClient(
        (_) async => http.Response('invalid json', 200),
      );
      final disconnected = MockClient(
        (request) async =>
            throw http.ClientException('Disconnected', request.url),
      );
      await expectLater(
        ArchiveAudioProvider(readJson: (uri) => getJson(uri, client: invalid))
            .search(track),
        throwsFormatException,
      );
      await expectLater(
        JamendoAudioProvider(
          'fixture',
          readJson: (uri) => getJson(uri, client: disconnected),
        ).search(track),
        throwsA(isA<http.ClientException>()),
      );
    },
  );

  group('audio file transfer', () {
    late Directory directory;
    setUp(
      () async => directory = await Directory.systemTemp.createTemp(
        'velocear-transfer-',
      ),
    );
    tearDown(() async => directory.delete(recursive: true));
    File destination(String ext) => File('${directory.path}/track.$ext');

    test(
      'catalog authorizes, transfers, and returns recording evidence',
      () async {
        final client = MockClient((request) async {
          if (request.url.host == 'api.jamendo.com') {
            return jsonResponse({
              'headers': {'status': 'success'},
              'results': [jamendoTrack(true)],
            });
          }
          expect(request.url.path, '/download/track/1848357/mp32/');
          return http.Response(
            'ID3audio',
            200,
            headers: {'content-type': 'audio/mpeg'},
          );
        });
        final provider = JamendoAudioProvider(
          'fixture',
          readJson: (uri) => getJson(uri, client: client),
        );
        final progress = <int?>[];
        final result = await Catalogs(
          '',
          audioProviders: [provider],
          transferClient: client,
        ).download(track, destination, onProgress: progress.add);
        expect(result!.id, '1848357');
        expect(result.licenseUrl, license);
        expect(await destination('mp3').readAsString(), 'ID3audio');
        expect(progress, isNotEmpty);
        expect(destination('mp3.part').existsSync(), isFalse);
      },
    );

    test('an ambiguous download transfers only the chosen recording', () async {
      final requests = <String>[];
      final client = MockClient((request) async {
        if (request.url.host == 'api.jamendo.com') {
          return jsonResponse({
            'headers': {'status': 'success'},
            'results': [
              jamendoTrack(true),
              {
                ...jamendoTrack(true),
                'id': '42',
                'audiodownload': 'https://prod-1.storage.jamendo.com/download/track/42/mp32/',
              },
            ],
          });
        }
        requests.add(request.url.path);
        return http.Response(
          'ID3audio',
          200,
          headers: {'content-type': 'audio/mpeg'},
        );
      });
      final provider = JamendoAudioProvider(
        'fixture',
        readJson: (uri) => getJson(uri, client: client),
      );
      final result =
          await Catalogs(
            '',
            audioProviders: [provider],
            transferClient: client,
          ).download(
            track,
            destination,
            chooseMatch: (choices) async {
              expect(choices, hasLength(2));
              return choices.singleWhere(
                (choice) => choice.provenance!.id == '42',
              );
            },
          );
      expect(result!.id, '42');
      expect(requests, ['/download/track/42/mp32/']);
    });

    test('unknown license never reaches the transfer client', () async {
      final client = MockClient((request) async {
        expect(request.url.host, 'api.jamendo.com');
        return jsonResponse({
          'headers': {'status': 'success'},
          'results': [jamendoTrack(true)..remove('license_ccurl')],
        });
      });
      final provider = JamendoAudioProvider(
        'fixture',
        readJson: (uri) => getJson(uri, client: client),
      );
      expect(
        await Catalogs(
          '',
          audioProviders: [provider],
          transferClient: client,
        ).download(track, destination),
        isNull,
      );
      expect(directory.listSync(), isEmpty);
    });

    test(
      'direct transfer rejects oversized, interrupted and invalid responses',
      () async {
        for (final (body, headers) in [
          (
            'ID3',
            {'content-type': 'audio/mpeg', 'content-length': '300000000'},
          ),
          ('ID3', {'content-type': 'audio/mpeg', 'content-length': '100'}),
          ('HTML', {'content-type': 'text/html'}),
        ]) {
          final client = MockClient.streaming(
            (_, _) async => http.StreamedResponse(
              Stream.value(utf8.encode(body)),
              200,
              headers: headers,
              contentLength: int.tryParse(headers['content-length'] ?? ''),
            ),
          );
          await expectLater(
            Catalogs.saveAudio(
              Uri.https('example.org', '/track'),
              destination,
              client: client,
            ),
            throwsException,
          );
          expect(directory.listSync(), isEmpty);
        }
      },
    );

    test('cancellation during progress prevents file promotion', () async {
      final queue = TransferQueue(1);
      final client = MockClient(
        (_) async => http.Response(
          'ID3audio',
          200,
          headers: {'content-type': 'audio/mpeg'},
        ),
      );
      await expectLater(
        Catalogs.saveAudio(
          Uri.https('example.org', '/track'),
          destination,
          client: client,
          transfers: queue,
          onProgress: (_) => queue.cancelPending(),
        ),
        throwsA(isA<TransferCancelled>()),
      );
      expect(directory.listSync(), isEmpty);
    });

    test('cancelled transfer makes no request and leaves no file', () async {
      final queue = TransferQueue(1)..cancelPending();
      final client = MockClient(
        (_) async => throw StateError('Unexpected HTTP request'),
      );
      await expectLater(
        Catalogs.saveAudio(
          Uri.https('example.org', '/track'),
          destination,
          client: client,
          transfers: queue,
        ),
        throwsA(isA<TransferCancelled>()),
      );
      expect(directory.listSync(), isEmpty);
    });
  });
}
