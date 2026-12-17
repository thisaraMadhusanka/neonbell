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
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:hive_ce/hive_ce.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:musify/services/lyrics/lrc_parser.dart';
import 'package:musify/services/lyrics/lyrics_models.dart';
import 'package:musify/services/lyrics/lyrics_query.dart';

export 'package:musify/services/lyrics/lyrics_models.dart';

class _CacheEntry {
  _CacheEntry(this.value) : storedAt = DateTime.now();
  final Lyrics? value;
  final DateTime storedAt;
}

/// One provider attempt: the lyrics (if any) and whether the provider
/// actually answered. A miss is only negative-cached when at least one
/// provider responded, so one offline play does not hide lyrics all day.
typedef _Attempt = ({Lyrics? lyrics, bool responded});

/// Fetches lyrics from several sources.
///
/// Order: LRCLIB (synced + plain, open API) first, then the plain-text
/// fallbacks lyrics.ovh, paroles.net and lyricsmania.com. Variants and
/// fallbacks are started concurrently and consumed in priority order, so
/// the worst case is one timeout instead of the sum of every attempt
/// (previously up to 3 sequential LRCLIB variants x 8s, then 2 sequential
/// fallback rounds).
///
/// Results are cached in memory and persisted in the Hive 'cache' box
/// (key `lyrics_<artist>|<title>`, plus the `<key>_date` sidecar the
/// data_manager cache cleanup expects), so reopening lyrics for a song
/// heard before is instant and works offline. Callers prefetch on track
/// change (see prefetchSongLyrics in common_services.dart), so by the
/// time the user flips to lyrics they are usually already here.
class LyricsManager {
  LyricsManager({this._client});

  final http.Client? _client;

  // LRCLIB normally answers in well under a second; these caps only bite
  // on a bad network, where failing over beats spinning.
  static const _lrclibTimeout = Duration(seconds: 5);
  static const _scraperTimeout = Duration(seconds: 4);
  static const _userAgent = 'NEONBELL (https://github.com/thisaraMadhusanka/neonbell)';
  static const _maxCacheEntries = 50;
  static const _hitTtl = Duration(days: 30);
  static const _missTtl = Duration(minutes: 5);
  static const _persistedMissTtl = Duration(hours: 12);

  /// One keep-alive client for every lookup: a fresh http.get per request
  /// pays a new TCP+TLS handshake to lrclib.net every time.
  static final http.Client _sharedClient = http.Client();

  // Shared between instances: callers create a new LyricsManager per request.
  static final LinkedHashMap<String, _CacheEntry> _cache =
      LinkedHashMap<String, _CacheEntry>();

  /// In-flight lookups by cache key, so prefetch + opening lyrics (or a
  /// double tap) share one network round instead of racing duplicates.
  static final Map<String, Future<Lyrics?>> _inFlight = {};

  /// Clears the in-memory cache (mainly for tests).
  static void clearCache() {
    _cache.clear();
    _inFlight.clear();
  }

  /// Backwards compatible entry point: plain text with a source credit.
  Future<String?> fetchLyrics(
    String artistName,
    String title, {
    Duration? duration,
    String? album,
  }) async {
    final lyrics = await fetchLyricsResult(
      TrackInfo(
        title: title,
        artist: artistName,
        album: album,
        duration: duration,
      ),
    );
    if (lyrics == null) return null;
    return addCopyright(lyrics.text, lyrics.source);
  }

  /// Fire-and-forget warm-up for [track]; errors are swallowed because a
  /// failed prefetch just means the real request fetches again.
  void prefetch(TrackInfo track) {
    unawaited(fetchLyricsResult(track).then((_) {}, onError: (Object _) {}));
  }

  /// Synchronous memory-cache peek (null = not loaded yet, which is not
  /// the same as "no lyrics"). Lets a caller render instantly when the
  /// prefetch already landed instead of flashing a spinner for a frame.
  Lyrics? cachedLyrics(TrackInfo track) {
    final variants = buildSearchVariants(track);
    if (variants.isEmpty) return null;
    return _readCache(_cacheKey(variants.first))?.value;
  }

