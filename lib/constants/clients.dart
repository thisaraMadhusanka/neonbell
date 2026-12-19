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
// Order follows the yt-dlp PO-token guide (checked 2026-12-18):
// android_vr / tv / web_embedded / visionos need no PO token;
// web (safari) and mweb need a GVS PO token we cannot mint, and
// android/ios need DroidGuard/iOSGuard player tokens — without
// them format URLs 403 and the IP can be blocked, so those sit
// last as desperation only. android_vr leads: it is yt-dlp's
// long-standing no-token default (erratic since 2026, hence the
// rotation/demotion machinery below).
final fallbackClients = [
  // ignore: deprecated_member_use
  YoutubeApiClient.androidVr,
  YoutubeApiClient.visionOs,
  YoutubeApiClient.tv,
  YoutubeApiClient.webEmbedded,
  YoutubeApiClient.tvDowngraded,
  YoutubeApiClient.safari,
  YoutubeApiClient.mweb,
  YoutubeApiClient.mediaConnect,
  YoutubeApiClient.android,
  YoutubeApiClient.ios,
  // ignore: deprecated_member_use
  YoutubeApiClient.androidMusic,
];

/// Head start for each client before the next one joins.
const _raceStagger = Duration(milliseconds: 1500);

/// Total cap for one staggered sweep. Clients that fail fast
/// (the build4 VideoUnavailable pattern) finish the sweep in
/// seconds; clients that hang would otherwise stack ten
/// per-client timeouts before the caller can fall back.
const _sweepDeadline = Duration(seconds: 30);

/// Hard cap on clients tried for one song. With a 20s per-client
/// timeout and a 1.5s stagger, an uncapped sweep starts ALL ten
/// clients in parallel while the first is still hanging — ten
/// player POSTs per song, repeated by the fresh-URL retry, the
/// error-skip to the next song and the alternative-upload retry.
/// That hammering is what turned a 403 into a flagged IP in the
/// log. Three clients (winner + two rotations) is plenty: if the
/// first three all fail, the IP/client set is blocked, not the
/// song, and more requests only deepen it.
const _maxClientsPerManifest = 3;

/// Distinct clients that must answer 403 for one song before the
/// cooldown starts: the first failure rotates to ONE different
/// client (a single client can be PO-token-blocked while others
/// work); a second 403 from a different client means the IP is
/// being refused, so stop like a rate limit instead of sweeping.
const _forbiddenClientsBeforeCooldown = 2;

/// Consecutive songs whose every tried client answered with an
/// empty/unplayable manifest before that is treated like a 403
/// block and the cooldown starts. One such song can genuinely
/// be removed/region-locked (the alternative-upload retry gets
/// its chance); two in a row — the 2026-12-18 22:45 log, where
/// every song came back "does not contain any playable
/// streams" — means YouTube is stripping streams for this
/// IP/client set, and retrying song after song only hammers it.
const _emptyManifestSongsBeforeCooldown = 2;
int _consecutiveEmptyManifestSongs = 0;

/// True once a song's clients all answered empty: the next
/// failure is probably a client/IP block, so callers should
/// keep alternative-upload attempts to a minimum.
bool get youtubeEmptyManifestSuspected => _consecutiveEmptyManifestSongs > 0;

/// True when [error] means the client answered but with no
/// playable streams (empty manifest / "video unavailable" /
/// "unplayable"). One client answering this can be a
/// client-specific strip (visionOs is known to return empty
/// for some videos other clients serve), so the client is
/// demoted and rotation continues; purchase/live answers are
/// genuine per-video states, not client blocks.
bool isYoutubeEmptyManifestError(Object error) =>
    error is VideoUnplayableException &&
    error is! VideoRequiresPurchaseException &&
    !error.message.contains('ongoing live stream');

class _SweepStats {
  int errors = 0;
  int emptyErrors = 0;
  bool get allEmpty => errors > 0 && errors == emptyErrors;
  void record(Object error) {
    errors++;
    if (isYoutubeEmptyManifestError(error)) emptyErrors++;
  }
}

/// Last client that successfully served a manifest this
/// session. When YouTube is blocking some clients but not
/// others, the winner is almost always the right first try for
/// the next song too — one request instead of a full sweep.
YoutubeApiClient? _sessionWinnerClient;

