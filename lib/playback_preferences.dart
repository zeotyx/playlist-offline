import 'dart:math';

import 'services.dart';

enum ShuffleStyle { off, standard, smart }

enum RepeatStyle { off, all, one }

List<Track> orderPlayback(
  Iterable<Track> tracks,
  ShuffleStyle shuffle, {
  Iterable<String> recent = const [],
  Track? first,
  Random? random,
}) => _playbackOrder(
  tracks,
  shuffle,
  recent: recent,
  first: first,
  random: random,
).toList();

Iterable<Track> _playbackOrder(
  Iterable<Track> tracks,
  ShuffleStyle shuffle, {
  required Iterable<String> recent,
  Track? first,
  Random? random,
}) sync* {
  final remaining = tracks.where((item) => item.id != first?.id).toList();
  if (shuffle != ShuffleStyle.off) remaining.shuffle(random);
  if (first != null) yield first;
  var lastArtist = first?.artist.toLowerCase();
  final heard = recent.toSet();
  while (remaining.isNotEmpty) {
    var next = 0;
    if (shuffle == ShuffleStyle.smart) {
      int score(Track track) =>
          (heard.contains(track.id) ? 2 : 0) +
          (track.artist.toLowerCase() == lastArtist ? 1 : 0);
      for (var index = 1; index < remaining.length; index++) {
        if (score(remaining[index]) < score(remaining[next])) next = index;
      }
    }
    final track = remaining.removeAt(next);
    lastArtist = track.artist.toLowerCase();
    yield track;
  }
}

List<Track> tripMix(
  Iterable<Track> tracks,
  Duration duration, {
  Iterable<String> recent = const [],
  Random? random,
}) {
  var seconds = 0;
  final mix = <Track>[];
  for (final track in _playbackOrder(
    tracks,
    ShuffleStyle.smart,
    recent: recent,
    random: random,
  )) {
    if (track.seconds <= 0) continue;
    if (seconds + track.seconds > duration.inSeconds && mix.isNotEmpty)
      continue;
    mix.add(track);
    seconds += track.seconds;
    if (seconds >= duration.inSeconds) break;
  }
  return mix;
}
