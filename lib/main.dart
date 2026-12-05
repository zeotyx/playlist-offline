import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'desktop_audio_tools.dart';
import 'capability_manager.dart';
import 'tool_manager.dart';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'provenance.dart';
import 'library_store.dart';
import 'services.dart';
import 'playback_preferences.dart';
import 'media_controls.dart';
import 'beat_grid.dart';
import 'portable_playlist.dart';
import 'volume_leveling.dart';
import 'desktop_track_panel.dart';
import 'account_sync.dart';
import 'account_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MediaControls.initialize();
  final folder = await getApplicationSupportDirectory();
  await folder.create(recursive: true);
  if (supportsDesktopAudioTools) {
    final manager = ToolManager(Directory('${folder.path}/audio-tools'));
    desktopTools = manager;
    try {
      await manager.recoverInterruptedInstalls();
    } on FileSystemException {
      debugPrint('Optional tool staging could not be cleaned up.');
    }
  }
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
  graphite('Graphite', Color(0xff101011), Color(0xff1d1d20), Color(0xffc7ceff)),
  midnight('Midnight', Color(0xff101217), Color(0xff1b2029), Color(0xffb7d0fb)),
  orchid('Orchid', Color(0xff151218), Color(0xff221d28), Color(0xffe0c3f1));

  final String label;
  final Color background, panel, accent;
  const AppPalette(this.label, this.background, this.panel, this.accent);
}

ThemeData appTheme([AppPalette palette = AppPalette.graphite]) {
  final quietSurface = Color.lerp(palette.background, palette.panel, .55)!;
  final raisedSurface = Color.lerp(palette.panel, Colors.white, .055)!;
  final outline = Color.lerp(palette.panel, Colors.white, .13)!;
  final colors = ColorScheme.dark(
    primary: palette.accent,
    onPrimary: const Color(0xff14141c),
    surface: palette.panel,
    surfaceContainerLow: quietSurface,
    surfaceContainer: palette.panel,
    surfaceContainerHigh: raisedSurface,
    onSurface: const Color(0xfff1f1f3),
    onSurfaceVariant: const Color(0xffaaaab3),
    secondaryContainer: Color.lerp(palette.panel, palette.accent, .12)!,
    onSecondaryContainer: const Color(0xfff1f1f3),
    outline: outline,
    outlineVariant: outline,
  );
  return ThemeData(
    brightness: Brightness.dark,
    fontFamily: 'DM Sans',
    colorScheme: colors,
    scaffoldBackgroundColor: palette.background,
    dividerColor: outline,
    textTheme: const TextTheme(
      headlineMedium: TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -.85,
        height: 1.12,
      ),
      headlineSmall: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -.50,
        height: 1.16,
      ),
      titleLarge: TextStyle(
        fontSize: 21,
        fontWeight: FontWeight.w700,
        letterSpacing: -.3,
      ),
      titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    cardTheme: CardThemeData(
      color: quietSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: quietSurface,
      selectedColor: colors.secondaryContainer,
      side: BorderSide(color: outline),
      shape: const StadiumBorder(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: quietSurface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.accent),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
  );
}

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

enum LibrarySort { recent, alphabetical, offline }

class _LibraryState extends State<Library> {
  AccountSync? account;
  SyncData? accountProfile;
  ImageProvider? accountPhoto;
  Timer? accountTimer;
  bool syncingAccount = false;
  String accountStatus = '';
  SyncData? lastSyncedData;

  File get accountIndex => File('${widget.folder.path}/account-sync.json');

  SyncData accountData() {
    final library = libraryData()
      ..remove('client')
      ..remove('jamendo')
      ..remove('saved');
    library['bookmarks'] = Map<String, int>.of(bookmarks);
    library['recentPlaylists'] = List<String>.of(recentPlaylistIds);
    final playback = playbackData()
      ..remove('desktopLibraryWidth')
      ..remove('desktopDetailsWidth')
      ..remove('desktopLibraryOpen')
      ..remove('desktopDetailsOpen');
    playback['recent'] = List<String>.of(recentTrackIds);
    for (final key in ['liked', 'pinnedPlaylists']) {
      library[key] = {
        for (final id in library[key] as List) id as String: true,
      };
    }
    library['tracks'] = {for (final track in tracks) track.id: track.toJson()};
    return {'library': library, 'playback': playback};
  }

  void applyAccountData(SyncData data) {
    final library = Map<String, dynamic>.from(data['library'] as Map);
    final playback = Map<String, dynamic>.from(data['playback'] as Map);
    for (final key in ['liked', 'pinnedPlaylists']) {
      library[key] = (library[key] as Map).keys.toList();
    }
    library['tracks'] = (library['tracks'] as Map).values.toList();
    readLibrary({...libraryData(), ...library});
    readPlaybackPreferences({...playbackData(), ...playback});
    if (playing == null) {
      final catalog = {for (final track in libraryTracks) track.id: track};
      resumeTrack = catalog[playback['current']];
      resumePosition = Duration(
        milliseconds: playback['position'] as int? ?? 0,
      );
      playbackQueue = [
        for (final id in playback['queue'] as List? ?? [])
          if (catalog[id] case final track?) track,
      ];
    }
    unawaited(
      player.setVolume(activeGain * playbackVolume).catchError((Object _) {}),
    );
    if (selectedPlaylist != null &&
        !availablePlaylists.containsKey(selectedPlaylist)) {
      selectedPlaylist = null;
    }
  }

