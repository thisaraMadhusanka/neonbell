import 'dart:async';
import 'dart:convert';

import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:musify/services/neonbell/neonbell_track.dart';

/// NEONBELL country trending (Phonk Only OFF home).
///
/// Country is auto-detected from the public IP on first launch
/// (ipwho.is free endpoint, no key, HTTPS; ipapi.co as fallback),
/// cached in Hive for 24h so lookups never spam — a VPN country
/// change is picked up at most once a day, and only in Auto mode.
/// A manual Settings pick always wins over detection. No location
/// permission is involved.
///
/// Trending songs come from Apple's free country chart feed
/// (rss.marketingtools.apple.com, most-played by storefront,
/// updated daily, no auth); Deezer's chart is the fallback when a
/// storefront has no Apple chart. Chart rows resolve to a full
/// song on tap through the existing player path, so loading home
/// costs zero YouTube requests (rate-limit budget stays intact).
class CountryService {
  CountryService._();

  static final CountryService instance = CountryService._();

  static const _box = 'settings';
  static const _manualKey = 'countryManualCode';
  static const _detectedCodeKey = 'countryDetectedCode';
  static const _detectedNameKey = 'countryDetectedName';
  static const _detectedAtKey = 'countryDetectedAt';
  static const _detectTtl = Duration(hours: 24);

  /// F-Droid build sets this false: no automatic IP lookup to
  /// third parties; manual country pick only (avoids Tracking).
  static bool autoDetectEnabled = true;
  static const _chartTtl = Duration(hours: 12);

  /// Manual pick (ISO alpha-2) or null for Auto (IP detection).
  final ValueNotifier<String?> manualCode = ValueNotifier<String?>(
    _readString(_manualKey),
  );

  /// Last IP-detected country code, if any.
  final ValueNotifier<String?> detectedCode = ValueNotifier<String?>(
    _readString(_detectedCodeKey),
  );

  /// Effective country for home trending: manual wins, else detected.
  /// Null until first detection completes (home falls back to the
  /// generic suggested/recommended meanwhile).
  final ValueNotifier<String?> effectiveCode = ValueNotifier<String?>(
    _readString(_manualKey) ?? _readString(_detectedCodeKey),
  );

  bool _detecting = false;
  final _chartCache = <String, ({List<NeonBellTrack> tracks, DateTime at})>{};

  static String? _readString(String key) {
    try {
      final value = Hive.box(_box).get(key);
      return value is String && value.isNotEmpty ? value : null;
    } catch (_) {
      return null;
    }
  }

  String? get effectiveName {
    final code = effectiveCode.value;
    if (code == null) return null;
    if (manualCode.value == null) {
      final detectedName = _readString(_detectedNameKey);
      if (detectedName != null && detectedCode.value == code) {
        return detectedName;
      }
    }
    return countryName(code);
  }

  static String countryName(String code) =>
      neonBellCountries[code.toUpperCase()] ?? code.toUpperCase();

  /// Sets (or clears, with null = Auto) the manual country pick.
  void setManualCountry(String? code) {
    final normalized = code?.toUpperCase();
    manualCode.value = normalized;
    final box = Hive.box(_box);
    if (normalized == null) {
      unawaited(box.delete(_manualKey));
    } else {
      unawaited(box.put(_manualKey, normalized));
    }
    effectiveCode.value = normalized ?? detectedCode.value;
    if (normalized == null) unawaited(ensureDetected());
  }

  /// IP detection, at most once per [_detectTtl] and never when a
  /// manual country is set. Safe to call on every home mount.
  Future<void> ensureDetected() async {
    if (!autoDetectEnabled || manualCode.value != null || _detecting) return;
    final atRaw = Hive.box(_box).get(_detectedAtKey);
    final at = atRaw is int ? DateTime.fromMillisecondsSinceEpoch(atRaw) : null;
    if (detectedCode.value != null &&
        at != null &&
        DateTime.now().difference(at) < _detectTtl) {
      return; // fresh enough; VPN changes wait for the daily refresh
    }
    _detecting = true;
    try {
      final result = await _detectFromIp();
      if (result == null) return;
      detectedCode.value = result.code;
      final box = Hive.box(_box);
      await box.put(_detectedCodeKey, result.code);
      await box.put(_detectedNameKey, result.name);
      await box.put(_detectedAtKey, DateTime.now().millisecondsSinceEpoch);
      if (manualCode.value == null) effectiveCode.value = result.code;
    } catch (_) {
      // Detection failure is silent: generic home keeps working,
      // next launch retries (no timestamp written).
    } finally {
      _detecting = false;
    }
  }

