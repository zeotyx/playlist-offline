import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'desktop_audio_tools.dart';
import 'provenance.dart';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

class Track {
  final String id, title, artist, spotifyUrl;
  final int seconds;
  final String? artwork, album, referenceProvider, referenceId, isrc;
  final String? referencePlaylistId, attribution;
  final TrackProvenance? importedEvidence;

  const Track(
    this.id,
    this.title,
    this.artist,
    this.seconds,
    this.spotifyUrl, {
    this.artwork,
    this.album,
    this.referenceProvider,
    this.referenceId,
    this.isrc,
    this.referencePlaylistId,
    this.attribution,
    this.importedEvidence,
  });

  factory Track.fromJson(Map<String, dynamic> json) => Track(
    json['id'],
    json['title'],
    json['artist'],
    json['seconds'],
    json['spotifyUrl'],
    artwork: json['artwork'] as String?,
    album: json['album'] as String?,
    referenceProvider: json['referenceProvider'] as String?,
    referenceId: json['referenceId'] as String?,
    isrc: json['isrc'] as String?,
    referencePlaylistId: json['referencePlaylistId'] as String?,
    attribution: json['attribution'] as String?,
    importedEvidence: TrackProvenance.readPortable(json['provenance']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'seconds': seconds,
    'spotifyUrl': spotifyUrl,
    if (artwork != null) 'artwork': artwork,
    if (album != null) 'album': album,
    if (referenceProvider != null) 'referenceProvider': referenceProvider,
    if (referenceId != null) 'referenceId': referenceId,
    if (isrc != null) 'isrc': isrc,
    if (referencePlaylistId != null) 'referencePlaylistId': referencePlaylistId,
    if (attribution != null) 'attribution': attribution,
    if (importedEvidence != null)
      'provenance': importedEvidence!.portableJson(),
  };
}

class Playlist {
  final String id, name;
  final String? soundCloudUrl, artwork;
  final PlaylistSource? catalogSource;
  final Uri? publicUrl;
  final int? trackCount;
  final String? owner;
  const Playlist(
    this.id,
    this.name, {
    this.soundCloudUrl,
    this.artwork,
    this.catalogSource,
    this.publicUrl,
    this.trackCount,
    this.owner,
  });
  PlaylistSource get source =>
      catalogSource ??
      (isSoundCloud ? PlaylistSource.soundCloud : PlaylistSource.spotify);
  bool get isSoundCloud => soundCloudUrl != null;

  Uri get url =>
      publicUrl ??
      Uri.parse(soundCloudUrl ?? 'https://open.spotify.com/playlist/$id');
}

Future<Map<String, dynamic>> getJson(
  Uri uri, {
  Map<String, String>? headers,
  http.Client? client,
}) async {
  final response =
      await (client?.get(uri, headers: headers) ??
              http.get(uri, headers: headers))
          .timeout(const Duration(seconds: 20));
  if (response.statusCode != 200) {
    throw Exception('${uri.host} returned HTTP ${response.statusCode}.');
  }
  return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
}

typedef LyricLine = ({Duration at, String text});
typedef TrackLyrics = ({String? plain, List<LyricLine> lines});

Future<TrackLyrics?> trackLyrics(Track track) async {
  if (track.artist.trim().isEmpty) return null;
  final response = await http
      .get(
        Uri.https('lrclib.net', '/api/get', {
          'track_name': track.title,
          'artist_name': track.artist,
          if (track.seconds > 0) 'duration': '${track.seconds}',
        }),
        headers: {'User-Agent': 'PlaylistOffline/0.2'},
      )
      .timeout(const Duration(seconds: 10));
  if (response.statusCode == 404) return null;
  if (response.statusCode != 200)
    throw Exception('Lyrics are temporarily unavailable.');
  final data = jsonDecode(utf8.decode(response.bodyBytes));
  if (data['instrumental'] == true) return null;
  final plain = data['plainLyrics'];
  final synced = data['syncedLyrics'];
  final lines = <LyricLine>[];
  final timestamp = RegExp(r'^\[(\d+):(\d+(?:\.\d+)?)\]\s*(.+)$');
  if (synced is String) {
    for (final line in const LineSplitter().convert(synced)) {
      final match = timestamp.firstMatch(line);
      if (match == null || match[3]!.trim().isEmpty) continue;
      final millis =
          (int.parse(match[1]!) * 60 + double.parse(match[2]!)) * 1000;
      lines.add((
        at: Duration(milliseconds: millis.round()),
        text: match[3]!.trim(),
      ));
    }
    lines.sort((a, b) => a.at.compareTo(b.at));
  }
  final fullText = plain is String && plain.trim().isNotEmpty
      ? plain.trim()
      : null;
  return fullText == null && lines.isEmpty
      ? null
      : (plain: fullText, lines: lines);
}

Future<Map<String, dynamic>?> trackCredits(Track track) async {
  final id = RegExp(r'^deezer-([0-9]+)$').firstMatch(track.id)?.group(1);
  if (id == null) return null;
  final details = await getJson(Uri.https('api.deezer.com', '/track/$id'));
  return details['error'] == null ? details : null;
}

typedef WritingCredits = ({Map<String, Set<String>> roles, Uri source});

final _creditsQueue = TransferQueue(1);
DateTime? _lastCreditsRequest;

Future<Map<String, dynamic>> _musicBrainz(
  String path,
  Map<String, String> query,
) => _creditsQueue.run(() async {
  final last = _lastCreditsRequest;
  if (last != null) {
    final delay =
        const Duration(milliseconds: 1100) - DateTime.now().difference(last);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
  }
  _lastCreditsRequest = DateTime.now();
  return getJson(
    Uri.https('musicbrainz.org', '/ws/2/$path', {'fmt': 'json', ...query}),
    headers: {
      'User-Agent': 'Velocear/0.2 (https://github.com/zeotyx/playlist-offline)',
    },
  );
});

Future<WritingCredits?> songwritingCredits(Track track, Object? isrc) async {
  if (isrc is! String || !RegExp(r'^[A-Z0-9]{12}$').hasMatch(isrc)) return null;
  final lookup = await _musicBrainz('isrc/$isrc', {});
  final recordings = lookup['recordings'];
  if (recordings is! List) return null;
  final matches = recordings
      .whereType<Map<String, dynamic>>()
      .where(
        (recording) =>
            recording['title']?.toString().trim().toLowerCase() ==
            track.title.trim().toLowerCase(),
      )
      .toList();
  if (matches.length != 1) return null;
  final id = matches.single['id'];
  if (id is! String || !RegExp(r'^[0-9a-f-]{36}$').hasMatch(id)) return null;
  final recording = await _musicBrainz('recording/$id', {
    'inc': 'work-rels+work-level-rels+artist-rels',
  });
  const labels = {
    'writer': 'Songwriting',
    'composer': 'Composition',
    'lyricist': 'Lyrics',
  };
  final roles = <String, Set<String>>{};
  for (final relation
      in (recording['relations'] as List? ?? []).whereType<Map>()) {
    if (relation['type'] != 'performance') continue;
    final work = relation['work'];
    if (work is! Map) continue;
    for (final credit in (work['relations'] as List? ?? []).whereType<Map>()) {
      final role = labels[credit['type']];
      final artist = credit['artist'];
      final name = credit['target-credit'];
      final credited = name is String && name.isNotEmpty
          ? name
          : artist is Map
          ? artist['name']
          : null;
      if (role != null && credited is String && credited.isNotEmpty) {
        roles.putIfAbsent(role, () => {}).add(credited);
      }
    }
  }
  if (roles.isEmpty) return null;
  return (roles: roles, source: Uri.https('musicbrainz.org', '/recording/$id'));
}

enum PlaylistSource {
  deezer('Deezer'),
  spotify('Spotify'),
  soundCloud('SoundCloud');