/// Rate-limit cooldown: once YouTube answers
/// RequestLimitExceededException (log 2026-12-18 07:31, IP
/// flagged), every further manifest/prefetch/similar request
/// only deepens the block. For [_rateLimitCooldown] no manifest
/// request is made at all; cached stream URLs still play.
const _rateLimitCooldown = Duration(minutes: 10);

/// Cooldown after repeated player/manifest 403s. Shorter than
/// the rate-limit one (a 403 can be a transient client block),
/// but long enough to break the retry/skip/alternative storm:
/// while it runs, no manifest, search or similar request is
/// made; cached stream URLs still play.
const _forbiddenCooldown = Duration(minutes: 3);
DateTime? _rateLimitCooldownUntil;

/// Clients that answered 403 this session, demoted to the end
/// of the order (and never session winner again until one
/// succeeds). A client YouTube is refusing must not be the
/// first try for every next song.
final Set<YoutubeApiClient> _forbiddenClients = {};

/// True after a manifest succeeded this session. Prefetch stays
/// off until then: warming caches before the first successful
/// play burns rate-limit budget for songs never tapped.
bool _manifestSucceededThisSession = false;
bool get youtubeManifestSucceededThisSession => _manifestSucceededThisSession;

bool get youtubeRateLimitCooldownActive {
  final until = _rateLimitCooldownUntil;
  return until != null && DateTime.now().isBefore(until);
}

Duration get youtubeRateLimitCooldownRemaining {
  final until = _rateLimitCooldownUntil;
  if (until == null) return Duration.zero;
  final remaining = until.difference(DateTime.now());
  return remaining.isNegative ? Duration.zero : remaining;
}

void _startCooldown(Duration duration) {
  final until = DateTime.now().add(duration);
  final current = _rateLimitCooldownUntil;
  // Never shorten a longer cooldown already running.
  if (current == null || until.isAfter(current)) {
    _rateLimitCooldownUntil = until;
  }
}

/// Record a rate-limit hit from any YouTube call (manifest,
/// search, similar) and start the cooldown.
void noteYoutubeRateLimit() => _startCooldown(_rateLimitCooldown);

/// True when [error] is YouTube refusing the request with
/// HTTP 403: a FatalFailureException from the player POST (or
/// any validated request), or the stream-URL HEAD check inside
/// getManifest reporting a 403.
bool isYoutubeForbiddenError(Object error) =>
    (error is FatalFailureException && error.statusCode == 403) ||
    (error is YoutubeExplodeException &&
        error.message.contains('returned 403'));

/// Record a 403 from a non-manifest YouTube call (search,
/// similar, artist) and start the forbidden cooldown, so the
/// next tap does not immediately repeat the refused request.
void noteYoutubeForbidden() => _startCooldown(_forbiddenCooldown);

/// Forget [client] as session winner and demote it behind
/// every client that has not 403'd this session.
void _forgetForbiddenClient(YoutubeApiClient client) {
  _forbiddenClients.add(client);
  if (_sessionWinnerClient == client) _sessionWinnerClient = null;
}

void _noteManifestSuccess(YoutubeApiClient client, String songId) {
  _consecutiveEmptyManifestSongs = 0;
  _forbiddenClients.remove(client);
  _sessionWinnerClient = client;
  _manifestSucceededThisSession = true;
  _rateLimitCooldownUntil = null;
  _rememberSongClient(songId, client);
}

