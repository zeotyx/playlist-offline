import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'services.dart';

/// Publishes Velocear playback to Android, iOS and Linux media surfaces.
/// The app still owns the player and queue.
class MediaControls extends BaseAudioHandler {
  static MediaControls? instance;
  static Future<MediaControls?>? _initialization;

  static Future<MediaControls?> initialize() => _initialization ??= _connect();

  static Future<MediaControls?> _connect() async {
    if (!Platform.isAndroid && !Platform.isIOS && !Platform.isLinux) {
      return null;
    }
    try {
      instance = await AudioService.init(
        builder: MediaControls.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.playlistoffline.velocear',
          androidNotificationChannelName: 'Velocear',
          androidNotificationChannelDescription: 'Music playback controls',
          androidStopForegroundOnPause: false,
        ),
      );
    } on PlatformException catch (error) {
      debugPrint('Velocear media controls are unavailable: ${error.code}');
    } on MissingPluginException {
      debugPrint('Velocear media controls are not registered.');
    } catch (error) {
      // Linux may be running without a session D-Bus service.
      debugPrint('Velocear media controls are unavailable: $error');
    }
    return instance;
  }

  Future<void> Function()? onPlay, onPause, onStop, onNext, onPrevious;
  Future<void> Function(Duration)? onSeek;

  @override
  Future<void> play() async => onPlay?.call();
  @override
  Future<void> pause() async => onPause?.call();
  @override
  Future<void> stop() async => (onStop ?? onPause)?.call();
  @override
  Future<void> skipToNext() async => onNext?.call();
  @override
  Future<void> skipToPrevious() async => onPrevious?.call();
  @override
  Future<void> seek(Duration position) async => onSeek?.call(position);

  bool _canNext = false;
  bool _canPrevious = false;

  void publish({
    required Track? track,
    required bool playing,
    Duration position = Duration.zero,
    Duration? duration,
    bool canNext = false,
    bool canPrevious = false,
  }) {
    final current = mediaItem.value;
    final nextDuration =
        duration ??
        (track != null && track.seconds > 0
            ? Duration(seconds: track.seconds)
            : null);
    final trackChanged = current?.id != track?.id;
    final itemChanged = trackChanged || current?.duration != nextDuration;
    if (itemChanged) {
      final image = Uri.tryParse(track?.artwork ?? '');
      mediaItem.add(
        track == null
            ? null
            : MediaItem(
                id: track.id,
                title: track.title,
                artist: track.artist,
                duration: nextDuration,
                artUri: image?.scheme == 'https' ? image : null,
              ),
      );
    }
    final previous = playbackState.value;
    final active = track != null && playing;
    final processingState = track == null
        ? AudioProcessingState.idle
        : AudioProcessingState.ready;
    final zero = track == null ? Duration.zero : position;
    if (!itemChanged &&
        previous.playing == active &&
        previous.processingState == processingState &&
        _canNext == canNext &&
        _canPrevious == canPrevious &&
        (previous.updatePosition - zero).abs() <
            const Duration(milliseconds: 900)) {
      return;
    }
    _canNext = canNext;
    _canPrevious = canPrevious;
    final controls = <MediaControl>[
      if (track != null && canPrevious) MediaControl.skipToPrevious,
      if (track != null) active ? MediaControl.pause : MediaControl.play,
      if (track != null && canNext) MediaControl.skipToNext,
    ];
    playbackState.add(
      PlaybackState(
        controls: controls,
        systemActions: {if (track != null) MediaAction.seek},
        androidCompactActionIndices: List.generate(controls.length, (i) => i),
        playing: active,
        updatePosition: zero,
        processingState: processingState,
      ),
    );
  }
}