  final String label;
  const PlaylistSource(this.label);
}

abstract interface class PlaylistProvider {
  Future<List<Playlist>> search(String query);
  Future<List<Track>> tracks(String id);
}

class Deezer implements PlaylistProvider {
  const Deezer();

  @override
  Future<List<Playlist>> search(String query) async {
    final page = await getJson(
      Uri.https('api.deezer.com', '/search/playlist', {
        'q': query,
        'limit': '20',
      }),
    );
    final items = page['data'];
    if (items is! List) throw Exception('Deezer search is unavailable.');
    return [
      for (final item in items.whereType<Map<String, dynamic>>())
        if (item['public'] == true &&
            item['id'] is int &&
            item['title'] is String)
          Playlist(
            item['id'].toString(),
            item['title'],
            catalogSource: PlaylistSource.deezer,
            publicUrl: Uri.https('www.deezer.com', '/playlist/${item['id']}'),
            artwork: item['picture_medium'] as String?,
            trackCount: item['nb_tracks'] as int?,
            owner: item['creator']?['name'] as String?,
          ),
    ];
  }

  @override
  Future<List<Track>> tracks(String id) async {
    final result = <Track>[];
    var offset = 0;
    while (true) {
      final page = await getJson(
        Uri.https('api.deezer.com', '/playlist/$id/tracks', {
          'limit': '100',
          'index': '$offset',
        }),
      );
      final items = page['data'];
      if (items is! List)
        throw Exception('Deezer playlist tracks are unavailable.');
      for (final item in items.whereType<Map<String, dynamic>>()) {
        final trackId = item['id'];
        final title = item['title'];
        final duration = item['duration'];
        if (trackId is! int || title is! String || duration is! int) continue;
        final artist = item['artist']?['name'];
        result.add(
          Track(
            'deezer-$trackId',
            title,
            artist is String ? artist : '',
            duration,
            'https://www.deezer.com/track/$trackId',
            referenceProvider: 'Deezer',
            referencePlaylistId: id,
            referenceId: '$trackId',
            artwork: item['album']?['cover_medium'] as String?,
            album: item['album']?['title'] as String?,
          ),
        );
      }
      if (page['next'] == null || items.isEmpty) return result;
      offset += items.length;
    }
  }
}

bool isPublicPlaylistLink(Uri link) {
  if (link.scheme != 'https') return false;
  final segments = link.pathSegments;
  final spotify = link.host == 'open.spotify.com';
  return spotify
      ? (segments.length == 2 || segments.length == 3) &&
            segments[segments.length - 2] == 'playlist' &&
            RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(segments.last)
      : {'soundcloud.com', 'www.soundcloud.com'}.contains(link.host) &&
            segments.length == 3 &&
            segments[1] == 'sets';
}

/// Reads track metadata already present in public playlist pages.
Future<(String, List<Track>, int)> importPublicPlaylist(Uri link) async {
  if (!isPublicPlaylistLink(link)) {
    throw Exception('Paste a public Spotify or SoundCloud playlist link.');
  }
  final segments = link.pathSegments;
  final spotify = link.host == 'open.spotify.com';
  final url = spotify
      ? Uri.https('open.spotify.com', '/embed/playlist/${segments.last}')
      : Uri(scheme: 'https', host: 'soundcloud.com', pathSegments: segments);
  final response = await http.get(url).timeout(const Duration(seconds: 20));
  if (response.statusCode != 200) {
    throw Exception(
      'Could not read the public playlist (HTTP ${response.statusCode}).',
    );
  }

  final html = utf8.decode(response.bodyBytes, allowMalformed: true);
  final pattern = spotify
      ? RegExp(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', dotAll: true)
      : RegExp(r'window\.__sc_hydration\s*=\s*(\[.*?\]);', dotAll: true);
  final payload = pattern.firstMatch(html)?.group(1);
  if (payload == null) {
    throw Exception('This playlist page did not expose a public track list.');
  }

  final data = jsonDecode(payload);
  final dynamic playlist;
  if (spotify) {
    playlist = data['props']?['pageProps']?['state']?['data']?['entity'];
  } else {
    final entry = (data as List)
        .where((entry) => entry['hydratable'] == 'playlist')
        .firstOrNull;
    playlist = entry?['data'];
  }
  final items = playlist?[spotify ? 'trackList' : 'tracks'];
  if (items is! List) {
    throw Exception('This playlist page did not expose a public track list.');
  }

  final tracks = <Track>[];
  for (final item in items.whereType<Map<String, dynamic>>()) {
    final title = item['title'];
    final duration = item['duration'];
    if (title is! String || duration is! int) continue;
    if (spotify) {
      final uri = item['uri'];
      if (uri is! String) continue;
      final id = RegExp(r'^spotify:track:([A-Za-z0-9]{22})$')
          .firstMatch(uri)
          ?.group(1);
      if (id == null) continue;
      tracks.add(
        Track(
          id,
          title,
          item['subtitle'] as String? ?? '',
          duration ~/ 1000,
          'https://open.spotify.com/track/$id',
          referenceProvider: 'Spotify',
          referenceId: id,
          referencePlaylistId: segments.last,
        ),
      );
    } else {
      final urn = item['urn'];
      if (urn is! String ||
          !RegExp(r'^soundcloud:tracks:[0-9]+$').hasMatch(urn) ||
          item['sharing'] == 'private')
        continue;
      tracks.add(
        Track(
          urn.replaceAll(':', '-'),
          title,
          item['publisher_metadata']?['artist'] ??
              item['user']?['username'] ??
              '',
          duration ~/ 1000,
          item['permalink_url'] ?? '',
          referenceProvider: 'SoundCloud',
          referenceId: urn,
          referencePlaylistId: segments.join('/'),
        ),
      );
    }
  }
  if (tracks.isEmpty)
    throw Exception('No public track details were available.');
  final name =
      playlist[spotify ? 'name' : 'title'] as String? ?? 'Imported playlist';
  final count = playlist['track_count'];
  return (
    name,
    tracks,
    count is int && count > items.length ? count : items.length,
  );
}

class Spotify implements PlaylistProvider {
  static const redirect = 'http://127.0.0.1:43821/callback';
  String? _token;

  bool get isConnected => _token != null;

  Future<void> connect(
    String clientId,
    Future<bool> Function(Uri) openBrowser,
  ) async {
    final random = Random.secure();
    String nonce() =>
        base64UrlEncode(List.generate(32, (_) => random.nextInt(256)))
            .replaceAll('=', '');
    final verifier = nonce();
    final state = nonce();
    final challenge = base64UrlEncode(
      sha256.convert(ascii.encode(verifier)).bytes,
    ).replaceAll('=', '');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 43821);
    final code = Completer<String>();
    server.listen((request) async {
      final params = request.uri.queryParameters;
      if (request.uri.path != '/callback' || params['state'] != state) {
        request.response.statusCode = 400;
        await request.response.close();
        return;
      }
      final value = params['code'];
      request.response.write(
        value == null
            ? 'Spotify authorization was declined. Return to Playlist Offline.'
            : 'Spotify approved access. Return to Playlist Offline.',
      );
      await request.response.close();
      if (code.isCompleted) return;
      if (value == null) {
        code.completeError(Exception('Spotify authorization was declined.'));
      } else {
        code.complete(value);
      }
    });

    try {
      final url = Uri.https('accounts.spotify.com', '/authorize', {
        'client_id': clientId,
        'response_type': 'code',
        'redirect_uri': redirect,
        'scope': 'playlist-read-private playlist-read-collaborative',
        'state': state,
        'code_challenge_method': 'S256',
        'code_challenge': challenge,
      });
      final authorization = await Future.wait([
        code.future.timeout(const Duration(minutes: 4)),
        openBrowser(url).then((opened) {
          if (!opened) throw Exception('Could not open Spotify sign-in.');
        }),
      ], eagerError: true);
      final response = await http
          .post(
            Uri.https('accounts.spotify.com', '/api/token'),
            body: {
              'client_id': clientId,
              'grant_type': 'authorization_code',
              'code': authorization.first as String,
              'redirect_uri': redirect,
              'code_verifier': verifier,
            },
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception(
          'Spotify sign-in failed (HTTP ${response.statusCode}).',
        );
      }
      _token = jsonDecode(response.body)['access_token'] as String;
    } finally {
      if (!code.isCompleted) {
        code.completeError(Exception('Spotify sign-in ended.'));
      }
      await server.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _get(Uri uri) {
    if (_token == null) throw Exception('Connect Spotify first.');
    if (uri.origin != 'https://api.spotify.com') {
      throw Exception('Invalid Spotify API address.');
    }
    return getJson(uri, headers: {'Authorization': 'Bearer $_token'});
  }

  Stream<dynamic> _items(String path) async* {
    Uri? next = Uri.https('api.spotify.com', path, {'limit': '50'});
    while (next != null) {
      final page = await _get(next);
      yield* Stream.fromIterable(page['items'] as List);
      next = Uri.tryParse(page['next'] as String? ?? '');
      if (next?.host.isEmpty ?? false) next = null;
    }
  }

  Future<List<Playlist>> playlists() => _items('/v1/me/playlists')
      .where((item) => item != null)
      .map(
        (item) => Playlist(
          item['id'],
          item['name'],
          artwork: (item['images'] as List?)?.firstOrNull?['url'],
        ),
      )
      .toList();

  @override
  Future<List<Playlist>> search(String query) async {
    final page = await _get(
      Uri.https('api.spotify.com', '/v1/search', {
        'q': query,
        'type': 'playlist',
        'limit': '10',
      }),
    );
    return [
      for (final item in page['playlists']['items'] as List)
        if (item != null && item['public'] != false)
          Playlist(
            item['id'],
            item['name'],
            artwork: (item['images'] as List?)?.firstOrNull?['url'],
          ),
    ];
  }

  @override
  Future<List<Track>> tracks(String id) async {
    final tracks = <Track>[];
    await for (final entry in _items('/v1/playlists/$id/items')) {
      final item = entry?['item'] ?? entry?['track'];
      if (item == null || item['type'] != 'track' || item['id'] == null) {
        continue;
      }
      tracks.add(
        Track(
          item['id'],
          item['name'],
          (item['artists'] as List).map((artist) => artist['name']).join(', '),
          (item['duration_ms'] as int) ~/ 1000,
          'https://open.spotify.com/track/${item['id']}',
          referenceProvider: 'Spotify',
          referencePlaylistId: id,
          referenceId: item['id'] as String,
          isrc: item['external_ids']?['isrc'] as String?,
        ),
      );
    }
    return tracks;
  }

  Future<Playlist> fromLink(String value) async {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'open.spotify.com' ||
        uri.pathSegments.length < 2 ||
        uri.pathSegments[uri.pathSegments.length - 2] != 'playlist') {
      throw Exception('Paste an open.spotify.com playlist link.');
    }
    final id = uri.pathSegments.last;
    if (!RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(id)) {
      throw Exception('Invalid Spotify playlist ID.');
    }
    final result = await _get(
      Uri.https('api.spotify.com', '/v1/playlists/$id'),
    );
    return Playlist(id, result['name']);
  }
}

class SoundCloud implements PlaylistProvider {
  final String token;
  const SoundCloud(this.token);

  Future<Map<String, dynamic>> _get(Uri uri) {
    if (token.isEmpty)
      throw Exception('Add a SoundCloud access token in Service setup.');
    if (uri.origin != 'https://api.soundcloud.com') {
      throw Exception('Invalid SoundCloud API address.');
    }
    return getJson(uri, headers: {'Authorization': 'OAuth $token'});
  }

  @override
  Future<List<Playlist>> search(String query) async {
    final page = await _get(
      Uri.https('api.soundcloud.com', '/playlists', {
        'q': query,
        'limit': '20',
        'linked_partitioning': 'true',
      }),
    );
    return [
      for (final item in page['collection'] as List)
        if (item['sharing'] == 'public' &&
            item['urn'] is String &&
            item['permalink_url'] is String)
          Playlist(
            item['urn'],
            item['title'],
            soundCloudUrl: item['permalink_url'],
            artwork: item['artwork_url'],
          ),
    ];
  }

  @override
  Future<List<Track>> tracks(String urn) async {
    Uri? next = Uri.https('api.soundcloud.com', '/playlists/$urn/tracks', {
      'linked_partitioning': 'true',
    });
    final result = <Track>[];
    while (next != null) {
      final page = await _get(next);
      for (final item in page['collection'] as List) {
        final id = item?['urn'] as String?;
        if (id == null ||
            item['sharing'] == 'private' ||
            item['duration'] is! int)
          continue;
        final metadata = item['publisher_metadata'];
        result.add(
          Track(
            id.replaceAll(':', '-'),
            item['title'],
            metadata?['artist'] ?? item['user']?['username'] ?? '',
            (item['duration'] as int) ~/ 1000,
            item['permalink_url'] ?? '',
            referenceProvider: 'SoundCloud',
            referencePlaylistId: urn,
            referenceId: id,
            artwork: item['artwork_url'] as String?,
          ),
        );
      }
      next = Uri.tryParse(page['next_href'] as String? ?? '');
      if (next?.host.isEmpty ?? false) next = null;
    }
    return result;
  }
}

enum MatchConfidence { exactIdentifier, high, ambiguous, low, none }

String? normalizeIsrc(String? value) {
  final candidate = value?.trim().toUpperCase().replaceAll('-', '');
  return candidate != null &&
          RegExp(r'^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$').hasMatch(candidate)
      ? candidate
      : null;
}

class Match {
  final String provider, title, artist;
  final int seconds;
  final Uri url;
  final TrackProvenance? provenance;
  final String? isrc;
  const Match(
    this.provider,
    this.title,
    this.artist,
    this.seconds,
    this.url, {
    this.provenance,
    this.isrc,
  });

  MatchConfidence confidenceFor(Track track) {
    final original = normalizeIsrc(track.isrc);
    final candidate = normalizeIsrc(isrc);
    if (original != null && candidate != null) {
      return original == candidate
          ? MatchConfidence.exactIdentifier
          : MatchConfidence.none;
    }
    final evidence = provenance;
    if (evidence != null &&
        track.referenceId == evidence.id &&
        track.referenceProvider?.toLowerCase() ==
            evidence.provider.toLowerCase() &&
        evidence.fileName == null)
      return MatchConfidence.exactIdentifier;

    String normalize(String value) =>
        value.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalize(title) != normalize(track.title) ||
        normalize(artist) != normalize(track.artist))
      return MatchConfidence.none;
    if (seconds <= 0 ||
        track.seconds <= 0 ||
        (seconds - track.seconds).abs() > 3) {
      return MatchConfidence.low;
    }
    if (track.album case final album?
        when evidence?.album != null &&
            normalize(album) != normalize(evidence!.album!)) {
      return MatchConfidence.ambiguous;
    }
    return MatchConfidence.high;
  }

  bool matches(Track track) => {
    MatchConfidence.exactIdentifier,
    MatchConfidence.high,
    MatchConfidence.ambiguous,
  }.contains(confidenceFor(track));

  static List<Match> preferred(Track track, Iterable<Match> candidates) {
    final distinct = {
      for (final match in candidates)
        if (match.matches(track)) match.url: match,
    }.values;
    final exact = distinct
        .where(
          (match) =>
              match.confidenceFor(track) == MatchConfidence.exactIdentifier,
        )
        .toList();
    return exact.isEmpty ? distinct.toList() : exact;
  }
}

class TransferQueue {
  final int limit;
  int _active = 0;
  final _waiting = Queue<Completer<void>>();

