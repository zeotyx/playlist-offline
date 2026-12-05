import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'desktop_audio_tools.dart';

/// Estimate loudness from the first minute and attenuate louder recordings.
Future<double> measurePlaybackGain(File audio) async {
  try {
    return await withAudioTools([0], () => _measurePlaybackGain(audio));
  } on FormatException {
    return 1;
  } on FileSystemException {
    return 1;
  }
}

Future<double> _measurePlaybackGain(File audio) async {
  try {
    final process = await Process.start(audioTool('ffmpeg'), [
      '-nostdin',
      '-hide_banner',
      '-nostats',
      '-i',
      audio.path,
      '-t',
      '60',
      '-vn',
      '-af',
      'ebur128',
      '-f',
      'null',
      '-',
    ]);
    final output = process.stderr.transform(utf8.decoder).join();
    final drained = process.stdout.drain<void>();
    final timeout = Timer(const Duration(seconds: 5), () {
      process.kill(
        Platform.isWindows ? ProcessSignal.sigterm : ProcessSignal.sigkill,
      );
    });
    try {
      final code = await process.exitCode;
      await drained;
      final log = await output;
      if (code != 0) return 1;
      final matches = RegExp(r'I:\s+(-?[\d.]+) LUFS').allMatches(log);
      final reading = matches.lastOrNull?.group(1);
      final loudness = reading == null ? null : double.tryParse(reading);
      if (loudness == null || loudness <= -18) return 1;
      return pow(10, (-18 - loudness) / 20).toDouble();
    } finally {
      timeout.cancel();
    }
  } on ProcessException {
    return 1;
  }
}
