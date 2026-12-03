import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'services.dart';

class DesktopTrackPanel extends StatefulWidget {
  const DesktopTrackPanel({
    super.key,
    required this.track,
    required this.artwork,
    required this.player,
    required this.queue,
    required this.playTrack,
    required this.close,
    required this.openFullPlayer,
  });

  final Track track;
  final Widget artwork;
  final AudioPlayer player;
  final List<Track> queue;
  final ValueChanged<Track> playTrack;
  final VoidCallback close;
  final VoidCallback openFullPlayer;

  @override
  State<DesktopTrackPanel> createState() => _DesktopTrackPanelState();
}

class _DesktopTrackPanelState extends State<DesktopTrackPanel> {
  int tab = 0;
  late final Future<TrackLyrics?> lyrics = trackLyrics(widget.track);
  late final Future<Map<String, dynamic>?> details = trackCredits(widget.track);
  late final Future<WritingCredits?> writing = details.then(
    (data) => songwritingCredits(widget.track, data?['isrc']),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = widget.track;
    final currentIndex = widget.queue.indexWhere((item) => item.id == track.id);
    final upcoming = widget.queue.skip(currentIndex + 1);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Now Playing', style: theme.textTheme.titleMedium),
              ),
              IconButton(
                tooltip: 'Open full player',
                onPressed: widget.openFullPlayer,
                icon: const Icon(Icons.open_in_full_rounded, size: 18),
              ),
              IconButton(
                tooltip: 'Close track panel',
                onPressed: widget.close,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Center(child: widget.artwork),
          const SizedBox(height: 12),
          Text(track.title, style: theme.textTheme.titleLarge),
          Text(track.artist, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 12),
          Wrap(
            spacing: 5,
            children: [
              for (final (index, label) in [
                'Queue',
                'Lyrics',
                'Artist',
                'Credits',
              ].indexed)
                ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                  showCheckmark: false,
                  selected: tab == index,
                  onSelected: (_) => setState(() => tab = index),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (tab == 0) ...[
            Text('Up next', style: theme.textTheme.titleSmall),
            if (upcoming.isEmpty) const Text('The queue is empty.'),
            for (final item in upcoming.take(20))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.play_arrow_rounded, size: 17),
                title: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  item.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => widget.playTrack(item),
              ),
          ],
          if (tab == 0 && upcoming.length > 20)
            TextButton(
              onPressed: widget.openFullPlayer,
              child: const Text('Full queue'),
            ),
          if (tab == 1)
            FutureBuilder<TrackLyrics?>(
              future: lyrics,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                final result = snapshot.data;
                if (result == null) {
                  return Text(
                    snapshot.hasError
                        ? 'Lyrics unavailable.'
                        : 'No lyrics found.',
                  );
                }
                if (result.lines.isEmpty)
                  return SelectableText(result.plain ?? '');
                return StreamBuilder<Duration>(
                  stream: widget.player.onPositionChanged,
                  builder: (context, time) {
                    final elapsed = time.data ?? Duration.zero;
                    final line = result.lines.lastIndexWhere(
                      (line) => line.at <= elapsed,
                    );
                    final start = math.max(0, line - 1);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (
                          var index = start;
                          index < math.min(start + 5, result.lines.length);
                          index++
                        )
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              result.lines[index].text,
                              style: TextStyle(
                                color: index == line
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                                fontWeight: index == line
                                    ? FontWeight.w700
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        TextButton(
                          onPressed: widget.openFullPlayer,
                          child: const Text('Full lyrics'),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          if (tab == 2) ...[
            Text('Artist', style: theme.textTheme.titleSmall),
            Text(track.artist.isEmpty ? 'Unknown artist' : track.artist),
            if (track.album case final album?) Text(album),
            FutureBuilder<Map<String, dynamic>?>(
              future: details,
              builder: (context, snapshot) {
                final artist = snapshot.data?['artist'];
                final url = artist is Map
                    ? Uri.tryParse(artist['link']?.toString() ?? '')
                    : null;
                if (url == null ||
                    url.scheme != 'https' ||
                    url.host != 'www.deezer.com') {
                  return const SizedBox.shrink();
                }
                return Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => launchUrl(url),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Artist on Deezer'),
                  ),
                );
              },
            ),
          ],
          if (tab == 3) ...[
            Text('Writing credits', style: theme.textTheme.titleSmall),
            FutureBuilder<WritingCredits?>(
              future: writing,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                final roles = snapshot.data?.roles;
                if (roles == null || roles.isEmpty)
                  return const Text('No writing credits available.');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final entry in roles.entries)
                      Text('${entry.key} · ${entry.value.join(', ')}'),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class PlaylistCoverAction extends StatefulWidget {
  const PlaylistCoverAction({super.key, required this.artwork, this.action});

  final Widget artwork;
  final Widget? action;

  @override
  State<PlaylistCoverAction> createState() => _PlaylistCoverActionState();
}

class _PlaylistCoverActionState extends State<PlaylistCoverAction> {
  bool hovering = false;
  bool focused = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => hovering = true),
    onExit: (_) => setState(() => hovering = false),
    child: Focus(
      canRequestFocus: false,
      onFocusChange: (value) => setState(() => focused = value),
      child: Stack(
        alignment: Alignment.bottomRight,
        children: [
          widget.artwork,
          if (widget.action case final action?)
            AnimatedOpacity(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              opacity:
                  hovering || focused || MediaQuery.sizeOf(context).width < 760
                  ? 1
                  : 0,
              child: IgnorePointer(
                ignoring: !hovering && MediaQuery.sizeOf(context).width >= 760,
                child: action,
              ),
            ),
        ],
      ),
    ),
  );
}

class WorkspaceDivider extends StatefulWidget {
  const WorkspaceDivider({
    super.key,
    required this.label,
    required this.onResize,
    required this.onCommit,
  });

  final String label;
  final ValueChanged<double> onResize;
  final VoidCallback onCommit;

  @override
  State<WorkspaceDivider> createState() => _WorkspaceDividerState();
}

class _WorkspaceDividerState extends State<WorkspaceDivider> {
  bool highlighted = false;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.resizeColumn,
      onShowHoverHighlight: (value) => setState(() => highlighted = value),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.arrowLeft): _ResizePanelIntent(-16),
        SingleActivator(LogicalKeyboardKey.arrowRight): _ResizePanelIntent(16),
      },
      actions: {
        _ResizePanelIntent: CallbackAction<_ResizePanelIntent>(
          onInvoke: (intent) {
            widget.onResize(intent.delta);
            widget.onCommit();
            return null;
          },
        ),
      },
      child: Tooltip(
        message: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (event) => widget.onResize(event.delta.dx),
          onHorizontalDragEnd: (_) => widget.onCommit(),
          onHorizontalDragCancel: widget.onCommit,
          child: SizedBox(
            width: 8,
            child: Center(
              child: Container(
                height: 32,
                width: 2,
                color: accent.withValues(alpha: highlighted ? .75 : .22),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResizePanelIntent extends Intent {
  const _ResizePanelIntent(this.delta);

  final double delta;
}
