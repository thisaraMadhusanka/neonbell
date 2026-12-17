import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:musify/services/neonbell/neonbell_track.dart';
import 'package:musify/services/neonbell/phonk_filter.dart';

/// Audius API — free plan (10 req/s, 500k/month with a free API key;
/// read search also works keyless with an app_name). Full streaming for
/// streamable tracks; download ONLY where the artist marked the track
/// downloadable. Good underground-phonk source.
class AudiusService {
  AudiusService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _base = 'https://api.audius.co/v1';
  static const _appName = 'NEONBELL';

  Future<List<NeonBellTrack>> searchPhonk(
    String query, {
    int limit = 50,
    int offset = 0,
  }) async {
    final uri = Uri.parse('$_base/tracks/search').replace(
      queryParameters: {
        'query': PhonkCategories.expandQuery(query),
        'limit': '$limit',
        'offset': '$offset',
        'app_name': _appName,
      },
    );
    final res = await _client.get(uri);
    if (res.statusCode != 200) {
      throw AudiusException('Audius HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(res.body);
    final items = decoded is Map<String, dynamic>
        ? (decoded['data'] as List<dynamic>? ?? const [])
        : const [];
    return items.whereType<Map<String, dynamic>>().map(_trackFromJson).toList();
  }

  NeonBellTrack _trackFromJson(Map<String, dynamic> j) {
    final user = j['user'] as Map<String, dynamic>? ?? const {};
    final artwork = j['artwork'] as Map<String, dynamic>? ?? const {};
    final seconds = (j['duration'] as num?)?.toInt();
    final id = '${j['id']}';
    final streamable = j['is_streamable'] as bool? ?? true;
    return NeonBellTrack(
      id: id,
      source: TrackSource.audius,
      title: (j['title'] as String? ?? 'Unknown').trim(),
      artist: (user['name'] as String? ?? 'Unknown artist').trim(),
      artworkUrl:
          artwork['480x480'] as String? ?? artwork['150x150'] as String?,
      duration: seconds == null ? null : Duration(seconds: seconds),
      streamUrl: streamable
          ? '$_base/tracks/$id/stream?app_name=$_appName'
          : null,
      isDownloadable: j['is_downloadable'] as bool? ?? false,
      externalUrl: j['permalink'] as String?,
    );
  }
}

class AudiusException implements Exception {
  const AudiusException(this.message);
  final String message;
  @override
  String toString() => message;
}
