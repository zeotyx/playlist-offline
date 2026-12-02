import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final folder = await getApplicationSupportDirectory();
  await folder.create(recursive: true);
  runApp(
    MaterialApp(
      title: 'Velocear',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: Library(folder: folder),
    ),
  );
}

enum AppPalette {
  graphite('Graphite', Color(0xff191b1d), Color(0xff292d30), Color(0xffa9e3da)),
  midnight('Midnight', Color(0xff121925), Color(0xff202d40), Color(0xffa2c7ff)),
  orchid('Orchid', Color(0xff211925), Color(0xff382a40), Color(0xffe6b8f5));

  final String label;
  final Color background, panel, accent;
  const AppPalette(this.label, this.background, this.panel, this.accent);
}

ThemeData appTheme([AppPalette palette = AppPalette.graphite]) => ThemeData(
  brightness: Brightness.dark,
  fontFamily: 'DM Sans',
  colorScheme: ColorScheme.dark(
    primary: palette.accent,
    onPrimary: Color(0xff142527),
    surface: palette.panel,
    onSurface: Color(0xfff1f1f3),
    onSurfaceVariant: Color(0xffababab),
    secondaryContainer: Color(0xff2c2e36),
    onSecondaryContainer: Color(0xfff1f1f3),
    outline: Color(0xff373944),
  ),
  scaffoldBackgroundColor: palette.background,
  textTheme: const TextTheme(
    titleLarge: TextStyle(fontSize: 24, fontWeight: FontWeight.w500),
    headlineSmall: TextStyle(fontSize: 28, fontWeight: FontWeight.w500),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: palette.panel,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
  ),
);

class Library extends StatefulWidget {
  const Library({super.key, required this.folder});
  final Directory folder;
  @override
  State<Library> createState() => _LibraryState();
}

typedef SavedPlaylist = ({
  String name,
  List<Track> tracks,
  String? artwork,
  String? url,
});

class _LibraryState extends State<Library> {
  final player = AudioPlayer();
  final spotify = Spotify();
  static const spotifyClientId = String.fromEnvironment('SPOTIFY_CLIENT_ID');
  static const jamendoClientId = String.fromEnvironment('JAMENDO_CLIENT_ID');
  final client = TextEditingController(text: spotifyClientId);
  final jamendo = TextEditingController(text: jamendoClientId);
  final link = TextEditingController();
  final playlistSearchFocus = FocusNode();
  Timer? playlistImportTimer;
  int searchRevision = 0;
  bool searching = false;
  String searchMessage = "";
  final soundCloudToken = TextEditingController();
  List<Playlist> searchResults = [];
  PlaylistSource searchSource = PlaylistSource.deezer;
  SoundCloud get soundCloud => SoundCloud(soundCloudToken.text.trim());
  List<Playlist> playlists = [];
  final tracks = <Track>[];
  final saved = <String, String>{};
  final status = <String, String>{};
  String title = 'Offline library';
  String message = '';
  final currentTrack = ValueNotifier<Track?>(null);
  Track? get playing => currentTrack.value;
  List<Track> playbackQueue = [];
  final failedDownloads = <String>{};
  List<Track> downloadBatch = [];
  TransferQueue? activeTransfers;
  StreamSubscription<void>? completion;
  bool busy = false;
  int section = 0;
  final availablePlaylists = <String, SavedPlaylist>{};
  String? selectedPlaylist;
  SavedPlaylist? previewPlaylist;
  double? downloadProgress;
  bool selectingTracks = false;
  final selectedTracks = <String>{};
  AppPalette palette = AppPalette.graphite;

  File get index => File('${widget.folder.path}/library.json');
  File file(Track track, [String? extension]) {
    File withExtension(String extension) =>
        File('${widget.folder.path}/${track.id}.$extension');
    if (extension != null) return withExtension(extension);
    for (final format in ['mp3', 'wav', 'flac', 'm4a']) {
      final candidate = withExtension(format);
      if (candidate.existsSync()) return candidate;
    }
    return withExtension('mp3');
  }

  @override
  void initState() {
    super.initState();
    completion = player.onPlayerComplete.listen((_) {
      if (mounted && canSkip(1)) unawaited(run(() => skipTrack(1)));
    });
    try {
      if (!index.existsSync()) return;
      final data = jsonDecode(index.readAsStringSync());
      title = data['title'];
      palette = AppPalette.values.firstWhere(
        (choice) => choice.name == data['theme'],
        orElse: () => AppPalette.graphite,
      );
      searchSource = PlaylistSource.values.firstWhere(
        (source) => source.name == data['searchSource'],
        orElse: () => PlaylistSource.deezer,
      );
      if (spotifyClientId.isEmpty)
        client.text = data['client'] as String? ?? '';
      if (jamendoClientId.isEmpty)
        jamendo.text = data['jamendo'] as String? ?? '';
      saved.addAll(Map<String, String>.from(data['saved']));
      tracks.addAll(
        (data['tracks'] as List).map((item) => Track.fromJson(item)),
      );
      final playlists = data['availablePlaylists'] as Map<String, dynamic>?;
      if (playlists != null) {
        for (final entry in playlists.entries) {
          availablePlaylists[entry.key] = (
            name: entry.value['name'] as String,
            artwork: entry.value['artwork'] as String?,
            url: entry.value['url'] as String?,
            tracks: (entry.value['tracks'] as List)
                .map((item) => Track.fromJson(item))
                .toList(),
          );
        }
      } else if (tracks.isNotEmpty && title != 'Offline library') {
        availablePlaylists['previous'] = (
          name: title,
          tracks: List.of(tracks),
          artwork: null,
          url: null,
        );
      }
    } catch (_) {
      message = 'Could not read the saved library.';
    }
  }

