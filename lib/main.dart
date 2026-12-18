/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/screens/local_sync_page.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart' show prefetchSongLyrics;
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/desktop_media_artwork.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/linux_media_controls.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_files_service.dart';
import 'package:musify/services/local_sync_service.dart';
import 'package:musify/services/logger_service.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/services/playlist_sharing.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/storage_migration_service.dart';
import 'package:musify/services/update_manager.dart';
import 'package:musify/services/windows_media_controls.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/language_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/playlist_utils.dart';
import 'package:musify/utilities/sharing_intent.dart';
import 'package:musify/widgets/horizontal_wheel_scroll.dart';
import 'package:musify/widgets/windows_title_bar.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

late MusifyAudioHandler audioHandler;
LinuxMediaControls? linuxMediaControls;
WindowsMediaControls? windowsMediaControls;
StreamSubscription<String?>? sharingIntentSubscription;
StreamSubscription<Uri?>? appLinksSubscription;

final logger = Logger();
final appLinks = AppLinks();

bool isFdroidBuild = false;
bool isUpdateChecked = false;

class Musify extends StatefulWidget {
  const Musify({super.key});

  static Future<void> updateAppState(
    BuildContext context, {
    ThemeMode? newThemeMode,
    Locale? newLocale,
    Color? newAccentColor,
    bool? useSystemColor,
  }) async {
    context.findAncestorStateOfType<_MusifyState>()!.changeSettings(
      newThemeMode: newThemeMode,
      newLocale: newLocale,
      newAccentColor: newAccentColor,
      systemColorStatus: useSystemColor,
    );
  }

  @override
  _MusifyState createState() => _MusifyState();
}

class _MusifyState extends State<Musify> with WidgetsBindingObserver {
  /// Memoized theme for the current palette. build() also reruns for
  /// unrelated setState calls (offline mode, locale, brightness); without
  /// this each one rebuilt the ColorScheme.fromSeed tonal palettes + the
  /// whole ThemeData and handed MaterialApp a new theme instance, which
  /// restarts AnimatedTheme's tween and rebuilds every Theme dependent.
  DynamicPalette? _themedPalette;
  ThemeData? _cachedTheme;
  bool? _themedPureBlack;
  Brightness? _themedBrightness;

  ThemeData _themeFor(DynamicPalette palette) {
    if (_cachedTheme == null ||
        _themedPalette != palette ||
        _themedPureBlack != usePureBlackColor.value ||
        _themedBrightness != brightness) {
      _themedPalette = palette;
      _themedPureBlack = usePureBlackColor.value;
      _themedBrightness = brightness;
      _cachedTheme = getAppTheme(
        ColorScheme.fromSeed(seedColor: palette.accent, brightness: brightness),
        palette: palette,
      );
    }
    return _cachedTheme!;
  }

