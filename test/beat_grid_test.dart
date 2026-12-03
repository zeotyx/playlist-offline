import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/beat_grid.dart';

void main() {
  test('finds a 120 bpm pulse and aligns the incoming recording', () {
    final pulse = List<double>.generate(600, (i) => i % 25 == 5 ? 1 : 0);
    final grid = estimateBeatGrid(pulse)!;
    expect(grid.period, closeTo(.5, .001));
    expect(grid.firstBeat, closeTo(.1, .001));
    final transition = alignBeatTransition(
      outgoing: grid,
      incoming: grid,
      outgoingWindowStart: 55,
      total: const Duration(seconds: 67),
      crossfadeSeconds: 4,
    )!;
    expect(transition.incomingAt, const Duration(milliseconds: 100));
    expect(transition.transitionAt, const Duration(milliseconds: 63100));
  });

  test(
    'uses the ordinary fade when tempo confidence is low or beats differ',
    () {
      expect(estimateBeatGrid(List<double>.filled(600, 0)), isNull);
      expect(
        alignBeatTransition(
          outgoing: (period: .5, firstBeat: 0),
          incoming: (period: .7, firstBeat: 0),
          outgoingWindowStart: 55,
          total: const Duration(seconds: 67),
          crossfadeSeconds: 4,
        ),
        isNull,
      );
    },
  );
}