  Future<void> syncAccount() async {
    final session = account;
    if (session == null || syncingAccount || !mounted) return;
    syncingAccount = true;
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        final cloud = await session.read();
        if (!mounted || account != session) return;
        final local = accountData();
        final SyncData remote = cloud?.data ?? {};
        final SyncData merged;
        if (cloud == null) {
          merged = local;
        } else if (lastSyncedData case final base?) {
          merged = mergeAccountData(base, local, remote);
        } else {
          // On a new device, preserve existing cloud preferences and bring
          // across collections from the local library.
          final localLibrary = local['library'] as SyncData;
          final remoteLibrary = remote['library'] as SyncData;
          merged = {
            ...local,
            ...remote,
            'library': {
              ...localLibrary,
              ...remoteLibrary,
              for (final key in [
                'availablePlaylists',
                'liked',
                'pinnedPlaylists',
                'bookmarks',
                'tracks',
              ])
                key: {
                  ...localLibrary[key] as Map,
                  ...remoteLibrary[key] as Map? ?? {},
                },
            },
          };
        }
        if (!sameSyncValue(merged, remote) &&
            !await session.write(cloud, merged))
          continue;
        if (!mounted || account != session) return;
        final current = accountData();
        final next = mergeAccountData(local, current, merged);
        // Persist the account binding before applying any cloud data. A
        // different account must never inherit these records on this device.
        if (!accountIndex.existsSync()) storeAccountIndex(session, null);
        if (!sameSyncValue(next, current)) {
          setState(() => applyAccountData(next));
          await save();
          storePlayback();
        }
        if (!sameSyncValue(lastSyncedData, merged)) {
          storeAccountIndex(session, merged);
          lastSyncedData = merged;
        }
        accountStatus = 'Library and preferences synced';
        try {
          final profile = await session.readProfile();
          if (mounted &&
              account == session &&
              !sameSyncValue(accountProfile, profile)) {
            final avatar = profile?['avatar'];
            final photo =
                avatar is String && avatar.startsWith('data:image/jpeg;base64,')
                ? MemoryImage(base64Decode(avatar.substring(23)))
                : null;
            setState(() {
              accountProfile = profile;
              accountPhoto = photo;
            });
          }
        } catch (_) {
          // Profile availability does not affect library sync.
        }
        return;
      }
      accountStatus =
          'Another device updated the library. Sync will retry shortly.';
    } catch (error) {
      accountStatus = 'Sync paused: ${accountError(error)}';
    } finally {
      syncingAccount = false;
    }
  }

  String accountError(Object error) => error is StateError
      ? error.message
      : 'Could not reach the account service. Please try again.';

  void storeAccountIndex(AccountSync session, SyncData? data) {
    final temporary = File('${accountIndex.path}.tmp');
    temporary.writeAsStringSync(
      jsonEncode({'owner': session.userId, 'data': data}),
      flush: true,
    );
    temporary.renameSync(accountIndex.path);
  }

  Widget profileAvatar({double radius = 24}) => CircleAvatar(
    radius: radius,
    backgroundColor: const Color(0xff292c2e),
    foregroundColor: const Color(0xff999ea1),
    foregroundImage: accountPhoto,
    child: Icon(Icons.person, size: radius * 1.2),
  );

  String get accountName {
    final name = accountProfile?['display_name'] as String?;
    return name != null && name.trim().isNotEmpty ? name : 'Velocear account';
  }

  Future<void> showAccount() async {
    final email = TextEditingController();
    final password = TextEditingController();
    final displayName = TextEditingController();
    final form = GlobalKey<FormState>();
    var pending = false;
    var feedback = accountStatus;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, refresh) {
          Future<void> submit({required bool create}) async {
            if (create && displayName.text.trim().isEmpty) {
              refresh(
                () => feedback = 'Choose a display name for your account.',
              );
              return;
            }
            if (pending || !form.currentState!.validate()) return;
            refresh(() {
              pending = true;
              feedback = '';
            });
            final session = AccountSync();
            try {
              final signedIn = await session.authenticate(
                email.text.trim(),
                password.text,
                create: create,
                displayName: create ? displayName.text : null,
              );
              if (!mounted || !dialogContext.mounted) return;
              if (!signedIn) {
                feedback = 'Confirm your email, then sign in here.';
                return;
              }
              final history = accountIndex.existsSync()
                  ? jsonDecode(accountIndex.readAsStringSync()) as SyncData
                  : null;
              if (history != null && history['owner'] != session.userId) {
                feedback = 'This local library is linked to another account. Use a separate device profile for this account.';
                return;
              }
              account = session;
              lastSyncedData = history?['data'] as SyncData?;
              password.clear();
              final existingProfile = await session.readProfile();
              final profileName =
                  (session.userMetadata['display_name'] as String? ?? '')
                      .trim();
              if (existingProfile == null && profileName.isNotEmpty) {
                await session.saveProfile({
                  'display_name': profileName.length > 50
                      ? profileName.substring(0, 50)
                      : profileName,
                  'bio': '',
                  'location': '',
                  'website': '',
                  'discoverable': false,
                });
              }
              await syncAccount();
              if (mounted && account == session) {
                accountTimer?.cancel();
                accountTimer = Timer.periodic(const Duration(seconds: 15), (_) {
                  unawaited(syncAccount());
                });
              }
              feedback = accountStatus;
            } catch (error) {
              feedback = accountError(error);
            } finally {
              if (account != session) session.close();
              if (dialogContext.mounted) refresh(() => pending = false);
            }
          }

          final signedIn = account != null;
          return AlertDialog(
            title: Row(
              children: [
                profileAvatar(),
                const SizedBox(width: 12),
                Expanded(child: Text(accountName)),
              ],
            ),
            content: SizedBox(
              width: 380,
              child: SingleChildScrollView(
                child: Form(
                  key: form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        signedIn ? account!.email ?? 'Signed in' : 'Sign in to sync this device’s library, preferences and recent plays. Audio files stay on this device.',
                      ),
                      if (!signedIn) ...[
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: displayName,
                          maxLength: 50,
                          textCapitalization: TextCapitalization.words,
                          autofillHints: const [AutofillHints.nickname],
                          decoration: const InputDecoration(
                            labelText: 'Display name',
                          ),
                        ),
                        TextFormField(
                          controller: email,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          decoration: const InputDecoration(labelText: 'Email'),
                          validator: (value) => value?.contains('@') == true
                              ? null
                              : 'Enter an email address',
                        ),
                        TextFormField(
                          controller: password,
                          obscureText: true,
                          autofillHints: const [AutofillHints.password],
                          decoration: const InputDecoration(
                            labelText: 'Password',
                          ),
                          validator: (value) => value?.isNotEmpty == true
                              ? null
                              : 'Enter a password',
                          onFieldSubmitted: (_) => submit(create: false),
                        ),
                      ],
                      if (pending) const LinearProgressIndicator(),
                      if (feedback.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(feedback),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: pending ? null : () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
              if (!signedIn) ...[
                TextButton(
                  onPressed: pending ? null : () => submit(create: true),
                  child: const Text('Create account'),
                ),
                FilledButton(
                  onPressed: pending ? null : () => submit(create: false),
                  child: const Text('Sign in'),
                ),
              ] else ...[
                TextButton(
                  onPressed: pending
                      ? null
                      : () => launchUrl(
                          Uri.parse('https://velocear.pages.dev/account'),
                          mode: LaunchMode.externalApplication,
                        ),
                  child: const Text('Change photo on web'),
                ),
                TextButton(
                  onPressed: pending
                      ? null
                      : () async {
                          final session = account!;
                          final saved = await showDialog<bool>(
                            context: context,
                            builder: (_) => EditAccountProfile(session),
                          );
                          if (saved == true && account == session)
                            await syncAccount();
                          if (dialogContext.mounted) refresh(() {});
                        },
                  child: const Text('Edit profile'),
                ),
                TextButton(
                  onPressed: pending
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (_) => AccountFriends(account!),
                        ),
                  child: const Text('Friends'),
                ),
                TextButton(
                  onPressed: pending || syncingAccount
                      ? null
                      : () {
                          accountTimer?.cancel();
                          account?.close();
                          refresh(() {
                            account = null;
                            accountProfile = null;
                            accountPhoto = null;
                            feedback = '';
                          });
                        },
                  child: const Text('Sign out'),
                ),
                FilledButton(
                  onPressed: pending
                      ? null
                      : () async {
                          refresh(() => pending = true);
                          await syncAccount();
                          if (dialogContext.mounted)
                            refresh(() {
                              pending = false;
                              feedback = accountStatus;
                            });
                        },
                  child: const Text('Sync now'),
                ),
              ],
            ],
          );
        },
      ),
    );
    email.dispose();
    password.dispose();
    displayName.dispose();
  }

  AudioPlayer player = AudioPlayer();
  AudioPlayer? fadePlayer;
  String? preloadedId;
  StreamSubscription<Duration>? positionUpdates;
  StreamSubscription<Duration>? durationUpdates;
  StreamSubscription<PlayerState>? mediaStateUpdates;
  Duration position = Duration.zero;
  Duration playingDuration = Duration.zero;
  int crossfadeSeconds = 0;
  bool mixingQueue = false;
  String? mixedPlaylistId;
  bool showPlaylistMix = true;
  final tempoQueue = TransferQueue(2);
  final measuredTempos = <String, Future<int?>>{};

  bool get viewingPlaylistMix =>
      previewPlaylist == null &&
      mixingQueue &&
      mixedPlaylistId != null &&
      mixedPlaylistId == selectedPlaylist &&
      showPlaylistMix &&
      !missingOnly &&
      !selectingTracks;

  Future<int?> tempoFor(Track track) {
    if (!audioCapabilities.available(AudioCapability.tempoAnalysis)) {
      return Future.value();
    }
    final audio = file(track);
    final stat = audio.statSync();
    if (stat.type != FileSystemEntityType.file) return Future.value();
    final key = '${audio.path}:${stat.modified}:${stat.size}';
    if (measuredTempos.length >= 100 && !measuredTempos.containsKey(key)) {
      measuredTempos.remove(measuredTempos.keys.first);
    }
    return measuredTempos.putIfAbsent(
      key,
      () => tempoQueue.run(() async {
        final grid = await analyzeBeatWindow(audio, 0);
        return grid == null ? null : (60 / grid.period).round();
      }),
    );
  }

  double playbackVolume = 1;
  bool desktopDetails = true;
  bool desktopLibraryOpen = true;
  double desktopLibraryWidth = 256;
  double desktopDetailsWidth = 308;
  final libraryFilter = TextEditingController();
  LibrarySort librarySort = LibrarySort.recent;
  double? desktopSeekFraction;
  final recentPlaylistIds = <String>[];
  final pinnedPlaylists = <String>{};
  int get transitionSeconds =>
      mixingQueue && crossfadeSeconds == 0 ? 6 : crossfadeSeconds;
  bool get alignMixBeats =>
      audioCapabilities.available(AudioCapability.tempoAnalysis) &&
      (mixingQueue || beatMix);
  bool volumeLeveling = false;
  final trackGains = <String, Future<double>>{};
  double activeGain = 1;
  Timer? sleepTimer;
  String? sleepAfterTrack;
  bool sleepExpired = false;

  Future<double> playbackGain(Track track) async {
    if (!volumeLeveling ||
        !audioCapabilities.available(AudioCapability.volumeLeveling)) {
      return 1;
    }
    final audio = file(track);
    final stat = await audio.stat();
    final key = '${audio.path}:${stat.modified}:${stat.size}';
    return trackGains.putIfAbsent(key, () => measurePlaybackGain(audio));
  }

  void clearSleepTimer() {
    sleepTimer?.cancel();
    sleepTimer = null;
    sleepAfterTrack = null;
  }

  Future<void> stopForSleep() async {
    if (!mounted) return;
    setState(clearSleepTimer);
    sleepExpired = true;
    await cancelFade();
    if (player.state == PlayerState.playing) await player.pause();
    storePlayback();
  }

  Future<void> showSleepTimer(BuildContext sheetContext) async {
    final choice = await showModalBottomSheet<int>(
      context: sheetContext,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Sleep timer')),
            for (final minutes in [15, 30, 45, 60])
              ListTile(
                title: Text('$minutes minutes'),
                onTap: () => Navigator.pop(context, minutes),
              ),
            ListTile(
              title: const Text('End of this track'),
              onTap: playing == null ? null : () => Navigator.pop(context, -1),
            ),
            if (sleepTimer != null || sleepAfterTrack != null)
              ListTile(
                title: const Text('Turn off timer'),
                onTap: () => Navigator.pop(context, 0),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    clearSleepTimer();
    if (choice == -1) {
      sleepAfterTrack = playing?.id;
      await cancelFade();
    } else if (choice > 0) {
      sleepTimer = Timer(
        Duration(minutes: choice),
        () => unawaited(playSafely(stopForSleep)),
      );
    }
    if (!mounted || !sheetContext.mounted) return;
    setState(() {});
    ScaffoldMessenger.of(sheetContext).showSnackBar(
      SnackBar(
        content: Text(switch (choice) {
          -1 => 'Playback will stop after this track.',
          0 => 'Sleep timer off.',
          _ => 'Playback will stop in $choice minutes.',
        }),
      ),
    );
  }

  Future<void> showMixControls(BuildContext sheetContext) async {
    await showModalBottomSheet<void>(
      context: sheetContext,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final current = playing;
          final available = playbackQueue
              .where((track) => file(track).existsSync())
              .toList();
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Remix & transitions',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: const Icon(Icons.multitrack_audio_rounded),
                  title: Text(
                    mixingQueue ? 'Remix the queue again' : 'Remix the queue',
                  ),
                  subtitle: Text(
                    available.length < 2
                        ? 'Queue at least two offline tracks'
                        : 'Shuffle upcoming tracks and blend the transitions',
                  ),
                  onTap: current == null || available.length < 2
                      ? null
                      : () async {
                          if (!mounted || !context.mounted) return;
                          setState(() {
                            mixingQueue = true;
                            playbackQueue = orderPlayback(
                              available,
                              ShuffleStyle.smart,
                              first: current,
                              recent: recentTrackIds,
                            );
                            beatAnalysisKey = null;
                            beatCue = null;
                          });
                          storePlayback();
                          Navigator.pop(context);
                        },
                ),
                DropdownButtonFormField<int>(
                  initialValue: crossfadeSeconds,
                  decoration: const InputDecoration(
                    labelText: 'Transition duration',
                    prefixIcon: Icon(Icons.linear_scale_rounded),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 0,
                      child: Text('Automatic in mixes'),
                    ),
                    for (final seconds in [2, 4, 6, 8, 10])
                      DropdownMenuItem(
                        value: seconds,
                        child: Text('$seconds seconds'),
                      ),
                  ],
                  onChanged: (seconds) {
                    if (seconds == null) return;
                    setState(() {
                      crossfadeSeconds = seconds;
                      beatAnalysisKey = null;
                      beatCue = null;
                    });
                    update(() {});
                    storePlayback();
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  crossfadeSeconds == 0
                      ? 'Mixes blend tracks for up to 6 seconds. Regular playback uses no overlap.'
                      : 'Transitions apply to the next pair of tracks.',
                ),
                if (mixingQueue)
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        mixingQueue = false;
                        beatAnalysisKey = null;
                        beatCue = null;
                      });
                      storePlayback();
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('End remix mode'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  bool offlineAutoplay = false;
  bool beatMix = false;
  String? beatAnalysisKey;
  ({Duration transitionAt, Duration incomingAt})? beatCue;
  bool preparingTransition = false;
  bool crossfading = false;
  bool changingTrack = false;
  int playbackRevision = 0;
  int lastSnapshotSecond = -1;
  ShuffleStyle shuffle = ShuffleStyle.off;
  RepeatStyle repeat = RepeatStyle.off;
  final recentTrackIds = <String>[];
  Track? resumeTrack;
  Duration resumePosition = Duration.zero;
  final spotify = Spotify();
  static const spotifyClientId = String.fromEnvironment('SPOTIFY_CLIENT_ID');
  static const jamendoClientId = String.fromEnvironment('JAMENDO_CLIENT_ID');
  static const audiusApiKey = String.fromEnvironment(
    'AUDIUS_API_KEY',
    defaultValue: '0xdcea102486b3ab5de2911d1452248c21fc901292',
  );
  final client = TextEditingController(text: spotifyClientId);
  final jamendo = TextEditingController(text: jamendoClientId);
  final link = TextEditingController();
  final playlistSearchFocus = FocusNode();
  Timer? playlistImportTimer;
  int searchRevision = 0;
  final deezerSearchCache =
      <String, ({DateTime expires, List<Playlist> results})>{};
  bool searching = false;
  String searchMessage = "";
  final soundCloudToken = TextEditingController();
  List<Playlist> searchResults = [];
  PlaylistSource searchSource = PlaylistSource.deezer;
  SoundCloud get soundCloud => SoundCloud(soundCloudToken.text.trim());
  List<Playlist> playlists = [];
  final tracks = <Track>[];
  final catalogSelectionQueue = TransferQueue(1);

  Future<Match?> chooseCatalogMatch(List<Match> matches, TransferQueue? batch) {
    return catalogSelectionQueue.run(() async {
      if (!mounted || batch?.cancelled == true) return null;
      return showModalBottomSheet<Match>(
        context: context,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text('Choose a catalog recording'),
                subtitle: Text(
                  'These recordings match the title, artist and duration.',
                ),
              ),
              for (final match in matches)
                ListTile(
                  title: Text('${match.title} · ${match.artist}'),
                  subtitle: Text(
                    [
                      match.provider,
                      match.provenance?.licenseName,
                      match.provenance?.fileName ?? match.provenance?.album,
                      match.provenance?.source,
                    ].whereType<String>().join(' · '),
                  ),
                  onTap: () => Navigator.pop(context, match),
                ),
            ],
          ),
        ),
      );
    });
  }

  final saved = <String, String>{};
  final provenance = <String, TrackProvenance>{};
  TrackProvenance? playingProvenance, preloadedProvenance;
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
  bool libraryRecoveryBlocked = false;
  int section = 0;
  int libraryTab = 0;
  String? albumSelection;
  final liked = <String>{};
  final bookmarks = <String, int>{};
  double lyricScale = 1;
  int lyricOffset = 0;
  bool followLyrics = true;
  final availablePlaylists = <String, SavedPlaylist>{};
  String? selectedPlaylist;
  SavedPlaylist? previewPlaylist;
  double? downloadProgress;
  bool selectingTracks = false;
  bool missingOnly = false;
  final selectedTracks = <String>{};
  AppPalette palette = AppPalette.graphite;

  File get index => File('${widget.folder.path}/library.json');
  File file(Track track, [String? extension]) {
    File withExtension(String extension) =>
        File('${widget.folder.path}/${track.id}.$extension');
    if (extension != null) return withExtension(extension);
    for (final format in Catalogs.audioExtensions) {
      final candidate = withExtension(format);
      if (candidate.existsSync()) return candidate;
    }
    return withExtension('mp3');
  }

  @override
  void initState() {
    super.initState();
    bindPlayback();
    final media = MediaControls.instance;
    media?.onPlay = () => playSafely(() async {
      if (player.state != PlayerState.playing) await togglePlayback();
    });
    media?.onPause = () => playSafely(() async {
      if (player.state == PlayerState.playing) await togglePlayback();
    });
    media?.onNext = () => playSafely(() => skipTrack(1));
    media?.onPrevious = () => playSafely(() => skipTrack(-1));
    media?.onSeek = (target) => playSafely(() => seekTrack(target));
    _restoreLibrary();
    restorePlayback();
  }

  void _restoreLibrary() {
    try {
      final restored = LibraryStore(index).readSync();
      if (restored != null) readLibrary(restored);
    } on Object {
      libraryRecoveryBlocked = true;
      message = 'Your saved library and its recovery copy could not be read. They have been kept unchanged. Velocear is in recovery-safe mode; library changes and downloads are paused to protect your data.';
    }
  }

  void readLibrary(SyncData data) {
    liked.clear();
    recentPlaylistIds.clear();
    pinnedPlaylists.clear();
    bookmarks.clear();
    saved.clear();
    tracks.clear();
    availablePlaylists.clear();
    title = data['title'];
    palette = AppPalette.values.firstWhere(
      (choice) => choice.name == data['theme'],
      orElse: () => AppPalette.graphite,
    );
    searchSource = PlaylistSource.values.firstWhere(
      (source) => source.name == data['searchSource'],
      orElse: () => PlaylistSource.deezer,
    );
    if (spotifyClientId.isEmpty) client.text = data['client'] as String? ?? '';
    if (jamendoClientId.isEmpty)
      jamendo.text = data['jamendo'] as String? ?? '';
    liked.addAll((data['liked'] as List? ?? []).whereType<String>());
    recentPlaylistIds.addAll(
      (data['recentPlaylists'] as List? ?? []).whereType<String>(),
    );
    pinnedPlaylists.addAll(
      (data['pinnedPlaylists'] as List? ?? []).whereType<String>(),
    );
    bookmarks.addAll(Map<String, int>.from(data['bookmarks'] as Map? ?? {}));
    lyricScale = (data['lyricScale'] as num? ?? 1).toDouble().clamp(.8, 1.5);
    lyricOffset = (data['lyricOffset'] as int? ?? 0).clamp(-3000, 3000);
    followLyrics = data['followLyrics'] != false;
    saved.addAll(Map<String, String>.from(data['saved']));
    tracks.addAll(readLibraryTracks(data['tracks']));
    final evidence = data['provenance'];
    if (evidence is Map) {
      for (final entry in evidence.entries) {
        try {
          provenance[entry.key as String] = TrackProvenance.fromJson(
            entry.value as Map,
          );
        } on Object {
          // A malformed evidence record must not hide the saved audio.
        }
      }
    }
    final playlists = data['availablePlaylists'] as Map<String, dynamic>?;
    if (playlists != null) {
      for (final entry in playlists.entries) {
        availablePlaylists[entry.key] = (
          name: entry.value['name'] as String,
          artwork: entry.value['artwork'] as String?,
          url: entry.value['url'] as String?,
          tracks: readLibraryTracks(entry.value['tracks']),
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
  }

  Future<void> pendingSave = Future<void>.value();

  Future<void> save() {
    final write = pendingSave.then((_) => writeLibrary());
    pendingSave = write.catchError((Object _) {});
    return write;
  }

  SyncData libraryData() => {
    'title': title,
    'theme': palette.name,
    'searchSource': searchSource.name,
    'client': client.text.trim(),
    'jamendo': jamendo.text.trim(),
    'schemaVersion': 2,
    'provenance': provenance.map(
      (id, evidence) => MapEntry(id, evidence.toJson()),
    ),
    'tracks': tracks.map((track) => track.toJson()).toList(),
    'saved': saved,
    'liked': liked.toList(),
    'pinnedPlaylists': pinnedPlaylists.toList(),
    'recentPlaylists': recentPlaylistIds,
    'bookmarks': bookmarks,
    'lyricScale': lyricScale,
    'lyricOffset': lyricOffset,
    'followLyrics': followLyrics,
    'availablePlaylists': {
      for (final entry in availablePlaylists.entries)
        entry.key: {
          'name': entry.value.name,
          'artwork': entry.value.artwork,
          'url': entry.value.url,
          'tracks': entry.value.tracks.map((track) => track.toJson()).toList(),
        },
    },
  };

  Future<void> writeLibrary() async {
    if (libraryRecoveryBlocked) {
      throw StateError(
        'Library saving is paused because the saved library needs recovery.',
      );
    }
    await LibraryStore(index).write(libraryData());
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    if (libraryRecoveryBlocked) {
      setState(
        () => message = 'Library changes are paused to protect the damaged saved data. Both library files have been kept for recovery.',
      );
      return;
    }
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

  PlaylistProvider playlistProvider(PlaylistSource source) => switch (source) {
    PlaylistSource.deezer => const Deezer(),
    PlaylistSource.soundCloud => soundCloud,
    PlaylistSource.spotify => spotify,
  };

  Future<void> load(Playlist playlist, {bool preview = false}) async {
    final imported = playlist.source == PlaylistSource.spotify
        ? await loadSpotifyTracks(playlist.id)
        : await playlistProvider(playlist.source).tracks(playlist.id);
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

  final downloadJobs = TransferQueue(4);
  Future<bool>? toolPrompt;

  Future<bool> requireTools(String feature, List<int> groups) async {
    final manager = desktopTools;
    if (manager == null || !mounted) return false;
    final missing = groups.where((group) => !manager.ready(group)).toList();
    if (missing.isEmpty) return true;
    if (toolPrompt != null) {
      await toolPrompt;
      return groups.every(manager.ready);
    }
    final future = _installTools(feature, manager, missing);
    toolPrompt = future;
    try {
      return await future;
    } finally {
      toolPrompt = null;
    }
  }

  Widget _managedToolTile(BuildContext context, StateSetter update, int group) {
    final manager = desktopTools;
    final label = ToolManager.tools[group].join(' and ');
    final version = manager?.installedVersion(group);
    final ready = manager?.ready(group) == true;
    final canUpdate = manager?.updateAvailable(group) == true;
    return ListTile(
      title: Text(label),
      subtitle: Text(
        version != null
            ? 'Managed · $version'
            : ready
            ? 'Installed with the app'
            : ToolManager.supported
            ? 'Available · ${ToolManager.versions[group]}'
            : 'Unavailable on this architecture',
      ),
      trailing: manager == null || !ToolManager.supported
          ? null
          : PopupMenuButton<String>(
              tooltip: 'Manage $label',
              itemBuilder: (_) => [
                if (!ready)
                  const PopupMenuItem(value: 'install', child: Text('Install')),
                if (canUpdate)
                  const PopupMenuItem(value: 'update', child: Text('Update')),
                if (version != null)
                  const PopupMenuItem(value: 'remove', child: Text('Remove')),
              ],
              onSelected: (action) async {
                if (action == 'remove') {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dialog) => AlertDialog(
                      title: Text('Remove $label?'),
                      content: const Text(
                        'This removes the copy installed by Velocear. You can reinstall it here.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: const Text('Remove'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true || !context.mounted) return;
                  try {
                    manager.remove(group);
                  } catch (_) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'The tool could not be removed. Close any active audio jobs and try again.',
                        ),
                      ),
                    );
                  }
                } else if (action == 'update') {
                  if (toolPrompt != null) return;
                  final pending = _installTools(label, manager, [
                    group,
                  ], updating: true);
                  toolPrompt = pending;
                  try {
                    await pending;
                  } finally {
                    toolPrompt = null;
                  }
                } else {
                  await requireTools(label, [group]);
                }
                if (context.mounted) update(() {});
              },
            ),
    );
  }

  Future<bool> _installTools(
    String feature,
    ToolManager manager,
    List<int> missing, {
    bool updating = false,
  }) async {
    final names = missing
        .map((group) => ToolManager.tools[group].first)
        .join(', ');
    final size =
        missing.fold<int>(
          0,
          (total, group) => total + ToolManager.downloadBytes(group),
        ) /
        1000000;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          updating ? 'Update $feature?' : 'Install tools for $feature?',
        ),
        content: Text(
          updating
              ? 'Install the verified update for $names. Download size: ${size.toStringAsFixed(1)} MB.'
              : 'This feature needs $names to find or process audio. Download size: ${size.toStringAsFixed(1)} MB.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Download and install'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return false;
    final messenger = ScaffoldMessenger.of(context);
    final status = ValueNotifier('Connecting to the tool download…');
    final control = ToolInstallControl(
      onProgress: (received, total) {
        final downloaded = (received / 1000000).toStringAsFixed(1);
        final size = total == null
            ? ''
            : ' / ${(total / 1000000).toStringAsFixed(1)}';
        final next = total == received
            ? 'Verifying and preparing the tool…'
            : 'Downloading optional tools · $downloaded$size MB';
        status.value = next;
      },
    );
    final progress = messenger.showSnackBar(
      SnackBar(
        content: ValueListenableBuilder<String>(
          valueListenable: status,
          builder: (_, text, _) => Text(text),
        ),
        duration: const Duration(hours: 1),
        action: SnackBarAction(label: 'Cancel', onPressed: control.cancel),
      ),
    );
    try {
      for (final group in missing) {
        await manager.install(group, control: control);
      }
      return true;
    } on ToolInstallCancelled {
      return false;
    } catch (_) {
      if (mounted)
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Tool installation failed. Check your connection and free space, then retry in Settings.',
            ),
          ),
        );
      return false;
    } finally {
      progress.close();
      status.dispose();
    }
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
          await downloadJobs.run(
            () => download(track, saveResult: false, transfers: transfers),
          );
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
    bool chooseRecording = false,
    TransferQueue? transfers,
  }) async {
    if (libraryRecoveryBlocked) {
      throw StateError(
        'Downloads are paused until the saved library can be recovered.',
      );
    }
    if (file(track).existsSync() || transfers?.cancelled == true) return;
    setState(() {
      failedDownloads.remove(track.id);
      status[track.id] = 'Searching…';
    });
    void updateProgress(int? progress) {
      if (!mounted) return;
      final label = progress == null
          ? 'Downloading audio…'
          : 'Downloading $progress%';
      if (status[track.id] != label) setState(() => status[track.id] = label);
    }

    try {
      Object? onlineError;
      TrackProvenance? source;
      try {
        source = await Catalogs(jamendo.text.trim(), audiusApiKey: audiusApiKey)
            .download(
              track,
              (extension) => file(track, extension),
              transfers: transfers,
              chooseMatch: (matches) => chooseCatalogMatch(matches, transfers),
              alwaysChoose: chooseRecording,
              onProgress: updateProgress,
            );
      } on TransferCancelled {
        rethrow;
      } catch (error) {
        onlineError = error;
      }
      if (source == null && transfers?.cancelled == true) {
        throw const TransferCancelled();
      }
      if (source == null && onlineError != null) throw onlineError;
      if (source == null) {
        failedDownloads.add(track.id);
        status[track.id] = 'No catalog match with download permission';
      } else {
        provenance[track.id] = source;
        saved[track.id] = source.provider;
        if (saveResult) {
          try {
            await save();
          } catch (_) {
            provenance.remove(track.id);
            saved.remove(track.id);
            final downloaded = file(track);
            if (await downloaded.exists()) await downloaded.delete();
            rethrow;
          }
        }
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
      allowedExtensions: Catalogs.audioExtensions,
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
      final extension = item.name.split('.').last.toLowerCase();
      if (!Catalogs.audioExtensions.contains(extension)) continue;
      final destination = file(track, extension);
      final temporary = await File(path).copy('${destination.path}.part');
      await temporary.rename(destination.path);
      tracks.add(track);
      provenance.remove(track.id);
      saved[track.id] = 'Local file';
      await save();
    }
  }

  List<Track> get libraryTracks => {
    for (final track in tracks) track.id: track,
    for (final playlist in availablePlaylists.values)
      for (final track in playlist.tracks) track.id: track,
  }.values.toList();

  List<Track> get offlineTracks =>
      libraryTracks.where((track) => file(track).existsSync()).toList();

  File get playbackIndex => File('${widget.folder.path}/playback.json');

  void restorePlayback() {
    try {
      if (!playbackIndex.existsSync()) return;
      final data = jsonDecode(playbackIndex.readAsStringSync());
      final catalog = {for (final item in libraryTracks) item.id: item};
      resumeTrack = catalog[data['current']];
      resumePosition = Duration(milliseconds: data['position'] as int? ?? 0);
      playbackQueue = [
        for (final id in (data['queue'] as List? ?? []))
          if (catalog[id] case final item?) item,
      ];
      readPlaybackPreferences(data);
    } catch (_) {
      // Playback history is independent of the library.
    }
  }

  void readPlaybackPreferences(SyncData data) {
    recentTrackIds
      ..clear()
      ..addAll((data['recent'] as List? ?? []).whereType<String>().take(100));
    crossfadeSeconds = (data['crossfade'] as int? ?? 0).clamp(0, 10);
    offlineAutoplay = data['autoplay'] == true;
    beatMix = data['beatMix'] == true;
    mixingQueue = data['mixingQueue'] == true;
    mixedPlaylistId = data['mixedPlaylistId'] as String?;
    desktopLibraryOpen = data['desktopLibraryOpen'] != false;
    desktopDetails = data['desktopDetailsOpen'] != false;
    desktopLibraryWidth = (data['desktopLibraryWidth'] as num? ?? 256)
        .toDouble()
        .clamp(196, 440);
    desktopDetailsWidth = (data['desktopDetailsWidth'] as num? ?? 308)
        .toDouble()
        .clamp(200, 520);
    librarySort = LibrarySort.values.firstWhere(
      (sort) => sort.name == data['librarySort'],
      orElse: () => LibrarySort.recent,
    );
    playbackVolume = (data['volume'] as num? ?? 1).toDouble().clamp(0, 1);
    volumeLeveling = data['volumeLeveling'] == true;
    shuffle = ShuffleStyle.values.firstWhere(
      (mode) => mode.name == data['shuffle'],
      orElse: () => ShuffleStyle.off,
    );
    repeat = RepeatStyle.values.firstWhere(
      (mode) => mode.name == data['repeat'],
      orElse: () => RepeatStyle.off,
    );
  }

  SyncData playbackData() => {
    'current': (playing ?? resumeTrack)?.id,
    'position': (playing == null ? resumePosition : position).inMilliseconds,
    'queue': playbackQueue.map((track) => track.id).toList(),
    'recent': recentTrackIds,
    'crossfade': crossfadeSeconds,
    'autoplay': offlineAutoplay,
    'beatMix': beatMix,
    'mixingQueue': mixingQueue,
    'mixedPlaylistId': mixedPlaylistId,
    'desktopLibraryOpen': desktopLibraryOpen,
    'desktopDetailsOpen': desktopDetails,
    'desktopLibraryWidth': desktopLibraryWidth,
    'desktopDetailsWidth': desktopDetailsWidth,
    'librarySort': librarySort.name,
    'volume': playbackVolume,
    'volumeLeveling': volumeLeveling,
    'shuffle': shuffle.name,
    'repeat': repeat.name,
  };

  void storePlayback() {
    try {
      final temp = File('${playbackIndex.path}.tmp');
      temp.writeAsStringSync(jsonEncode(playbackData()));
      temp.renameSync(playbackIndex.path);
    } catch (_) {
      // Playback remains available if the snapshot cannot be written.
    }
  }

  void publishPlayback() {
    MediaControls.instance?.publish(
      track: playing,
      playing: player.state == PlayerState.playing,
      position: position,
      duration: playingDuration > Duration.zero ? playingDuration : null,
      canNext: canSkip(1),
      canPrevious: canSkip(-1),
    );
  }

  void bindPlayback() {
    completion?.cancel();
    positionUpdates?.cancel();
    durationUpdates?.cancel();
    mediaStateUpdates?.cancel();
    final deck = player;
    mediaStateUpdates = deck.onPlayerStateChanged.listen(
      (_) => publishPlayback(),
    );
    durationUpdates = deck.onDurationChanged.listen(
      (duration) => playingDuration = duration,
    );
    positionUpdates = deck.onPositionChanged.listen((elapsed) {
      if (!mounted || changingTrack || deck != player) return;
      position = elapsed;
      resumePosition = elapsed;
      publishPlayback();
      if (elapsed.inSeconds ~/ 3 != lastSnapshotSecond) {
        lastSnapshotSecond = elapsed.inSeconds ~/ 3;
        storePlayback();
      }
      final remaining = playingDuration - elapsed;
      if (!sleepExpired &&
          sleepAfterTrack == null &&
          !crossfading &&
          !preparingTransition &&
          remaining > const Duration(milliseconds: 350) &&
          deck.state == PlayerState.playing) {
        final next = nextTrack(1, automatic: true);
        final seconds = transitionSeconds;
        if (next != null && seconds > 0) {
          if (alignMixBeats) {
            unawaited(prepareBeatCue(next));
          }
          final threshold =
              beatCue?.transitionAt ??
              playingDuration -
                  Duration(
                    milliseconds: math.min(
                      seconds * 1000,
                      playingDuration.inMilliseconds ~/ 2,
                    ),
                  );
          if (elapsed >= threshold &&
              remaining <= Duration(seconds: seconds + 1)) {
            unawaited(
              fadeInto(next, remaining, incomingAt: beatCue?.incomingAt),
            );
          }
        } else if (next != null &&
            seconds == 0 &&
            remaining <= const Duration(seconds: 3) &&
            fadePlayer == null) {
          unawaited(preloadNext(next));
        }
      }
    });
    completion = deck.onPlayerComplete.listen((_) {
      if (!mounted || crossfading || changingTrack || deck != player) return;
      if (sleepExpired ||
          (sleepAfterTrack != null && sleepAfterTrack == playing?.id)) {
        unawaited(playSafely(stopForSleep));
        return;
      }
      final next = nextTrack(1, automatic: true);
      if (next != null) unawaited(playSafely(() => playNextPrepared(next)));
    });
  }

  Future<void> preloadNext(Track track) async {
    final revision = playbackRevision;
    final incoming = AudioPlayer();
    preparingTransition = true;
    fadePlayer = incoming;
    TrackProvenance? evidence;
    try {
      final nextFile = file(track);
      if (nextFile.existsSync()) {
        await incoming.setSource(DeviceFileSource(nextFile.path));
      } else {
        final match = await Catalogs(
          jamendo.text.trim(),
          audiusApiKey: audiusApiKey,
        ).resolvePlayable(track);
        if (match == null) return;
        await incoming.setSource(UrlSource(match.url.toString()));
        evidence = match.provenance;
      }
      if (mounted && revision == playbackRevision) {
        preloadedId = track.id;
        preloadedProvenance = evidence;
      }
    } catch (_) {
      if (mounted && revision == playbackRevision) await cancelFade();
    } finally {
      preparingTransition = false;
    }
  }

  Future<void> playNextPrepared(Track track) async {
    final incoming = fadePlayer;
    if (incoming == null || preloadedId != track.id || changingTrack) {
      await play(track);
      return;
    }
    changingTrack = true;
    final outgoing = player;
    try {
      final gain = await playbackGain(track);
      if (!mounted || sleepExpired || incoming != fadePlayer) return;
      await incoming.setVolume(gain * playbackVolume);
      await incoming.resume();
      if (!mounted || sleepExpired || incoming != fadePlayer) return;
      activeGain = gain;
      player = incoming;
      fadePlayer = null;
      preloadedId = null;
      playingProvenance = preloadedProvenance;
      preloadedProvenance = null;
      bindPlayback();
      rememberTrack(track);
      await outgoing.dispose();
    } catch (_) {
      await cancelFade();
      changingTrack = false;
      if (!sleepExpired && sleepAfterTrack == null) await play(track);
    } finally {
      changingTrack = false;
    }
  }

  Future<void> prepareBeatCue(Track next) async {
    final current = playing;
    if (current == null || playingDuration <= const Duration(seconds: 14))
      return;
    final key = '${current.id}:${next.id}:$transitionSeconds';
    if (beatAnalysisKey == key) return;
    beatAnalysisKey = key;
    beatCue = null;
    final duration = playingDuration;
    final tail = duration.inMilliseconds / 1000 - 12;
    final grids = await Future.wait([
      analyzeBeatWindow(file(current), tail),
      analyzeBeatWindow(file(next), 0),
    ]);
    if (!mounted ||
        beatAnalysisKey != key ||
        !alignMixBeats ||
        grids[0] == null ||
        grids[1] == null)
      return;
    beatCue = alignBeatTransition(
      outgoing: grids[0]!,
      incoming: grids[1]!,
      outgoingWindowStart: tail,
      total: duration,
      crossfadeSeconds: transitionSeconds,
    );
  }

  void rememberTrack(Track track, {Duration start = Duration.zero}) {
    position = start;
    beatAnalysisKey = null;
    beatCue = null;
    playingDuration = Duration(seconds: track.seconds);
    lastSnapshotSecond = -1;
    resumeTrack = track;
    resumePosition = start;
    recentTrackIds.remove(track.id);
    recentTrackIds.insert(0, track.id);
    if (recentTrackIds.length > 100) recentTrackIds.removeLast();
    setState(() => currentTrack.value = track);
    final upcoming = nextTrack(1, automatic: true);
    if (volumeLeveling && upcoming != null) {
      unawaited(playbackGain(upcoming));
    }
    publishPlayback();
    storePlayback();
  }

  Future<void> cancelFade() async {
    playbackRevision++;
    final secondary = fadePlayer;
    fadePlayer = null;
    preloadedId = null;
    crossfading = false;
    if (secondary != null) {
      await secondary.dispose();
      await player.setVolume(activeGain * playbackVolume);
    }
  }

  Future<void> fadeInto(
    Track track,
    Duration overlap, {
    Duration? incomingAt,
  }) async {
    if (!file(track).existsSync()) return;
    final revision = playbackRevision;
    final outgoing = player;
    preparingTransition = true;
    final incoming = AudioPlayer();
    fadePlayer = incoming;
    try {
      final incomingGain = await playbackGain(track);
      if (!mounted || revision != playbackRevision) return;
      await incoming.play(
        DeviceFileSource(file(track).path),
        volume: 0,
        position: incomingAt,
      );
      if (!mounted || revision != playbackRevision) return;
      crossfading = true;
      final watch = Stopwatch()..start();
      while (watch.elapsed < overlap) {
        if (!mounted || revision != playbackRevision) return;
        final gain = (watch.elapsedMicroseconds / overlap.inMicroseconds).clamp(
          0.0,
          1.0,
        );
        await Future.wait([
          outgoing.setVolume(
            activeGain * playbackVolume * math.cos(gain * math.pi / 2),
          ),
          incoming.setVolume(
            incomingGain * playbackVolume * math.sin(gain * math.pi / 2),
          ),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 70));
      }
      if (!mounted || revision != playbackRevision) return;
      await incoming.setVolume(incomingGain * playbackVolume);
      if (!mounted || revision != playbackRevision) return;
      activeGain = incomingGain;
      player = incoming;
      fadePlayer = null;
      bindPlayback();
      rememberTrack(
        track,
        start: watch.elapsed + (incomingAt ?? Duration.zero),
      );
      await outgoing.dispose();
    } catch (_) {
      if (mounted && revision == playbackRevision) {
        await cancelFade();
        if (outgoing.state == PlayerState.completed) {
          unawaited(playSafely(() => play(track)));
        }
      }
    } finally {
      preparingTransition = false;
      crossfading = false;
    }
  }

  Future<void> play(
    Track track, {
    List<Track>? queue,
    Duration? start,
    bool mix = false,
    String? playlistId,
  }) async {
    if (changingTrack) return;
    changingTrack = true;
    sleepExpired = false;
    try {
      await cancelFade();
      if (sleepAfterTrack != track.id) sleepAfterTrack = null;
      final gain = await playbackGain(track);
      if (!mounted || sleepExpired) return;
      TrackProvenance? streamEvidence;
      Source source = DeviceFileSource(file(track).path);
      if (!file(track).existsSync()) {
        final match =
            await Catalogs(
              jamendo.text.trim(),
              audiusApiKey: audiusApiKey,
            ).resolvePlayable(
              track,
              chooseMatch: (matches) => chooseCatalogMatch(matches, null),
            );
        if (match != null) {
          source = UrlSource(match.url.toString());
          streamEvidence = match.provenance;
        } else {
          throw Exception('No playable catalog audio found for this track.');
        }
      }
      await player.play(source, position: start, volume: gain * playbackVolume);
      if (!mounted) return;
      playingProvenance = streamEvidence;
      activeGain = gain;
      if (sleepExpired) await player.pause();
      if (!mounted) return;
      if (queue != null) {
        mixingQueue = mix;
        mixedPlaylistId = mix ? playlistId : null;
        showPlaylistMix = true;
        final available = {for (final item in queue) item.id: item}.values;
        playbackQueue = mix || shuffle == ShuffleStyle.off
            ? available.toList()
            : orderPlayback(
                available,
                shuffle,
                first: track,
                recent: recentTrackIds,
              );
      }
      if (!playbackQueue.any((item) => item.id == track.id))
        playbackQueue = [track];
      if (playlistId != null) {
        recentPlaylistIds.remove(playlistId);
        recentPlaylistIds.insert(0, playlistId);
        if (recentPlaylistIds.length > 12) recentPlaylistIds.removeLast();
        unawaited(save());
      }
      rememberTrack(track, start: start ?? Duration.zero);
    } finally {
      changingTrack = false;
    }
  }

  Track? nextTrack(int direction, {bool automatic = false}) {
    final current = playbackQueue.indexWhere(
      (track) => track.id == playing?.id,
    );
    if (current < 0) return null;
    if (automatic && repeat == RepeatStyle.one) return playing;
    final target = current + direction;
    if (target >= 0 && target < playbackQueue.length)
      return playbackQueue[target];
    if (repeat == RepeatStyle.all)
      return direction > 0 ? playbackQueue.first : playbackQueue.last;
    if (automatic && offlineAutoplay) {
      final choices = offlineTracks.where((track) => track.id != playing?.id);
      return orderPlayback(
        choices,
        ShuffleStyle.smart,
        recent: recentTrackIds,
      ).firstOrNull;
    }
    return null;
  }

  bool canSkip(int direction) => nextTrack(direction) != null;

  Future<void> skipTrack(int direction) async {
    final next = nextTrack(direction);
    if (next != null) await play(next);
  }

  Future<void> seekTrack(Duration target) async {
    await cancelFade();
    await player.seek(target);
    position = target;
    storePlayback();
  }

  Future<void> togglePlayback() async {
    await cancelFade();
    if (player.state == PlayerState.playing) {
      await player.pause();
      storePlayback();
    } else if (player.state == PlayerState.paused) {
      sleepExpired = false;
      await player.resume();
    } else if (playing ?? resumeTrack case final track?) {
      await play(track, start: playing == null ? resumePosition : null);
    }
  }

  Future<void> playSafely(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => message = 'Could not play this audio file.');
    }
  }

  Future<void> startTripMix(int minutes) async {
    final mix = tripMix(
      offlineTracks,
      Duration(minutes: minutes),
      recent: recentTrackIds,
    );
    if (mix.isEmpty) {
      throw Exception('Save tracks with a known duration to make a mix.');
    }
    await play(mix.first, queue: mix, mix: true);
  }

  Future<void> mixPlaylist(String id, List<Track> tracks) async {
    final mix = orderPlayback(
      {
        for (final track in tracks)
          if (file(track).existsSync()) track.id: track,
      }.values,
      ShuffleStyle.smart,
      recent: recentTrackIds,
    );
    if (mix.length >= 2)
      await play(mix.first, queue: mix, mix: true, playlistId: id);
  }

  @override
  void dispose() {
    accountTimer?.cancel();
    account?.close();
    playlistImportTimer?.cancel();
    clearSleepTimer();
    storePlayback();
    completion?.cancel();
    positionUpdates?.cancel();
    durationUpdates?.cancel();
    mediaStateUpdates?.cancel();
    fadePlayer?.dispose();
    currentTrack.dispose();
    player.dispose();
    client.dispose();
    jamendo.dispose();
    link.dispose();
    playlistSearchFocus.dispose();
    libraryFilter.dispose();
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
    final cached = canSearch ? cachedPlaylists(query) : null;
    setState(() {
      searchResults = cached ?? [];
      searchMessage = query.length >= 2 && !hasSearchAccess
          ? 'Connect your selected service in Settings.'
          : '';
      searching = canSearch && cached == null;
    });
    if (!canSearch || cached != null) return;
    playlistImportTimer = Timer(const Duration(milliseconds: 220), () {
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

  List<Playlist>? cachedPlaylists(String query) {
    if (searchSource != PlaylistSource.deezer) return null;
    final entry = deezerSearchCache[query.toLowerCase()];
    return entry != null && entry.expires.isAfter(DateTime.now())
        ? entry.results
        : null;
  }

  Future<void> findPlaylists(String query, int revision) async {
    final source = searchSource;
    try {
      final results =
          cachedPlaylists(query) ??
          await playlistProvider(source).search(query);
      if (!mounted || revision != searchRevision || source != searchSource) {
        return;
      }
      if (source == PlaylistSource.deezer &&
          results.isNotEmpty &&
          cachedPlaylists(query) == null) {
        if (deezerSearchCache.length >= 24) {
          deezerSearchCache.remove(deezerSearchCache.keys.first);
        }
        deezerSearchCache[query.toLowerCase()] = (
          expires: DateTime.now().add(const Duration(minutes: 5)),
          results: results,
        );
      }
      setState(() {
        searchResults = results;
        searching = false;
        searchMessage = results.isEmpty
            ? 'No playlists found for “$query”.'
            : '';
      });
    } catch (error) {
      if (!mounted || revision != searchRevision || source != searchSource) {
        return;
      }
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
      constraints: const BoxConstraints(maxWidth: 620),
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
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: profileAvatar(),
                trailing: const Icon(Icons.chevron_right_rounded),
                title: Text(accountName),
                subtitle: Text(
                  account?.email ?? 'Sign in to sync this library',
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(showAccount());
                },
              ),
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
              Text('Playback', style: Theme.of(context).textTheme.titleLarge),
              DropdownButtonFormField<ShuffleStyle>(
                initialValue: shuffle,
                decoration: const InputDecoration(labelText: 'Shuffle'),
                items: [
                  for (final mode in ShuffleStyle.values)
                    DropdownMenuItem(value: mode, child: Text(mode.name)),
                ],
                onChanged: (mode) {
                  if (mode == null) return;
                  setState(() => shuffle = mode);
                  storePlayback();
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<RepeatStyle>(
                initialValue: repeat,
                decoration: const InputDecoration(labelText: 'Repeat'),
                items: [
                  for (final mode in RepeatStyle.values)
                    DropdownMenuItem(value: mode, child: Text(mode.name)),
                ],
                onChanged: (mode) {
                  if (mode == null) return;
                  setState(() => repeat = mode);
                  storePlayback();
                },
              ),
              if (supportsDesktopAudioTools)
                StatefulBuilder(
                  builder: (context, update) => ExpansionTile(
                    title: const Text('Optional audio tools'),
                    subtitle: const Text('Beat analysis and volume leveling'),
                    children: [
                      for (final group in const [0, 1, 2])
                        _managedToolTile(context, update, group),
                    ],
                  ),
                ),
              if (supportsDesktopAudioTools)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Volume leveling'),
                  subtitle: const Text(
                    'Reduce loudness jumps between saved tracks. Applies from the next track.',
                  ),
                  value: volumeLeveling,
                  onChanged: (enabled) async {
                    if (enabled && !await requireTools('volume leveling', [0]))
                      return;
                    if (!mounted) return;
                    setState(() => volumeLeveling = enabled);
                    storePlayback();
                  },
                ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                initialValue: crossfadeSeconds,
                decoration: const InputDecoration(
                  labelText: 'Crossfade',
                  prefixIcon: Icon(Icons.linear_scale_rounded),
                  helperText:
                      'Mixes use 6 seconds when regular crossfade is off.',
                ),
                items: [
                  for (final seconds in [0, 2, 4, 6, 8, 10])
                    DropdownMenuItem(
                      value: seconds,
                      child: Text(seconds == 0 ? 'Off' : '$seconds seconds'),
                    ),
                ],
                onChanged: (seconds) {
                  if (seconds == null) return;
                  setState(() => crossfadeSeconds = seconds);
                  storePlayback();
                },
              ),
              StatefulBuilder(
                builder: (context, update) => SwitchListTile(
                  title: const Text('Offline autoplay'),
                  value: offlineAutoplay,
                  onChanged: (value) {
                    update(() => offlineAutoplay = value);
                    storePlayback();
                  },
                ),
              ),
              if (supportsDesktopAudioTools)
                StatefulBuilder(
                  builder: (context, update) => SwitchListTile(
                    secondary: const Icon(Icons.equalizer_rounded),
                    title: const Text('Beat-aware crossfade'),
                    subtitle: const Text(
                      'Aligns downloaded tracks with a similar tempo.',
                    ),
                    value: beatMix,
                    onChanged: (enabled) async {
                      if (enabled &&
                          !await requireTools('beat-aware crossfade', [0]))
                        return;
                      if (!context.mounted) return;
                      update(() => beatMix = enabled);
                      beatAnalysisKey = null;
                      beatCue = null;
                      if (enabled && crossfadeSeconds == 0) {
                        crossfadeSeconds = 4;
                        Navigator.pop(context);
                      }
                      storePlayback();
                    },
                  ),
                ),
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
                    child: const Text('Import audio files'),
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
    final active = previewPlaylist ?? availablePlaylists[selectedPlaylist];
    final albumGroups = <String, List<Track>>{};
    for (final track in offlineTracks) {
      final label = '${track.artist} · ${track.album ?? 'Unknown release'}';
      albumGroups.putIfAbsent(label, () => []).add(track);
    }
    final mixView = section == 1 && viewingPlaylistMix;
    final visible = mixView
        ? playbackQueue
        : section == 3
        ? downloadBatch
        : section == 2
        ? <Track>[]
        : section == 1
        ? (active == null
                  ? null
                  : missingOnly
                  ? active.tracks
                        .where((track) => !file(track).existsSync())
                        .toList()
                  : active.tracks) ??
              switch (libraryTab) {
                1 => offlineTracks,
                2 => albumGroups[albumSelection] ?? <Track>[],
                3 =>
                  allTracks.values
                      .where((track) => liked.contains(track.id))
                      .toList(),
                _ => <Track>[],
              }
        : tracks;
    final desktop = MediaQuery.sizeOf(context).width >= 760;
    final padding = desktop ? 24.0 : 16.0;
    final content = CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, desktop ? 18 : 74, padding, 20),
          sliver: SliverList.list(
            children: [
              if (section == 0) ...[
                if (desktop)
                  desktopHome(offlineTracks)
                else
                  libraryCard(offlineTracks),
                const SizedBox(height: 12),
                if (resumeTrack case final track?)
                  ListTile(
                    leading: cover(track.artwork, 44),
                    title: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: const Text('Continue listening'),
                    trailing: const Icon(Icons.play_arrow_rounded),
                    onTap: () =>
                        playSafely(() => play(track, start: resumePosition)),
                  ),
                if (!desktop && offlineTracks.any((track) => track.seconds > 0))
                  PopupMenuButton<int>(
                    tooltip: 'Offline trip mix',
                    onSelected: (minutes) => run(() => startTripMix(minutes)),
                    itemBuilder: (context) => [
                      for (final minutes in [15, 30, 45, 60])
                        PopupMenuItem(
                          value: minutes,
                          child: Text('$minutes minutes'),
                        ),
                    ],
                    child: const ListTile(
                      leading: Icon(Icons.multitrack_audio_rounded),
                      title: Text('Offline trip mix'),
                      subtitle: Text('Shuffled tracks with smooth transitions'),
                      trailing: Icon(Icons.chevron_right),
                    ),
                  ),
                if (recentTrackIds.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Recently played',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  for (final id in recentTrackIds.take(4))
                    if (allTracks[id] case final recent?)
                      ListTile(
                        leading: cover(recent.artwork, 42),
                        title: Text(recent.title),
                        subtitle: Text(recent.artist),
                        trailing: bookmarks.containsKey(id)
                            ? const Icon(Icons.bookmark, size: 18)
                            : null,
                        onTap: !file(recent).existsSync()
                            ? null
                            : () => playSafely(
                                () => play(
                                  recent,
                                  start: bookmarks[id] == null
                                      ? null
                                      : Duration(milliseconds: bookmarks[id]!),
                                ),
                              ),
                      ),
                ],

                if (availablePlaylists.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  savedPlaylistShelf(),
                ],
              ] else if (section == 2) ...[
                searchResultsPanel(),
              ] else if (section == 3) ...[
                downloadsHeader(),
              ] else if (active == null) ...[
                libraryNavigation(albumGroups),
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
              if (section == 1 && (active != null || libraryTab != 0)) ...[
                const SizedBox(height: 18),
                if (active == null)
                  const Text(
                    'Saved tracks',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                  ),
                if (mixView) ...[
                  Text(
                    'Mix order',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Offline tracks · up to $transitionSeconds seconds of overlap',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ],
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
                  playlistColumns(mix: mixView),
              ],
            ],
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 0, padding, 24),
          sliver: SliverList.builder(
            itemCount: section == 0 ? 0 : visible.length,
            itemBuilder: (context, index) {
              final track = visible[index];
              if (section == 3) return downloadRow(track);
              final row = trackRow(
                track,
                playlist: active,
                queue: visible,
                number: desktop || mixView ? index + 1 : null,
                mix: mixView,
              );
              if (!mixView || index == visible.length - 1) return row;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  row,
                  Padding(
                    padding: const EdgeInsets.only(left: 64, bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.linear_scale_rounded,
                          size: 15,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Auto blend',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () =>
            playSafely(togglePlayback),
        const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () =>
            playSafely(() => skipTrack(1)),
        const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () =>
            playSafely(() => skipTrack(-1)),
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          control: true,
        ): () =>
            playSafely(() => skipTrack(1)),
        const SingleActivator(
          LogicalKeyboardKey.arrowLeft,
          control: true,
        ): () =>
            playSafely(() => skipTrack(-1)),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: desktop
                ? desktopWorkspace(content, colors)
                : Stack(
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
              if (activeTransfers != null && section != 3)
                TextButton.icon(
                  onPressed: () => setState(() => section = 3),
                  icon: const Icon(Icons.downloading_rounded, size: 18),
                  label: Text(
                    'Downloads · ${((downloadProgress ?? 0) * 100).round()}% checked',
                  ),
                ),
              if (desktop)
                desktopTransport(colors)
              else ...[
                if (playing != null) playerBar(colors),
                navigationDock(colors),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Duration interfaceMotion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 160);

  Widget glassHeader(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: colors.outlineVariant),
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
      if (playlist.owner?.isNotEmpty == true) playlist.owner!,
      if (total != null) '$total tracks',
      if (saved != null) 'Saved',
      if (offline > 0) '$offline offline',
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
              color: colors.surfaceContainerHigh,
              border: Border.all(color: colors.outlineVariant),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .24),
                  blurRadius: 14,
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
                        color: colors.secondaryContainer,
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

  Future<void> reorderLibrary() async {
    final keys = availablePlaylists.keys.toList();
    final order = await editOrder(
      'Reorder playlists',
      keys,
      (key) => availablePlaylists[key]!.name,
    );
    if (!mounted || order == null) return;
    await run(() async {
      final entries = {for (final key in order) key: availablePlaylists[key]!};
      availablePlaylists
        ..clear()
        ..addAll(entries);
      await save();
    });
  }

  Future<List<T>?> editOrder<T>(
    String title,
    List<T> items,
    String Function(T) label,
  ) {
    return showModalBottomSheet<List<T>>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .65,
            child: Column(
              children: [
                ListTile(
                  title: Text(title),
                  trailing: TextButton(
                    onPressed: () => Navigator.pop(context, items),
                    child: const Text('Save order'),
                  ),
                ),
                Expanded(
                  child: ReorderableListView.builder(
                    itemCount: items.length,
                    onReorderItem: (from, to) =>
                        update(() => items.insert(to, items.removeAt(from))),
                    itemBuilder: (context, index) => ListTile(
                      key: ValueKey(items[index]),
                      title: Text(label(items[index])),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> reorderPlaylist(String id, SavedPlaylist playlist) async {
    final order = await editOrder(
      'Reorder tracks',
      List<Track>.of(playlist.tracks),
      (track) => track.title,
    );
    if (!mounted || order == null) return;
    await run(() async {
      availablePlaylists[id] = (
        name: playlist.name,
        url: playlist.url,
        artwork: playlist.artwork,
        tracks: order,
      );
      await save();
    });
  }

  Widget libraryNavigation(Map<String, List<Track>> albums) {
    final entries = availablePlaylists.entries.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (MediaQuery.sizeOf(context).width < 760)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (index, label) in [
                'Playlists',
                'Offline',
                'Albums',
                'Liked',
              ].indexed)
                ChoiceChip(
                  label: Text(label),
                  selected: libraryTab == index,
                  onSelected: (_) => setState(() {
                    libraryTab = index;
                    albumSelection = null;
                  }),
                ),
            ],
          ),
        if (libraryTab == 0) ...[
          const SizedBox(height: 12),
          Text(
            'Available playlists',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Wrap(
            spacing: 6,
            children: [
              TextButton.icon(
                onPressed: busy ? null : () => editPlaylistName(),
                icon: const Icon(Icons.add),
                label: const Text('New playlist'),
              ),
              TextButton.icon(
                onPressed: busy ? null : () => run(importPlaylistFile),
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Import playlist file'),
              ),
              if (entries.length > 1)
                TextButton(
                  onPressed: busy ? null : reorderLibrary,
                  child: const Text('Reorder playlists'),
                ),
            ],
          ),
          if (entries.isEmpty)
            const Text('Save a playlist from Search to see it here.'),
          for (final entry in entries)
            ListTile(
              leading: cover(playlistArt(entry.key, entry.value), 48),
              title: Text(entry.value.name),
              subtitle: Text('${entry.value.tracks.length} tracks'),
              onTap: busy
                  ? null
                  : () => run(() => showSavedPlaylist(entry.key)),
              trailing: TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        downloadBatch = List.of(entry.value.tracks);
                        section = 3;
                      }),
                child: Text(
                  '${entry.value.tracks.where((track) => file(track).existsSync()).length} of ${entry.value.tracks.length} offline',
                ),
              ),
            ),
        ],
        if (libraryTab == 2 && albumSelection == null)
          for (final entry in albums.entries)
            ListTile(
              leading: cover(entry.value.first.artwork, 48),
              title: Text(entry.key),
              subtitle: Text('${entry.value.length} offline'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() => albumSelection = entry.key),
            ),
        if (libraryTab == 2 && albumSelection != null)
          TextButton.icon(
            onPressed: () => setState(() => albumSelection = null),
            icon: const Icon(Icons.arrow_back_rounded),
            label: Text(albumSelection!),
          ),
      ],
    );
  }

  Future<void> editPlaylistName([String? id]) async {
    final existing = availablePlaylists[id];
    var value = existing?.name ?? '';
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? 'New playlist' : 'Rename playlist'),
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          maxLength: 100,
          onChanged: (text) => value = text,
          decoration: const InputDecoration(labelText: 'Playlist name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, value.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || name == null || name.isEmpty) return;
    await run(() async {
      final key = id ?? 'personal-${DateTime.now().microsecondsSinceEpoch}';
      availablePlaylists[key] = (
        name: name,
        tracks: existing?.tracks ?? <Track>[],
        url: existing?.url,
        artwork: existing?.artwork,
      );
      await save();
      openPlaylist(key);
    });
  }

  Future<void> importPlaylistFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final path = result.firstOrNull?.path;
    if (path == null) return;
    final source = File(path);
    if (await source.length() > 4 * 1024 * 1024)
      throw Exception('Playlist file is too large.');
    final playlist = decodePlaylist(await source.readAsString());
    final id = 'imported-${DateTime.now().microsecondsSinceEpoch}';
    availablePlaylists[id] = playlist;
    await save();
    if (mounted) openPlaylist(id);
  }

  Future<void> exportPlaylistFile(SavedPlaylist playlist) async {
    final name = playlist.name.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '-');
    await FilePicker.saveFile(
      fileName: '${name.isEmpty ? 'Velocear-playlist' : name}.json',
      bytes: Uint8List.fromList(
        utf8.encode(encodePlaylist(playlist, provenance: provenance)),
      ),
      mimeType: 'application/json',
    );
  }

  Future<void> addToPlaylist(List<Track> additions) async {
    final target = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Add tracks to playlist')),
            for (final entry in availablePlaylists.entries)
              ListTile(
                title: Text(entry.value.name),
                onTap: () => Navigator.pop(context, entry.key),
              ),
          ],
        ),
      ),
    );
    if (!mounted || target == null || !availablePlaylists.containsKey(target))
      return;
    await run(() async {
      final playlist = availablePlaylists[target]!;
      availablePlaylists[target] = (
        name: playlist.name,
        url: playlist.url,
        artwork: playlist.artwork,
        tracks: {
          for (final item in [...playlist.tracks, ...additions]) item.id: item,
        }.values.toList(),
      );
      await save();
      message = 'Added to ${playlist.name}.';
    });
  }

  Future<void> attachAudioLink(Track track) async {
    final link = await showDialog<String>(
      context: context,
      builder: (context) => const DirectAudioLinkDialog(),
    );
    if (!mounted || link == null) return;
    final url = Uri.tryParse(link.trim());
    if (url == null) throw Exception('Enter a direct HTTPS audio link.');
    try {
      await Catalogs.saveAudio(
        url,
        (extension) => file(track, extension),
        onProgress: (progress) {
          if (!mounted) return;
          final label = progress == null
              ? 'Downloading audio…'
              : 'Downloading $progress%';
          if (status[track.id] != label)
            setState(() => status[track.id] = label);
        },
      );
    } finally {
      status.remove(track.id);
    }
    provenance[track.id] = TrackProvenance(
      provider: 'User-supplied link',
      id: track.id,
      source: url.toString(),
      title: track.title,
      creator: track.artist,
      seconds: track.seconds,
      album: track.album,
      retrievedAt: DateTime.now().toUtc(),
    );
    saved[track.id] = 'Direct audio link';
    failedDownloads.remove(track.id);
    await save();
  }

  Future<void> attachAudio(Track track) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: Catalogs.audioExtensions,
    );
    final path = files.firstOrNull?.path;
    if (path == null) return;
    final extension = path.split('.').last.toLowerCase();
    if (!Catalogs.audioExtensions.contains(extension)) return;
    final destination = file(track, extension);
    final partial = await File(path).copy('${destination.path}.part');
    await partial.rename(destination.path);
    provenance.remove(track.id);
    saved[track.id] = 'Local file';
    await save();
  }

  Future<void> removeOfflineAudio(List<Track> selection) async {
    final count = selection
        .where(
          (track) =>
              file(track).existsSync() &&
              track.id != playing?.id &&
              saved[track.id] != 'Local file',
        )
        .length;
    if (count == 0) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove offline audio?'),
        content: Text(
          '$count downloads will be removed from this device. The tracks stay in your playlists, including any other playlist using those files.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove downloads'),
          ),
        ],
      ),
    );
    if (!mounted || approved != true) return;
    await run(() async {
      for (final track in selection) {
        if (track.id == playing?.id || saved[track.id] == 'Local file')
          continue;
        final target = file(track);
        if (await target.exists()) await target.delete();
        saved.remove(track.id);
        provenance.remove(track.id);
      }
      await save();
    });
  }

  Widget libraryCard(List<Track> available) {
    final phone = MediaQuery.sizeOf(context).width < 560;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        height: phone ? 172 : 192,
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
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                gradient: LinearGradient(
                  begin: phone ? Alignment.bottomLeft : Alignment.centerLeft,
                  end: phone ? Alignment.topRight : Alignment.centerRight,
                  colors: [
                    palette.background.withValues(alpha: .98),
                    palette.panel.withValues(alpha: .76),
                    Colors.transparent,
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
                          fontSize: phone ? 30 : 40,
                          height: 1.03,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -1.2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (available.isNotEmpty)
                        Text(
                          '${available.length} tracks offline',
                          style: const TextStyle(color: Color(0xffdddde5)),
                        ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.accent,
                          foregroundColor: Theme.of(context)
                              .colorScheme
                              .onPrimary,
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
                      PlaylistCoverAction(
                        artwork: cover(
                          playlistArt(entry.key, entry.value),
                          112,
                        ),
                        action:
                            entry.value.tracks.any(
                              (track) => file(track).existsSync(),
                            )
                            ? Padding(
                                padding: const EdgeInsets.all(4),
                                child: IconButton.filled(
                                  tooltip: 'Play ${entry.value.name}',
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  onPressed: busy
                                      ? null
                                      : () {
                                          final offline = entry.value.tracks
                                              .where(
                                                (track) =>
                                                    file(track).existsSync(),
                                              )
                                              .toList();
                                          if (offline.isNotEmpty) {
                                            unawaited(
                                              playSafely(
                                                () => play(
                                                  offline.first,
                                                  queue: offline,
                                                  playlistId: entry.key,
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                ),
                              )
                            : null,
                      ),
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
                subtitle: Text(
                  playlistSearchSummary(playlist),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: busy
                    ? null
                    : () => run(() => load(playlist, preview: true)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (MediaQuery.sizeOf(context).width >= 440)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => run(() => load(playlist, preview: true)),
                        child: const Text('Preview'),
                      ),
                    IconButton(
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
                  ],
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
              album: fresh
                  .where((item) => item.id == track.id)
                  .firstOrNull
                  ?.album,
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
    missingOnly = false;
    selectedTracks.clear();
  }

  String? playlistArt(String id, SavedPlaylist playlist) =>
      playlist.artwork ??
      (id.startsWith('deezer:')
          ? 'https://api.deezer.com/playlist/${id.split(':').last}/image'
          : playlist.tracks.firstOrNull?.artwork);

  Widget playlistColumns({required bool mix}) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 530;
      final style = Theme.of(context).textTheme.labelMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 0),
        child: Column(
          children: [
            Row(
              children: [
                SizedBox(width: 30, child: Text('#', style: style)),
                Expanded(child: Text('Track', style: style)),
                const SizedBox(width: 44),
                if (wide && mix && supportsDesktopAudioTools)
                  SizedBox(width: 56, child: Text('Tempo', style: style)),
                if (wide)
                  SizedBox(width: 112, child: Text('Album', style: style)),
                const SizedBox(
                  width: 45,
                  child: Icon(Icons.schedule_rounded, size: 15),
                ),
              ],
            ),
            const Divider(height: 16),
          ],
        ),
      );
    },
  );

  Widget cover(String? artwork, double size) {
    final fallback = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Icon(Icons.music_note_rounded, size: size * .42),
    );
    final imagePixels = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(
        dimension: size,
        child: artwork == null
            ? fallback
            : Image.network(
                artwork,
                cacheWidth: imagePixels,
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
    final missing = [
      for (final track in tracks)
        if (!file(track).existsSync()) track,
    ];
    final count = tracks.length - missing.length;
    final hasFailures = missing.any(
      (track) => failedDownloads.contains(track.id),
    );
    final bytes = tracks.fold<int>(0, (sum, track) {
      final audio = file(track);
      return sum + (audio.existsSync() ? audio.lengthSync() : 0);
    });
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
        LayoutBuilder(
          builder: (context, box) {
            final theme = Theme.of(context);
            final large = box.maxWidth >= 550;
            final duration = Duration(
              seconds: tracks.fold<int>(
                0,
                (total, track) => total + math.max(0, track.seconds),
              ),
            );
            return Container(
              padding: EdgeInsets.all(large ? 22 : 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(palette.panel, palette.accent, .17)!,
                    palette.panel,
                    palette.background,
                  ],
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  cover(playlistArt(id, playlist), large ? 158 : 94),
                  SizedBox(width: large ? 22 : 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          preview ? 'Playlist preview' : 'Saved playlist',
                          style: theme.textTheme.labelMedium,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          playlist.name,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style:
                              (large
                                      ? theme.textTheme.headlineMedium
                                      : theme.textTheme.titleLarge)
                                  ?.copyWith(fontSize: large ? 38 : 23),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${tracks.length} tracks · ${duration.inMinutes} min',
                          style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          '$count of ${tracks.length} ready offline · ${missing.length} missing',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        if (!preview) ...[
          if (tracks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: LinearProgressIndicator(
                value: count / tracks.length,
                semanticsLabel:
                    '$count of ${tracks.length} tracks ready offline',
              ),
            ),
          const SizedBox(height: 8),
          Text(
            '${(bytes / 1048576).toStringAsFixed(1)} MB stored',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              IconButton.filled(
                tooltip: 'Play playlist',
                icon: const Icon(Icons.play_arrow_rounded, size: 27),
                onPressed: busy || count == 0
                    ? null
                    : () {
                        final queue = tracks
                            .where((track) => file(track).existsSync())
                            .toList();
                        if (queue.isNotEmpty) {
                          unawaited(
                            playSafely(
                              () => play(
                                queue.first,
                                queue: queue,
                                playlistId: id,
                              ),
                            ),
                          );
                        }
                      },
              ),
              IconButton(
                tooltip: 'Remix playlist',
                isSelected: viewingPlaylistMix,
                icon: const Icon(Icons.multitrack_audio_rounded),
                selectedIcon: Icon(
                  Icons.multitrack_audio_rounded,
                  color: palette.accent,
                ),
                onPressed: busy || count < 2
                    ? null
                    : () => run(() => mixPlaylist(id, tracks)),
              ),
              if (mixingQueue && mixedPlaylistId == id)
                FilterChip(
                  label: const Text('Mix order'),
                  selected: showPlaylistMix,
                  onSelected: (enabled) => setState(() {
                    showPlaylistMix = enabled;
                    if (enabled) missingOnly = false;
                  }),
                ),
              IconButton(
                tooltip: 'Rename playlist',
                icon: const Icon(Icons.edit_outlined),
                onPressed: busy ? null : () => editPlaylistName(id),
              ),
              IconButton(
                tooltip: 'Export playlist',
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: busy
                    ? null
                    : () => run(() => exportPlaylistFile(playlist)),
              ),
              if (tracks.length > 1)
                IconButton(
                  tooltip: 'Reorder tracks',
                  icon: const Icon(Icons.reorder_rounded),
                  onPressed: busy ? null : () => reorderPlaylist(id, playlist),
                ),
              IconButton(
                tooltip: 'Remove downloads',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: busy || count == 0
                    ? null
                    : () => removeOfflineAudio(tracks),
              ),
              IconButton(
                tooltip: 'Missing tracks (${missing.length})',
                isSelected: missingOnly,
                icon: const Icon(Icons.filter_list_rounded),
                selectedIcon: Icon(
                  Icons.filter_list_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                onPressed: busy
                    ? null
                    : () => setState(() => missingOnly = !missingOnly),
              ),
              if (selectingTracks &&
                  selection.isNotEmpty &&
                  availablePlaylists.length > 1)
                TextButton(
                  onPressed: busy ? null : () => addToPlaylist(selection),
                  child: const Text('Add selected to playlist'),
                ),
            ],
          ),
        ],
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
                        (selectingTracks
                            ? selection.every(
                                (track) => file(track).existsSync(),
                              )
                            : missing.isEmpty)
                    ? null
                    : () => run(() async {
                        final target = selectingTracks ? selection : missing;
                        final saved = await downloadTracks(target);
                        message =
                            '$saved of ${target.length} tracks are now ready offline.';
                      }),
                icon: Icon(
                  hasFailures && !selectingTracks
                      ? Icons.refresh_rounded
                      : Icons.download_rounded,
                  size: 20,
                ),
                label: Text(
                  selectingTracks
                      ? 'Download selected'
                      : hasFailures
                      ? 'Retry missing (${missing.length})'
                      : 'Download missing (${missing.length})',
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
    int? number,
    bool mix = false,
  }) {
    final available = file(track).existsSync();
    void toggle() => setState(() {
      if (!selectedTracks.add(track.id)) selectedTracks.remove(track.id);
    });
    final picking = playlist != null && selectingTracks;
    final tile = ListTile(
      dense: true,
      tileColor: playing?.id == track.id
          ? Theme.of(context).colorScheme.secondaryContainer
          : null,
      leading: cover(
        track.artwork ??
            (playlist == null
                ? null
                : playlistArt(selectedPlaylist!, playlist)),
        42,
      ),
      title: Row(
        children: [
          if (available)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: 'Available offline',
                child: Icon(
                  Icons.download_done_rounded,
                  size: 15,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          Expanded(
            child: Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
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
          : () => run(
              () => play(
                track,
                queue: mix ? null : queue,
                playlistId: mix || playlist == null ? null : selectedPlaylist,
              ),
            ),
      trailing: picking
          ? Checkbox(
              value: selectedTracks.contains(track.id),
              onChanged: busy ? null : (_) => toggle(),
            )
          : PopupMenuButton<String>(
              tooltip: 'Track actions',
              enabled: !busy,
              onSelected: (action) {
                switch (action) {
                  case 'like':
                    run(() async {
                      if (!liked.add(track.id)) liked.remove(track.id);
                      await save();
                    });
                  case 'next':
                  case 'queue':
                    if (playing?.id == track.id) return;
                    setState(() {
                      playbackQueue.removeWhere((item) => item.id == track.id);
                      final position = playbackQueue.indexWhere(
                        (item) => item.id == playing?.id,
                      );
                      playbackQueue.insert(
                        action == 'next' ? position + 1 : playbackQueue.length,
                        track,
                      );
                    });
                    storePlayback();
                  case 'alternate':
                    run(() async {
                      await download(track, chooseRecording: true);
                      if (failedDownloads.contains(track.id)) {
                        message = status[track.id] ?? 'Download failed.';
                      }
                    });
                  case 'attach':
                    run(() => attachAudio(track));
                  case 'audio-link':
                    run(() => attachAudioLink(track));
                  case 'playlist':
                    addToPlaylist([track]);
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'like',
                  child: menuAction(
                    liked.contains(track.id)
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    liked.contains(track.id)
                        ? 'Remove from Liked Songs'
                        : 'Like track',
                  ),
                ),
                if (available && playing != null) ...[
                  PopupMenuItem(
                    value: 'next',
                    child: menuAction(Icons.skip_next_rounded, 'Play next'),
                  ),
                  PopupMenuItem(
                    value: 'queue',
                    child: menuAction(
                      Icons.queue_music_rounded,
                      'Add to queue',
                    ),
                  ),
                ],
                if (!available)
                  PopupMenuItem(
                    value: 'alternate',
                    child: menuAction(
                      Icons.swap_horiz_rounded,
                      'Choose a recording',
                    ),
                  ),
                if (!available)
                  PopupMenuItem(
                    value: 'attach',
                    child: menuAction(
                      Icons.attach_file_rounded,
                      'Attach local audio',
                    ),
                  ),
                if (!available)
                  PopupMenuItem(
                    value: 'audio-link',
                    child: menuAction(
                      Icons.link_rounded,
                      'Download from audio link',
                    ),
                  ),
                if (availablePlaylists.isNotEmpty)
                  PopupMenuItem(
                    value: 'playlist',
                    child: menuAction(
                      Icons.playlist_add_rounded,
                      'Add to playlist',
                    ),
                  ),
              ],
            ),
    );
    if (number == null) return tile;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 530;
        final theme = Theme.of(context);
        final metadata = theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
        return Row(
          children: [
            SizedBox(
              width: 30,
              child: Center(child: Text('$number', style: metadata)),
            ),
            Expanded(child: tile),
            if (wide && mix && supportsDesktopAudioTools)
              SizedBox(
                width: 56,
                child: FutureBuilder<int?>(
                  future: tempoFor(track),
                  builder: (_, snapshot) => Text(
                    snapshot.data == null ? '—' : '${snapshot.data} BPM',
                    style: metadata,
                  ),
                ),
              ),
            if (wide)
              SizedBox(
                width: 112,
                child: Text(
                  track.album ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: metadata,
                ),
              ),
            SizedBox(
              width: 45,
              child: Text(
                track.seconds > 0
                    ? playbackTime(Duration(seconds: track.seconds))
                    : '—',
                textAlign: TextAlign.center,
                style: metadata,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget menuAction(IconData icon, String label) => Row(
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 12),
      Flexible(child: Text(label)),
    ],
  );

  int positionOffset(Track track) =>
      playing?.id == track.id ? position.inMilliseconds : 0;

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
                provenance:
                    provenance[current.id] ??
                    (current.id == playing?.id ? playingProvenance : null) ??
                    current.importedEvidence,
                player: player,
                position: current.id == track.id ? position : Duration.zero,
                duration: current.id == track.id
                    ? duration
                    : Duration(seconds: current.seconds),
                artwork: Hero(
                  tag: 'playing-cover-${current.id}',
                  child: cover(current.artwork, 240),
                ),
                replay: togglePlayback,
                sleepTimer: showSleepTimer,
                mixControls: showMixControls,
                mixingQueue: mixingQueue,
                seek: seekTrack,
                previous: () => playSafely(() => skipTrack(-1)),
                next: () => playSafely(() => skipTrack(1)),
                queue: List.of(playbackQueue),
                playQueued: (item) => run(() => play(item)),
                initialLyrics: (
                  scale: lyricScale,
                  offset: lyricOffset,
                  follow: followLyrics,
                ),
                updateLyrics: (settings) {
                  lyricScale = settings.scale;
                  lyricOffset = settings.offset;
                  followLyrics = settings.follow;
                  unawaited(save());
                },
                initiallyLiked: liked.contains(current.id),
                like: (value) {
                  if (value) {
                    liked.add(current.id);
                  } else {
                    liked.remove(current.id);
                  }
                  unawaited(save());
                },
                bookmark: () {
                  bookmarks[current.id] = positionOffset(current);
                  unawaited(save());
                },
                reorderQueue: (order) {
                  playbackQueue = List.of(order);
                  storePlayback();
                },
              );
            },
          ),
        ),
      ),
    );
  }

  void openLibraryFilter(int filter) => setState(() {
    section = 1;
    libraryTab = filter;
    albumSelection = null;
    openPlaylist(null);
  });

  List<MapEntry<String, SavedPlaylist>> get desktopPlaylists {
    final query = libraryFilter.text.trim().toLowerCase();
    final entries = availablePlaylists.entries
        .where((entry) => entry.value.name.toLowerCase().contains(query))
        .toList();
    final recent = {
      for (final (rank, id) in recentPlaylistIds.indexed) id: rank,
    };
    final offline = librarySort == LibrarySort.offline
        ? {
            for (final entry in entries)
              entry.key: entry.value.tracks
                  .where((track) => file(track).existsSync())
                  .length,
          }
        : <String, int>{};

    entries.sort((a, b) {
      final pin = (pinnedPlaylists.contains(b.key) ? 1 : 0).compareTo(
        pinnedPlaylists.contains(a.key) ? 1 : 0,
      );
      if (pin != 0) return pin;
      final order = switch (librarySort) {
        LibrarySort.recent => (recent[a.key] ?? recent.length).compareTo(
          recent[b.key] ?? recent.length,
        ),
        LibrarySort.alphabetical => 0,
        LibrarySort.offline => offline[b.key]!.compareTo(offline[a.key]!),
      };
      return order != 0
          ? order
          : a.value.name.toLowerCase().compareTo(b.value.name.toLowerCase());
    });
    return entries;
  }

  void toggleDesktopDetails() {
    setState(() => desktopDetails = !desktopDetails);
    storePlayback();
  }

  void toggleDesktopLibrary() {
    setState(() => desktopLibraryOpen = !desktopLibraryOpen);
    storePlayback();
  }

  Widget desktopWorkspace(Widget content, ColorScheme colors) {
    final size = MediaQuery.sizeOf(context);
    final showDetails = desktopDetails && playing != null;
    final sideBudget = size.width - 344;
    final libraryMax = math.min(440.0, sideBudget - (showDetails ? 200 : 0));
    final left = desktopLibraryOpen
        ? desktopLibraryWidth.clamp(196.0, libraryMax).toDouble()
        : 0.0;
    final detailsMax = math.min(520.0, sideBudget - left);
    final right = showDetails
        ? desktopDetailsWidth.clamp(200.0, detailsMax).toDouble()
        : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                IconButton(
                  tooltip: desktopLibraryOpen
                      ? 'Collapse library'
                      : 'Expand library',
                  icon: const Icon(Icons.view_sidebar_outlined),
                  color: desktopLibraryOpen ? colors.primary : null,
                  onPressed: toggleDesktopLibrary,
                ),
                IconButton(
                  tooltip: 'Go to Home',
                  icon: const Icon(Icons.home_rounded),
                  onPressed: () => setState(() => section = 0),
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: glassHeader(context),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Open settings',
                  onPressed: showSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (desktopLibraryOpen) ...[
                  SizedBox(
                    width: left,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: desktopLibrary(colors),
                    ),
                  ),
                  WorkspaceDivider(
                    label: 'Resize library',
                    onResize: (delta) => setState(
                      () => desktopLibraryWidth = (left + delta).clamp(
                        196.0,
                        libraryMax,
                      ),
                    ),
                    onCommit: storePlayback,
                  ),
                ],
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Material(
                      color: Color.lerp(
                        palette.background,
                        palette.panel,
                        .22,
                      )!,
                      child: content,
                    ),
                  ),
                ),
                if (showDetails) ...[
                  WorkspaceDivider(
                    label: 'Resize track panel',
                    onResize: (delta) => setState(
                      () => desktopDetailsWidth = (right - delta).clamp(
                        200.0,
                        detailsMax,
                      ),
                    ),
                    onCommit: storePlayback,
                  ),
                  SizedBox(
                    width: right,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: DesktopTrackPanel(
                        key: ValueKey(playing!.id),
                        track: playing!,
                        artwork: cover(
                          playing!.artwork,
                          math.min(right - 28, size.height * .36),
                        ),
                        player: player,
                        queue: List.of(playbackQueue),
                        playTrack: (track) => playSafely(() => play(track)),
                        close: toggleDesktopDetails,
                        openFullPlayer: showNowPlaying,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget desktopLibrary(ColorScheme colors) {
    final entries = desktopPlaylists;
    return Material(
      color: Color.lerp(palette.background, palette.panel, .65),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: const Text('Library'),
            leading: const Icon(Icons.library_music_outlined),
            selected:
                section == 1 && selectedPlaylist == null && libraryTab == 0,
            onTap: () => openLibraryFilter(0),
            trailing: IconButton(
              tooltip: 'New playlist',
              onPressed: busy ? null : () => editPlaylistName(),
              icon: const Icon(Icons.add_rounded),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
            child: Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                for (final (label, filter) in [
                  ('Offline', 1),
                  ('Albums', 2),
                  ('Liked', 3),
                ])
                  ChoiceChip(
                    label: Text(label, style: const TextStyle(fontSize: 12)),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                    showCheckmark: false,
                    selected:
                        section == 1 &&
                        selectedPlaylist == null &&
                        libraryTab == filter,
                    onSelected: (_) => openLibraryFilter(filter),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: libraryFilter,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Filter playlists',
                      prefixIcon: Icon(Icons.search_rounded, size: 17),
                      prefixIconConstraints: BoxConstraints(minWidth: 34),
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 6,
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<LibrarySort>(
                  tooltip: 'Sort playlists',
                  icon: const Icon(Icons.sort_rounded, size: 20),
                  initialValue: librarySort,
                  onSelected: (value) {
                    setState(() => librarySort = value);
                    storePlayback();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: LibrarySort.recent,
                      child: Text('Recently played'),
                    ),
                    PopupMenuItem(
                      value: LibrarySort.alphabetical,
                      child: Text('Alphabetical'),
                    ),
                    PopupMenuItem(
                      value: LibrarySort.offline,
                      child: Text('Most offline tracks'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (entries.isEmpty && libraryFilter.text.trim().isNotEmpty)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text('No matching playlists'),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                final pinned = pinnedPlaylists.contains(entry.key);
                return ListTile(
                  dense: true,
                  horizontalTitleGap: 8,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  minLeadingWidth: 36,
                  selected: section == 1 && selectedPlaylist == entry.key,
                  leading: cover(playlistArt(entry.key, entry.value), 36),
                  title: Text(
                    entry.value.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text('${entry.value.tracks.length} tracks'),
                  onTap: busy
                      ? null
                      : () => setState(() {
                          section = 1;
                          openPlaylist(entry.key);
                        }),
                  trailing: IconButton(
                    tooltip: pinned ? 'Unpin playlist' : 'Pin playlist',
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 36,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                      size: 16,
                    ),
                    onPressed: () {
                      setState(() {
                        if (!pinnedPlaylists.add(entry.key))
                          pinnedPlaylists.remove(entry.key);
                      });
                      unawaited(save());
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget desktopHome(List<Track> offline) {
    final theme = Theme.of(context);
    final recent = [
      for (final id in recentPlaylistIds)
        if (availablePlaylists[id] case final playlist?) MapEntry(id, playlist),
    ];
    final mixes = {
      for (final minutes in [15, 30, 60])
        minutes: tripMix(
          offline,
          Duration(minutes: minutes),
          recent: recentTrackIds,
          random: math.Random(minutes),
        ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Listen',
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (offline.isEmpty && availablePlaylists.isEmpty)
          TextButton.icon(
            onPressed: focusPlaylistImport,
            icon: const Icon(Icons.search_rounded),
            label: const Text('Find a playlist'),
          ),
        if (recent.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Recently played playlists', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in recent.take(6))
                SizedBox(
                  width: 192,
                  child: Material(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(9),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: busy
                          ? null
                          : () => setState(() {
                              section = 1;
                              openPlaylist(entry.key);
                            }),
                      child: Row(
                        children: [
                          cover(playlistArt(entry.key, entry.value), 44),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              entry.value.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (offline.where((track) => track.seconds > 0).length >= 2) ...[
          const SizedBox(height: 16),
          Text('Offline mixes', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final entry in mixes.entries)
                if (entry.value.isNotEmpty)
                  SizedBox(
                    width: 202,
                    child: Material(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      child: ListTile(
                        leading: cover(entry.value.first.artwork, 42),
                        title: Text('${entry.key} min mix', maxLines: 1),
                        subtitle: Text(
                          entry.value
                              .map((track) => track.artist)
                              .where((artist) => artist.isNotEmpty)
                              .toSet()
                              .take(3)
                              .join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(
                          Icons.multitrack_audio_rounded,
                          size: 19,
                        ),
                        onTap: busy
                            ? null
                            : () => run(
                                () => play(
                                  entry.value.first,
                                  queue: entry.value,
                                  mix: true,
                                ),
                              ),
                      ),
                    ),
                  ),
            ],
          ),
        ],
      ],
    );
  }

  Widget desktopTransport(ColorScheme colors) {
    final track = playing ?? resumeTrack;
    return Material(
      color: Color.lerp(palette.background, Colors.black, .18),
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 3,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 13),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 170,
                  child: track == null
                      ? const Text('Choose a track')
                      : ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: cover(track.artwork, 38),
                          title: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: playing == null ? null : showNowPlaying,
                        ),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Shuffle: ${shuffle.name}',
                            icon: const Icon(Icons.shuffle_rounded),
                            color: shuffle == ShuffleStyle.off
                                ? null
                                : colors.primary,
                            onPressed: () {
                              setState(() {
                                shuffle =
                                    ShuffleStyle.values[(shuffle.index + 1) %
                                        ShuffleStyle.values.length];
                                playbackQueue = orderPlayback(
                                  playbackQueue,
                                  shuffle,
                                  first: playing,
                                );
                              });
                              storePlayback();
                            },
                          ),
                          IconButton(
                            tooltip: 'Previous track',
                            icon: const Icon(Icons.skip_previous_rounded),
                            onPressed: canSkip(-1)
                                ? () => playSafely(() => skipTrack(-1))
                                : null,
                          ),
                          StreamBuilder<PlayerState>(
                            stream: player.onPlayerStateChanged,
                            initialData: player.state,
                            builder: (context, snapshot) {
                              final active =
                                  snapshot.data == PlayerState.playing;
                              return IconButton.filled(
                                tooltip: active ? 'Pause' : 'Play',
                                onPressed: track == null
                                    ? null
                                    : () => playSafely(togglePlayback),
                                icon: Icon(
                                  active
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                              );
                            },
                          ),
                          IconButton(
                            tooltip: 'Next track',
                            icon: const Icon(Icons.skip_next_rounded),
                            onPressed: canSkip(1)
                                ? () => playSafely(() => skipTrack(1))
                                : null,
                          ),
                          IconButton(
                            tooltip: 'Repeat: ${repeat.name}',
                            icon: Icon(
                              repeat == RepeatStyle.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                            ),
                            color: repeat == RepeatStyle.off
                                ? null
                                : colors.primary,
                            onPressed: () {
                              setState(
                                () => repeat =
                                    RepeatStyle.values[(repeat.index + 1) %
                                        RepeatStyle.values.length],
                              );
                              storePlayback();
                            },
                          ),
                          IconButton(
                            tooltip: 'Remix & transitions',
                            icon: const Icon(Icons.multitrack_audio_rounded),
                            color: mixingQueue ? colors.primary : null,
                            onPressed: () => showMixControls(context),
                          ),
                          IconButton(
                            tooltip: 'Sleep timer',
                            icon: Icon(
                              sleepTimer != null || sleepAfterTrack != null
                                  ? Icons.bedtime_rounded
                                  : Icons.bedtime_outlined,
                            ),
                            color: sleepTimer != null || sleepAfterTrack != null
                                ? colors.primary
                                : null,
                            onPressed: () => showSleepTimer(context),
                          ),
                        ],
                      ),
                      StreamBuilder<Duration>(
                        key: ObjectKey(player),
                        stream: player.onPositionChanged,
                        builder: (context, snapshot) {
                          final total = playingDuration.inMilliseconds;
                          final elapsed = (snapshot.data ?? position)
                              .inMilliseconds
                              .clamp(0, math.max(0, total))
                              .toInt();
                          return StatefulBuilder(
                            builder: (context, update) => Row(
                              children: [
                                Text(
                                  playbackTime(Duration(milliseconds: elapsed)),
                                ),
                                Expanded(
                                  child: Slider(
                                    value:
                                        desktopSeekFraction ??
                                        (total > 0 ? elapsed / total : 0),
                                    onChanged: playing == null || total <= 0
                                        ? null
                                        : (fraction) => update(
                                            () =>
                                                desktopSeekFraction = fraction,
                                          ),
                                    onChangeEnd: (fraction) {
                                      update(() => desktopSeekFraction = null);
                                      unawaited(
                                        playSafely(
                                          () => seekTrack(
                                            Duration(
                                              milliseconds: (total * fraction)
                                                  .round(),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                Text(playbackTime(playingDuration)),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.volume_up_outlined,
                        size: 19,
                        semanticLabel: 'Volume',
                      ),
                      Expanded(
                        child: Slider(
                          value: playbackVolume,
                          onChanged: (value) {
                            setState(() => playbackVolume = value);
                            if (!crossfading && playing != null) {
                              unawaited(
                                playSafely(
                                  () => player.setVolume(activeGain * value),
                                ),
                              );
                            }
                          },
                          onChangeEnd: (_) => storePlayback(),
                        ),
                      ),
                      IconButton(
                        tooltip: desktopDetails
                            ? 'Hide track panel'
                            : 'Show track panel',
                        icon: const Icon(Icons.view_sidebar_outlined),
                        color: desktopDetails ? colors.primary : null,
                        onPressed: playing == null
                            ? null
                            : toggleDesktopDetails,
                      ),
                    ],
                  ),
                ),
              ],
            ),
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
                color: colors.surfaceContainerLow,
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
                        onPressed: () => playSafely(togglePlayback),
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

String playbackTime(Duration time) =>
    '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';

class DirectAudioLinkDialog extends StatefulWidget {
  const DirectAudioLinkDialog({super.key});

  @override
  State<DirectAudioLinkDialog> createState() => _DirectAudioLinkDialogState();
}

class _DirectAudioLinkDialogState extends State<DirectAudioLinkDialog> {
  String link = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Download from audio link'),
    content: TextField(
      autofocus: true,
      keyboardType: TextInputType.url,
      decoration: const InputDecoration(
        labelText: 'Direct HTTPS audio link',
        helperText: 'Use only links you have permission to download.',
        helperMaxLines: 2,
      ),
      onChanged: (value) => setState(() => link = value.trim()),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: link.startsWith('https://')
            ? () => Navigator.pop(context, link)
            : null,
        child: const Text('Download'),
      ),
    ],
  );
}

typedef LyricsSettings = ({double scale, int offset, bool follow});

class NowPlaying extends StatefulWidget {
  final TrackProvenance? provenance;
  final Track track;
  final AudioPlayer player;
  final Duration position, duration;
  final Widget artwork;
  final Future<void> Function() replay;
  final Future<void> Function(BuildContext)? sleepTimer;
  final Future<void> Function(BuildContext)? mixControls;
  final bool mixingQueue;
  final Future<void> Function(Duration) seek;
  final VoidCallback? previous, next;
  final List<Track> queue;
  final ValueChanged<Track> playQueued;
  final ValueChanged<List<Track>> reorderQueue;
  final LyricsSettings initialLyrics;
  final ValueChanged<LyricsSettings> updateLyrics;
  final bool initiallyLiked;
  final ValueChanged<bool> like;
  final VoidCallback bookmark;
  const NowPlaying({
    super.key,
    required this.track,
    this.provenance,
    required this.player,
    required this.position,
    required this.duration,
    required this.artwork,
    required this.replay,
    this.sleepTimer,
    this.mixControls,
    this.mixingQueue = false,
    required this.seek,
    this.previous,
    this.next,
    required this.queue,
    required this.playQueued,
    required this.reorderQueue,
    required this.initialLyrics,
    required this.updateLyrics,
    required this.initiallyLiked,
    required this.like,
    required this.bookmark,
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
  late LyricsSettings lyricSettings = widget.initialLyrics;
  late bool isLiked = widget.initiallyLiked;
  int playerTab = 0;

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
        style: TextStyle(
          fontSize: 24 * lyricSettings.scale,
          fontWeight: FontWeight.w700,
        ),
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

  Future<void> adjustLyrics() async {
    var copy = lyricSettings;
    final value = await showModalBottomSheet<LyricsSettings>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Lyric size · ${(copy.scale * 100).round()}%'),
                Slider(
                  value: copy.scale,
                  min: .8,
                  max: 1.5,
                  divisions: 7,
                  onChanged: (size) => update(
                    () => copy = (
                      scale: size,
                      offset: copy.offset,
                      follow: copy.follow,
                    ),
                  ),
                ),
                Text('Timing offset · ${copy.offset} ms'),
                Slider(
                  value: copy.offset.toDouble(),
                  min: -3000,
                  max: 3000,
                  divisions: 24,
                  onChanged: (offset) => update(
                    () => copy = (
                      scale: copy.scale,
                      offset: offset.round(),
                      follow: copy.follow,
                    ),
                  ),
                ),
                SwitchListTile(
                  title: const Text('Follow full lyrics'),
                  value: copy.follow,
                  onChanged: (follow) => update(
                    () => copy = (
                      scale: copy.scale,
                      offset: copy.offset,
                      follow: follow,
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, copy),
                  child: const Text('Apply'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || value == null) return;
    setState(() => lyricSettings = value);
    widget.updateLyrics(value);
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
            style: TextStyle(
              height: 1.65,
              fontSize: (full ? 22 : 15) * lyricSettings.scale,
            ),
          );
        return StreamBuilder<Duration>(
          stream: widget.player.onPositionChanged,
          initialData: widget.position,
          builder: (context, snapshot) {
            final position =
                (snapshot.data ?? widget.position) +
                Duration(milliseconds: lyricSettings.offset);
            final lines = result.lines;
            final current = lines.lastIndexWhere((line) => line.at <= position);
            final reducedMotion = MediaQuery.disableAnimationsOf(context);
            if (full &&
                lyricSettings.follow &&
                current >= 0 &&
                current != followedLine) {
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
                    onPressed: () {
                      final target =
                          lines[index].at -
                          Duration(milliseconds: lyricSettings.offset);
                      widget.seek(
                        target < Duration.zero ? Duration.zero : target,
                      );
                    },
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
                              fontSize: (full ? 21 : 17) * lyricSettings.scale,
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
            if (widget.provenance case final evidence?) ...[
              Text(evidence.provider),
              Text(
                evidence.license == null
                    ? 'License information unavailable'
                    : '${evidence.licenseName} · Provider reported',
              ),
              Text(
                evidence.canDownload
                    ? 'Catalog download supported'
                    : 'Catalog download permission unknown',
              ),
              for (final restriction in evidence.restrictions)
                Text(restriction),
              SelectableText(evidence.attribution),
              for (final (label, link) in [
                ('Original source', evidence.source),
                ('License', evidence.licenseUrl),
              ])
                if (Uri.tryParse(link ?? '') case final uri?
                    when {'http', 'https'}.contains(uri.scheme) &&
                        uri.host.isNotEmpty)
                  TextButton(
                    onPressed: () =>
                        launchUrl(uri, mode: LaunchMode.externalApplication),
                    child: Text(label),
                  ),
            ] else
              const Text('License information unavailable'),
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
      appBar: AppBar(
        title: const Text('Now playing'),
        actions: [
          if (widget.mixControls case final showMix?)
            IconButton(
              tooltip: 'Remix & transitions',
              icon: const Icon(Icons.multitrack_audio_rounded),
              color: widget.mixingQueue ? theme.colorScheme.primary : null,
              onPressed: () => showMix(context),
            ),
          if (widget.sleepTimer case final showTimer?)
            IconButton(
              tooltip: 'Sleep timer',
              icon: const Icon(Icons.bedtime_outlined),
              onPressed: () => showTimer(context),
            ),
          IconButton(
            tooltip: isLiked ? 'Remove from Liked Songs' : 'Like track',
            icon: Icon(
              isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            ),
            onPressed: () {
              setState(() => isLiked = !isLiked);
              widget.like(isLiked);
            },
          ),
          IconButton(
            tooltip: 'Bookmark this moment',
            icon: const Icon(Icons.bookmark_add_outlined),
            onPressed: () {
              widget.bookmark();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Moment bookmarked')),
              );
            },
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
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
                                    : (value) =>
                                          setState(() => seeking = value),
                                onChangeEnd: max <= 0
                                    ? null
                                    : (value) async {
                                        try {
                                          await widget.seek(
                                            Duration(
                                              milliseconds: value.round(),
                                            ),
                                          );
                                        } finally {
                                          if (mounted)
                                            setState(() => seeking = null);
                                        }
                                      },
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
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
                              onPressed: widget.replay,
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
                ],
              ),
            ),
          ),
        ),
      ),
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
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final (index, label) in [
                      'Lyrics',
                      'Queue',
                      'Credits',
                    ].indexed)
                      ChoiceChip(
                        label: Text(label),
                        selected: playerTab == index,
                        onSelected: (_) => setState(() => playerTab = index),
                      ),
                  ],
                ),
                if (playerTab == 1)
                  ExpansionTile(
                    title: Text('Play queue · ${orderedQueue.length} tracks'),
                    initiallyExpanded: true,
                    children: [
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: orderedQueue.length,
                        onReorderItem: (from, to) {
                          setState(() {
                            final item = orderedQueue.removeAt(from);
                            orderedQueue.insert(to, item);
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
                if (playerTab == 0) ...[
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: openFullLyrics,
                        icon: const Icon(Icons.open_in_full_rounded, size: 17),
                        label: const Text('Full lyrics'),
                      ),
                      TextButton(
                        onPressed: adjustLyrics,
                        child: const Text('Lyric settings'),
                      ),
                    ],
                  ),
                  lyricsPanel(),
                ],
                if (playerTab == 2) entrance(creditPanel(), delay: 120),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