  /// Full result, including timestamps when the provider supplies them.
  Future<Lyrics?> fetchLyricsResult(TrackInfo track) {
    if (track.title.trim().isEmpty || track.artist.trim().isEmpty) {
      return Future.value();
    }

    final variants = buildSearchVariants(track);
    if (variants.isEmpty) return Future.value();

    final cacheKey = _cacheKey(variants.first);
    final cached = _readCache(cacheKey);
    if (cached != null) return Future.value(cached.value);

    final persisted = _readPersisted(cacheKey);
    if (persisted != null) {
      _writeCache(cacheKey, persisted.value);
      return Future.value(persisted.value);
    }

    return _inFlight.putIfAbsent(cacheKey, () async {
      try {
        final outcome = await _search(variants);
        _writeCache(cacheKey, outcome.lyrics);
        // Persist hits always; persist misses only when a provider
        // actually answered (a timeout/offline miss must retry soon).
        if (outcome.lyrics != null || outcome.responded) {
          unawaited(_writePersisted(cacheKey, outcome.lyrics));
        }
        return outcome.lyrics;
      } finally {
        unawaited(_inFlight.remove(cacheKey));
      }
    });
  }

  Future<_Attempt> _search(List<TrackInfo> variants) async {
    // Every variant at once, consumed in variant priority order: the
    // first (best-guess) variant still wins, but a slow/missing one no
    // longer blocks the others behind its own timeout.
    final lrclibAttempts = [
      for (final variant in variants.take(3)) _fetchFromLrclib(variant),
    ];
    var responded = false;
    for (final attempt in lrclibAttempts) {
      final result = await attempt;
      responded = responded || result.responded;
      if (result.lyrics != null) return result;
    }

    // Same for the scrapers, across both fallback variants at once.
    final scraperAttempts = <Future<_Attempt>>[
      for (final variant in variants.take(2)) ...[
        _fetchFromLyricsOvh(variant),
        _fetchFromParolesNet(variant),
        _fetchFromLyricsMania(variant),
      ],
    ];
    for (final attempt in scraperAttempts) {
      final result = await attempt;
      responded = responded || result.responded;
      if (result.lyrics != null) return result;
    }
    return (lyrics: null, responded: responded);
  }

  // ---------------------------------------------------------------- LRCLIB

  Future<_Attempt> _fetchFromLrclib(TrackInfo track) async {
    try {
      final uri = Uri.https('lrclib.net', '/api/search', {
        'track_name': track.title,
        'artist_name': track.artist,
      });
      final response = await _get(uri, _lrclibTimeout);
      if (response.statusCode != 200) {
        return (lyrics: null, responded: true);
      }

      final data = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (data is! List) return (lyrics: null, responded: true);

      final best = selectBestLrclibMatch(data, track);
      if (best == null) return (lyrics: null, responded: true);

      final syncedRaw = best['syncedLyrics'];
      final plainRaw = best['plainLyrics'];
      final synced = syncedRaw is String && syncedRaw.trim().isNotEmpty
          ? parseLrc(syncedRaw)
          : null;
      final plain = plainRaw is String && plainRaw.trim().isNotEmpty
          ? plainRaw
          : null;

      final lyrics = Lyrics(
        source: 'lrclib.net',
        plain: plain,
        synced: synced != null && synced.isNotEmpty ? synced : null,
      );
      return (lyrics: lyrics.isEmpty ? null : lyrics, responded: true);
    } catch (e, st) {
      _logError('LRCLIB lookup failed', e, st);
      return (lyrics: null, responded: false);
    }
  }

  // ------------------------------------------------------------ lyrics.ovh

