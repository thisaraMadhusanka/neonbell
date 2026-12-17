import 'dart:async';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Clients raced in parallel for a stream manifest; the first success
/// wins. (NEONBELL v6: previously visionOs then android sequentially,
/// up to 2x the per-client timeout before the proxy fallback even
/// started, which was the biggest tap-to-play delay.)
const fallbackClients = [YoutubeApiClient.visionOs, YoutubeApiClient.android];

// Client that produced the stream URL of each song, so playback can send
// the matching headers.
final Map<String, YoutubeApiClient> _songClients = {};
const _maxSongClients = 100;

void _rememberSongClient(String songId, YoutubeApiClient client) {
  if (_songClients.length >= _maxSongClients &&
      !_songClients.containsKey(songId)) {
    _songClients.remove(_songClients.keys.first);
  }
  _songClients[songId] = client;
}

Future<StreamManifest> _manifestForClient(
  YoutubeExplode yt,
  String songId,
  YoutubeApiClient client,
  Duration timeout,
) async {
  final manifest = await yt.videos.streams
      .getManifest(songId, ytClients: [client])
      .timeout(timeout);
  if (manifest.audioOnly.isEmpty) {
    throw VideoUnavailableException('No audio streams for "$songId"');
  }
  return manifest;
}

/// Fetches a stream manifest, racing [fallbackClients] in parallel and
/// returning the first success. The losing request is ignored (its
/// result/error is swallowed and it never overwrites the recorded
/// client); only when every client fails does this throw, so callers
/// can fall back to the proxy path.
///
/// [timeout] is per client. Set [race] to false for proxy validation,
/// where doubling requests through one candidate proxy would distort
/// the check; clients are then tried sequentially as before.
Future<StreamManifest> getManifestWithFallback(
  YoutubeExplode yt,
  String songId, {
  required Duration timeout,
  bool race = true,
}) async {
  if (!race) {
    Object? lastError;
    StackTrace? lastStack;
    for (final client in fallbackClients) {
      try {
        final manifest = await _manifestForClient(yt, songId, client, timeout);
        _rememberSongClient(songId, client);
        return manifest;
      } catch (e, s) {
        lastError = e;
        lastStack = s;
      }
    }
    Error.throwWithStackTrace(lastError!, lastStack!);
  }

  final completer = Completer<StreamManifest>();
  var remaining = fallbackClients.length;
  Object? lastError;
  StackTrace? lastStack;

  for (final client in fallbackClients) {
    unawaited(() async {
      try {
        final manifest = await _manifestForClient(yt, songId, client, timeout);
        // First success wins; a late loser must not replace the
        // recorded client (playback headers must match the winner).
        if (!completer.isCompleted) {
          _rememberSongClient(songId, client);
          completer.complete(manifest);
        }
      } catch (e, s) {
        lastError = e;
        lastStack = s;
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.completeError(
            lastError ?? StateError('manifest race failed'),
            lastStack,
          );
        }
      }
    }());
  }

  return completer.future;
}

/// Headers googlevideo.com expects for URLs minted by the client that served
/// [songId]; a mismatched User-Agent can cause HTTP 403.
Map<String, String> streamPlaybackHeaders(String? songId) {
  final client = _songClients[songId] ?? fallbackClients.first;
  final userAgent = client.payload['context']?['client']?['userAgent'];
  return {
    if (userAgent is String) 'user-agent': userAgent,
    for (final entry in client.headers.entries) entry.key: '${entry.value}',
  };
}