  void changeSettings({
    ThemeMode? newThemeMode,
    Locale? newLocale,
    Color? newAccentColor,
    bool? systemColorStatus,
  }) {
    setState(() {
      if (newThemeMode != null) {
        themeMode = newThemeMode;
        brightness = getBrightnessFromThemeMode(newThemeMode);
      }
      if (newLocale != null) {
        languageSetting = newLocale;
      }
      if (newAccentColor != null) {
        if (systemColorStatus != null &&
            useSystemColor.value != systemColorStatus) {
          useSystemColor.value = systemColorStatus;
          addOrUpdateData<bool>(
            'settings',
            'useSystemColor',
            systemColorStatus,
          );
        }
        primaryColorSetting = newAccentColor;
      }
    });
  }

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    if (isMobilePlatform) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }

    final platformDispatcher = PlatformDispatcher.instance;

    // This callback is called every time the brightness changes.
    platformDispatcher.onPlatformBrightnessChanged = () {
      if (themeMode == ThemeMode.system) {
        setState(() {
          brightness = platformDispatcher.platformBrightness;
        });
      }
    };

    offlineMode.addListener(_onOfflineModeChanged);
    LocalSyncService.instance.incomingPairingRequest.addListener(
      showIncomingPairingDialog,
    );

    if (isMobilePlatform) {
      sharingIntentSubscription = ReceiveSharingIntent.getTextStream().listen(
        (String? value) async {
          await consumeYoutubeSharedTextIntent(
            value,
            audioHandler: audioHandler,
            onError: (error, stackTrace) {
              logger.log(
                'Error while playing shared song:',
                error: error,
                stackTrace: stackTrace,
              );
            },
          );
        },
        onError: (err) {
          logger.log('getTextStream error:', error: err);
        },
      );
    }

    try {
      LicenseRegistry.addLicense(() async* {
        final license = await rootBundle.loadString(
          'assets/licenses/paytone.txt',
        );
        yield LicenseEntryWithLineBreaks(['paytoneOne'], license);
      });
    } catch (e, stackTrace) {
      logger.log(
        'License Registration Error',
        error: e,
        stackTrace: stackTrace,
      );
    }

    if (!isFdroidBuild) {
      // NEONBELL: update checks ON by default (own repo only).
      // NOTE: no kReleaseMode gate — our APK is a debug build,
      // so gating on release mode meant checks never ran.
      if (shouldWeCheckUpdates.value != false) {
        if (!isUpdateChecked) {
          SchedulerBinding.instance.addPostFrameCallback((_) {
            if (!offlineMode.value) {
              checkAppUpdates();
            }
            isUpdateChecked = true;
          });
        }
      } else {
        SchedulerBinding.instance.addPostFrameCallback((_) async {
          if (!offlineMode.value) {
            await fetchAnnouncementOnly();
          }
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(LocalSyncService.instance.syncOnResume());
    }
    super.didChangeAppLifecycleState(state);
    // Persist listening stats when the app leaves the foreground. This is the
    // reliable moment to snapshot and flush: unlike widget dispose, these
    // callbacks are delivered before the OS suspends or terminates the process.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      listeningStatsService.recordListeningSessionProgress(
        wasPlaying: audioHandler.audioPlayer.playing,
      );
      unawaited(listeningStatsService.flush());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    offlineMode.removeListener(_onOfflineModeChanged);
    PlatformDispatcher.instance.onPlatformBrightnessChanged = null;

    LocalSyncService.instance.incomingPairingRequest.removeListener(
      showIncomingPairingDialog,
    );
    unawaited(LocalSyncService.instance.dispose());
    unawaited(linuxMediaControls?.dispose());
    unawaited(windowsMediaControls?.dispose());
    Hive.close();
    unawaited(sharingIntentSubscription?.cancel());
    unawaited(appLinksSubscription?.cancel());
    super.dispose();
  }

  void _onOfflineModeChanged() {
    // Force rebuild when offline mode changes
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // NEONBELL is a dark neon app; theme is forced dark in v2.
    brightness = Brightness.dark;
    const iconBrightness = Brightness.light;

    // v6: theme follows the playing song's cover palette. The
    // palette notifier fires only on an actual colour change
    // (track change / extraction complete / idle reset), never per
    // pulse frame; MaterialApp's AnimatedTheme tweens the change.
    return ValueListenableBuilder<DynamicPalette>(
      valueListenable: DynamicAccent.instance.palette,
      builder: (context, palette, _) {
        final theme = _themeFor(palette);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarContrastEnforced: true,
            statusBarBrightness: iconBrightness,
            statusBarIconBrightness: iconBrightness,
            systemNavigationBarIconBrightness: iconBrightness,
          ),
          child: MaterialApp.router(
            title: 'NEONBELL',
            // Desktop: mouse/trackpad drag-scroll everywhere.
            scrollBehavior: const NeonBellScrollBehavior(),
            // Windows is frameless natively; the app draws its own
            // glass title bar. Other platforms keep native chrome.
            builder: (context, child) {
              if (!isWindowsPlatform || child == null) {
                return child ?? const SizedBox.shrink();
              }
              return Column(
                children: [
                  const NeonBellWindowsTitleBar(),
                  Expanded(child: child),
                ],
              );
            },
            debugShowCheckedModeBanner: false,
            themeMode: ThemeMode.dark,
            darkTheme: theme,
            theme: theme,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: appSupportedLocales,
            locale: languageSetting,
            routerConfig: NavigationManager.router,
          ),
        );
      },
    );
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initialisation();

  runApp(const Musify());
}

