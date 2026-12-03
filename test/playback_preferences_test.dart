import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/playback_preferences.dart';
import 'package:playlist_offline/services.dart';

void main() {
  const first = Track('a', 'First', 'One', 180, '');
  const second = Track('b', 'Second', 'One', 160, '');
  const third = Track('c', 'Third', 'Two', 120, '');
  const fourth = Track('d', 'Fourth', 'Three', 90, '');
  const tracks = [first, second, third, fourth];

  test('smart shuffle preserves the first song and avoids recent repeats', () {
    final ordered = orderPlayback(
      tracks,
      ShuffleStyle.smart,
      first: first,
      recent: [second.id],
      random: Random(4),
    );
    expect(ordered.first, first);
    expect(ordered.last, second);
    expect(ordered.map((item) => item.id).toSet(), {'a', 'b', 'c', 'd'});
  });

  test('standard shuffle keeps every song and trip mix respects its time', () {
    expect(
      orderPlayback(tracks, ShuffleStyle.standard, random: Random(2)).toSet(),
      tracks.toSet(),
    );
    final mix = tripMix(tracks, const Duration(minutes: 5));
    expect(mix, isNotEmpty);
    expect(
      mix.fold(0, (total, track) => total + track.seconds),
      lessThanOrEqualTo(300),
    );
  });
}
