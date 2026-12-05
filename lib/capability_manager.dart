import 'tool_manager.dart';

enum AudioCapability {
  localPlayback,
  catalogDownloads,
  playlistImport,
  crossfade,
  tempoAnalysis,
  volumeLeveling,
}

class CapabilityManager {
  const CapabilityManager(this.tools);

  final ToolManager? tools;

  bool available(AudioCapability feature) => switch (feature) {
    AudioCapability.tempoAnalysis ||
    AudioCapability.volumeLeveling => tools?.ready(0) == true,
    _ => true,
  };
}
