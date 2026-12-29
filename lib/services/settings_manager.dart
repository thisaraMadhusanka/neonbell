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

import 'package:audio_service/audio_service.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/screens/user_songs_page.dart';
import 'package:musify/services/local_files_service.dart';
import 'package:musify/utilities/language_utils.dart';

// Preferences

final shouldWeCheckUpdates = ValueNotifier<bool?>(
  Hive.box('settings').get('shouldWeCheckUpdates', defaultValue: null),
);

final playNextSongAutomatically = ValueNotifier<bool>(
  Hive.box('settings').get('playNextSongAutomatically', defaultValue: true),
);

final useSystemColor = ValueNotifier<bool>(
  Hive.box('settings').get('useSystemColor', defaultValue: true),
);

// NEONBELL 'Artwork colour' (v6, replaces the inert 'Dynamic accent
// color (Android 12+)' setting in the UI): when true, DynamicAccent
// follows the playing song's artwork; when false, the app keeps the
// fixed NEONBELL blue/violet base. DynamicAccent is expected to
// listen to this notifier: on false it pins its accent to
// DynamicAccent.defaultAccent and skips extraction; on true it
// re-extracts from the current track. Persisted in the 'settings'
// Hive box under 'artworkColorEnabled' (default true).
final artworkColorEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('artworkColorEnabled', defaultValue: true),
);

/// Sets and persists [artworkColorEnabled].
void setArtworkColorEnabled(bool value) {
  artworkColorEnabled.value = value;
  unawaited(Hive.box('settings').put('artworkColorEnabled', value));
}

final usePureBlackColor = ValueNotifier<bool>(
  Hive.box('settings').get('usePureBlackColor', defaultValue: false),
);

// NEONBELL: when true, home + search show phonk only; when false,
// all songs (generic suggested/recommended home, unscoped search).
final phonkOnly = ValueNotifier<bool>(
  Hive.box('settings').get('phonkOnly', defaultValue: false),
);

final offlineMode = ValueNotifier<bool>(
  Hive.box('settings').get('offlineMode', defaultValue: false),
);

final wrappedEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('wrappedEnabled', defaultValue: true),
);

final sponsorBlockSupport = ValueNotifier<bool>(
  Hive.box('settings').get('sponsorBlockSupport', defaultValue: false),
);

final externalRecommendations = ValueNotifier<bool>(
  Hive.box('settings').get('externalRecommendations', defaultValue: false),
);

// NEONBELL: proxy default OFF (2026-12-19). Free public proxies
// are mostly dead/flagged: with the v1.2.4 default ON, every
// failed direct resolve burned up to 8s validating dead proxies
// before the failure surfaced (user log 2026-12-19 11:03). The
// one-time migration also turns it off for installs that got
// the ON default (or enabled it chasing the flagging); anyone
// who wants it can re-enable it in Settings afterwards.
bool _readUseProxy() {
  final settings = Hive.box('settings');
  // V3 (2026-12-20): proxy validation was still running on the
  // user's phone (log 17:14, dead-proxy timeouts after every
  // failed song) despite the V2 default-off migration — the
  // setting had been turned back on. Force it off once more;
  // anyone who wants it can re-enable it in Settings after
  // this update, and that choice then sticks.
  if (settings.get('useProxyDefaultOffV3', defaultValue: false) != true) {
    unawaited(settings.put('useProxyDefaultOffV3', true));
    unawaited(settings.put('useProxy', false));
    return false;
  }
  return settings.get('useProxy', defaultValue: false) == true;
}

final useProxy = ValueNotifier<bool>(_readUseProxy());

final audioQualitySetting = ValueNotifier<String>(
  Hive.box('settings').get('audioQuality', defaultValue: 'medium'),
);

final showAudioQualityBadge = ValueNotifier<bool>(
  Hive.box('settings').get('showAudioQualityBadge', defaultValue: false),
);

final syncedLyricsEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('syncedLyricsEnabled', defaultValue: true),
);

List<double> _readEqualizerGains() {
  final raw = Hive.box('settings')
      .get('equalizerBandGains', defaultValue: const <dynamic>[]);

  if (raw is List) {
    return raw.map((value) => value is num ? value.toDouble() : 0.0).toList();
  }

  return <double>[];
}

final equalizerEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('equalizerEnabled', defaultValue: false),
);

final equalizerBandGains = ValueNotifier<List<double>>(_readEqualizerGains());

// NEONBELL Sound Lab (1-wave inspired, 2026-12-29): crossfade
// fade length, slowed/sped speed preset, 8D-style sway and
// headphone correction profile. All default OFF/normal so
// existing playback is unchanged until the user opts in.
final crossfadeSeconds = ValueNotifier<int>(
  Hive.box('settings').get('crossfadeSeconds', defaultValue: 0) as int,
);
final playbackSpeedPreset = ValueNotifier<double>(
  (Hive.box('settings').get('playbackSpeedPreset', defaultValue: 1.0) as num)
      .toDouble(),
);
final sway8dEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('sway8dEnabled', defaultValue: false),
);
final headphoneProfile = ValueNotifier<String>(
  Hive.box('settings').get('headphoneProfile', defaultValue: 'Flat') as String,
);


Locale languageSetting = getLocaleFromLanguageCode(
  Hive.box('settings').get('languageCode', defaultValue: 'en') as String,
);

