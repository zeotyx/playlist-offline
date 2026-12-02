import 'dart:convert';
import 'dart:io';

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
      title: 'Playlist Offline',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: Library(folder: folder),
    ),
  );
}

ThemeData appTheme() => ThemeData(
  brightness: Brightness.dark,
  fontFamily: 'DM Sans',
  colorScheme: const ColorScheme.dark(
    primary: Color(0xffb7e5d7),
    onPrimary: Color(0xff152722),
    surface: Color(0xff202127),
    onSurface: Color(0xfff1f1f3),
    onSurfaceVariant: Color(0xffaaaab5),
    secondaryContainer: Color(0xff303239),
    onSecondaryContainer: Color(0xfff1f1f3),
    outline: Color(0xff41424c),
  ),
  scaffoldBackgroundColor: const Color(0xff191a20),
  textTheme: const TextTheme(
    titleLarge: TextStyle(fontSize: 24, fontWeight: FontWeight.w500),
    headlineSmall: TextStyle(fontSize: 28, fontWeight: FontWeight.w500),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: const Color(0xff272830),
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

class _LibraryState extends State<Library> {
  final player = AudioPlayer();
  final spotify = Spotify();
  static const spotifyClientId = String.fromEnvironment('SPOTIFY_CLIENT_ID');
  static const jamendoClientId = String.fromEnvironment('JAMENDO_CLIENT_ID');
  final client = TextEditingController(text: spotifyClientId);
  final jamendo = TextEditingController(text: jamendoClientId);
  final audius = TextEditingController();
  final link = TextEditingController();
  final soundCloudToken = TextEditingController();
  List<Playlist> searchResults = [];
  bool searchSoundCloud = false;
  SoundCloud get soundCloud => SoundCloud(soundCloudToken.text.trim());
  List<Playlist> playlists = [];
  final tracks = <Track>[];
  final saved = <String, String>{};
  final status = <String, String>{};
  String title = 'Offline library';
  String message = '';
  Track? playing;
  bool busy = false;
  int section = 0;
  final importKey = GlobalKey();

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
    try {
      if (!index.existsSync()) return;
      final data = jsonDecode(index.readAsStringSync());
      title = data['title'];
      if (spotifyClientId.isEmpty)
        client.text = data['client'] as String? ?? '';
      if (jamendoClientId.isEmpty)
        jamendo.text = data['jamendo'] as String? ?? '';
      saved.addAll(Map<String, String>.from(data['saved']));
      tracks.addAll(
        (data['tracks'] as List).map((item) => Track.fromJson(item)),
      );
    } catch (_) {
      message = 'Could not read the saved library.';
    }
  }

  Future<void> save() async {
    final temporary = File('${index.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'title': title,
        'client': client.text.trim(),
        'jamendo': jamendo.text.trim(),
        'tracks': tracks.map((track) => track.toJson()).toList(),
        'saved': saved,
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

  Future<void> load(Playlist playlist) async {
    final imported = playlist.isSoundCloud
        ? await soundCloud.tracks(playlist.id)
        : await loadSpotifyTracks(playlist.id);
    final retained = tracks.where((track) => file(track).existsSync()).toList();
    final ids = imported.map((track) => track.id).toSet();
    tracks
      ..clear()
      ..addAll(imported)
      ..addAll(retained.where((track) => !ids.contains(track.id)));
    title = playlist.name;
    status.clear();
    await save();
  }

  Future<void> download(Track track) async {
    if (file(track).existsSync()) return;
    setState(() => status[track.id] = 'Searching…');
    try {
      final source = await Catalogs(
        jamendo.text.trim(),
        audius.text.trim(),
      ).download(track, (extension) => file(track, extension));
      if (source == null) {
        status[track.id] = 'No downloadable match';
      } else {
        saved[track.id] = source;
        await save();
      }
    } catch (error) {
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

  Future<void> play(Track track) async {
    await player.play(DeviceFileSource(file(track).path));
    if (mounted) setState(() => playing = track);
  }

  @override
  void dispose() {
    player.dispose();
    client.dispose();
    jamendo.dispose();
    audius.dispose();
    link.dispose();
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

  Future<void> searchPlaylists() async {
    final query = link.text.trim();
    if (query.isEmpty) throw Exception('Enter a playlist name to search.');
    if (Uri.tryParse(query)?.host == 'open.spotify.com') {
      await load(await spotify.fromLink(query));
      return;
    }
    searchResults = [];
    searchResults = await (searchSoundCloud
        ? soundCloud.search(query)
        : spotify.search(query));
    if (searchResults.isEmpty) message = 'No public playlists found.';
  }

  void showSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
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
                'Service setup',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 18),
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
                controller: audius,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Audius API key (optional)',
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
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final offline = tracks.where((track) => file(track).existsSync()).length;
    final visible = section == 1
        ? tracks.where((track) => file(track).existsSync()).toList()
        : tracks;
    final desktop = MediaQuery.sizeOf(context).width >= 760;
    final padding = desktop ? 32.0 : 20.0;
    final content = CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 20, padding, 20),
          sliver: SliverList.list(
            children: [
              Row(
                children: [
                  if (!desktop) ...[
                    Icon(
                      Icons.graphic_eq_rounded,
                      color: colors.primary,
                      size: 24,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      desktop
                          ? (section == 0 ? 'Discover' : 'Your library')
                          : 'Playlist Offline',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    '$offline saved',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    tooltip: 'Service setup',
                    onPressed: busy ? null : showSettings,
                    icon: const Icon(Icons.tune_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              reveal(libraryCard(offline)),
              const SizedBox(height: 28),
              Container(key: importKey, child: importCard()),
              if (busy)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: LinearProgressIndicator(),
                ),
              if (message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: SelectableText(
                    message,
                    style: TextStyle(color: colors.error),
                  ),
                ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      section == 1 ? 'Saved tracks' : title,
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
                              for (final track in tracks) {
                                await download(track);
                              }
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
                    border: Border(top: BorderSide(color: Color(0xff303139))),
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
                                  : 'Search by name, paste a Spotify link, or import your own MP3s',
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
                            color: Color(0xffaaaab5),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 120,
                        child: Text(
                          'Duration',
                          style: TextStyle(
                            color: Color(0xffaaaab5),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 104,
                        child: Text(
                          'Playback',
                          style: TextStyle(
                            color: Color(0xffaaaab5),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 0, padding, 24),
          sliver: SliverList.builder(
            itemCount: visible.length,
            itemBuilder: (context, index) => trackRow(visible[index], colors),
          ),
        ),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            if (desktop)
              Container(
                width: 88,
                color: const Color(0xff131419),
                child: Column(
                  children: [
                    const SizedBox(height: 28),
                    Icon(
                      Icons.graphic_eq_rounded,
                      color: colors.primary,
                      size: 28,
                    ),
                    const SizedBox(height: 40),
                    railButton(Icons.explore_outlined, 'Discover', 0),
                    const SizedBox(height: 12),
                    railButton(Icons.library_music_outlined, 'Library', 1),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Service setup',
                      onPressed: busy ? null : showSettings,
                      icon: const Icon(Icons.tune_rounded, size: 20),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            Expanded(child: content),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (playing != null) playerBar(colors),
          if (!desktop)
            NavigationBar(
              height: 68,
              backgroundColor: const Color(0xff16171c),
              selectedIndex: section,
              onDestinationSelected: (value) => setState(() => section = value),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.explore_outlined),
                  label: 'Discover',
                ),
                NavigationDestination(
                  icon: Icon(Icons.library_music_outlined),
                  label: 'Library',
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget railButton(IconData icon, String label, int value) {
    return IconButton.filledTonal(
      tooltip: label,
      style: IconButton.styleFrom(
        backgroundColor: section == value
            ? const Color(0xffb7e5d7)
            : Colors.transparent,
        foregroundColor: section == value
            ? const Color(0xff152722)
            : const Color(0xffaaaab5),
        minimumSize: const Size(44, 44),
      ),
      onPressed: () => setState(() => section = value),
      icon: Icon(icon, size: 22),
    );
  }

  Widget libraryCard(int offline) {
    final phone = MediaQuery.sizeOf(context).width < 560;
    final available = tracks
        .where((track) => file(track).existsSync())
        .toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: phone ? 280 : 276,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/listening.jpg',
              fit: BoxFit.cover,
              alignment: Alignment.centerRight,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xff202127),
                    Color(0xe6202127),
                    Color(0x00202127),
                  ],
                  stops: [0, .35, 1],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: phone ? 220 : 320,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Your music, offline',
                        style: TextStyle(
                          color: Color(0xffb7e5d7),
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        title == 'Offline library'
                            ? 'Take the music\nwith you'
                            : title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: phone ? 32 : 40,
                          height: 1.08,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -.8,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '$offline saved · ${tracks.length} tracks in your library',
                        style: const TextStyle(
                          color: Color(0xffc2c2cb),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xfff1f3f2),
                          foregroundColor: const Color(0xff17191b),
                        ),
                        onPressed: busy
                            ? null
                            : () {
                                if (available.isNotEmpty) {
                                  run(() => play(available.first));
                                } else {
                                  Scrollable.ensureVisible(
                                    importKey.currentContext!,
                                    duration: const Duration(milliseconds: 220),
                                  );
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

  Widget importCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xff202127),
        border: Border.all(color: const Color(0xff303139)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Find a playlist',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: link,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: searchSoundCloud
                  ? 'Search SoundCloud playlists'
                  : 'Search Spotify playlists or paste a link',
              prefixIcon: const Icon(Icons.search_rounded),
            ),
            onSubmitted: busy ? null : (_) => run(searchPlaylists),
          ),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Spotify')),
              ButtonSegment(value: true, label: Text('SoundCloud')),
            ],
            selected: {searchSoundCloud},
            onSelectionChanged: busy
                ? null
                : (selection) => setState(() {
                    searchSoundCloud = selection.single;
                    searchResults = [];
                    message = '';
                  }),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton.icon(
                onPressed: busy ? null : () => run(searchPlaylists),
                icon: const Icon(Icons.search),
                label: const Text('Search playlists'),
              ),
              if (!searchSoundCloud)
                OutlinedButton(
                  onPressed: busy ? null : () => run(connect),
                  child: const Text('Connect Spotify'),
                ),
              TextButton.icon(
                onPressed: busy ? null : () => run(importFiles),
                icon: const Icon(Icons.audio_file_outlined),
                label: const Text('Import MP3s'),
              ),
            ],
          ),
          if (searchResults.isNotEmpty) ...[
            const SizedBox(height: 20),
            SizedBox(
              height: 210,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: searchResults.length,
                separatorBuilder: (context, index) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final playlist = searchResults[index];
                  return SizedBox(
                    width: 168,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: busy ? null : () => run(() => load(playlist)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(
                              height: 144,
                              width: 168,
                              child: playlist.artwork == null
                                  ? const ColoredBox(
                                      color: Color(0xff303239),
                                      child: Icon(
                                        Icons.queue_music_rounded,
                                        size: 36,
                                      ),
                                    )
                                  : Image.network(
                                      playlist.artwork!,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stack) =>
                                          const ColoredBox(
                                            color: Color(0xff303239),
                                            child: Icon(
                                              Icons.queue_music_rounded,
                                              size: 36,
                                            ),
                                          ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            playlist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  playlist.isSoundCloud
                                      ? 'SoundCloud'
                                      : 'Spotify',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xffaaaab5),
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: 36,
                                width: 36,
                                child: IconButton(
                                  tooltip: 'Open original playlist',
                                  padding: EdgeInsets.zero,
                                  onPressed: () => launchUrl(
                                    playlist.url,
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  icon: const Icon(Icons.open_in_new, size: 16),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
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
                      if (playlist != null) run(() => load(playlist));
                    },
            ),
          ],
        ],
      ),
    );
  }

  Widget trackRow(Track track, ColorScheme colors) {
    final available = file(track).existsSync();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        tileColor: playing?.id == track.id
            ? const Color(0xff2b2e34)
            : Colors.transparent,
        shape: const Border(bottom: BorderSide(color: Color(0xff303139))),
        leading: Icon(
          playing?.id == track.id
              ? Icons.graphic_eq_rounded
              : available
              ? Icons.offline_pin_rounded
              : Icons.music_note_rounded,
          color: available ? colors.primary : colors.onSurfaceVariant,
        ),
        title: Text(track.title),
        subtitle: Text(
          '${track.artist}\n${available ? 'Saved offline · ${saved[track.id] ?? 'Local file'}' : status[track.id] ?? 'Ready to search'}',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (MediaQuery.sizeOf(context).width >= 760)
              SizedBox(
                width: 120,
                child: Text(
                  track.seconds == 0
                      ? '—'
                      : '${track.seconds ~/ 60}:${(track.seconds % 60).toString().padLeft(2, '0')}',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ),

            if (track.spotifyUrl.isNotEmpty)
              IconButton(
                tooltip: 'Open original track',
                onPressed: () => launchUrl(
                  Uri.parse(track.spotifyUrl),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.open_in_new, size: 18),
              ),
            IconButton.filledTonal(
              tooltip: available ? 'Play offline' : 'Find download',
              icon: Icon(
                available ? Icons.play_arrow_rounded : Icons.download_rounded,
              ),
              onPressed: busy
                  ? null
                  : () => run(() => available ? play(track) : download(track)),
            ),
          ],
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
                color: const Color(0xff292b32),
                child: ListTile(
                  leading: Icon(
                    Icons.graphic_eq_rounded,
                    color: colors.primary,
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
