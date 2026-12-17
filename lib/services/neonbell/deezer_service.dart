import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:musify/services/neonbell/neonbell_track.dart';
import 'package:musify/services/neonbell/phonk_filter.dart';

/// Deezer public API — no key, no auth for catalog search.
/// ~50 requests / 5s per IP. Search gives artwork, duration, rank and a
/// 30s preview; BPM/ISRC need the /track/{id} detail call.
/// Previews only: never download or store Deezer audio.
class DeezerService {
  DeezerService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _base = 'https://api.deezer.com';

  Future<List<NeonBellTrack>> searchPhonk(
    String query, {
    int limit = 30,
    int index = 0,
    bool expand = true,
  }) async {
    final q = expand ? PhonkCategories.expandQuery(query) : query.trim();
    final uri = Uri.parse('$_base/search').replace(
      queryParameters: {
        'q': q,
        'limit': '$limit',
        'index': '$index',
        'order': 'RANKING',
      },
    );
    final data = await _get(uri);
    final items = data['data'] as List<dynamic>? ?? const [];
    return items.whereType<Map<String, dynamic>>().map(_trackFromJson).toList();
  }

  /// Category feed: both terms searched IN PARALLEL (was sequential),
  /// merged + deduped. 30 per term is plenty for a home feed and
  /// halves payload/decode vs the old 50+50.
  Future<List<NeonBellTrack>> categoryFeed(PhonkCategory category) async {
    final results = await Future.wait(
      category.searchTerms.map((term) => searchPhonk(term, expand: false)),
    );
    final seen = <String>{};
    final out = <NeonBellTrack>[];
    for (final tracks in results) {
      for (final track in tracks) {
        if (seen.add(track.sourceKey)) out.add(track);
      }
    }
    return out;
  }

  /// Detail call for BPM/ISRC (search results don't carry BPM).
  Future<double?> trackBpm(String deezerId) async {
    final data = await _get(Uri.parse('$_base/track/$deezerId'));
    final bpm = (data['bpm'] as num?)?.toDouble();
    return (bpm == null || bpm == 0) ? null : bpm;
  }

  NeonBellTrack _trackFromJson(Map<String, dynamic> j) {
    final artist = j['artist'] as Map<String, dynamic>? ?? const {};
    final album = j['album'] as Map<String, dynamic>? ?? const {};
    final seconds = (j['duration'] as num?)?.toInt();
    return NeonBellTrack(
      id: '${j['id']}',
      source: TrackSource.deezer,
      title: (j['title'] as String? ?? 'Unknown').trim(),
      artist: (artist['name'] as String? ?? 'Unknown artist').trim(),
      // cover_big (500px) is enough for rows + now playing; cover_xl
      // (1000px) into a 54px thumb was pure decode waste.
      artworkUrl:
          album['cover_big'] as String? ??
          album['cover_medium'] as String? ??
          album['cover_xl'] as String?,
      duration: seconds == null ? null : Duration(seconds: seconds),
      previewUrl: j['preview'] as String?,
      externalUrl: j['link'] as String?,
    );
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final res = await _client.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw DeezerException('Deezer HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic>) {
      throw const DeezerException('Deezer: unexpected response');
    }
    if (decoded['error'] != null) {
      throw DeezerException('Deezer error: ${decoded['error']}');
    }
    return decoded;
  }
}

class DeezerException implements Exception {
  const DeezerException(this.message);
  final String message;
  @override
  String toString() => message;
}