  TransferQueue(this.limit);
  bool cancelled = false;

  void cancelPending() {
    cancelled = true;
    while (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete();
    }
  }

  Future<T> run<T>(Future<T> Function() transfer) async {
    if (cancelled) throw const TransferCancelled();
    if (_active < limit) {
      _active++;
    } else {
      final ready = Completer<void>();
      _waiting.add(ready);
      await ready.future;
      if (cancelled) throw const TransferCancelled();
    }
    try {
      return await transfer();
    } finally {
      if (_waiting.isEmpty) {
        _active--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }
}

class TransferCancelled implements Exception {
  const TransferCancelled();
}

typedef ReadProviderJson = Future<Map<String, dynamic>> Function(Uri uri);

abstract interface class AudioProvider {
  Future<List<Match>> search(Track track, {bool streaming = false});
}

class ArchiveAudioProvider implements AudioProvider {
  const ArchiveAudioProvider({this.readJson = getJson});
  final ReadProviderJson readJson;
  static final _metadataRequests = TransferQueue(4);

  @override
  Future<List<Match>> search(Track track, {bool streaming = false}) async {
    if (track.title.trim().isEmpty ||
        track.artist.trim().isEmpty ||
        track.seconds <= 0)
      return [];
    String phrase(String value) =>
        '"${value.replaceAll(r'\', ' ').replaceAll('"', ' ')}"';
    final title = phrase(track.title);
    final artist = phrase(track.artist);
    final page = await readJson(
      Uri.https('archive.org', '/advancedsearch.php', {
        'q': 'mediatype:audio AND creator:$artist AND title:$title',
        'fl[]': 'identifier',
        'rows': '12',
        'output': 'json',
      }),
    );
    final docs = page['response']?['docs'];
    if (docs is! List) throw Exception('Public audio search is unavailable.');
    final identifiers = docs
        .whereType<Map<String, dynamic>>()
        .map((doc) => doc['identifier'])
        .whereType<String>()
        .where(
          (id) =>
              RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id) &&
              id != '.' &&
              id != '..',
        )
        .toSet()
        .take(8)
        .toList();
    // Archive metadata requests are independent. Bound concurrency to avoid
    // overloading Archive while removing the old serial network wait.
    final results = await Future.wait(
      identifiers.map((id) async {
        try {
          return await _metadataRequests.run(() => _archiveMatches(id, track));
        } catch (_) {
          return <Match>[];
        }
      }),
    );
    return results.expand((matches) => matches).toList();
  }

  Future<List<Match>> _archiveMatches(String id, Track track) async {
    final item = await readJson(Uri.https('archive.org', '/metadata/$id'));
    final metadata = item['metadata'];
    final files = item['files'];
    if (metadata is! Map || files is! List) return [];
    final restricted = metadata['access-restricted-item'];
    if (restricted == true || restricted == 'true' || item['is_dark'] == true)
      return [];
    final results = <Match>[];
    for (final file in files.whereType<Map<String, dynamic>>()) {
      final fileLicense = file['licenseurl'];
      final itemLicense = metadata['licenseurl'];
      final license = fileLicense ?? itemLicense;
      final collections = metadata['collection'];
      final name = file['name'];
      final title = file['title'] ?? metadata['title'];
      final artist = file['artist'] ?? file['creator'] ?? metadata['creator'];
      final length = file['length'].toString().split(':');
      final values = length.map(double.tryParse).toList();
      if (name is! String ||
          !RegExp(
            r'\.(mp3|wav|flac|m4a)$',
            caseSensitive: false,
          ).hasMatch(name) ||
          file['private'] == true ||
          file['private'] == 'true' ||
          title is! String ||
          artist is! String ||
          values.any((v) => v == null || !v.isFinite || v < 0))
        continue;
      final path = name.split('/');
      if (path.any((part) => part.isEmpty || part == '.' || part == '..'))
        continue;
      final seconds = values.fold<double>(0, (sum, v) => sum * 60 + v!).round();
      final audio = Uri(
        scheme: 'https',
        host: 'archive.org',
        pathSegments: ['download', id, ...path],
      );
      final provenance = TrackProvenance(
        provider: 'Internet Archive',
        id: id,
        fileName: name,
        title: title,
        creator: artist,
        seconds: seconds,
        source: 'https://archive.org/details/$id',
        metadataUrl: 'https://archive.org/metadata/$id',
        audio: audio.toString(),
        retrievedAt: DateTime.now().toUtc(),
        licenseUrl: license is String ? license : null,
        conflicting:
            fileLicense != null &&
            itemLicense != null &&
            (MusicLicense.parse(fileLicense) !=
                    MusicLicense.parse(itemLicense) ||
                fileLicense
                        .toString()
                        .replaceFirst(RegExp(r'^https?://(?:www\.)?'), '')
                        .replaceFirst(RegExp(r'/$'), '') !=
                    itemLicense
                        .toString()
                        .replaceFirst(RegExp(r'^https?://(?:www\.)?'), '')
                        .replaceFirst(RegExp(r'/$'), '')),
        collections: collections is List
            ? collections.whereType<String>().toList()
            : collections is String
            ? [collections]
            : [],
      );
      if (!provenance.canDownload) continue;
      final match = Match(
        provenance.provider,
        title,
        artist,
        seconds,
        audio,
        provenance: provenance,
      );
      if (match.matches(track)) results.add(match);
    }
    return results;
  }
}

class JamendoAudioProvider implements AudioProvider {
  const JamendoAudioProvider(this.jamendoId, {this.readJson = getJson});
  final String jamendoId;
  final ReadProviderJson readJson;