  Future<void> save() async {
    final temporary = File('${index.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'title': title,
        'theme': palette.name,
        'searchSource': searchSource.name,
        'client': client.text.trim(),
        'jamendo': jamendo.text.trim(),
        'tracks': tracks.map((track) => track.toJson()).toList(),
        'saved': saved,
        'availablePlaylists': {
          for (final entry in availablePlaylists.entries)
            entry.key: {
              'name': entry.value.name,
              'artwork': entry.value.artwork,
              'url': entry.value.url,
              'tracks': entry.value.tracks
                  .map((track) => track.toJson())
                  .toList(),
            },
        },
      }),
      flush: true,
    );
    await temporary.rename(index.path);
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await work();
    } catch (error) {
      message = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load(Playlist playlist, {bool preview = false}) async {
    final imported = await switch (playlist.source) {
      PlaylistSource.deezer => const Deezer().tracks(playlist.id),
      PlaylistSource.soundCloud => soundCloud.tracks(playlist.id),
      PlaylistSource.spotify => loadSpotifyTracks(playlist.id),
    };
    if (preview) {
      if (!mounted) return;
      setState(() {
        openPlaylist('${playlist.source.name}:${playlist.id}');
        previewPlaylist = (
          name: playlist.name,
          tracks: imported,
          artwork: playlist.artwork,
          url: playlist.url.toString(),
        );
        section = 1;
      });
      return;
    }
    await importPlaylist(
      '${playlist.source.name}:${playlist.id}',
      playlist.name,
      imported,
      artwork: playlist.artwork,
      url: playlist.url.toString(),
    );
  }

  Future<void> importPlaylist(
    String id,
    String name,
    List<Track> imported, {
    int? total,
    String? artwork,
    String? url,
  }) async {
    if (imported.isEmpty)
      throw Exception('This playlist has no importable tracks.');
    final previous = availablePlaylists[id];
    availablePlaylists[id] = (
      name: name,
      tracks: imported,
      artwork: artwork,
      url: url,
    );
    try {
      await save();
    } catch (_) {
      if (previous == null) {
        availablePlaylists.remove(id);
      } else {
        availablePlaylists[id] = previous;
      }
      rethrow;
    }
    if (!mounted) return;
    setState(() {
      section = 1;
      openPlaylist(id);
      searchRevision++;
      searching = false;
      searchResults = [];
    });
    final count = total != null && imported.length < total
        ? '${imported.length} of $total listed tracks'
        : '${imported.length} tracks';
    message = 'Saved $name · $count';
  }

  Future<int> downloadTracks(List<Track> selection) async {
    final pending = {for (final track in selection) track.id: track}.values
        .where((track) => !file(track).existsSync())
        .toList();
    if (pending.isNotEmpty) {
      final transfers = TransferQueue(4);
      var finished = 0;
      setState(() {
        downloadProgress = 0;
        if (section != 3 || downloadBatch.isEmpty) {
          downloadBatch = pending;
        } else {
          downloadBatch = {
            for (final item in [...downloadBatch, ...pending]) item.id: item,
          }.values.toList();
        }
        activeTransfers = transfers;
        message = 'Finding ${pending.length} tracks…';
      });
      await Future.wait(
        pending.map((track) async {
          await download(track, saveResult: false, transfers: transfers);
          if (!mounted) return;
          setState(() {
            finished++;
            downloadProgress = finished / pending.length;
            final offline = pending
                .where((item) => saved.containsKey(item.id))
                .length;
            message =
                '$offline downloaded · $finished of ${pending.length} processed';
          });
        }),
      );
      downloadProgress = null;
      activeTransfers = null;
      await save();
    }
    return selection.where((track) => file(track).existsSync()).length;
  }

  Future<void> download(
    Track track, {
    bool saveResult = true,
    TransferQueue? transfers,
  }) async {
    if (file(track).existsSync()) return;
    setState(() {
      failedDownloads.remove(track.id);
      status[track.id] = 'Searching…';
    });
    try {
      Object? onlineError;
      String? source;
      try {
        source = await downloadDesktopAudio(
          track,
          file(track, 'mp3'),
          transfers: transfers,
          onProgress: (progress) {
            if (!mounted) return;
            final label = progress == null
                ? 'Finishing audio…'
                : 'Downloading $progress%';
            if (status[track.id] != label)
              setState(() => status[track.id] = label);
          },
        );
      } catch (error) {
        onlineError = error;
      }
      if (source == null && transfers?.cancelled == true) {
        throw const TransferCancelled();
      }
      source ??= await Catalogs(jamendo.text.trim()).download(
        track,
        (extension) => file(track, extension),
        transfers: transfers,
      );
      if (source == null && onlineError != null) throw onlineError;
      if (source == null) {
        failedDownloads.add(track.id);
        status[track.id] = 'No downloadable match';
      } else {
        saved[track.id] = source;
        if (saveResult) await save();
      }
    } on TransferCancelled {
      status[track.id] = 'Cancelled before transfer';
    } catch (error) {
      failedDownloads.add(track.id);
      status[track.id] = error.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() {});
  }

  Future<void> importFiles() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp3'],
    );
    for (final item in result) {
      final path = item.path;
      if (path == null) continue;
      final track = Track(
        'local-${DateTime.now().microsecondsSinceEpoch}',
        item.name,
        'Local file',
        0,
        '',
      );
      final temporary = await File(path).copy('${file(track).path}.part');
      await temporary.rename(file(track).path);
      tracks.add(track);
      saved[track.id] = 'Local file';
      await save();
    }
  }

  Future<void> play(Track track, {List<Track>? queue}) async {
    await player.play(DeviceFileSource(file(track).path));
    if (!mounted) return;
    if (queue != null) {
      playbackQueue = {
        for (final item in queue)
          if (file(item).existsSync()) item.id: item,
      }.values.toList();
    }
    if (!playbackQueue.any((item) => item.id == track.id)) {
      playbackQueue = [track];
    }
    setState(() => currentTrack.value = track);
  }

  bool canSkip(int direction) {
    final current = playbackQueue.indexWhere(
      (track) => track.id == playing?.id,
    );
    final target = current + direction;
    return current >= 0 && target >= 0 && target < playbackQueue.length;
  }

  Future<void> skipTrack(int direction) async {
    if (!canSkip(direction)) return;
    final current = playbackQueue.indexWhere(
      (track) => track.id == playing!.id,
    );
    await play(playbackQueue[current + direction]);
  }

  @override
  void dispose() {
    playlistImportTimer?.cancel();
    completion?.cancel();
    currentTrack.dispose();
    player.dispose();
    client.dispose();
    jamendo.dispose();
    link.dispose();
    playlistSearchFocus.dispose();
    soundCloudToken.dispose();
    super.dispose();
  }

  Widget reveal(Widget child, {int delay = 0}) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return child
        .animate(delay: delay.ms)
        .fadeIn(duration: 320.ms, curve: Curves.easeOut)
        .slideY(begin: .08, end: 0, curve: Curves.easeOutCubic);
  }

  Future<void> connect() async {
    if (client.text.trim().isEmpty) {
      throw Exception('Enter your Spotify client ID in Service setup.');
    }
    await spotify.connect(
      client.text.trim(),
      (url) => launchUrl(url, mode: LaunchMode.externalApplication),
    );
    playlists = await spotify.playlists();
    await save();
  }

  Future<List<Track>> loadSpotifyTracks(String id) async {
    try {
      return await spotify.tracks(id);
    } catch (error) {
      if (error.toString().contains('HTTP 403')) {
        throw Exception(
          'Spotify only allows track imports for playlists you own or collaborate on. You can still open this playlist in Spotify.',
        );
      }
      rethrow;
    }
  }

  bool get hasSearchAccess => switch (searchSource) {
    PlaylistSource.deezer => true,
    PlaylistSource.soundCloud => soundCloud.token.isNotEmpty,
    PlaylistSource.spotify => spotify.isConnected,
  };

  void schedulePlaylistImport(String value) {
    playlistImportTimer?.cancel();
    final revision = ++searchRevision;
    final query = value.trim();
    final canSearch = query.length >= 2 && hasSearchAccess;
    setState(() {
      searchResults = [];
      searchMessage = query.length >= 2 && !hasSearchAccess
          ? 'Connect your selected service in Settings.'
          : '';
      searching = canSearch;
    });
    if (!canSearch) return;
    playlistImportTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted && revision == searchRevision)
        unawaited(findPlaylists(query, revision));
    });
  }

  Future<void> importLink(Uri url) async {
    final (name, imported, total) = await importPublicPlaylist(url);
    await importPlaylist(
      '${url.host}:${url.path}',
      name,
      imported,
      total: total,
      url: url.toString(),
    );
  }

  Future<void> findPlaylists(String query, int revision) async {
    try {
      final results = await switch (searchSource) {
        PlaylistSource.deezer => const Deezer().search(query),
        PlaylistSource.soundCloud => soundCloud.search(query),
        PlaylistSource.spotify => spotify.search(query),
      };
      if (!mounted || revision != searchRevision) return;
      setState(() {
        searchResults = results;
        searching = false;
        searchMessage = results.isEmpty
            ? 'No playlists found for “$query”.'
            : '';
      });
    } catch (error) {
      if (!mounted || revision != searchRevision) return;
      setState(() {
        searching = false;
        searchMessage = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void submitPlaylistSearch() {
    playlistImportTimer?.cancel();
    final revision = ++searchRevision;
    final query = link.text.trim();
    if (query.isEmpty || !hasSearchAccess) {
      setState(() {
        searching = false;
        searchMessage = query.isEmpty
            ? 'Enter a playlist name.'
            : 'Connect your selected service in Settings.';
      });
      return;
    }
    setState(() {
      searching = true;
      searchMessage = '';
    });
    unawaited(findPlaylists(query, revision));
  }

  void focusPlaylistImport() {
    setState(() => section = 2);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && section == 2) playlistSearchFocus.requestFocus();
    });
  }

  void showSettings() {
    var pastedLink = '';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: palette.panel,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            0,
            24,
            24 + MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Settings',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<AppPalette>(
                initialValue: palette,
                decoration: const InputDecoration(labelText: 'Theme'),
                items: [
                  for (final choice in AppPalette.values)
                    DropdownMenuItem(value: choice, child: Text(choice.label)),
                ],
                onChanged: (choice) {
                  if (choice == null) return;
                  setState(() => palette = choice);
                  Navigator.pop(sheetContext);
                  run(save);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<PlaylistSource>(
                initialValue: searchSource,
                decoration: const InputDecoration(
                  labelText: 'Playlist search source',
                ),
                items: [
                  for (final source in PlaylistSource.values)
                    DropdownMenuItem(value: source, child: Text(source.label)),
                ],
                onChanged: (source) {
                  if (source == null) return;
                  setState(() => searchSource = source);
                  schedulePlaylistImport(link.text);
                },
              ),
              const SizedBox(height: 16),
              Text('Import', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              TextField(
                onChanged: (value) => pastedLink = value,
                decoration: const InputDecoration(
                  labelText: 'Public playlist link',
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      run(() async {
                        final uri = Uri.tryParse(pastedLink.trim());
                        if (uri == null)
                          throw Exception('Paste a public playlist link.');
                        await importLink(uri);
                      });
                    },
                    child: const Text('Save playlist from link'),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      run(importFiles);
                    },
                    child: const Text('Import MP3s'),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      run(connect);
                    },
                    child: const Text('Connect Spotify'),
                  ),
                ],
              ),
              if (playlists.isNotEmpty) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<Playlist>(
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Your Spotify playlists',
                  ),
                  items: playlists
                      .map(
                        (playlist) => DropdownMenuItem(
                          value: playlist,
                          child: Text(
                            playlist.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: busy
                      ? null
                      : (playlist) {
                          if (playlist == null) return;
                          Navigator.pop(sheetContext);
                          run(() => load(playlist));
                        },
                ),
              ],
              TextField(
                controller: client,
                readOnly: spotifyClientId.isNotEmpty,
                decoration: const InputDecoration(
                  labelText: 'Spotify client ID',
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: SelectableText(Spotify.redirect),
              ),
              TextField(
                controller: jamendo,
                readOnly: jamendoClientId.isNotEmpty,
                decoration: const InputDecoration(
                  labelText: 'Jamendo client ID',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: soundCloudToken,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'SoundCloud access token (session only)',
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  run(save);
                },
                child: const Text('Save settings'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: appTheme(palette),
    child: Builder(builder: buildDashboard),
  );

  Widget buildDashboard(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final allTracks = {
      for (final track in tracks) track.id: track,
      for (final playlist in availablePlaylists.values)
        for (final track in playlist.tracks) track.id: track,
    };
    final offlineTracks = allTracks.values
        .where((track) => file(track).existsSync())
        .toList();
    final offline = offlineTracks.length;
    final active = previewPlaylist ?? availablePlaylists[selectedPlaylist];
    final visible = section == 3
        ? downloadBatch
        : section == 2
        ? <Track>[]
        : section == 1
        ? active?.tracks ?? offlineTracks
        : tracks;
    final desktop = MediaQuery.sizeOf(context).width >= 760;
    final padding = desktop ? 24.0 : 16.0;
    final content = CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 74, padding, 20),
          sliver: SliverList.list(
            children: [
              if (section == 0) ...[
                reveal(libraryCard(offlineTracks)),
                if (availablePlaylists.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  savedPlaylistShelf(),
                ],
              ] else if (section == 2) ...[
                searchResultsPanel(),
              ] else if (section == 3) ...[
                downloadsHeader(),
              ] else if (active == null) ...[
                Text(
                  'Available playlists',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (availablePlaylists.isEmpty)
                  const Text('Save a playlist from Discover to see it here.'),
                for (final entry in availablePlaylists.entries)
                  ListTile(
                    leading: cover(playlistArt(entry.key, entry.value), 48),
                    title: Text(entry.value.name),
                    subtitle: Text('${entry.value.tracks.length} tracks'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: busy
                        ? null
                        : () => run(() => showSavedPlaylist(entry.key)),
                  ),
              ] else
                playlistHeader(
                  selectedPlaylist!,
                  active,
                  preview: previewPlaylist != null,
                ),
              if (busy)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: AnimatedSwitcher(
                    duration: interfaceMotion(context),
                    child: downloadProgress == null
                        ? const LinearProgressIndicator(key: ValueKey('busy'))
                        : TweenAnimationBuilder<double>(
                            tween: Tween(end: downloadProgress!),
                            duration: interfaceMotion(context),
                            builder: (context, amount, child) =>
                                LinearProgressIndicator(
                                  value: amount,
                                  semanticsLabel: 'Playlist download progress',
                                ),
                          ),
                  ),
                ),
              if (message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: SelectableText(
                    message,
                    style: TextStyle(color: colors.error),
                  ),
                ),
              if (section < 2) ...[
                const SizedBox(height: 28),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        section == 1
                            ? (active == null ? 'Saved tracks' : 'Tracks')
                            : title,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (offline < tracks.length && section == 0)
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                final available = await downloadTracks(tracks);
                                message =
                                    '$available of ${tracks.length} tracks available offline.';
                              }),
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Download all'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (visible.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: Color(0xff2c2e36))),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.library_music_outlined,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                section == 1
                                    ? 'Your saved music will appear here'
                                    : 'Find your first playlist',
                                style: const TextStyle(fontSize: 16),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                section == 1
                                    ? 'Download an available match or import an MP3 to listen offline'
                                    : 'Paste a public playlist link or import your own MP3s',
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (visible.isNotEmpty && desktop)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        SizedBox(width: 44),
                        Expanded(
                          child: Text(
                            'Title',
                            style: TextStyle(
                              color: Color(0xffababab),
                              fontSize: 12,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 120,
                          child: Text(
                            'Duration',
                            style: TextStyle(
                              color: Color(0xffababab),
                              fontSize: 12,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 104,
                          child: Text(
                            'Playback',
                            style: TextStyle(
                              color: Color(0xffababab),
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 0, padding, 24),
          sliver: SliverList.builder(
            itemCount: visible.length,
            itemBuilder: (context, index) => section == 3
                ? downloadRow(visible[index])
                : trackRow(visible[index], playlist: active, queue: visible),
          ),
        ),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(section),
                tween: Tween(begin: 0.0, end: 1.0),
                duration: interfaceMotion(context),
                curve: Curves.easeOutCubic,
                builder: (context, amount, child) => Opacity(
                  opacity: amount,
                  child: Transform.translate(
                    offset: Offset(0, 7 * (1 - amount)),
                    child: child,
                  ),
                ),
                child: content,
              ),
            ),
            Positioned(
              top: 10,
              left: padding,
              right: padding,
              child: glassHeader(context),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (playing != null) playerBar(colors),
          navigationDock(colors),
        ],
      ),
    );
  }

  Duration interfaceMotion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 220);

  Widget glassHeader(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: Colors.white24),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(
                  palette.panel,
                  Colors.white,
                  .10,
                )!.withValues(alpha: .80),
                palette.panel.withValues(alpha: .62),
              ],
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.graphic_eq_rounded, color: colors.primary, size: 20),
              const SizedBox(width: 10),
              Expanded(child: playlistSearchField()),
              const SizedBox(width: 8),
              IconButton(
                tooltip: activeTransfers == null
                    ? 'Downloads'
                    : 'Downloads in progress',
                icon: Badge(
                  isLabelVisible: activeTransfers != null,
                  child: Icon(
                    section == 3 ? Icons.download : Icons.download_outlined,
                    size: 21,
                  ),
                ),
                color: section == 3 ? colors.primary : colors.onSurfaceVariant,
                onPressed: () {
                  playlistSearchFocus.unfocus();
                  setState(() => section = section == 3 ? 1 : 3);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget downloadsHeader() {
    final files = downloadBatch
        .where((track) => file(track).existsSync())
        .length;
    final failed = downloadBatch
        .where((track) => failedDownloads.contains(track.id))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Downloads', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          downloadBatch.isEmpty
              ? 'Download tracks from a saved playlist to see them here.'
              : '$files of ${downloadBatch.length} saved offline',
        ),
        const SizedBox(height: 8),
        if (activeTransfers != null)
          OutlinedButton(
            onPressed: activeTransfers!.cancelled
                ? null
                : () => setState(() {
                    activeTransfers!.cancelPending();
                    message = 'Waiting for active downloads to finish.';
                  }),
            child: const Text('Cancel pending'),
          )
        else if (failed.isNotEmpty)
          TextButton.icon(
            onPressed: busy
                ? null
                : () => run(() async {
                    final saved = await downloadTracks(failed);
                    message =
                        '$saved of ${failed.length} retried tracks saved.';
                  }),
            icon: const Icon(Icons.refresh_rounded),
            label: Text('Retry failed (${failed.length})'),
          ),
      ],
    );
  }

  Widget downloadRow(Track track) {
    final offline = file(track).existsSync();
    return ListTile(
      leading: cover(track.artwork, 42),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(offline ? 'Saved offline' : status[track.id] ?? 'Pending'),
      trailing: offline ? const Icon(Icons.check_circle_outline) : null,
    );
  }

  String playlistSearchSummary(Playlist playlist) {
    final saved = availablePlaylists['${playlist.source.name}:${playlist.id}'];
    final total = saved?.tracks.length ?? playlist.trackCount;
    final offline =
        saved?.tracks.where((track) => file(track).existsSync()).length ?? 0;
    return [
      playlist.source.label,
      if (total != null) '$total tracks',
      if (saved != null) offline > 0 ? '$offline offline' : 'Saved',
    ].join(' · ');
  }

  Widget navigationDock(ColorScheme colors) {
    const destinations = [
      (Icons.home_rounded, 'Home'),
      (Icons.library_music_outlined, 'Library'),
      (Icons.search_rounded, 'Search'),
      (Icons.settings_outlined, 'Settings'),
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(38),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(palette.panel, Colors.white, .10)!,
                  palette.panel,
                ],
              ),
              border: Border.all(color: Colors.white24),
              boxShadow: [
                BoxShadow(
                  color: colors.primary.withValues(alpha: .14),
                  blurRadius: 22,
                  offset: const Offset(0, 7),
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedAlign(
                  duration: interfaceMotion(context),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment(
                    -1 + 2 * (section == 3 ? 1 : section) / 3,
                    0,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: .25,
                    child: Container(
                      height: 54,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .12),
                        border: Border.all(color: Colors.white12),
                        borderRadius: BorderRadius.circular(32),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var index = 0; index < destinations.length; index++)
                      Expanded(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 54),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 6,
                            ),
                            foregroundColor: section == index
                                ? colors.primary
                                : colors.onSurface,
                            shape: const StadiumBorder(),
                          ),
                          onPressed: index == 3
                              ? (busy ? null : showSettings)
                              : index == 2
                              ? focusPlaylistImport
                              : () => setState(() {
                                  section = index;
                                  if (index == 1) openPlaylist(null);
                                }),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(destinations[index].$1, size: 20),
                              const SizedBox(height: 3),
                              Text(
                                destinations[index].$2,
                                style: const TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget libraryCard(List<Track> available) {
    final phone = MediaQuery.sizeOf(context).width < 560;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        height: phone ? 250 : 242,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: FractionallySizedBox(
                widthFactor: phone ? 1 : .68,
                heightFactor: 1,
                child: Image.asset(
                  'assets/record-deck.jpg',
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: Colors.white24),
                gradient: LinearGradient(
                  begin: phone ? Alignment.bottomLeft : Alignment.centerLeft,
                  end: phone ? Alignment.topRight : Alignment.centerRight,
                  colors: [
                    palette.background.withValues(alpha: .98),
                    palette.panel.withValues(alpha: .76),
                    palette.accent.withValues(alpha: .12),
                  ],
                  stops: const [0, .48, 1],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Align(
                alignment: phone ? Alignment.bottomLeft : Alignment.centerLeft,
                child: SizedBox(
                  width: phone ? 220 : 320,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Velocear',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: phone ? 32 : 46,
                          height: 1.03,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -1.2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Good music goes with you.',
                        style: TextStyle(
                          color: Color(0xffdddde5),
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.accent,
                          foregroundColor: const Color(0xff142527),
                        ),
                        onPressed: busy
                            ? null
                            : () {
                                if (available.isNotEmpty) {
                                  run(
                                    () =>
                                        play(available.first, queue: available),
                                  );
                                } else {
                                  focusPlaylistImport();
                                }
                              },
                        icon: Icon(
                          available.isEmpty
                              ? Icons.search_rounded
                              : Icons.play_arrow_rounded,
                          size: 20,
                        ),
                        label: Text(
                          available.isEmpty ? 'Find a playlist' : 'Play saved',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget playlistSearchField() {
    return TextField(
      controller: link,
      focusNode: playlistSearchFocus,
      enabled: !busy,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 14),
      onChanged: (value) {
        if (section != 2 && value.trim().isNotEmpty)
          setState(() => section = 2);
        schedulePlaylistImport(value);
      },
      onSubmitted: busy
          ? null
          : (_) {
              if (section != 2) setState(() => section = 2);
              submitPlaylistSearch();
            },
      decoration: InputDecoration(
        hintText: 'Search playlists',
        filled: false,
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 32,
          minHeight: 36,
        ),
        suffixIcon: link.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.close, size: 17),
                onPressed: busy
                    ? null
                    : () {
                        link.clear();
                        schedulePlaylistImport('');
                        playlistSearchFocus.requestFocus();
                      },
              ),
      ),
    );
  }

  Widget savedPlaylistShelf() {
    final entries = availablePlaylists.entries.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Saved playlists',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      section = 1;
                      openPlaylist(null);
                    }),
              child: const Text('View library'),
            ),
          ],
        ),
        SizedBox(
          height: 156,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: entries.length,
            separatorBuilder: (context, index) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final entry = entries[index];
              return SizedBox(
                width: 112,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: busy
                      ? null
                      : () => run(() async {
                          setState(() => section = 1);
                          await showSavedPlaylist(entry.key);
                        }),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      cover(playlistArt(entry.key, entry.value), 112),
                      const SizedBox(height: 6),
                      Text(
                        entry.value.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${entry.value.tracks.length} tracks',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget searchResultsPanel() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: const Color(0xff2c2e36)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (searching)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(),
            ),
          if (searchMessage.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(searchMessage),
            ),
          if (searchResults.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Playlists', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            for (final playlist in searchResults)
              ListTile(
                minVerticalPadding: 8,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                leading: cover(playlist.artwork, 52),
                title: Text(
                  playlist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(playlistSearchSummary(playlist)),
                onTap: busy
                    ? null
                    : () => run(() => load(playlist, preview: true)),
                trailing: IconButton(
                  tooltip: 'Save playlist',
                  onPressed:
                      busy ||
                          availablePlaylists.containsKey(
                            '${playlist.source.name}:${playlist.id}',
                          )
                      ? null
                      : () => run(() => load(playlist)),
                  icon: Icon(
                    availablePlaylists.containsKey(
                          '${playlist.source.name}:${playlist.id}',
                        )
                        ? Icons.check_circle_outline
                        : Icons.add_circle_outline_rounded,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> showSavedPlaylist(String id) async {
    setState(() => openPlaylist(id));
    final playlist = availablePlaylists[id];
    if (playlist == null ||
        !id.startsWith('deezer:') ||
        playlist.tracks.isEmpty ||
        playlist.tracks.any((track) => track.artwork != null))
      return;
    try {
      final fresh = await const Deezer().tracks(id.split(':').last);
      final covers = {for (final track in fresh) track.id: track.artwork};
      if (!mounted || !covers.values.any((artwork) => artwork != null)) return;
      availablePlaylists[id] = (
        name: playlist.name,
        artwork: playlist.artwork,
        url: playlist.url,
        tracks: [
          for (final track in playlist.tracks)
            Track(
              track.id,
              track.title,
              track.artist,
              track.seconds,
              track.spotifyUrl,
              artwork: covers[track.id],
            ),
        ],
      );
      try {
        await save();
      } catch (_) {
        availablePlaylists[id] = playlist;
      }
    } catch (_) {
      // The playlist remains available when covers cannot be refreshed.
    }
  }

  void openPlaylist(String? id) {
    selectedPlaylist = id;
    previewPlaylist = null;
    selectingTracks = false;
    selectedTracks.clear();
  }

  String? playlistArt(String id, SavedPlaylist playlist) =>
      playlist.artwork ??
      (id.startsWith('deezer:')
          ? 'https://api.deezer.com/playlist/${id.split(':').last}/image'
          : null);

  Widget cover(String? artwork, double size) {
    final fallback = ColoredBox(
      color: const Color(0xff2c353c),
      child: Icon(Icons.music_note_rounded, size: size * .42),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(
        dimension: size,
        child: artwork == null
            ? fallback
            : Image.network(
                artwork,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => fallback,
              ),
      ),
    );
  }

  Widget playlistHeader(
    String id,
    SavedPlaylist playlist, {
    required bool preview,
  }) {
    final tracks = playlist.tracks;
    final selection = selectingTracks
        ? tracks.where((track) => selectedTracks.contains(track.id)).toList()
        : tracks;
    final url = Uri.tryParse(
      playlist.url ??
          (id.startsWith('deezer:')
              ? 'https://www.deezer.com/playlist/${id.split(':').last}'
              : ''),
    );
    final count = tracks.where((track) => file(track).existsSync()).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: busy
              ? null
              : () => setState(() {
                  openPlaylist(null);
                  if (preview) section = 2;
                }),
          icon: const Icon(Icons.arrow_back_rounded),
          label: Text(preview ? 'Search results' : 'Available playlists'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            cover(playlistArt(id, playlist), 108),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    playlist.name,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 6),
                  Text('${tracks.length} tracks · $count offline'),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (preview)
              FilledButton.icon(
                onPressed: busy || tracks.isEmpty
                    ? null
                    : () => run(
                        () => importPlaylist(
                          id,
                          playlist.name,
                          tracks,
                          artwork: playlist.artwork,
                          url: playlist.url,
                        ),
                      ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Save playlist'),
              ),
            if (!preview) ...[
              FilledButton.icon(
                onPressed:
                    busy ||
                        selection.isEmpty ||
                        selection.every((track) => file(track).existsSync())
                    ? null
                    : () => run(() async {
                        final saved = await downloadTracks(selection);
                        message =
                            '$saved of ${selection.length} tracks available offline.';
                      }),
                icon: const Icon(Icons.download_rounded, size: 20),
                label: Text(
                  selectingTracks ? 'Download selected' : 'Download all',
                ),
              ),
              TextButton(
                onPressed: busy || tracks.isEmpty
                    ? null
                    : () => setState(() {
                        selectingTracks = !selectingTracks;
                        selectedTracks.clear();
                      }),
                child: Text(selectingTracks ? 'Done' : 'Select tracks'),
              ),
            ],
            if (!preview &&
                tracks.any((track) => failedDownloads.contains(track.id)))
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        final failed = tracks
                            .where(
                              (track) => failedDownloads.contains(track.id),
                            )
                            .toList();
                        final count = await downloadTracks(failed);
                        message =
                            '$count of ${failed.length} retried tracks are now offline.';
                      }),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry failed tracks'),
              ),
            if (!selectingTracks && url?.scheme == 'https')
              IconButton(
                tooltip: 'Open playlist in browser',
                onPressed: () =>
                    launchUrl(url!, mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new_rounded, size: 20),
              ),
            if (selectingTracks) ...[
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        if (selection.length == tracks.length) {
                          selectedTracks.clear();
                        } else {
                          selectedTracks.addAll(
                            tracks.map((track) => track.id),
                          );
                        }
                      }),
                child: Text(
                  selection.length == tracks.length
                      ? 'Clear selection'
                      : 'Select all',
                ),
              ),
              TextButton(
                onPressed: busy || selection.isEmpty
                    ? null
                    : () => run(() async {
                        final retained = this.tracks.toList();
                        for (final track in selection) {
                          if (file(track).existsSync() &&
                              !this.tracks.any(
                                (entry) => entry.id == track.id,
                              )) {
                            this.tracks.add(track);
                          }
                        }
                        availablePlaylists[id] = (
                          name: playlist.name,
                          artwork: playlist.artwork,
                          url: playlist.url,
                          tracks: tracks
                              .where(
                                (track) => !selectedTracks.contains(track.id),
                              )
                              .toList(),
                        );
                        try {
                          await save();
                        } catch (_) {
                          availablePlaylists[id] = playlist;
                          this.tracks
                            ..clear()
                            ..addAll(retained);
                          rethrow;
                        }
                        openPlaylist(id);
                        message =
                            'Removed ${selection.length} tracks from the playlist.';
                      }),
                child: Text('Remove selected (${selection.length})'),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget trackRow(
    Track track, {
    SavedPlaylist? playlist,
    required List<Track> queue,
  }) {
    final available = file(track).existsSync();
    void toggle() => setState(() {
      if (!selectedTracks.add(track.id)) selectedTracks.remove(track.id);
    });
    final picking = playlist != null && selectingTracks;
    return ListTile(
      dense: true,
      tileColor: playing?.id == track.id ? const Color(0xff263538) : null,
      leading: cover(
        track.artwork ??
            (playlist == null
                ? null
                : playlistArt(selectedPlaylist!, playlist)),
        42,
      ),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${track.artist}${available
            ? ' · Offline'
            : status[track.id] == null
            ? ''
            : ' · ${status[track.id]}'}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: busy
          ? null
          : picking
          ? toggle
          : available
          ? () => run(() => play(track, queue: queue))
          : null,
      trailing: picking
          ? Checkbox(
              value: selectedTracks.contains(track.id),
              onChanged: busy ? null : (_) => toggle(),
            )
          : available
          ? IconButton(
              tooltip: 'Play offline',
              onPressed: busy
                  ? null
                  : () => run(() => play(track, queue: queue)),
              icon: const Icon(Icons.play_arrow_rounded),
            )
          : null,
    );
  }

  Future<void> showNowPlaying() async {
    final track = playing;
    if (track == null) return;
    final position = await player.getCurrentPosition() ?? Duration.zero;
    final duration =
        await player.getDuration() ?? Duration(seconds: track.seconds);
    if (!mounted || playing?.id != track.id) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Theme(
          data: appTheme(palette),
          child: ValueListenableBuilder<Track?>(
            valueListenable: currentTrack,
            builder: (context, current, _) {
              if (current == null) return const SizedBox.shrink();
              return NowPlaying(
                key: ValueKey(current.id),
                track: current,
                player: player,
                position: current.id == track.id ? position : Duration.zero,
                duration: current.id == track.id
                    ? duration
                    : Duration(seconds: current.seconds),
                artwork: Hero(
                  tag: 'playing-cover-${current.id}',
                  child: cover(current.artwork, 240),
                ),
                replay: () => play(current),
                previous: () => run(() => skipTrack(-1)),
                next: () => run(() => skipTrack(1)),
                queue: List.of(playbackQueue),
                playQueued: (item) => run(() => play(item)),
                reorderQueue: (order) => playbackQueue = List.of(order),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget playerBar(ColorScheme colors) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 746),
            child: reveal(
              Material(
                borderRadius: BorderRadius.circular(12),
                color: const Color(0xff191919),
                child: ListTile(
                  onTap: showNowPlaying,
                  leading: Hero(
                    tag: 'playing-cover-${playing!.id}',
                    child: cover(playing!.artwork, 42),
                  ),
                  title: Text(playing!.title, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    playing!.artist,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: StreamBuilder<PlayerState>(
                    stream: player.onPlayerStateChanged,
                    initialData: player.state,
                    builder: (context, snapshot) {
                      final active = snapshot.data == PlayerState.playing;
                      return IconButton.filled(
                        tooltip: active ? 'Pause' : 'Play',
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                if (active) {
                                  await player.pause();
                                } else if (player.state == PlayerState.paused) {
                                  await player.resume();
                                } else {
                                  await play(playing!);
                                }
                              }),
                        icon: AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : 160.ms,
                          child: Icon(
                            active
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            key: ValueKey(active),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NowPlaying extends StatefulWidget {
  final Track track;
  final AudioPlayer player;
  final Duration position, duration;
  final Widget artwork;
  final Future<void> Function() replay;
  final VoidCallback? previous, next;
  final List<Track> queue;
  final ValueChanged<Track> playQueued;
  final ValueChanged<List<Track>> reorderQueue;
  const NowPlaying({
    super.key,
    required this.track,
    required this.player,
    required this.position,
    required this.duration,
    required this.artwork,
    required this.replay,
    this.previous,
    this.next,
    required this.queue,
    required this.playQueued,
    required this.reorderQueue,
  });

  @override
  State<NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<NowPlaying> {
  late final Future<TrackLyrics?> lyrics = trackLyrics(widget.track);
  late final Future<Map<String, dynamic>?> credits = trackCredits(widget.track);
  late final Future<WritingCredits?> authors = credits.then(
    (details) => songwritingCredits(widget.track, details?['isrc']),
  );
  late final orderedQueue = List<Track>.of(widget.queue);
  final activeLyricKey = GlobalKey();
  int? followedLine;
  double? seeking;

  String clock(Duration time) =>
      '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';

  Widget flowingLyric(
    BuildContext context,
    LyricLine line,
    Duration end,
    Duration position,
  ) {
    final colors = Theme.of(context).colorScheme;
    final letters = line.text.characters.toList(growable: false);
    final length = (end - line.at).inMilliseconds;
    final progress = length <= 0
        ? 1.0
        : ((position - line.at).inMilliseconds / length).clamp(0.0, 1.0);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: reducedMotion ? 1.0 : progress),
      duration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 170),
      builder: (context, amount, child) => Text.rich(
        TextSpan(
          children: [
            for (var index = 0; index < letters.length; index++)
              TextSpan(
                text: letters[index],
                style: TextStyle(
                  color: Color.lerp(
                    colors.onSurfaceVariant,
                    colors.primary,
                    (amount * letters.length - index).clamp(0.0, 1.0),
                  ),
                ),
              ),
          ],
        ),
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget entrance(Widget child, {int delay = 0}) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return child
        .animate(delay: delay.ms)
        .fadeIn(duration: 320.ms)
        .slideY(
          begin: .06,
          end: 0,
          duration: 320.ms,
          curve: Curves.easeOutCubic,
        );
  }

  Future<void> openFullLyrics() async {
    followedLine = null;
    final theme = Theme.of(context);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Theme(
          data: theme,
          child: Scaffold(
            appBar: AppBar(title: Text(widget.track.title)),
            body: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 80),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          widget.track.artist,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 24),
                        lyricsPanel(full: true),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget lyricsPanel({bool full = false}) {
    return FutureBuilder<TrackLyrics?>(
      future: lyrics,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done)
          return const LinearProgressIndicator();
        if (snapshot.hasError) return const Text('Could not load lyrics.');
        final result = snapshot.data;
        if (result == null)
          return const Text('No lyrics found for this track.');
        if (result.lines.isEmpty)
          return SelectableText(
            result.plain ?? '',
            style: TextStyle(height: 1.65, fontSize: full ? 22 : 15),
          );
        return StreamBuilder<Duration>(
          stream: widget.player.onPositionChanged,
          initialData: widget.position,
          builder: (context, snapshot) {
            final position = snapshot.data ?? widget.position;
            final lines = result.lines;
            final current = lines.lastIndexWhere((line) => line.at <= position);
            final reducedMotion = MediaQuery.disableAnimationsOf(context);
            if (full && current >= 0 && current != followedLine) {
              followedLine = current;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final target = activeLyricKey.currentContext;
                if (target != null && followedLine == current) {
                  Scrollable.ensureVisible(
                    target,
                    alignment: .35,
                    duration: reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                  );
                }
              });
            }
            final colors = Theme.of(context).colorScheme;
            final start = full || current < 1 ? 0 : current - 1;
            final end = full
                ? lines.length
                : (start + 4).clamp(0, lines.length);
            final content = Column(
              key: full ? null : ValueKey(current),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = start; index < end; index++)
                  TextButton(
                    key: full && index == current
                        ? activeLyricKey
                        : ValueKey(index),
                    onPressed: () => widget.player.seek(lines[index].at),
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: full ? 12 : 7,
                      ),
                      foregroundColor: colors.onSurfaceVariant,
                    ),
                    child: index == current
                        ? flowingLyric(
                            context,
                            lines[index],
                            index + 1 < lines.length
                                ? lines[index + 1].at
                                : widget.duration > lines[index].at
                                ? widget.duration
                                : lines[index].at + const Duration(seconds: 3),
                            position,
                          )
                        : Text(
                            lines[index].text,
                            style: TextStyle(
                              fontSize: full ? 21 : 17,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                  ),
              ],
            );
            if (full) return content;
            return AnimatedSwitcher(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              child: content,
            );
          },
        );
      },
    );
  }

  Widget creditPanel() {
    final theme = Theme.of(context);
    return FutureBuilder<Map<String, dynamic>?>(
      future: credits,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final artist = data?['artist'];
        final album = data?['album'];
        final name = artist?['name'] as String? ?? widget.track.artist;
        final image = artist?['picture_medium'] as String?;
        final artistPage = Uri.tryParse(artist?['link'] as String? ?? '');
        final release = data?['release_date'] as String?;
        final contributors = (data?['contributors'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .where(
              (credit) => credit['name'] is String && credit['name'] != name,
            )
            .map((credit) {
              final role = credit['role'];
              return role == 'Featured'
                  ? "${credit['name']} (featured artist)"
                  : credit['name'] as String;
            })
            .toSet();
        final details = <(String, String)>[
          if (album?['title'] is String) ('Release', album['title'] as String),
          if (release != null && release.isNotEmpty) ('Released', release),
          if (contributors.isNotEmpty)
            ('Also credited', contributors.join(', ')),
          if (widget.duration > Duration.zero)
            ('Length', clock(widget.duration)),
          ('Playback', 'Available offline'),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('About the artist', style: theme.textTheme.titleLarge),
            const SizedBox(height: 10),
            Material(
              borderRadius: BorderRadius.circular(16),
              color: theme.colorScheme.surface,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundImage: image == null ? null : NetworkImage(image),
                  child: image == null
                      ? const Icon(Icons.person_outline_rounded)
                      : null,
                ),
                title: Text(name.isEmpty ? 'Unknown artist' : name),
                subtitle: Text(
                  artistPage?.scheme == 'https'
                      ? 'Primary artist · View profile'
                      : 'Primary artist',
                ),
                trailing: artistPage?.scheme == 'https'
                    ? const Icon(Icons.open_in_new_rounded, size: 18)
                    : null,
                onTap: artistPage?.scheme == 'https'
                    ? () => launchUrl(
                        artistPage!,
                        mode: LaunchMode.externalApplication,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 24),
            Text('Songwriting credits', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            FutureBuilder<WritingCredits?>(
              future: authors,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Text('Looking up songwriting credits…');
                }
                if (snapshot.hasError)
                  return const Text('Songwriting credits could not be loaded.');
                final result = snapshot.data;
                if (result == null)
                  return const Text(
                    'No songwriting credits found for this recording.',
                  );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final entry in result.roles.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text('${entry.key} · ${entry.value.join(', ')}'),
                      ),
                    TextButton.icon(
                      onPressed: () => launchUrl(
                        result.source,
                        mode: LaunchMode.externalApplication,
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('View credits on MusicBrainz'),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            Text('Track details', style: theme.textTheme.titleLarge),
            const SizedBox(height: 10),
            for (final (label, value) in details)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 105,
                      child: Text(
                        label,
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(child: Text(value)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final player = widget.player;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Now playing')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
              children: [
                entrance(
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      gradient: RadialGradient(
                        radius: .9,
                        colors: [
                          theme.colorScheme.primary.withValues(alpha: .18),
                          theme.scaffoldBackgroundColor,
                        ],
                      ),
                    ),
                    child: Center(child: widget.artwork),
                  ),
                ),
                const SizedBox(height: 22),
                Text(track.title, style: theme.textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(track.artist, style: theme.textTheme.titleMedium),
                const SizedBox(height: 18),
                StreamBuilder<Duration>(
                  stream: player.onDurationChanged,
                  initialData: widget.duration,
                  builder: (context, length) {
                    final duration = length.data ?? Duration.zero;
                    final max = duration.inMilliseconds.toDouble();
                    return StreamBuilder<Duration>(
                      stream: player.onPositionChanged,
                      initialData: widget.position,
                      builder: (context, snapshot) {
                        final position =
                            (seeking ??
                                    snapshot.data!.inMilliseconds.toDouble())
                                .clamp(0.0, max);
                        return Column(
                          children: [
                            Slider(
                              value: max > 0 ? position : 0,
                              max: max > 0 ? max : 1,
                              onChanged: max <= 0
                                  ? null
                                  : (value) => setState(() => seeking = value),
                              onChangeEnd: max <= 0
                                  ? null
                                  : (value) async {
                                      try {
                                        await player.seek(
                                          Duration(milliseconds: value.round()),
                                        );
                                      } finally {
                                        if (mounted)
                                          setState(() => seeking = null);
                                      }
                                    },
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  clock(
                                    Duration(milliseconds: position.round()),
                                  ),
                                ),
                                Text(clock(duration)),
                              ],
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
                Center(
                  child: StreamBuilder<PlayerState>(
                    stream: player.onPlayerStateChanged,
                    initialData: player.state,
                    builder: (context, snapshot) {
                      final active = snapshot.data == PlayerState.playing;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: "Previous track",
                            onPressed:
                                orderedQueue.indexWhere(
                                      (item) => item.id == track.id,
                                    ) >
                                    0
                                ? widget.previous
                                : null,
                            icon: const Icon(Icons.skip_previous_rounded),
                          ),
                          IconButton.filled(
                            tooltip: active ? 'Pause' : 'Play',
                            iconSize: 32,
                            onPressed: () async {
                              if (active) {
                                await player.pause();
                              } else if (player.state == PlayerState.paused) {
                                await player.resume();
                              } else {
                                await widget.replay();
                              }
                            },
                            icon: Icon(
                              active
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next track',
                            onPressed:
                                orderedQueue.indexWhere(
                                      (item) => item.id == track.id,
                                    ) <
                                    orderedQueue.length - 1
                                ? widget.next
                                : null,
                            icon: const Icon(Icons.skip_next_rounded),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (orderedQueue.length > 1)
                  ExpansionTile(
                    title: Text('Play queue · ${orderedQueue.length} tracks'),
                    children: [
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: orderedQueue.length,
                        onReorder: (from, to) {
                          setState(() {
                            final item = orderedQueue.removeAt(from);
                            orderedQueue.insert(to > from ? to - 1 : to, item);
                          });
                          widget.reorderQueue(orderedQueue);
                        },
                        itemBuilder: (context, index) {
                          final item = orderedQueue[index];
                          return ListTile(
                            key: ValueKey(item.id),
                            dense: true,
                            selected: item.id == track.id,
                            title: Text(item.title),
                            subtitle: Text(item.artist),
                            onTap: item.id == track.id
                                ? null
                                : () => widget.playQueued(item),
                            trailing: ReorderableDragStartListener(
                              index: index,
                              child: const Tooltip(
                                message: 'Drag to reorder',
                                child: Icon(Icons.drag_handle_rounded),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: Text('Lyrics', style: theme.textTheme.titleLarge),
                    ),
                    TextButton.icon(
                      onPressed: openFullLyrics,
                      icon: const Icon(Icons.open_in_full_rounded, size: 17),
                      label: const Text('Full lyrics'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                lyricsPanel(),
                const SizedBox(height: 24),
                entrance(creditPanel(), delay: 120),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