  Future<({String code, String name})?> _detectFromIp() async {
    final client = http.Client();
    try {
      // ipwho.is: free, no key, HTTPS, country_code + country.
      try {
        final res = await client
            .get(
              Uri.parse(
                'https://ipwho.is/?fields=success,country,country_code',
              ),
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data is Map && data['success'] != false) {
            final code = data['country_code']?.toString().toUpperCase();
            if (code != null && code.length == 2) {
              return (
                code: code,
                name: data['country']?.toString() ?? countryName(code),
              );
            }
          }
        }
      } catch (_) {
        // fall through to the backup provider
      }
      // ipapi.co fallback (small free quota; only on ipwho failure).
      final res = await client
          .get(Uri.parse('https://ipapi.co/json/'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map) {
          final code = data['country_code']?.toString().toUpperCase();
          if (code != null && code.length == 2) {
            return (
              code: code,
              name: data['country_name']?.toString() ?? countryName(code),
            );
          }
        }
      }
      return null;
    } finally {
      client.close();
    }
  }

  /// Country top songs for the Recommended section. Apple country
  /// chart first, Deezer chart fallback; cached 12h per country.
  /// Empty list = caller keeps the generic recommended songs.
  Future<List<NeonBellTrack>> countryTopTracks(String code) async {
    final cc = code.toLowerCase();
    final cached = _chartCache[cc];
    if (cached != null && DateTime.now().difference(cached.at) < _chartTtl) {
      return cached.tracks;
    }
    var tracks = await _appleChart(cc);
    if (tracks.isEmpty) tracks = await _deezerChart();
    if (tracks.isNotEmpty) {
      _chartCache[cc] = (tracks: tracks, at: DateTime.now());
    }
    return tracks;
  }

  Future<List<NeonBellTrack>> _appleChart(String cc) async {
    try {
      final res = await http
          .get(
            Uri.parse(
              'https://rss.marketingtools.apple.com/api/v2/$cc/music/'
              'most-played/25/songs.json',
            ),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(res.body);
      final results = (data as Map?)?['feed']?['results'];
      if (results is! List) return const [];
      final items = results.whereType<Map>().toList();
      // Apple chart feed has no durations; one batched iTunes lookup
      // (free, no auth) fills trackTimeMillis for all chart songs.
      final durations = await _appleDurations(
        cc,
        items.map((i) => i['id']?.toString()).whereType<String>().toList(),
      );
      return items.map((item) {
        final artwork = item['artworkUrl100']?.toString();
        return NeonBellTrack(
          id: 'apple_${item['id']}',
          source: TrackSource.deezer,
          title: (item['name']?.toString() ?? 'Unknown').trim(),
          artist: (item['artistName']?.toString() ?? 'Unknown artist').trim(),
          // 100px thumb is small for rows/now playing; Apple CDN
          // serves larger sizes by swapping the dimension segment.
          artworkUrl: artwork?.replaceAll('100x100', '500x500'),
          duration: durations[item['id']?.toString()],
          externalUrl: item['url']?.toString(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, Duration>> _appleDurations(
    String cc,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return const {};
    try {
      final res = await http
          .get(
            Uri.parse(
              'https://itunes.apple.com/lookup?id=${ids.join(',')}'
              '&country=${cc.toLowerCase()}&entity=song',
            ),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return const {};
      final data = jsonDecode(res.body);
      final results = (data as Map?)?['results'];
      if (results is! List) return const {};
      return {
        for (final item in results.whereType<Map>())
          if (item['trackId'] != null &&
              item['trackTimeMillis'] is num &&
              (item['trackTimeMillis'] as num) > 0)
            '${item['trackId']}': Duration(
              milliseconds: (item['trackTimeMillis'] as num).round(),
            ),
      };
    } catch (_) {
      return const {};
    }
  }

  Future<List<NeonBellTrack>> _deezerChart() async {
    try {
      final res = await http
          .get(Uri.parse('https://api.deezer.com/chart/0/tracks?limit=25'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(res.body);
      final items = (data as Map?)?['data'];
      if (items is! List) return const [];
      return items.whereType<Map>().map((item) {
        final artist = item['artist'] as Map? ?? const {};
        final album = item['album'] as Map? ?? const {};
        final seconds = (item['duration'] as num?)?.toInt();
        return NeonBellTrack(
          id: '${item['id']}',
          source: TrackSource.deezer,
          title: (item['title']?.toString() ?? 'Unknown').trim(),
          artist: (artist['name']?.toString() ?? 'Unknown artist').trim(),
          artworkUrl:
              album['cover_big']?.toString() ??
              album['cover_medium']?.toString(),
          duration: seconds == null ? null : Duration(seconds: seconds),
          externalUrl: item['link']?.toString(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }
}

/// Picker list: Sri Lanka first (home market), then common
/// storefronts. Any detected code outside this list still works
/// for charts; it just is not offered as a manual pick.
const Map<String, String> neonBellCountries = {
  'LK': 'Sri Lanka',
  'IN': 'India',
  'US': 'United States',
  'GB': 'United Kingdom',
  'AU': 'Australia',
  'CA': 'Canada',
  'AE': 'UAE',
  'SG': 'Singapore',
  'MY': 'Malaysia',
  'PK': 'Pakistan',
  'BD': 'Bangladesh',
  'NP': 'Nepal',
  'MV': 'Maldives',
  'DE': 'Germany',
  'FR': 'France',
  'IT': 'Italy',
  'ES': 'Spain',
  'NL': 'Netherlands',
  'BR': 'Brazil',
  'MX': 'Mexico',
  'JP': 'Japan',
  'KR': 'South Korea',
  'ID': 'Indonesia',
  'TH': 'Thailand',
  'PH': 'Philippines',
  'VN': 'Vietnam',
  'TR': 'Türkiye',
  'SA': 'Saudi Arabia',
  'QA': 'Qatar',
  'KW': 'Kuwait',
  'ZA': 'South Africa',
  'NG': 'Nigeria',
  'KE': 'Kenya',
  'NZ': 'New Zealand',
  'IE': 'Ireland',
  'CH': 'Switzerland',
  'SE': 'Sweden',
  'NO': 'Norway',
  'PL': 'Poland',
  'RU': 'Russia',
};