  @override
  Future<List<Match>> search(Track track, {bool streaming = false}) async {
    final data = await readJson(
      Uri.https('api.jamendo.com', '/v3.0/tracks/', {
        'client_id': jamendoId,
        'namesearch': track.title,
        'artist_name': track.artist,
        'type': 'single albumtrack',
        'audiodlformat': 'mp32',
        'include': 'licenses',
        'limit': '20',
      }),
    );
    if (data['headers']['status'] != 'success') {
      throw Exception('Jamendo rejected the search. Check your client ID.');
    }
    final results = data['results'];
    if (results is! List) return [];
    final matches = <Match>[];
    for (final item in results.whereType<Map>()) {
      final title = item['name'];
      final artist = item['artist_name'];
      final duration = item['duration'];
      final id = item['id'];
      final raw = item[streaming ? 'audio' : 'audiodownload'];
      final audio = raw is String ? Uri.tryParse(raw) : null;
      if (id is! String ||
          title is! String ||
          artist is! String ||
          duration is! int ||
          audio == null ||
          audio.scheme != 'https' ||
          audio.host.isEmpty)
        continue;
      final provenance = TrackProvenance(
        provider: 'Jamendo',
        id: id,
        title: title,
        creator: artist,
        seconds: duration,
        album: item['album_name'] is String ? item['album_name'] : null,
        source: item['shareurl'] is String
            ? item['shareurl']
            : 'https://www.jamendo.com/track/$id',
        audio: streaming ? null : audio.toString(),
        retrievedAt: DateTime.now().toUtc(),
        licenseUrl: item['license_ccurl'] is String
            ? item['license_ccurl']
            : null,
        downloadAllowed: item['audiodownload_allowed'] == true,
      );
      if (streaming || provenance.canDownload) {
        matches.add(
          Match(
            'Jamendo',
            title,
            artist,
            duration,
            audio,
            provenance: provenance,
          ),
        );
      }
    }
    return matches;
  }
}

/// Audius is queried only after the established Archive and Jamendo sources.
class AudiusAudioProvider implements AudioProvider {
  const AudiusAudioProvider(this.apiKey, {this.readJson = getJson});
  final String apiKey;
  final ReadProviderJson readJson;

