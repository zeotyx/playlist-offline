import 'dart:convert';

import 'services.dart';
import 'provenance.dart';

typedef PortablePlaylist = ({
  String name,
  List<Track> tracks,
  String? artwork,
  String? url,
});

String encodePlaylist(
  PortablePlaylist playlist, {
  Map<String, TrackProvenance> provenance = const {},
}) => const JsonEncoder.withIndent('  ').convert({
  'format': 'velocear-playlist-v1',
  'name': playlist.name,
  'artwork': playlist.artwork,
  'url': playlist.url,
  'tracks': [
    for (final track in playlist.tracks)
      {
        ...track.toJson(),
        if (provenance[track.id] case final evidence?
            when evidence.provider == 'Internet Archive' ||
                evidence.provider == 'Jamendo') ...{
          'attribution': evidence.attribution,
          'provenance': evidence.portableJson(),
        },
      },
  ],
});

PortablePlaylist decodePlaylist(String source) {
  final data = jsonDecode(source);
  if (data is! Map ||
      data['format'] != 'velocear-playlist-v1' ||
      data['name'] is! String ||
      data['tracks'] is! List) {
    throw const FormatException('Choose a Velocear playlist export.');
  }
  String? https(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    return uri?.scheme == 'https' && uri!.host.isNotEmpty
        ? uri.toString()
        : null;
  }

  final name = (data['name'] as String).trim();
  if (name.isEmpty || name.length > 200) {
    throw const FormatException('Playlist name is invalid.');
  }
  final tracks = <String, Track>{};
  for (final item in data['tracks'] as List) {
    if (item is! Map ||
        item['id'] is! String ||
        !RegExp(r'^[A-Za-z0-9._-]{1,140}$').hasMatch(item['id'] as String) ||
        {'.', '..'}.contains(item['id']) ||
        item['title'] is! String ||
        item['artist'] is! String ||
        item['seconds'] is! int ||
        (item['seconds'] as int) < 0) {
      throw const FormatException(
        'The playlist contains an invalid audio reference.',
      );
    }
    tracks[item['id'] as String] = Track(
      item['id'] as String,
      item['title'] as String,
      item['artist'] as String,
      item['seconds'] as int,
      https(item['spotifyUrl']) ?? '',
      artwork: https(item['artwork']),
      album: item['album'] is String ? item['album'] as String : null,
      referenceProvider: item['referenceProvider'] is String
          ? item['referenceProvider'] as String
          : null,
      referenceId: item['referenceId'] is String
          ? item['referenceId'] as String
          : null,
      isrc: item['isrc'] is String ? item['isrc'] as String : null,
      referencePlaylistId: item['referencePlaylistId'] is String
          ? item['referencePlaylistId'] as String
          : null,
      attribution: item['attribution'] is String
          ? item['attribution'] as String
          : null,
      importedEvidence: TrackProvenance.readPortable(item['provenance']),
    );
  }
  return (
    name: name,
    tracks: tracks.values.toList(),
    artwork: https(data['artwork']),
    url: https(data['url']),
  );
}
