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

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

BorderRadius getItemBorderRadius(
  int index,
  int totalLength, {
  bool hasItemsBefore = false,
  bool hasItemsAfter = false,
}) {
  // Determine if this item is the absolute top or absolute bottom of the visual block
  final isAbsoluteFirst = index == 0 && !hasItemsBefore;
  final isAbsoluteLast = index == totalLength - 1 && !hasItemsAfter;

  if (isAbsoluteFirst && isAbsoluteLast) {
    return commonCustomBarRadius; // Single item in the entire block
  } else if (isAbsoluteFirst) {
    return commonCustomBarRadiusFirst; // Top of the block
  } else if (isAbsoluteLast) {
    return commonCustomBarRadiusLast; // Bottom of the block
  }
  return BorderRadius.zero; // Default for middle items
}

ValueKey<int> listItemKey(String scope, int index, [Object? item]) {
  return ValueKey<int>(Object.hash(scope, index, item));
}

/// Reads a stored/decoded `List` of maps back into typed maps, dropping any
/// entry that is not a map. Returns an empty list for anything else.
List<Map<String, dynamic>> asMapList(dynamic value) {
  if (value is! List) return const [];
  return value.whereType<Map>().map(Map<String, dynamic>.from).toList();
}

/// Validates if a URL is a YouTube playlist URL
bool isYoutubePlaylistUrl(String url) {
  return _youtubePlaylistRegExp.hasMatch(url);
}

/// Extracts the playlist ID from a YouTube playlist URL
String? extractYoutubePlaylistId(String url) {
  if (!isYoutubePlaylistUrl(url)) {
    return null;
  }

  final match = _youtubePlaylistIdRegExp.firstMatch(url);
  return match?.group(1);
}

double getResponsiveTitleFontSize(Size size) {
  final isDesktop = size.width > 800;
  final isLandscape = size.width > size.height;
  if (isDesktop || isLandscape) return 20;
  if (size.width < 360) return 20;
  if (size.width < 400) return 22;
  return size.height * 0.028;
}

double getResponsiveArtistFontSize(Size size) {
  final isDesktop = size.width > 800;
  final isLandscape = size.width > size.height;
  if (isDesktop || isLandscape) return 14;
  if (size.width < 360) return 14;
  if (size.width < 400) return 15;
  return size.height * 0.018;
}

final RegExp _youtubePlaylistRegExp = RegExp(
  r'^(https?:\/\/)?(www\.|m\.|music\.)?(youtube\.com|youtu\.be)\/.*(list=([a-zA-Z0-9_-]+)).*$',
);

final RegExp _youtubePlaylistIdRegExp = RegExp('[&?]list=([a-zA-Z0-9_-]+)');

bool isSponsorshipAnnouncementUrl(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase();
  return host != null && (host == 'ko-fi.com' || host.endsWith('.ko-fi.com'));
}

/// Formats a [monthKey] (e.g. "2026-06") into a locale-aware month label
/// such as "June 2026". Falls back to [monthKey] if parsing fails.
String formatMonthPeriodLabel(Locale locale, String monthKey) {
  final parts = monthKey.split('-');
  if (parts.length != 2) return monthKey;

  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  if (year == null || month == null) return monthKey;

  final label = DateFormat.yMMMM(locale.toString())
      .format(DateTime(year, month));
  return label.isEmpty
      ? monthKey
      : '${label[0].toUpperCase()}${label.substring(1)}';
}

/// Picks the audio stream for the quality setting by TARGET bitrate,
/// not by position in the list. The old medium pick took the middle
/// entry of the manifest, which on a typical manifest
/// (Opus ~160/70/50 + AAC 128/48) landed on ~70 kbps Opus.
///
/// Targets: low ~64 kbps (data saver), medium ~128 kbps,
/// high = maximum available bitrate. Best public YouTube audio is
/// Opus itag 251 (~130-160 kbps VBR); AAC itag 140 is 128 kbps.
/// 256 kbps (Opus 774 / AAC 141) is YouTube Music Premium-only and
/// is not in these manifests; if it ever appears, high picks it.
/// At a similar bitrate Opus wins over AAC (better quality per bit);
/// no transcoding anywhere — the chosen stream plays as-is.
AudioOnlyStreamInfo? selectAudioOnlyStreamForQuality(
  List<AudioOnlyStreamInfo> availableSources,
) {
  if (availableSources.isEmpty) return null;

  final compatibleSources = _filterCompatibleAudioOnlySources(availableSources);
  final pool = compatibleSources.isNotEmpty
      ? compatibleSources
      : List<AudioOnlyStreamInfo>.from(availableSources);

  double kbps(AudioOnlyStreamInfo s) => s.bitrate.kiloBitsPerSecond;
  bool isOpus(AudioOnlyStreamInfo s) =>
      s.codec.toString().toLowerCase().contains('opus') ||
      s.audioCodec.toLowerCase().contains('opus');

  // Effective quality: Opus at the same bitrate sounds cleaner than
  // AAC, so credit it ~15% when comparing near-equal streams.
  double score(AudioOnlyStreamInfo s) => kbps(s) * (isOpus(s) ? 1.15 : 1.0);

  final qualitySetting = audioQualitySetting.value;
  if (qualitySetting == 'high') {
    return pool.reduce((a, b) => score(b) > score(a) ? b : a);
  }

  final target = qualitySetting == 'low' ? 64.0 : 128.0;
  // Closest effective bitrate to the target; on a near tie prefer
  // the higher real bitrate so medium never drops to ~70 kbps when
  // a ~128 kbps stream exists.
  return pool.reduce((a, b) {
    final da = (score(a) - target).abs();
    final db = (score(b) - target).abs();
    if ((da - db).abs() < 8) return kbps(b) > kbps(a) ? b : a;
    return db < da ? b : a;
  });
}

List<AudioOnlyStreamInfo> _filterCompatibleAudioOnlySources(
  List<AudioOnlyStreamInfo> sources,
) {
  return sources
      .where((stream) => _audioOnlyCompatibilityScore(stream) >= 2)
      .toList();
}

int _audioOnlyCompatibilityScore(AudioOnlyStreamInfo stream) {
  final codec = stream.codec.toString().toLowerCase();
  final container = stream.container.name.toLowerCase();

  if (_isDolbyCodec(codec)) {
    return 0;
  }

  // Surround (5.1) AAC itags: higher bitrate on paper, but a
  // downmix on stereo playback sounds worse than stereo Opus.
  if (const {256, 258, 325, 328}.contains(stream.tag)) {
    return 0;
  }

  if ((codec.contains('mp4a') || codec.contains('aac')) &&
      (container == 'mp4' || container == 'm4a')) {
    return 3;
  }

  if (codec.contains('opus') || codec.contains('vorbis')) {
    return 2;
  }

  return 1;
}

bool _isDolbyCodec(String codec) {
  return codec.contains('ec-3') ||
      codec.contains('ac-3') ||
      codec.contains('eac3') ||
      codec.contains('dolby');
}
