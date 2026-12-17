import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:musify/services/neonbell/neonbell_track.dart';
import 'package:musify/services/neonbell/phonk_filter.dart';

/// YouTube Data API v3 (official, free key).
///
/// Quota strategy — this is the whole design:
/// * Categories/home page through curated public playlists with
///   playlistItems.list: 1 unit per page of 50, 10,000 units/day.
///   Thousands of songs, zero local song database.
/// * search.list is capped at 100 calls/day per project, so it is used
///   only on explicit user search submit (never as-you-type), phonk-scoped,
///   and results should be cached locally with a TTL.
/// * Playback is the official embedded player only. No download, no audio
///   separation, no background/offline YouTube playback.
///
/// Key: pass at build time, never commit it:
///   flutter run --dart-define=YOUTUBE_API_KEY=...
class YouTubeDataService {
  YouTubeDataService({http.Client? client, String? apiKey})
    : _client = client ?? http.Client(),
      _apiKey = apiKey ?? const String.fromEnvironment('YOUTUBE_API_KEY');

  final http.Client _client;
  final String _apiKey;
  static const _base = 'https://www.googleapis.com/youtube/v3';

  bool get hasKey => _apiKey.isNotEmpty;

  /// One page (<=50) of a public playlist. Returns tracks + next token.
  Future<({List<NeonBellTrack> tracks, String? nextPageToken})> playlistPage(
    String playlistId, {
    String? pageToken,
  }) async {
    final data = await _get('playlistItems', {
      'part': 'snippet,contentDetails',
      'playlistId': playlistId,
      'maxResults': '50',
      if (pageToken != null) 'pageToken': pageToken,
    });
    final items = data['items'] as List<dynamic>? ?? const [];
    final tracks = <NeonBellTrack>[];
    for (final item in items.whereType<Map<String, dynamic>>()) {
      final snippet = item['snippet'] as Map<String, dynamic>? ?? const {};
      final details =
          item['contentDetails'] as Map<String, dynamic>? ?? const {};
      final videoId =
          details['videoId'] as String? ??
          (snippet['resourceId'] as Map<String, dynamic>?)?['videoId']
              as String?;
      final title = snippet['title'] as String? ?? '';
      if (videoId == null ||
          title == 'Private video' ||
          title == 'Deleted video') {
        continue;
      }
      tracks.add(
        NeonBellTrack(
          id: videoId,
          source: TrackSource.youtube,
          title: title.trim(),
          artist: (snippet['videoOwnerChannelTitle'] as String? ?? '').trim(),
          artworkUrl: _thumbnail(snippet),
          youtubeVideoId: videoId,
          externalUrl: 'https://www.youtube.com/watch?v=$videoId',
        ),
      );
    }
    return (tracks: tracks, nextPageToken: data['nextPageToken'] as String?);
  }

  /// Category feed from its curated playlist, if one is configured.
  Future<List<NeonBellTrack>> categoryFeed(PhonkCategory category) async {
    final playlistId = category.youtubePlaylistId;
    if (playlistId == null || !hasKey) return const [];
    return (await playlistPage(playlistId)).tracks;
  }

  /// Explicit user search only (100/day cap). Phonk-scoped, music category.
  Future<List<NeonBellTrack>> searchPhonk(String query) async {
    final data = await _get('search', {
      'part': 'snippet',
      'q': PhonkCategories.expandQuery(query),
      'type': 'video',
      'videoCategoryId': '10', // Music
      'maxResults': '50',
      'order': 'relevance',
      'safeSearch': 'none',
    });
    final items = data['items'] as List<dynamic>? ?? const [];
    final tracks = <NeonBellTrack>[];
    for (final item in items.whereType<Map<String, dynamic>>()) {
      final id = item['id'] as Map<String, dynamic>? ?? const {};
      final snippet = item['snippet'] as Map<String, dynamic>? ?? const {};
      final videoId = id['videoId'] as String?;
      if (videoId == null) continue;
      tracks.add(
        NeonBellTrack(
          id: videoId,
          source: TrackSource.youtube,
          title: (snippet['title'] as String? ?? '').trim(),
          artist: (snippet['channelTitle'] as String? ?? '').trim(),
          artworkUrl: _thumbnail(snippet),
          youtubeVideoId: videoId,
          externalUrl: 'https://www.youtube.com/watch?v=$videoId',
        ),
      );
    }
    return tracks;
  }

  String? _thumbnail(Map<String, dynamic> snippet) {
    final thumbs = snippet['thumbnails'] as Map<String, dynamic>?;
    if (thumbs == null) return null;
    for (final size in ['high', 'medium', 'default']) {
      final url = (thumbs[size] as Map<String, dynamic>?)?['url'] as String?;
      if (url != null) return url;
    }
    return null;
  }

  Future<Map<String, dynamic>> _get(
    String endpoint,
    Map<String, String> params,
  ) async {
    if (!hasKey) {
      throw const YouTubeDataException(
        'No YouTube API key. Build with --dart-define=YOUTUBE_API_KEY=...',
      );
    }
    final uri = Uri.parse('$_base/$endpoint')
        .replace(queryParameters: {...params, 'key': _apiKey});
    final res = await _client.get(uri);
    if (res.statusCode != 200) {
      throw YouTubeDataException('YouTube HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic>) {
      throw const YouTubeDataException('YouTube: unexpected response');
    }
    return decoded;
  }
}

class YouTubeDataException implements Exception {
  const YouTubeDataException(this.message);
  final String message;
  @override
  String toString() => message;
}