  @override
  Future<List<Match>> search(Track track, {bool streaming = false}) async {
    if (apiKey.isEmpty || track.title.trim().isEmpty) return [];
    final response = await readJson(
      Uri.https('api.audius.co', '/v1/tracks/search', {
        'query': '${track.title} ${track.artist}',
        'app_name': 'Velocear',
        'api_key': apiKey,
        'limit': '20',
      }),
    );
    final rows = response['data'];
    if (rows is! List) return [];
    final matches = <Match>[];
    for (final item in rows.whereType<Map>()) {
      final id = item['id'];
      final title = item['title'];
      final user = item['user'];
      final artist = user is Map ? user['name'] : null;
      final duration = item['duration'];
      final downloadable = item['downloadable'] == true;
      final license = switch (item['license']) {
        'cc-by' => 'https://creativecommons.org/licenses/by/4.0/',
        'cc-by-sa' => 'https://creativecommons.org/licenses/by-sa/4.0/',
        'cc-by-nd' => 'https://creativecommons.org/licenses/by-nd/4.0/',
        'cc-by-nc' => 'https://creativecommons.org/licenses/by-nc/4.0/',
        'cc-by-nc-sa' => 'https://creativecommons.org/licenses/by-nc-sa/4.0/',
        'cc-by-nc-nd' => 'https://creativecommons.org/licenses/by-nc-nd/4.0/',
        'cc0' => 'https://creativecommons.org/publicdomain/zero/1.0/',
        _ => null,
      };
      if (id is! String ||
          title is! String ||
          artist is! String ||
          duration is! num)
        continue;
      if (duration.toInt() <= 0 ||
          (track.seconds > 0 && (duration.toInt() - track.seconds).abs() > 5))
        continue;
      if (!streaming && !downloadable) continue;
      final audio = Uri.https(
        'api.audius.co',
        '/v1/tracks/$id/${streaming ? 'stream' : 'download'}',
        {'api_key': apiKey},
      );
      final provenance = TrackProvenance(
        provider: 'Audius',
        id: id,
        title: title,
        creator: artist,
        seconds: duration.toInt(),
        source: 'https://audius.co/$id',
        audio: streaming ? null : audio.toString(),
        retrievedAt: DateTime.now().toUtc(),
        licenseUrl: license,
        downloadAllowed: downloadable,
      );
      if (streaming || provenance.canDownload) {
        matches.add(
          Match(
            'Audius',
            title,
            artist,
            duration.toInt(),
            audio,
            provenance: provenance,
          ),
        );
      }
    }
    return matches;
  }
}

class Catalogs {
  final String jamendoId;
  final String audiusApiKey;
  const Catalogs(
    this.jamendoId, {
    this.audioProviders,
    this.transferClient,
    this.audiusApiKey = '',
  });
  final List<AudioProvider>? audioProviders;
  final http.Client? transferClient;
  List<AudioProvider> get providers =>
      audioProviders ??
      [
        const ArchiveAudioProvider(),
        if (jamendoId.isNotEmpty) JamendoAudioProvider(jamendoId),
        if (audiusApiKey.isNotEmpty) AudiusAudioProvider(audiusApiKey),
      ];