List<YoutubeApiClient> _orderedClients() {
  final winner = _sessionWinnerClient;
  final ordered = winner == null
      ? List<YoutubeApiClient>.of(fallbackClients)
      : [winner, ...fallbackClients.where((client) => client != winner)];
  if (_forbiddenClients.isEmpty) return ordered;
  // Clients that 403'd this session go last (stable order):
  // rotation means the next song starts from a different
  // client, not the one YouTube just refused.
  return [
    ...ordered.where((client) => !_forbiddenClients.contains(client)),
    ...ordered.where(_forbiddenClients.contains),
  ];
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

/// Request pacing (yt-dlp `-t sleep` equivalent): manifest
/// sweeps are SERIALIZED and at least [_manifestMinGap] apart.
/// The flagging pattern in the logs is burst volume — tap +
/// preload x3 + similar + alternative-upload all POSTing player
/// requests in the same seconds, each sweeping clients. A guest
/// session is limited to roughly 300 videos / ~1000 player
/// requests per hour, and bursts trip the bot wall far sooner.
/// One sweep at a time, spaced out, looks like a person tapping
/// songs; parallel sweeps look like a scraper. Low-priority
/// sweeps (preload) additionally wait while any user-initiated
/// sweep is queued, so pacing never delays a tap behind a
/// preload.
const _manifestMinGap = Duration(milliseconds: 1000);
Future<void> _manifestGate = Future.value();
DateTime? _lastManifestStart;
int _queuedUserManifests = 0;

Future<StreamManifest> _pacedManifest(
  Future<StreamManifest> Function() run, {
  required bool lowPriority,
}) {
  if (!lowPriority) _queuedUserManifests++;
  final result = _manifestGate.then((_) async {
    try {
      // Preload yields to a queued user tap.
      while (lowPriority && _queuedUserManifests > 0) {
        await Future.delayed(const Duration(milliseconds: 250));
      }
      final last = _lastManifestStart;
      if (last != null) {
        final wait = _manifestMinGap - DateTime.now().difference(last);
        if (wait > Duration.zero) await Future.delayed(wait);
      }
      _lastManifestStart = DateTime.now();
      return await run();
    } finally {
      if (!lowPriority) _queuedUserManifests--;
    }
  });
  // Keep the gate alive across failures.
  _manifestGate = result.then((_) {}, onError: (_) {});
  return result;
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
  bool lowPriority = false,
}) {
  // Proxy validation (explicit clients) is already capped and
  // user-triggered via settings; pace only the normal path.
  if (clients != null) {
    return _getManifestWithFallback(
      yt,
      songId,
      timeout: timeout,
      race: race,
      clients: clients,
    );
  }
  return _pacedManifest(
    () => _getManifestWithFallback(
      yt,
      songId,
      timeout: timeout,
      race: race,
      clients: clients,
    ),
    lowPriority: lowPriority,
  );
}

Future<StreamManifest> _getManifestWithFallback(
  YoutubeExplode yt,
  String songId, {
  required Duration timeout,
  bool race = true,
  List<YoutubeApiClient>? clients,
}) async {
  final stats = _SweepStats();
  try {
    return await _getManifestSweep(
      yt,
      songId,
      timeout: timeout,
      race: race,
      clients: clients,
      stats: stats,
    );
  } catch (e) {
    // Every client in the first batch answered empty/unplayable:
    // those clients were demoted during the sweep, so a second
    // batch rotates to the NEXT clients in the list (safari,
    // mweb, androidVr...) instead of stopping at the first
    // three. Only for the normal sweep — proxy validation
    // (explicit clients) must not burn extra requests.
    if (clients == null && race && stats.allEmpty) {
      final retryStats = _SweepStats();
      try {
        return await _getManifestSweep(
          yt,
          songId,
          timeout: timeout,
          race: race,
          stats: retryStats,
        );
      } catch (retryError) {
        if (retryStats.allEmpty) _noteEmptyManifestSong();
        rethrow;
      }
    }
    if (clients == null && stats.allEmpty) _noteEmptyManifestSong();
    rethrow;
  }
}

/// A song exhausted its clients with only empty/unplayable
/// answers. The first one may be a genuinely dead upload
/// (alternative-upload retry still allowed); the second in a
/// row is a client/IP block, so start the 403-style cooldown
/// and stop the retry/skip/preload storm.
void _noteEmptyManifestSong() {
  if (++_consecutiveEmptyManifestSongs >= _emptyManifestSongsBeforeCooldown) {
    noteYoutubeForbidden();
  }
}

