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
}) {
  final remaining = tracks.where((item) => item.id != first?.id).toList();
  if (shuffle != ShuffleStyle.off) remaining.shuffle(random);
  final ordered = <Track>[?first];
  final heard = recent.toSet();
  while (remaining.isNotEmpty) {
    var next = 0;
    if (shuffle == ShuffleStyle.smart) {
      final last = ordered.lastOrNull?.artist.toLowerCase();
      int score(Track track) =>
          (heard.contains(track.id) ? 2 : 0) +
          (track.artist.toLowerCase() == last ? 1 : 0);
      for (var index = 1; index < remaining.length; index++) {
        if (score(remaining[index]) < score(remaining[next])) next = index;
      }
    }
    ordered.add(remaining.removeAt(next));
  }
  return ordered;
}

List<Track> tripMix(
  Iterable<Track> tracks,
  Duration duration, {
  Iterable<String> recent = const [],
}) {
  var seconds = 0;
  final mix = <Track>[];
  for (final track in orderPlayback(
    tracks,
    ShuffleStyle.smart,
    recent: recent,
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