  static final _playbackCache =
      <
        (
          String,
          String,
          String,
          String,
          int,
          String?,
          String?,
          String?,
          String?,
        ),
        ({Match match, DateTime expires})
      >{};

  Future<Match?> resolvePlayable(
    Track track, {
    Future<Match?> Function(List<Match>)? chooseMatch,
  }) async {
    final key = (
      jamendoId,
      track.id,
      track.title,
      track.artist,
      track.seconds,
      track.isrc,
      track.referenceProvider,
      track.referenceId,
      track.album,
    );
    final cached = audioProviders == null ? _playbackCache[key] : null;
    if (cached != null && cached.expires.isAfter(DateTime.now()))
      return cached.match;
    final results = await Future.wait([
      for (final provider in providers)
        provider.search(track, streaming: true).catchError((_) => <Match>[]),
    ]);
    final matches = Match.preferred(track, results.expand((items) => items));
    if (matches.isEmpty) return null;
    if (matches.length == 1 &&
        matches.single.confidenceFor(track) != MatchConfidence.ambiguous) {
      if (audioProviders == null) {
        if (_playbackCache.length >= 128)
          _playbackCache.remove(_playbackCache.keys.first);
        _playbackCache[key] = (
          match: matches.single,
          expires: DateTime.now().add(const Duration(minutes: 20)),
        );
      }
      return matches.single;
    }
    final choice = await chooseMatch?.call(matches);
    return matches.contains(choice) ? choice : null;
  }

  static const audioExtensions = ['mp3', 'wav', 'flac', 'm4a'];

