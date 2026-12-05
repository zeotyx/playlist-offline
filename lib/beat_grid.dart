import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'desktop_audio_tools.dart';

/// A simple pulse estimate for a short window of a local recording.
typedef BeatGrid = ({double period, double firstBeat});

BeatGrid? estimateBeatGrid(List<double> onset, {int framesPerSecond = 50}) {
  if (onset.length < framesPerSecond * 5) return null;
  final average = onset.reduce((a, b) => a + b) / onset.length;
  final peaks = onset.map((value) => max(0.0, value - average)).toList();
  final power = peaks.fold<double>(0, (sum, value) => sum + value * value);
  if (power <= 0) return null;
  var period = 0;
  var best = .29;
  for (
    var lag = (framesPerSecond * .36).round();
    lag <= (framesPerSecond * .86).round();
    lag++
  ) {
    var similarity = 0.0;
    for (var i = lag; i < peaks.length; i++) {
      similarity += peaks[i] * peaks[i - lag];
    }
    final score = similarity / power;
    if (score > best + .008) {
      best = score;
      period = lag;
    }
  }
  if (period == 0) return null;
  final phases = List<double>.filled(period, 0);
  for (var i = 0; i < peaks.length; i++) {
    phases[i % period] += peaks[i];
  }
  var first = 0;
  for (var i = 1; i < phases.length; i++) {
    if (phases[i] > phases[first]) first = i;
  }
  return (period: period / framesPerSecond, firstBeat: first / framesPerSecond);
}

Future<BeatGrid?> analyzeBeatWindow(File file, double start) async {
  try {
    return await withAudioTools([0], () => _analyzeBeatWindow(file, start));
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}

Future<BeatGrid?> _analyzeBeatWindow(File file, double start) async {
  if ((!Platform.isLinux && !Platform.isWindows) || !file.existsSync())
    return null;
  try {
    final process = await Process.start(audioTool('ffmpeg'), [
      '-nostdin',
      '-v',
      'error',
      '-ss',
      start.toStringAsFixed(3),
      '-i',
      file.path,
      '-t',
      '12',
      '-vn',
      '-ac',
      '1',
      '-ar',
      '4000',
      '-f',
      's16le',
      'pipe:1',
    ]);
    final data = BytesBuilder();
    final output = process.stdout.forEach(data.add);
    final errors = process.stderr.drain<void>();
    final int code;
    try {
      code = await process.exitCode.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      process.kill(
        Platform.isWindows ? ProcessSignal.sigterm : ProcessSignal.sigkill,
      );
      await process.exitCode;
      return null;
    }
    await Future.wait([output, errors]);
    if (code != 0) return null;
    final samples = ByteData.sublistView(data.takeBytes());
    final onset = <double>[];
    var previous = 0.0;
    const frameBytes = 160;
    for (
      var at = 0;
      at + frameBytes <= samples.lengthInBytes;
      at += frameBytes
    ) {
      var energy = 0.0;
      for (var byte = at; byte < at + frameBytes; byte += 2) {
        final sample = samples.getInt16(byte, Endian.little) / 32768;
        energy += sample * sample;
      }
      final level = sqrt(energy / (frameBytes / 2));
      onset.add(max(0, level - previous));
      previous = level;
    }
    return estimateBeatGrid(onset);
  } catch (_) {
    return null;
  }
}

({Duration transitionAt, Duration incomingAt})? alignBeatTransition({
  required BeatGrid outgoing,
  required BeatGrid incoming,
  required double outgoingWindowStart,
  required Duration total,
  required int crossfadeSeconds,
}) {
  if ((outgoing.period - incoming.period).abs() / outgoing.period > .055)
    return null;
  final target = total.inMilliseconds / 1000 - crossfadeSeconds;
  final anchor = outgoingWindowStart + outgoing.firstBeat;
  final beat =
      anchor + ((target - anchor) / outgoing.period).round() * outgoing.period;
  if (beat <= 0 || beat >= total.inMilliseconds / 1000 - .35) return null;
  return (
    transitionAt: Duration(milliseconds: (beat * 1000).round()),
    incomingAt: Duration(milliseconds: (incoming.firstBeat * 1000).round()),
  );
}