Future<StreamManifest> _getManifestSweep(
  YoutubeExplode yt,
  String songId, {
  required Duration timeout,
  required bool race,
  List<YoutubeApiClient>? clients,
  required _SweepStats stats,
}) async {
  if (youtubeRateLimitCooldownActive) {
    throw RequestLimitExceededException(
      'YouTube rate-limit cooldown: '
      '${youtubeRateLimitCooldownRemaining.inMinutes + 1} min left',
    );
  }
  final sweep = (clients ?? _orderedClients())
      .take(_maxClientsPerManifest)
      .toList();
  if (!race) {
    Object? lastError;
    StackTrace? lastStack;
    var forbiddenCount = 0;
    for (final client in sweep) {
      try {
        final manifest = await _manifestForClient(yt, songId, client, timeout);
        _noteManifestSuccess(client, songId);
        return manifest;
      } catch (e, s) {
        stats.record(e);
        if (e is RequestLimitExceededException) {
          noteYoutubeRateLimit();
          rethrow;
        }
        if (isYoutubeEmptyManifestError(e)) {
          // Client answered with no streams: demote it so the
          // next song/batch starts from a different client.
          _forgetForbiddenClient(client);
        }
        if (isYoutubeForbiddenError(e)) {
          // Forget this client; one rotation to a different
          // client is allowed, a second 403 starts the
          // cooldown and stops the sweep at once.
          _forgetForbiddenClient(client);
          if (++forbiddenCount >= _forbiddenClientsBeforeCooldown) {
            noteYoutubeForbidden();
            rethrow;
          }
        }
        lastError = e;
        lastStack = s;
      }
    }
    Error.throwWithStackTrace(lastError!, lastStack!);
  }

  // Single client first: the session winner (or visionOs) gets
  // the song alone; the staggered sweep of the rest only runs
  // on a non-rate-limit failure. A rate-limit answer stops
  // everything and starts the cooldown instead of sweeping
  // ten clients into a flagged IP.
  var forbiddenCount = 0;
  try {
    final manifest = await _manifestForClient(yt, songId, sweep.first, timeout);
    _noteManifestSuccess(sweep.first, songId);
    return manifest;
  } on RequestLimitExceededException {
    noteYoutubeRateLimit();
    rethrow;
  } catch (e) {
    stats.record(e);
    if (isYoutubeEmptyManifestError(e)) {
      // Empty manifest from this client: demote it (never the
      // session winner again until it succeeds) and rotate.
      _forgetForbiddenClient(sweep.first);
    }
    if (sweep.length == 1) {
      if (isYoutubeForbiddenError(e)) {
        _forgetForbiddenClient(sweep.first);
        noteYoutubeForbidden();
      }
      rethrow;
    }
    if (isYoutubeForbiddenError(e)) {
      // Client rotation: forget the refused client and let the
      // sweep try the next DIFFERENT client once. A second 403
      // there starts the cooldown (see the sweep catch).
      _forgetForbiddenClient(sweep.first);
      forbiddenCount = 1;
    }
    // fall through to the sweep of the remaining clients
  }
  final rest = sweep.sublist(1);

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
    if (completer.isCompleted || started >= rest.length) return;
    final client = rest[started++];
    // Next client joins after the stagger unless this one
    // settles first (success: never starts; failure: starts at
    // once, handled in the catch below).
    staggerTimer?.cancel();
    if (started < rest.length) {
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
          _noteManifestSuccess(client, songId);
          completer.complete(manifest);
        }
      } catch (e, s) {
        finished++;
        stats.record(e);
        if (isYoutubeEmptyManifestError(e)) {
          _forgetForbiddenClient(client);
        }
        lastError = e;
        lastStack = s;
        if (completer.isCompleted) return;
        if (e is RequestLimitExceededException) {
          // IP flagged: stop the sweep now, cooldown applies.
          noteYoutubeRateLimit();
          staggerTimer?.cancel();
          completer.completeError(e, s);
          return;
        }
        if (isYoutubeForbiddenError(e)) {
          _forgetForbiddenClient(client);
          if (++forbiddenCount >= _forbiddenClientsBeforeCooldown) {
            // Two different clients refused with 403: the IP
            // is being blocked. Start the cooldown and stop —
            // do not start another client, and callers checking
            // youtubeRateLimitCooldownActive will not retry,
            // skip-storm or try an alternative upload either.
            noteYoutubeForbidden();
            staggerTimer?.cancel();
            completer.completeError(e, s);
            return;
          }
        }
        if (started < rest.length) {
          // A started client failed and nobody is left running
          // ahead of the next one: bring it in now instead of
          // waiting out the stagger.
          if (finished >= started) {
            staggerTimer?.cancel();
            startNext();
          }
        } else if (finished >= rest.length) {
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

/// Forget the client recorded for [songId] and, if it was the
/// session winner, the winner too. A client whose manifest
/// succeeds but whose stream URL then fails playback (403 /
/// PO-token) would otherwise stay winner and poison every
/// next song; the next sweep re-probes from the top.
void forgetClientForSong(String songId) {
  final client = _songClients.remove(songId);
  if (client != null) _forgetForbiddenClient(client);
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