  /// Copy a direct audio response into local storage, promoting only a complete file.
  static Future<void> saveAudio(
    Uri url,
    File Function(String) destination, {
    void Function(int?)? onProgress,
    TransferQueue? transfers,
    http.Client? client,
  }) async {
    if (url.scheme != 'https' || url.host.isEmpty) {
      throw Exception('Enter a direct HTTPS audio link.');
    }
    final targetFile = destination('mp3');
    final staging = await targetFile.parent.createTemp('.velocear-audio-');
    final partial = File('${staging.path}/audio.part');
    final transport = client ?? http.Client();
    try {
      final timeout = const Duration(seconds: 25);
      var target = url;
      late http.StreamedResponse response;
      var attempts = 0;
      var redirects = 0;
      while (true) {
        if (transfers?.cancelled == true) throw const TransferCancelled();
        final request = http.Request('GET', target)..followRedirects = false;
        response = await transport.send(request).timeout(timeout);
        if (const {429, 502, 503, 504}.contains(response.statusCode) &&
            attempts < 2) {
          final suggested = response.headers['retry-after'];
          final seconds = suggested == null
              ? 1 << attempts
              : int.tryParse(suggested);
          if (seconds != null && seconds >= 0 && seconds <= 10) {
            await response.stream.listen(null).cancel();
            await Future<void>.delayed(Duration(seconds: seconds));
            attempts++;
            continue;
          }
        }
        final location = response.headers['location'];
        if (!{301, 302, 303, 307, 308}.contains(response.statusCode) ||
            location == null)
          break;
        await response.stream.listen(null).cancel();
        target = target.resolve(location);
        if (++redirects > 4 ||
            target.scheme != 'https' ||
            target.host.isEmpty ||
            target.userInfo.isNotEmpty) {
          throw Exception('Audio download redirected to an unsupported URL.');
        }
      }
      final type = (response.headers['content-type'] ?? '')
          .split(';')
          .first
          .trim()
          .toLowerCase();
      if (response.statusCode != 200 ||
          !(type.startsWith('audio/') ||
              type == 'application/octet-stream' ||
              type == 'binary/octet-stream')) {
        throw Exception(
          'The link did not return an audio file (HTTP ${response.statusCode}).',
        );
      }
      var received = 0;
      final total = response.contentLength;
      const limit = 250 * 1024 * 1024;
      if (total != null && total > limit)
        throw Exception('Audio exceeds the 250 MiB limit.');
      final sample = <int>[];
      await response.stream
          .timeout(timeout)
          .map((chunk) {
            final remaining = 16 - sample.length;
            if (remaining > 0) sample.addAll(chunk.take(remaining));
            if (transfers?.cancelled == true) throw const TransferCancelled();
            received += chunk.length;
            if (received > limit)
              throw Exception('Audio exceeds the 250 MiB limit.');
            onProgress?.call(
              total == null || total == 0
                  ? null
                  : (received * 100 ~/ total).clamp(0, 100),
            );
            return chunk;
          })
          .pipe(partial.openWrite());
      if (transfers?.cancelled == true) throw const TransferCancelled();
      if (received == 0 || (total != null && received != total)) {
        throw Exception('The audio download ended before it was complete.');
      }
      bool signature(String value, [int start = 0]) =>
          sample.length >= start + value.length &&
          String.fromCharCodes(sample.skip(start).take(value.length)) == value;
      final extension = switch (sample) {
        _ when signature('RIFF') && signature('WAVE', 8) => 'wav',
        _ when signature('fLaC') => 'flac',
        _ when signature('ftyp', 4) => 'm4a',
        _
            when signature('ID3') ||
                (sample.length >= 2 &&
                    sample[0] == 255 &&
                    (sample[1] & 0xe6) == 0xe2) =>
          'mp3',
        _ => throw Exception('Choose an MP3, WAV, FLAC, or M4A file.'),
      };
      final promoted = destination(extension);
      if (await promoted.exists()) {
        throw FileSystemException(
          'A file already exists at the selected audio path.',
          promoted.path,
        );
      }
      await partial.rename(promoted.path);
    } finally {
      if (client == null) transport.close();
      await staging.delete(recursive: true);
    }
  }

