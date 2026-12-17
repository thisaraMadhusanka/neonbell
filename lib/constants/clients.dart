import 'dart:async';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Clients tried for a stream manifest, in order; the first
/// success wins and is remembered as the session winner, tried
/// first for the next song (see [_orderedClients]).
///
/// Build4 log evidence (2026-12-18): visionOs + android both
/// returned VideoUnavailableException for EVERY song, then the
/// proxy fallback validated 155 dead proxies and playback timed
/// out — universal client/IP blocking, not bad videos. So the
/// sweep now covers every plausible client the local
/// youtube_explode_dart offers, staggered (see
/// [getManifestWithFallback]) so a fast winner means exactly
/// one request: the old v6 parallel race doubled requests,
/// invited the rate limiting visible later in that log, and let
/// the android client — whose googlevideo URLs can 403 without
/// a PO token even when its manifest succeeds — win and poison
/// playback. Deprecated/broken clients (androidVr, androidMusic)
/// sit late in the order: enforcement is inconsistent, and a
/// late client that answers beats no song at all.
const fallbackClients = [
  YoutubeApiClient.visionOs,
  YoutubeApiClient.tv,
  YoutubeApiClient.webEmbedded,
  YoutubeApiClient.safari,
  YoutubeApiClient.mweb,
  // ignore: deprecated_member_use
  YoutubeApiClient.androidVr,
  YoutubeApiClient.android,
  // ignore: deprecated_member_use
  YoutubeApiClient.androidMusic,
  YoutubeApiClient.tvDowngraded,
  YoutubeApiClient.mediaConnect,
];

/// Head start for each client before the next one joins.
const _raceStagger = Duration(milliseconds: 1500);

/// Total cap for one staggered sweep. Clients that fail fast
/// (the build4 VideoUnavailable pattern) finish the sweep in
/// seconds; clients that hang would otherwise stack ten
/// per-client timeouts before the caller can fall back.
const _sweepDeadline = Duration(seconds: 30);

/// Last client that successfully served a manifest this
/// session. When YouTube is blocking some clients but not
/// others, the winner is almost always the right first try for
/// the next song too — one request instead of a full sweep.
YoutubeApiClient? _sessionWinnerClient;

List<YoutubeApiClient> _orderedClients() {
  final winner = _sessionWinnerClient;
  if (winner == null || winner == fallbackClients.first) {
    return fallbackClients;
  }
  return [winner, ...fallbackClients.where((client) => client != winner)];
}

/// Clients worth trying through a candidate proxy: the session
/// winner (or visionOs) plus one alternative. A full sweep per
/// proxy is what turned the build4 proxy fallback into 155
/// validations; two clients prove a proxy works.
List<YoutubeApiClient> manifestClientsForValidation() =>
    _orderedClients().take(2).toList();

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

/// Fetches a stream manifest from [fallbackClients], returning the
/// first success. With [race] (default) the first client starts
/// immediately and each next client joins [_raceStagger] later —
/// or immediately if every started client has already failed —
/// and never starts at all once one has succeeded. The losing
/// request is ignored (its result/error is swallowed and it
/// never overwrites the recorded client); only when every client
/// fails does this throw, so callers can retry/fall back.
///
/// [timeout] is per client. Set [race] to false for proxy
/// validation, where doubling requests through one candidate
/// proxy would distort the check. [clients] overrides the sweep
/// list (proxy validation passes only the first two ordered
/// clients, so one dead proxy cannot burn a full sweep).
Future<StreamManifest> getManifestWithFallback(
  YoutubeExplode yt,
  String songId, {
  required Duration timeout,
  bool race = true,
  List<YoutubeApiClient>? clients,
}) async {
  final sweep = clients ?? _orderedClients();
  if (!race) {
    Object? lastError;
    StackTrace? lastStack;
    for (final client in sweep) {
      try {
        final manifest = await _manifestForClient(yt, songId, client, timeout);
        _sessionWinnerClient = client;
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
  var started = 0;
  var finished = 0;
  Object? lastError;
  StackTrace? lastStack;
  Timer? staggerTimer;
  final deadlineTimer = Timer(_sweepDeadline, () {
    if (!completer.isCompleted) {
      staggerTimer?.cancel();
      completer.completeError(
        lastError ??
            TimeoutException('manifest sweep exceeded $_sweepDeadline'),
        lastStack,
      );
    }
  });

  void startNext() {
    if (completer.isCompleted || started >= sweep.length) return;
    final client = sweep[started++];
    // Next client joins after the stagger unless this one
    // settles first (success: never starts; failure: starts at
    // once, handled in the catch below).
    staggerTimer?.cancel();
    if (started < sweep.length) {
      staggerTimer = Timer(_raceStagger, startNext);
    }
    unawaited(() async {
      try {
        final manifest = await _manifestForClient(yt, songId, client, timeout);
        finished++;
        // First success wins; a late loser must not replace the
        // recorded client (playback headers must match the winner).
        if (!completer.isCompleted) {
          staggerTimer?.cancel();
          _sessionWinnerClient = client;
          _rememberSongClient(songId, client);
          completer.complete(manifest);
        }
      } catch (e, s) {
        finished++;
        lastError = e;
        lastStack = s;
        if (completer.isCompleted) return;
        if (started < sweep.length) {
          // A started client failed and nobody is left running
          // ahead of the next one: bring it in now instead of
          // waiting out the stagger.
          if (finished >= started) {
            staggerTimer?.cancel();
            startNext();
          }
        } else if (finished >= sweep.length) {
          completer.completeError(
            lastError ?? StateError('manifest race failed'),
            lastStack,
          );
        }
      }
    }());
  }

  startNext();
  return completer.future.whenComplete(deadlineTimer.cancel);
}

/// Name of the client that minted [songId]'s stream URL, for
/// persisting alongside a cached URL. [_songClients] is
/// in-memory only, so after an app restart a cached URL minted
/// by the android client would otherwise be played with
/// visionOs headers — a User-Agent mismatch googlevideo can
/// 403. Null when no client is recorded for the song.
String? songClientName(String songId) {
  final client = _songClients[songId];
  if (client == null) return null;
  final name = client.payload['context']?['client']?['clientName'];
  return name is String ? name : null;
}

/// Restores a persisted [songClientName] so playback headers
/// match the client that minted a cached URL. Unknown names are
/// ignored (headers fall back to the first client).
void restoreSongClient(String songId, String? clientName) {
  if (clientName == null || clientName.isEmpty) return;
  for (final client in fallbackClients) {
    if (client.payload['context']?['client']?['clientName'] == clientName) {
      _rememberSongClient(songId, client);
      return;
    }
  }
}

/// Headers googlevideo.com expects for URLs minted by the client that served
/// [songId]; a mismatched User-Agent can cause HTTP 403.
Map<String, String> streamPlaybackHeaders(String? songId) {
  final client =
      _songClients[songId] ?? _sessionWinnerClient ?? fallbackClients.first;
  final userAgent = client.payload['context']?['client']?['userAgent'];
  return {
    if (userAgent is String) 'user-agent': userAgent,
    for (final entry in client.headers.entries) entry.key: '${entry.value}',
  };
}
