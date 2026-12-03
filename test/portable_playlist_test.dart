import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/portable_playlist.dart';
import 'package:playlist_offline/services.dart';

void main() {
  test('playlist export round trips order, metadata and source links', () {
    const playlist = (
      name: 'Road mix',
      artwork: null,
      url: 'https://www.deezer.com/playlist/42',
      tracks: [
        Track(
          'deezer-2',
          'Second',
          'Artist',
          120,
          'https://www.deezer.com/track/2',
          album: 'Release',
        ),
        Track('deezer-1', 'First', 'Artist', 180, ''),
      ],
    );
    final decoded = decodePlaylist(encodePlaylist(playlist));
    expect(decoded.name, playlist.name);
    expect(decoded.url, playlist.url);
    expect(decoded.tracks.map((track) => track.id), ['deezer-2', 'deezer-1']);
    expect(decoded.tracks.first.album, 'Release');
  });

  test(
    'playlist imports reject track ids that could escape the audio folder',
    () {
      const unsafe = (
        name: 'Invalid',
        artwork: null,
        url: null,
        tracks: [Track('../file', 'Track', 'Artist', 1, '')],
      );
      expect(
        () => decodePlaylist(encodePlaylist(unsafe)),
        throwsFormatException,
      );
    },
  );
}
