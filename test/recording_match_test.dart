import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/portable_playlist.dart';
import 'package:playlist_offline/provenance.dart';
import 'package:playlist_offline/services.dart';

const original = Track(
  'old-id',
  'Song',
  'Artist',
  180,
  '',
  isrc: 'US-ABC-24-00001',
  referenceProvider: 'Spotify',
  referenceId: 'original',
  referencePlaylistId: 'playlist42',
);

Match recording({
  String title = 'Song',
  String artist = 'Artist',
  int seconds = 180,
  String? isrc,
  String id = '1',
}) => Match(
  'Example',
  title,
  artist,
  seconds,
  Uri.https('example.org', '/$id'),
  isrc: isrc,
);

void main() {
  test(
    'valid ISRC is stronger than title and conflicting ISRC rejects a match',
    () {
      expect(
        recording(isrc: 'usabc2400001').confidenceFor(original),
        MatchConfidence.exactIdentifier,
      );
      expect(
        recording(isrc: 'USABC2400002').confidenceFor(original),
        MatchConfidence.none,
      );
      expect(
        recording(isrc: 'invalid').confidenceFor(original),
        MatchConfidence.high,
      );
      expect(recording().confidenceFor(original), MatchConfidence.high);
    },
  );

  test('version suffixes, similar artist names and duration do not silently substitute', () {
    for (final title in [
      'Song (Remastered)',
      'Song (Live)',
      'Song (Acoustic)',
    ]) {
      expect(
        recording(title: title).confidenceFor(original),
        MatchConfidence.none,
      );
    }
    expect(
      recording(artist: 'The Artist').confidenceFor(original),
      MatchConfidence.none,
    );
    expect(
      recording(seconds: 185).confidenceFor(original),
      MatchConfidence.low,
    );
    expect(
      Match.preferred(original, [recording(), recording(id: '2')]),
      hasLength(2),
    );
    expect(
      Match.preferred(original, [
        recording(),
        recording(id: '2', isrc: 'USABC2400001'),
      ]).single.url.path,
      '/2',
    );
  });

  test(
    'portable attribution survives import, local serialization and re-export',
    () {
      final evidence = TrackProvenance(
        provider: 'Jamendo',
        id: '42',
        source: 'https://www.jamendo.com/track/42',
        title: 'Song',
        creator: 'Artist',
        seconds: 180,
        retrievedAt: DateTime.utc(2026),
        licenseUrl: 'https://creativecommons.org/licenses/by/4.0/',
        audio: 'https://example.org/private.mp3',
        downloadAllowed: true,
      );
      const playlist = (
        name: 'Mix',
        artwork: null,
        url: 'https://open.spotify.com/playlist/playlist42',
        tracks: [original],
      );
      final encoded = encodePlaylist(
        playlist,
        provenance: {'old-id': evidence},
      );
      expect(encoded, isNot(contains('private.mp3')));
      final imported = decodePlaylist(encoded);
      final persisted = Track.fromJson(imported.tracks.single.toJson());
      expect(persisted.referencePlaylistId, 'playlist42');
      expect(persisted.referenceId, 'original');
      expect(persisted.attribution, evidence.attribution);
      expect(persisted.importedEvidence!.canDownload, isFalse);
      expect(
        decodePlaylist(encodePlaylist(imported))
            .tracks
            .single
            .importedEvidence!
            .licenseUrl,
        evidence.licenseUrl,
      );
    },
  );
}