Future<void> initialisation() async {
  try {
    // Independent platform-channel lookups: run them together instead of
    // serialising two round trips before the first frame.
    final dirs = await Future.wait([
      getApplicationDocumentsDirectory(),
      getTemporaryDirectory(),
    ]);
    final docsDir = dirs[0].path;
    applicationDirPath = '$docsDir/Musify';
    localFilesCacheDirPath = dirs[1].path;
    final migrate = await needsStorageMigration(applicationDirPath);
    if (migrate) {
      await migrateLegacyBoxFiles(oldDir: docsDir, newDir: applicationDirPath);
    }
    await FilePaths.ensureDirectoriesExist();

    Hive.init(applicationDirPath);

    await Future.wait([
      Hive.openBox('settings'),
      Hive.openBox('user'),
      Hive.openBox('userNoBackup'),
      Hive.openBox('cache'),
    ]);

    if (migrate) {
      await migrateOfflineSongFiles();
      await markStorageMigrated(applicationDirPath);
    }

    // Nothing else removes cache entries nobody asks for again.
    unawaited(cleanupOldCacheEntries());

    unawaited(() async {
      try {
        await LocalSyncService.instance.initialise();
      } catch (e, stackTrace) {
        logger.log(
          'Local sync could not start',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }());

    if (isMobilePlatform) {
      audioHandler = await AudioService.init(
        builder: MusifyAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.thisaramadhusanka.neonbell',
          androidNotificationChannelName: 'NEONBELL',
          androidNotificationIcon: 'drawable/ic_launcher_foreground',
          androidShowNotificationBadge: true,
          androidStopForegroundOnPause: false,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
          // Handed to Android Auto on the browsable root. Without the search
          // flag the car never offers a search box, and without the content
          // style keys it falls back to an undifferentiated list of everything.
          androidBrowsableRootExtras: {
            AndroidContentStyle.supportedKey: true,
            AndroidContentStyle.browsableHintKey:
                AndroidContentStyle.gridItemHintValue,
            AndroidContentStyle.playableHintKey:
                AndroidContentStyle.listItemHintValue,
            'android.media.browse.SEARCH_SUPPORTED': true,
          },
        ),
      );
    } else {
      // Use the desktop audio backend without mobile service plugins.
      JustAudioMediaKit.title = 'NEONBELL';
      JustAudioMediaKit.ensureInitialized();
      audioHandler = MusifyAudioHandler();
    }

    // NEONBELL: app colour follows the playing song's artwork.
    DynamicAccent.instance.attach(audioHandler.mediaItem);

    // NEONBELL v7: prefetch lyrics on track change (debounced inside
    // prefetchSongLyrics) so flipping to lyrics is instant instead of
    // starting the LRCLIB round trip only after the tap.
    audioHandler.mediaItem.listen((item) {
      if (item == null) return;
      prefetchSongLyrics(
        item.artist,
        item.title,
        duration: item.duration,
        album: item.album,
        songId: item.extras?['ytid'],
        isLive: item.extras?['isLive'] == true,
      );
    });

    audioHandler.onLocalFileUnavailable = () {
      final context = NavigationManager.parentNavigatorKey.currentContext;
      final l10n = context?.l10n;
      if (context == null || l10n == null) return;
      showToast(context, l10n.localFileUnavailable);
    };

    unawaited(initializeWindowsMediaControls());
    unawaited(initializeLinuxMediaControls());

    // Init router
    NavigationManager.instance;

    try {
      // Listen to incoming links while app is running
      appLinksSubscription = appLinks.uriLinkStream.listen(
        handleIncomingLink,
        onError: (err) {
          logger.log('URI link error:', error: err);
        },
      );
    } on PlatformException {
      logger.log('Failed to get initial uri');
    }

    if (isFdroidBuild && !offlineMode.value) {
      unawaited(fetchAnnouncementOnly());
    }
  } catch (e, stackTrace) {
    logger.log('Initialization Error', error: e, stackTrace: stackTrace);
  }
}

Future<void> initializeWindowsMediaControls() async {
  if (defaultTargetPlatform != TargetPlatform.windows) return;
  final artwork = DesktopMediaArtwork();
  final controls = WindowsMediaControls(
    canGoNext: () => audioHandler.canSkipToNext,
    canGoPrevious: () => audioHandler.hasPrevious,
    navigationChanges: Listenable.merge([
      repeatNotifier,
      playNextSongAutomatically,
      offlineMode,
    ]),
    resolveArtwork: artwork.resolve,
    onError: (error, stackTrace) => logger.log(
      'Windows media controls error',
      error: error,
      stackTrace: stackTrace,
    ),
  );
  try {
    await controls.start(audioHandler);
    windowsMediaControls = controls;
  } catch (error, stackTrace) {
    logger.log(
      'Could not initialize Windows media controls',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

Future<void> initializeLinuxMediaControls() async {
  if (defaultTargetPlatform != TargetPlatform.linux) return;

  final artwork = DesktopMediaArtwork();
  final controls = LinuxMediaControls(
    handler: audioHandler,
    skipToNext: () => audioHandler.skipToNext(
      playWhenReady: audioHandler.shouldContinuePlayback,
    ),
    skipToPrevious: () => audioHandler.skipToPrevious(
      playWhenReady: audioHandler.shouldContinuePlayback,
    ),
    resolveArtwork: artwork.resolve,
    volume: () => audioHandler.volume,
    volumeStream: audioHandler.volumeStream,
    setVolume: audioHandler.setVolume,
    canGoNext: () => audioHandler.canSkipToNext,
    navigationChanges: Listenable.merge([
      repeatNotifier,
      playNextSongAutomatically,
      offlineMode,
    ]),
    canGoPrevious: () => audioHandler.hasPrevious,
    raise: () =>
        const MethodChannel('musify/window').invokeMethod<void>('raise'),
    position: () => audioHandler.currentPositionData.position,
    onError: (error, stackTrace) => logger.log(
      'Linux media controls error',
      error: error,
      stackTrace: stackTrace,
    ),
  );
  try {
    await controls.start();
    linuxMediaControls = controls;
  } catch (error, stackTrace) {
    logger.log(
      'Could not initialize Linux media controls',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

void handleIncomingLink(Uri? uri) async {
  if (uri == null || uri.scheme != 'musify' || uri.host != 'playlist') return;

  if (uri.pathSegments.length < 2 || uri.pathSegments[0] != 'custom') return;

  try {
    final encodedPlaylist = uri.pathSegments[1];
    final playlist = await PlaylistSharingService.decodeAndExpandPlaylist(
      encodedPlaylist,
    );

    if (playlist == null) {
      _showPlaylistError();
      return;
    }

    // Ensure the incoming playlist has a unique id so it can be removed later
    if (playlist['ytid'] == null || playlist['ytid'].toString().isEmpty) {
      playlist['ytid'] = PlaylistUtils.generateCustomPlaylistId();
    }

    // Check for duplicate by title and song ytids
    final incomingYtids = (playlist['list'] as List<dynamic>)
        .map((s) => s['ytid'].toString())
        .toList();

    final isDuplicate = PlaylistUtils.playlistExists(
      playlist,
      incomingYtids,
      userCustomPlaylists.value,
    );

    if (isDuplicate) {
      showToast(
        NavigationManager().context,
        NavigationManager().context.l10n!.playlistAlreadyExists,
      );
    } else {
      userCustomPlaylists.value = [...userCustomPlaylists.value, playlist];
      unawaited(
        addOrUpdateData<List>(
          'user',
          'customPlaylists',
          userCustomPlaylists.value,
        ),
      );
      showToast(
        NavigationManager().context,
        '${NavigationManager().context.l10n!.addedSuccess}!',
      );
    }
  } catch (e) {
    _showPlaylistError();
  }
}

void _showPlaylistError() {
  showToast(
    NavigationManager().context,
    NavigationManager().context.l10n!.failedToLoadPlaylist,
  );
}