  Future<_Attempt> _fetchFromLyricsOvh(TrackInfo track) async {
    try {
      // pathSegments percent-encodes each segment, so accents and non-Latin
      // scripts are sent as-is instead of being stripped.
      final uri = Uri(
        scheme: 'https',
        host: 'api.lyrics.ovh',
        pathSegments: ['v1', track.artist, track.title],
      );
      final response = await _get(uri, _scraperTimeout);
      if (response.statusCode != 200) {
        return (lyrics: null, responded: true);
      }

      final json = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      ) as Map<String, dynamic>;
      final lyrics = json['lyrics'];
      if (lyrics is String && lyrics.trim().isNotEmpty) {
        return (
          lyrics: Lyrics(source: 'lyrics.ovh', plain: lyrics),
          responded: true,
        );
      }
      return (lyrics: null, responded: true);
    } catch (e, st) {
      _logError('lyrics.ovh lookup failed', e, st);
      return (lyrics: null, responded: false);
    }
  }

  // ------------------------------------------------------------ paroles.net

  Future<_Attempt> _fetchFromParolesNet(TrackInfo track) async {
    final artist = lyricsSlug(track.artist);
    final title = lyricsSlug(track.title);
    if (artist.isEmpty || title.isEmpty) {
      return (lyrics: null, responded: false);
    }

    try {
      final uri = Uri.parse('https://www.paroles.net/$artist/paroles-$title');
      final response = await _get(uri, _scraperTimeout);
      if (response.statusCode != 200) {
        return (lyrics: null, responded: true);
      }

      final document = html_parser.parse(response.body);
      final elements = document.querySelectorAll('.song-text');
      if (elements.isEmpty) return (lyrics: null, responded: true);

      final lines = elements.first.text.split('\n');
      if (lines.length <= 1) return (lyrics: null, responded: true);
      lines.removeAt(0);

      final text = _removeSpaces(lines.join('\n'));
      if (text.trim().isEmpty) return (lyrics: null, responded: true);
      return (
        lyrics: Lyrics(source: 'www.paroles.net', plain: text),
        responded: true,
      );
    } catch (e, st) {
      _logError('paroles.net lookup failed', e, st);
      return (lyrics: null, responded: false);
    }
  }

  // ------------------------------------------------------------ lyricsmania

  Future<_Attempt> _fetchFromLyricsMania(TrackInfo track) async {
    final artist = lyricsManiaSlug(track.artist);
    final title = lyricsManiaSlug(track.title);
    if (artist.isEmpty || title.isEmpty) {
      return (lyrics: null, responded: false);
    }

    try {
      final uri = Uri.parse(
        'https://www.lyricsmania.com/${title}_lyrics_$artist.html',
      );
      final response = await _get(uri, _scraperTimeout);
      if (response.statusCode != 200) {
        return (lyrics: null, responded: true);
      }

      final document = html_parser.parse(response.body);
      final elements = document.querySelectorAll('.lyrics-body');
      if (elements.isEmpty) return (lyrics: null, responded: true);

      final text = elements.first.text;
      if (text.trim().isEmpty) return (lyrics: null, responded: true);
      return (
        lyrics: Lyrics(source: 'www.lyricsmania.com', plain: text),
        responded: true,
      );
    } catch (e, st) {
      _logError('lyricsmania lookup failed', e, st);
      return (lyrics: null, responded: false);
    }
  }

  // --------------------------------------------------------------- helpers

  Future<http.Response> _get(Uri uri, Duration timeout) {
    final client = _client ?? _sharedClient;
    return client
        .get(uri, headers: {'User-Agent': _userAgent})
        .timeout(timeout);
  }

  void _logError(String message, Object error, StackTrace stackTrace) {
    developer.log(
      message,
      name: 'LyricsManager',
      error: error,
      stackTrace: stackTrace,
    );
  }

  /// Artist|title only (no duration): prefetch fires before the player
  /// always knows the exact duration, and a duration-suffixed key would
  /// make the lyrics view miss the prefetched entry and refetch.
  String _cacheKey(TrackInfo t) =>
      '${foldDiacritics(t.artist)}|${foldDiacritics(t.title)}';

  _CacheEntry? _readCache(String key) {
    final entry = _cache.remove(key);
    if (entry == null) return null;
    final ttl = entry.value == null ? _missTtl : _hitTtl;
    if (DateTime.now().difference(entry.storedAt) > ttl) return null;
    _cache[key] = entry; // re-insert: most recently used goes last
    return entry;
  }

  void _writeCache(String key, Lyrics? value) {
    _cache.remove(key);
    _cache[key] = _CacheEntry(value);
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  // ----------------------------------------------------- Hive persistence
  // Stored in the existing 'cache' box under 'lyrics_<artist>|<title>'
  // with a '<key>_date' sidecar, matching the data_manager convention so
  // cleanupOldCacheEntries (30-day sweep) covers these entries too.
  // All access is guarded: unit tests run without Hive initialised.

  Box<dynamic>? get _cacheBox {
    try {
      return Hive.isBoxOpen('cache') ? Hive.box('cache') : null;
    } catch (_) {
      return null;
    }
  }

  _CacheEntry? _readPersisted(String cacheKey) {
    try {
      final raw = _cacheBox?.get('lyrics_$cacheKey');
      if (raw is! Map) return null;
      final storedAtMs = raw['ts'];
      if (storedAtMs is! num) return null;
      final storedAt = DateTime.fromMillisecondsSinceEpoch(storedAtMs.round());
      final age = DateTime.now().difference(storedAt);
      if (raw['miss'] == true) {
        return age < _persistedMissTtl ? _CacheEntry(null) : null;
      }
      if (age >= _hitTtl) return null;
      final syncedRaw = raw['synced'];
      final synced = syncedRaw is List
          ? [
              for (final line in syncedRaw)
                if (line is List && line.length >= 2 && line[0] is num)
                  LyricLine(
                    Duration(milliseconds: (line[0] as num).round()),
                    line[1].toString(),
                  ),
            ]
          : null;
      final lyrics = Lyrics(
        source: raw['source']?.toString() ?? 'cache',
        plain: raw['plain']?.toString(),
        synced: synced != null && synced.isNotEmpty ? synced : null,
      );
      return lyrics.isEmpty ? null : _CacheEntry(lyrics);
    } catch (_) {
      return null; // unreadable cache just means a fresh fetch
    }
  }

  Future<void> _writePersisted(String cacheKey, Lyrics? lyrics) async {
    try {
      final box = _cacheBox;
      if (box == null) return;
      final key = 'lyrics_$cacheKey';
      await box.put(key, {
        'v': 1,
        'ts': DateTime.now().millisecondsSinceEpoch,
        if (lyrics == null) 'miss': true,
        if (lyrics != null) ...{
          'source': lyrics.source,
          'plain': lyrics.plain,
          'synced': [
            for (final line in lyrics.synced ?? const <LyricLine>[])
              [line.start.inMilliseconds, line.text],
          ],
        },
      });
      await box.put('${key}_date', DateTime.now());
    } catch (_) {
      // Persistence is best-effort; the memory cache still serves.
    }
  }

  String _removeSpaces(String input) {
    return input.replaceAll(RegExp(' {2,}'), ' ');
  }

  String addCopyright(String input, String copyright) {
    return '$input\n\n© $copyright';
  }
}

