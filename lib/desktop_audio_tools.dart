import 'dart:io';

import 'capability_manager.dart';
import 'tool_manager.dart';

ToolManager? desktopTools;
CapabilityManager get audioCapabilities => CapabilityManager(desktopTools);

bool get supportsDesktopAudioTools => Platform.isLinux || Platform.isWindows;

String? bundledAudioTool(String name) {
  final managed = desktopTools?.locate(name);
  if (managed != null) return managed;
  final app = File(Platform.resolvedExecutable).parent;
  final suffix = Platform.isWindows ? '.exe' : '';
  final tool = File('${app.path}/audio-tools/$name$suffix');
  return tool.existsSync() ? tool.path : null;
}

String audioTool(String name) => bundledAudioTool(name) ?? name;

Future<T> withAudioTools<T>(List<int> groups, Future<T> Function() work) {
  final manager = desktopTools;
  return manager == null ? work() : manager.use(groups, work);
}