  Future<TrackProvenance?> download(
    Track track,
    File Function(String) destination, {
    TransferQueue? transfers,
    Future<Match?> Function(List<Match>)? chooseMatch,
    bool alwaysChoose = false,
    void Function(int?)? onProgress,
  }) async {
    final errors = <String>[];
    Future<List<Match>> lookup(Future<List<Match>> request) async {
      try {
        return await request;
      } catch (error) {
        errors.add(error.toString());
        return [];
      }
    }

    final catalogs = await Future.wait([
      for (final provider in providers) lookup(provider.search(track)),
    ]);
    final matches = Match.preferred(
      track,
      catalogs
          .expand((items) => items)
          .where(
            (match) =>
                match.provenance?.canDownload == true &&
                match.provenance?.audio == match.url.toString(),
          ),
    );
    if ((alwaysChoose && matches.isNotEmpty) ||
        matches.length > 1 ||
        (matches.length == 1 &&
            matches.single.confidenceFor(track) == MatchConfidence.ambiguous)) {
      final selected = await chooseMatch?.call(matches);
      if (selected == null || !matches.contains(selected)) {
        throw Exception(
          'Multiple catalog recordings match. No recording selected.',
        );
      }
      matches
        ..clear()
        ..add(selected);
    }
    Future<TrackProvenance?> transferMatches() async {
      for (final match in matches.where((match) => match.matches(track))) {
        try {
          await saveAudio(
            match.url,
            destination,
            onProgress: onProgress,
            transfers: transfers,
            client: transferClient,
          );
          return match.provenance;
        } on TransferCancelled {
          rethrow;
        } catch (error) {
          errors.add('${match.provider}: $error');
        }
      }
      if (errors.isNotEmpty) throw Exception(errors.join('\n'));
      return null;
    }

    return transfers == null
        ? transferMatches()
        : transfers.run(transferMatches);
  }
}

typedef RecordingCandidate = ({
  String id,
  String title,
  String channel,
  int seconds,
  int score,
});

/// Desktop audio lookup using the locally installed media downloader.
Future<String?> downloadDesktopAudio(
  Track track,
  File destination, {
  TransferQueue? transfers,
  void Function(int?)? onProgress,
  Future<String?> Function(List<RecordingCandidate>)? chooseRecording,
}) async {
  if (!supportsDesktopAudioTools ||
      track.seconds <= 0 ||
      track.title.trim().isEmpty ||
      track.artist.trim().isEmpty)
    return null;

  Future<String> runDownloader(List<String> arguments, Duration timeout) =>
      withAudioTools([0, 1, 2], () async {
        final converter = bundledAudioTool('ffmpeg');
        final runtime = bundledAudioTool('deno');
        final process = await Process.start(audioTool('yt-dlp'), [
          if (converter != null) ...['--ffmpeg-location', converter],
          if (runtime != null) ...['--js-runtimes', 'deno:$runtime'],
          '--ignore-config',
          '--socket-timeout',
          '10',
          '--retries',
          '1',
          '--extractor-retries',
          '1',
          ...arguments,
        ]);
        final output = process.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .map((line) {
              if (line.startsWith('VELOCEAR_PROGRESS:')) {
                final percent = RegExp(r'([0-9]+(?:\.[0-9]+)?)%')
                    .firstMatch(line);
                if (percent != null) {
                  final value = double.parse(percent[1]!).round();
                  onProgress?.call(value >= 100 ? null : value);
                }
              }
              return '$line\n';
            })
            .join();
        final errors = process.stderr.drain<void>();
        try {
          final code = await process.exitCode.timeout(timeout);
          await errors;
          if (code != 0)
            throw Exception(
              'The online audio source did not respond successfully.',
            );
          return await output;
        } on TimeoutException {
          process.kill(
            Platform.isWindows ? ProcessSignal.sigterm : ProcessSignal.sigkill,
          );
          await process.exitCode;
          throw Exception('The online audio request timed out.');
        }
      });

  String normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  final title = normalize(track.title);
  final artist = normalize(track.artist);
  if (title.isEmpty || artist.isEmpty) return null;
  final leadArtist = normalize(
    track.artist
        .split(RegExp(r',|\s+(?:feat\.?|ft\.?)\s+', caseSensitive: false))
        .first,
  );
  final artists = {artist, if (leadArtist.isNotEmpty) leadArtist};
  final baseTitle = title.replaceFirst(RegExp(r' (?:feat|ft) .+$'), '');
  final search = jsonDecode(
    await runDownloader([
      '--flat-playlist',
      '--dump-single-json',
      '--',
      'ytsearch12:${track.artist} ${track.title}',
    ], const Duration(seconds: 30)),
  );
  final entries = search['entries'];
  if (entries is! List) return null;

  final ranked = <RecordingCandidate>[];
  for (final item in entries.whereType<Map<String, dynamic>>()) {
    final id = item['id'];
    final name = item['title'];
    final duration = item['duration'];
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) ||
        name is! String ||
        duration is! num ||
        (chooseRecording == null && (duration - track.seconds).abs() > 8))
      continue;
    final videoTitle = normalize(name).replaceFirst(
      RegExp(
        r' (?:official audio|official music video|official video|audio|lyrics|lyric video|visualizer)$',
      ),
      '',
    );
    final channel = normalize(
      (item['channel'] ?? item['uploader'] ?? '').toString(),
    );
    final artistChannel = artists.any(
      (name) =>
          channel == name ||
          channel == '$name topic' ||
          channel == '${name}vevo' ||
          channel == '$name vevo',
    );
    final titleMatch = videoTitle == title || videoTitle == baseTitle;
    final credited = artists.any(
      (name) => {title, baseTitle}.any(
        (song) => videoTitle == '$name $song' || videoTitle == '$song $name',
      ),
    );
    if (chooseRecording == null && !credited && !(artistChannel && titleMatch))
      continue;
    final error = (duration - track.seconds).abs().round();
    ranked.add((
      id: id,
      title: name,
      channel: (item['channel'] ?? item['uploader'] ?? '').toString(),
      seconds: duration.round(),
      score: (artistChannel ? 20 : 10) + (videoTitle == title ? 4 : 0) - error,
    ));
  }
  ranked.sort((a, b) => b.score.compareTo(a.score));
  if (ranked.isEmpty) return null;
  final chosen = chooseRecording == null ? null : await chooseRecording(ranked);
  if (chooseRecording != null && chosen == null) return null;
  final candidates = chosen == null
      ? ranked.take(3)
      : ranked.where((item) => item.id == chosen).take(1);
  if (candidates.isEmpty) return null;
  Future<String?> transferMatches() async {
    final directory = await destination.parent.createTemp('.download-');
    Object? lastError;
    try {
      for (final item in candidates) {
        final temp = File('${directory.path}/track.mp3');
        try {
          await runDownloader([
            '--newline',
            '--progress',
            '--progress-template',
            'download:VELOCEAR_PROGRESS:%(progress._percent_str)s',
            '--no-playlist',
            '--extract-audio',
            '--audio-format',
            'mp3',
            '--audio-quality',
            '2',
            '--output',
            '${directory.path}/track.%(ext)s',
            '--',
            'https://www.youtube.com/watch?v=${item.id}',
          ], const Duration(minutes: 2));
          if (await temp.exists() && await temp.length() > 0) {
            await temp.rename(destination.path);
            return 'Online audio';
          }
          throw Exception('The online source did not return an audio file.');
        } catch (error) {
          lastError = error;
          if (await temp.exists()) await temp.delete();
        }
      }
      if (lastError != null) throw lastError;
      return null;
    } finally {
      await directory.delete(recursive: true);
    }
  }

  return transfers == null ? transferMatches() : transfers.run(transferMatches);
}

List<Track> readLibraryTracks(Object? records) {
  if (records is! List) return [];
  final tracks = <Track>[];
  for (final record in records.whereType<Map<String, dynamic>>()) {
    try {
      tracks.add(Track.fromJson(record));
    } on TypeError {
      // Skip this record and keep the rest of the library.
    }
  }
  return tracks;
}
