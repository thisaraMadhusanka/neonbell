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

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/localization/app_localizations_en.dart';
import 'package:musify/main.dart';
import 'package:musify/widgets/mini_player.dart';


/// NEONBELL: toast/snackbar messages are always English, whatever
/// the app language is set to. Known localized message strings are
/// mapped back to their English text; unknown text (song titles,
/// already-English messages) passes through unchanged.
String englishToastText(BuildContext context, String text) {
  final l = AppLocalizations.of(context);
  if (l == null || l.localeName.startsWith('en')) return text;
  final en = AppLocalizationsEn();
  final map = <String, String>{
    l.error: en.error,
    l.settingChangedMsg: en.settingChangedMsg,
    l.playlistUpdated: en.playlistUpdated,
    l.songAdded: en.songAdded,
    l.spotifyPlaylistEmpty: en.spotifyPlaylistEmpty,
    l.sleepTimerSet: en.sleepTimerSet,
    l.recentlyPlayedMsg: en.recentlyPlayedMsg,
    l.noSongsInPlaylist: en.noSongsInPlaylist,
    l.localFileUnavailable: en.localFileUnavailable,
    l.syncPinInstructions: en.syncPinInstructions,
    l.syncCouldNotStart: en.syncCouldNotStart,
    l.spotifyPlaylistMissingSongs: en.spotifyPlaylistMissingSongs,
    l.spotifyPlaylistInvalid: en.spotifyPlaylistInvalid,
    l.spotifyPlaylistAlreadyImporting: en.spotifyPlaylistAlreadyImporting,
    l.songRemovedFromOffline: en.songRemovedFromOffline,
    l.songRemoved: en.songRemoved,
    l.songInfoCopied: en.songInfoCopied,
    l.songAddedToOffline: en.songAddedToOffline,
    l.sleepTimerCancelled: en.sleepTimerCancelled,
    l.searchHistoryMsg: en.searchHistoryMsg,
    l.removeOffline: en.removeOffline,
    l.provideIdOrNameError: en.provideIdOrNameError,
    l.playlistRemovedFromOffline: en.playlistRemovedFromOffline,
    l.playlistEmpty: en.playlistEmpty,
    l.playlistDownloaded: en.playlistDownloaded,
    l.playlistAlreadyExists: en.playlistAlreadyExists,
    l.pinnedPlaylistsLimit: en.pinnedPlaylistsLimit,
    l.noPlaylistsAdded: en.noPlaylistsAdded,
    l.listeningStatsCleared: en.listeningStatsCleared,
    l.linkCopied: en.linkCopied,
    l.languageMsg: en.languageMsg,
    l.failedToLoadPlaylist: en.failedToLoadPlaylist,
    l.failedPlayingRadio: en.failedPlayingRadio,
    l.enterPlaylistName: en.enterPlaylistName,
    l.enterFolderName: en.enterFolderName,
    l.downloadsDeleted: en.downloadsDeleted,
    l.downloadFailed: en.downloadFailed,
    l.downloadCancelled: en.downloadCancelled,
    l.cancellingDownload: en.cancellingDownload,
    l.cacheMsg: en.cacheMsg,
    l.audioQualityMsg: en.audioQualityMsg,
    l.alreadyDownloading: en.alreadyDownloading,
    l.addedSuccess: en.addedSuccess,
    l.accentChangeMsg: en.accentChangeMsg,
    l.copy: en.copy,
    l.notYTlist: en.notYTlist,
    l.invalidYouTubePlaylist: en.invalidYouTubePlaylist,
    l.songAlreadyInPlaylist: en.songAlreadyInPlaylist,
    l.folderAlreadyExists: en.folderAlreadyExists,
    l.folderUpdated: en.folderUpdated,
    l.folderDeleted: en.folderDeleted,
    l.copyLogsSuccess: en.copyLogsSuccess,
    l.copyLogsNoLogs: en.copyLogsNoLogs,
    l.spotifyPlaylistImportFailed: en.spotifyPlaylistImportFailed,
    l.fieldsNotEmpty: en.fieldsNotEmpty,
  };
  String line(String s) {
    final exact = map[s];
    if (exact != null) return exact;
    for (final suffix in const ['!', '.', ':']) {
      if (s.endsWith(suffix)) {
        final base = map[s.substring(0, s.length - 1)];
        if (base != null) return '$base$suffix';
      }
    }
    // "Downloaded: 3/10" style — translate head, keep numbers.
    final colon = s.indexOf(': ');
    if (colon > 0) {
      final head = map[s.substring(0, colon)];
      if (head != null) return '$head${s.substring(colon)}';
    }
    // Parameterized messages, matched by template shape.
    final templates = <(String, String)>[
      (l.spotifyPlaylistImportResult(111, 222),
          en.spotifyPlaylistImportResult(111, 222)),
      (l.localFilesImportResult(111, 222),
          en.localFilesImportResult(111, 222)),
      (l.syncPairedWith('\u0001'), en.syncPairedWith('\u0001')),
    ];
    for (final (from, to) in templates) {
      final parts = from.split(RegExp('111|222|\u0001'));
      if (parts.length < 2) continue;
      final pattern = RegExp(
        '^${parts.map(RegExp.escape).join('(.+?)')}\$',
      );
      final m = pattern.firstMatch(s);
      if (m == null) continue;
      var out = to;
      for (var i = 1; i <= m.groupCount; i++) {
        out = out.replaceFirst(
          RegExp('111|222|\u0001'),
          m.group(i) ?? '',
        );
      }
      return out;
    }
    return s;
  }

  return text.split('\n').map(line).join('\n');
}

void showToast(
  BuildContext context,
  String text, {
  Duration duration = const Duration(seconds: 3),
  IconData? icon,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  final isMiniPlayerVisible = audioHandler.mediaItem.value != null;
  final bottomMargin =
      12.0 + (isMiniPlayerVisible ? MiniPlayer.playerHeight : 0.0);

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      // Capped + centred on desktop instead of a full-width bar.
      width: math.min(560, MediaQuery.sizeOf(context).width - 32),
      margin: EdgeInsets.only(bottom: bottomMargin),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      content: Row(
        children: [
          Icon(
            icon ?? FluentIcons.checkmark_circle_20_regular,
            color: colorScheme.onSecondaryContainer,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(englishToastText(context, text))),
        ],
      ),
      duration: duration,
    ),
  );
}

void showToastWithButton(
  BuildContext context,
  String text,
  String buttonName,
  VoidCallback onPressedToast, {
  Duration duration = const Duration(seconds: 3),
  IconData? icon,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  final isMiniPlayerVisible = audioHandler.mediaItem.value != null;
  final bottomMargin =
      12.0 + (isMiniPlayerVisible ? MiniPlayer.playerHeight : 0.0);

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      // Capped + centred on desktop instead of a full-width bar.
      width: math.min(560, MediaQuery.sizeOf(context).width - 32),
      margin: EdgeInsets.only(bottom: bottomMargin),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      content: Row(
        children: [
          Icon(
            icon ?? FluentIcons.info_20_regular,
            color: colorScheme.onSecondaryContainer,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(englishToastText(context, text))),
        ],
      ),
      action: SnackBarAction(
        label: englishToastText(context, buttonName),
        onPressed: () => onPressedToast(),
      ),
      persist: false,
      duration: duration,
    ),
  );
}