/// Picks the LRCLIB search result that best matches [track], or null when
/// nothing is convincing. Prefers matching duration (so live/remix versions
/// are not chosen) and results that carry synced lyrics.
Map<String, dynamic>? selectBestLrclibMatch(
  List<dynamic> results,
  TrackInfo track,
) {
  final wantTitle = foldDiacritics(cleanTitle(track.title));
  final wantArtist = foldDiacritics(cleanArtist(track.artist));
  final wantSeconds = track.duration?.inSeconds;

  int textScore(String have, String want) {
    if (have.isEmpty || want.isEmpty) return 0;
    if (have == want) return 4;
    if (have.contains(want) || want.contains(have)) return 2;
    return 0;
  }

  Map<String, dynamic>? best;
  var bestScore = -1 << 30;

  for (final raw in results) {
    if (raw is! Map<String, dynamic>) continue;
    if (raw['instrumental'] == true) continue;

    final hasPlain =
        (raw['plainLyrics'] as String?)?.trim().isNotEmpty ?? false;
    final hasSynced =
        (raw['syncedLyrics'] as String?)?.trim().isNotEmpty ?? false;
    if (!hasPlain && !hasSynced) continue;

    final titleScore = textScore(
      foldDiacritics(cleanTitle((raw['trackName'] ?? '').toString())),
      wantTitle,
    );
    final artistScore = textScore(
      foldDiacritics(cleanArtist((raw['artistName'] ?? '').toString())),
      wantArtist,
    );

    var durationScore = 0;
    var durationClose = false;
    final seconds = raw['duration'];
    if (wantSeconds != null && seconds is num) {
      final diff = (seconds - wantSeconds).abs();
      if (diff <= 2) {
        durationScore = 6;
        durationClose = true;
      } else if (diff <= 5) {
        durationScore = 3;
      } else if (diff > 15) {
        durationScore = -5;
      }
    }

    // Title must at least roughly match; artist may differ in spelling if the
    // duration is an almost exact match.
    if (titleScore < 2) continue;
    if (artistScore < 2 && !durationClose) continue;

    final score =
        titleScore + artistScore + durationScore + (hasSynced ? 2 : 0);
    if (score > bestScore) {
      bestScore = score;
      best = raw;
    }
  }
  return best;
}