int themeModeSetting =
    Hive.box('settings').get('themeIndex', defaultValue: 0) as int;

String playlistSortSetting = Hive.box('settings')
    .get('playlistSortType', defaultValue: PlaylistSortType.default_.name);

String offlineSortSetting = Hive.box('settings')
    .get('offlineSortType', defaultValue: OfflineSortType.default_.name);

Color primaryColorSetting = Color(
  Hive.box('settings').get('accentColor', defaultValue: 0xff91cef4),
);

final shuffleNotifier = ValueNotifier<bool>(
  Hive.box('settings').get('shuffleEnabled', defaultValue: false),
);

final repeatNotifier = ValueNotifier<AudioServiceRepeatMode>(
  AudioServiceRepeatMode.values[Hive.box('settings')
      .get('repeatMode', defaultValue: 0)],
);

final localSyncEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('localSyncEnabled', defaultValue: false),
);

final localSyncAutomatic = ValueNotifier<bool>(
  Hive.box('settings').get('localSyncAutomatic', defaultValue: true),
);

final localSyncLastSyncedAt = ValueNotifier<DateTime?>(
  _readDateTimeSetting('localSyncLastSyncedAt'),
);

bool _readShowLocalFiles(Box settings) =>
    settings.get('showLocalFiles', defaultValue: localFiles.value.isNotEmpty);

final showLocalFiles = ValueNotifier<bool>(
  _readShowLocalFiles(Hive.box('settings')),
);

// Non-storage notifiers

var sleepTimerNotifier = ValueNotifier<Duration?>(null);

// Server-Notifiers

final announcementURL = ValueNotifier<String?>(null);

DateTime? _readDateTimeSetting(String key) =>
    DateTime.tryParse(Hive.box('settings').get(key)?.toString() ?? '');

void reloadSettingsFromStorage() {
  final settings = Hive.box('settings');

  shouldWeCheckUpdates.value = settings.get(
    'shouldWeCheckUpdates',
    defaultValue: null,
  );
  playNextSongAutomatically.value = settings.get(
    'playNextSongAutomatically',
    defaultValue: false,
  );
  useSystemColor.value = settings.get('useSystemColor', defaultValue: true);
  artworkColorEnabled.value = settings.get(
    'artworkColorEnabled',
    defaultValue: true,
  );
  usePureBlackColor.value = settings.get(
    'usePureBlackColor',
    defaultValue: false,
  );
  phonkOnly.value = settings.get('phonkOnly', defaultValue: false);
  offlineMode.value = settings.get('offlineMode', defaultValue: false);
  wrappedEnabled.value = settings.get('wrappedEnabled', defaultValue: true);
  sponsorBlockSupport.value = settings.get(
    'sponsorBlockSupport',
    defaultValue: false,
  );
  externalRecommendations.value = settings.get(
    'externalRecommendations',
    defaultValue: false,
  );
  useProxy.value = _readUseProxy();
  showLocalFiles.value = _readShowLocalFiles(settings);
  audioQualitySetting.value = settings.get(
    'audioQuality',
    defaultValue: 'medium',
  );
  showAudioQualityBadge.value = settings.get(
    'showAudioQualityBadge',
    defaultValue: false,
  );
  syncedLyricsEnabled.value = settings.get(
    'syncedLyricsEnabled',
    defaultValue: true,
  );
  equalizerEnabled.value = settings.get(
    'equalizerEnabled',
    defaultValue: false,
  );
  equalizerBandGains.value = _readEqualizerGains();

  final restoredThemeIndex = settings.get('themeIndex', defaultValue: 0);
  if (restoredThemeIndex is int) themeModeSetting = restoredThemeIndex;

  final restoredLanguageCode = settings.get('languageCode', defaultValue: 'en');
  if (restoredLanguageCode is String) {
    languageSetting = getLocaleFromLanguageCode(restoredLanguageCode);
  }

  final restoredPlaylistSort = settings.get(
    'playlistSortType',
    defaultValue: PlaylistSortType.default_.name,
  );
  if (restoredPlaylistSort is String) {
    playlistSortSetting = restoredPlaylistSort;
  }

  final restoredOfflineSort = settings.get(
    'offlineSortType',
    defaultValue: OfflineSortType.default_.name,
  );
  if (restoredOfflineSort is String) {
    offlineSortSetting = restoredOfflineSort;
  }

  final restoredAccentColor = settings.get(
    'accentColor',
    defaultValue: 0xff91cef4,
  );
  if (restoredAccentColor is int) {
    primaryColorSetting = Color(restoredAccentColor);
  }

  shuffleNotifier.value = settings.get('shuffleEnabled', defaultValue: false);
  final restoredRepeatIndex = settings.get('repeatMode', defaultValue: 0);
  if (restoredRepeatIndex is int &&
      restoredRepeatIndex >= 0 &&
      restoredRepeatIndex < AudioServiceRepeatMode.values.length) {
    repeatNotifier.value = AudioServiceRepeatMode.values[restoredRepeatIndex];
  }

  localSyncEnabled.value = settings.get(
    'localSyncEnabled',
    defaultValue: false,
  );
  localSyncAutomatic.value = settings.get(
    'localSyncAutomatic',
    defaultValue: true,
  );

  localSyncLastSyncedAt.value = _readDateTimeSetting('localSyncLastSyncedAt');
}
