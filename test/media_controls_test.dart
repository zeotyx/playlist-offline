import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playlist_offline/media_controls.dart';
import 'package:playlist_offline/services.dart';

void main() {
  test('publishes metadata, transport controls, seek and idle state', () {
    final handler = MediaControls();
    const track = Track(
      'local-1',
      'First track',
      'Example Artist',
      130,
      '',
      artwork: 'https://example.test/cover.png',
    );

    handler.publish(
      track: track,
      playing: true,
      position: const Duration(seconds: 20),
      canNext: true,
    );
    expect(handler.mediaItem.value?.title, track.title);
    expect(handler.mediaItem.value?.artist, track.artist);
    expect(handler.mediaItem.value?.duration, const Duration(seconds: 130));
    expect(handler.playbackState.value.playing, isTrue);
    expect(
      handler.playbackState.value.updatePosition,
      const Duration(seconds: 20),
    );
    expect(handler.playbackState.value.controls, [
      MediaControl.pause,
      MediaControl.skipToNext,
    ]);
    expect(handler.playbackState.value.systemActions, {MediaAction.seek});

    handler.publish(track: track, playing: false);
    expect(handler.playbackState.value.controls, [MediaControl.play]);

    handler.publish(track: null, playing: false);
    expect(handler.mediaItem.value, isNull);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
  });

  test('forwards media transport events to the app', () async {
    final handler = MediaControls();
    final actions = <Object>[];
    handler.onPlay = () async => actions.add('play');
    handler.onPause = () async => actions.add('pause');
    handler.onNext = () async => actions.add('next');
    handler.onPrevious = () async => actions.add('previous');
    handler.onSeek = (position) async => actions.add(position);

    await handler.play();
    await handler.skipToNext();
    await handler.skipToPrevious();
    await handler.seek(const Duration(seconds: 35));
    await handler.stop(); // Falls back to pause if there is no stop callback.
    expect(actions, [
      'play',
      'next',
      'previous',
      const Duration(seconds: 35),
      'pause',
    ]);
  });
}
