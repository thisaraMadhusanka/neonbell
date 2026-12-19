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

// NEONBELL home: phonk-only live feed (Deezer categories), neon identity.
// Tapping a track resolves the full song through the existing Musify
// YouTube search/player path; if that fails, the Deezer 30s preview
// plays through the same audio handler. No fake playback.

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/constants/clients.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/neonbell/country_service.dart';
import 'package:musify/services/neonbell/deezer_service.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/services/neonbell/neonbell_track.dart';
import 'package:musify/services/neonbell/phonk_filter.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/async_loader.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/glass_container.dart';
import 'package:musify/widgets/horizontal_wheel_scroll.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/neonbell_background.dart';
import 'package:musify/widgets/playlist_cube.dart';
import 'package:musify/widgets/recommended_songs_section.dart';
import 'package:musify/widgets/section_header.dart';
import 'package:musify/widgets/song_bar.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _deezer = DeezerService();

  /// Feed cache with timestamp (10 min TTL), mirrored to Hive so a
  /// cold start renders the last feed instantly; stale entries
  /// refresh in the background.
  final _feedCache = <String, ({List<NeonBellTrack> tracks, DateTime at})>{};
  final _feedInFlight = <String, Future<List<NeonBellTrack>>>{};
  static const _feedTtl = Duration(minutes: 10);

  /// Top-of-feed resolve prefetch: generation cancels the loop on
  /// category change or tap; signature avoids re-prefetching the
  /// same top 3 when a stale feed is replaced by an identical
  /// fresh one. Build4: top-5 prefetch (each a manifest sweep)
  /// competed with the tapped song and fed YouTube rate
  /// limiting; top-3 with longer gaps keeps the instant-tap
  /// benefit at a fraction of the request load.
  int _prefetchGeneration = 0;
  String? _prefetchedSignature;
  static const _prefetchCount = 3;

  PhonkCategory _category = PhonkCategories.all.first;
  List<NeonBellTrack>? _tracks;
  bool _feedLoading = true;
  bool _feedError = false;
  String? _resolvingId;
  String? _currentTitle;

  /// Tap-to-play generation: a newer tap invalidates older resolves.
  int _playGeneration = 0;

  /// Deezer track -> resolved full song (memory; Hive copy below).
  final _resolvedCache = <String, Map>{};

  /// In-flight resolves, so tapping a track that is being prefetched
  /// shares that search instead of starting a second one.
  final _resolveInFlight = <String, Future<Map?>>{};
  StreamSubscription<MediaItem?>? _mediaSubscription;

  // All-songs (Phonk Only OFF) data, loaded lazily on first use and
  // cached so toggling back and forth does not refetch. When a
  // country is known (IP-detected or manual pick), suggested
  // playlists + recommended reflect that country instead of the
  // generic lists — same sections, no extra home section.
  Future<List>? _suggestedPlaylistsFuture;
  Future<List>? _recommendedSongsFuture;
  Future<List<NeonBellTrack>>? _countryTracksFuture;
  String? _allSongsCountryCode;

  @override
  void initState() {
    super.initState();
    externalRecommendations.addListener(_refreshRecommendedSongs);
    phonkOnly.addListener(_onPhonkOnlyChanged);
    CountryService.instance.effectiveCode.addListener(_onCountryChanged);
    // IP country detection (24h cache, manual pick skips it) so
    // Phonk OFF home is country-ready; silent on failure.
    unawaited(CountryService.instance.ensureDetected());
    _mediaSubscription = audioHandler.mediaItem.listen((item) {
      final title = item?.title.toLowerCase();
      if (mounted && title != _currentTitle) {
        setState(() => _currentTitle = title);
      }
    });
    unawaited(_loadCategory(_category));
  }

  @override
  void dispose() {
    _prefetchGeneration++;
    externalRecommendations.removeListener(_refreshRecommendedSongs);
    phonkOnly.removeListener(_onPhonkOnlyChanged);
    CountryService.instance.effectiveCode.removeListener(_onCountryChanged);
    unawaited(_mediaSubscription?.cancel());
    super.dispose();
  }

  void _onPhonkOnlyChanged() {
    if (!phonkOnly.value) _prefetchGeneration++; // cancel prefetch
    if (mounted) setState(() {});
  }

  void _onCountryChanged() {
    // Country changed (detection finished or manual pick): drop
    // the all-songs futures so suggested/recommended reload for
    // the new country. Phonk feed is untouched.
    _suggestedPlaylistsFuture = null;
    _recommendedSongsFuture = null;
    _countryTracksFuture = null;
    _allSongsCountryCode = null;
    if (mounted && !phonkOnly.value) setState(() {});
  }

  void _refreshRecommendedSongs() {
    if (!mounted || _recommendedSongsFuture == null) return;
    setState(() {
      _recommendedSongsFuture = getRecommendedSongs();
    });
  }

  Future<List<NeonBellTrack>> _fetchFeed(PhonkCategory category) {
    return _feedInFlight.putIfAbsent(category.label, () async {
      try {
        final tracks = await _deezer.categoryFeed(category);
        _feedCache[category.label] = (tracks: tracks, at: DateTime.now());
        if (tracks.isNotEmpty) _persistFeed(category.label, tracks);
        return tracks;
      } finally {
        unawaited(_feedInFlight.remove(category.label));
      }
    });
  }

  // --- Persisted feed cache (Hive 'cache' box) ---------------------
  // Keys follow the data_manager convention ('<key>' + '<key>_date')
  // so the existing 30-day cache cleanup also covers feeds.

  String _feedCacheKey(String label) => 'nbFeed_$label';

  void _persistFeed(String label, List<NeonBellTrack> tracks) {
    unawaited(
      addOrUpdateData(
        'cache',
        _feedCacheKey(label),
        tracks.map(_trackToMap).toList(),
      ),
    );
  }

  /// Last persisted feed for [label], however old; null if none.
  ({List<NeonBellTrack> tracks, DateTime at})? _readPersistedFeed(
    String label,
  ) {
    try {
      final box = Hive.box('cache');
      final raw = box.get(_feedCacheKey(label));
      if (raw is! List || raw.isEmpty) return null;
      final tracks = raw
          .whereType<Map>()
          .map(_trackFromMap)
          .whereType<NeonBellTrack>()
          .toList();
      if (tracks.isEmpty) return null;
      final at = box.get('${_feedCacheKey(label)}_date');
      return (
        tracks: tracks,
        at: at is DateTime ? at : DateTime.fromMillisecondsSinceEpoch(0),
      );
    } catch (_) {
      return null; // unreadable cache just means a fresh fetch
    }
  }

  Map<String, dynamic> _trackToMap(NeonBellTrack track) => {
    'id': track.id,
    'source': track.source.name,
    'title': track.title,
    'artist': track.artist,
    'artworkUrl': track.artworkUrl,
    'durationMs': track.duration?.inMilliseconds,
    'previewUrl': track.previewUrl,
    'streamUrl': track.streamUrl,
    'youtubeVideoId': track.youtubeVideoId,
    'bpm': track.bpm,
    'isDownloadable': track.isDownloadable,
    'externalUrl': track.externalUrl,
  };

  NeonBellTrack? _trackFromMap(Map raw) {
    final id = raw['id']?.toString() ?? '';
    final title = raw['title']?.toString() ?? '';
    if (id.isEmpty || title.isEmpty) return null;
    final durationMs = raw['durationMs'];
    final bpm = raw['bpm'];
    return NeonBellTrack(
      id: id,
      source: TrackSource.values.firstWhere(
        (source) => source.name == raw['source'],
        orElse: () => TrackSource.deezer,
      ),
      title: title,
      artist: raw['artist']?.toString() ?? '',
      artworkUrl: raw['artworkUrl']?.toString(),
      duration: durationMs is num
          ? Duration(milliseconds: durationMs.round())
          : null,
      previewUrl: raw['previewUrl']?.toString(),
      streamUrl: raw['streamUrl']?.toString(),
      youtubeVideoId: raw['youtubeVideoId']?.toString(),
      bpm: bpm is num ? bpm.toDouble() : null,
      isDownloadable: raw['isDownloadable'] == true,
      externalUrl: raw['externalUrl']?.toString(),
    );
  }

  Future<void> _loadCategory(
    PhonkCategory category, {
    bool forceRefresh = false,
  }) async {
    _category = category;
    _prefetchGeneration++; // cancel any running top-3 prefetch
    // Memory first, then the persisted feed: either renders instantly,
    // stale or not, while a refresh runs behind it.
    var cached = _feedCache[category.label];
    if (cached == null) {
      cached = _readPersistedFeed(category.label);
      if (cached != null) _feedCache[category.label] = cached;
    }
    final fresh =
        cached != null && DateTime.now().difference(cached.at) < _feedTtl;
    setState(() {
      _tracks = cached?.tracks;
      _feedLoading = cached == null;
      _feedError = false;
    });
    if (cached != null && cached.tracks.isNotEmpty) {
      _prefetchTopTracks(category, cached.tracks);
    }
    if (fresh && !forceRefresh) {
      _prefetchOtherCategories();
      return;
    }
    try {
      final tracks = await _fetchFeed(category);
      if (!mounted || _category.label != category.label) return;
      setState(() {
        _feedLoading = false;
        // An empty refresh must not blank a stale feed on screen.
        if (tracks.isNotEmpty) _tracks = tracks;
        _feedError = _tracks == null || _tracks!.isEmpty;
      });
      if (tracks.isNotEmpty) _prefetchTopTracks(category, tracks);
      _prefetchOtherCategories();
    } catch (_) {
      if (!mounted || _category.label != category.label) return;
      setState(() {
        _feedLoading = false;
        _feedError = _tracks == null || _tracks!.isEmpty;
      });
    }
  }

  /// Warm the resolve + stream-URL caches for the first
  /// [_prefetchCount] rows so tapping one starts almost instantly.
  /// Metadata/manifest only, no audio is downloaded. Runs one track
  /// at a time with a gap (data-conscious), starts after a short
  /// delay so the feed itself and an immediate tap win the bandwidth,
  /// and stops on category change, Phonk Only OFF, or dispose.
  void _prefetchTopTracks(PhonkCategory category, List<NeonBellTrack> tracks) {
    // No prefetch before the first successful play this session,
    // and none during a YouTube rate-limit cooldown: warming
    // caches burns the request budget that got the IP flagged.
    if (offlineMode.value ||
        !youtubeManifestSucceededThisSession ||
        youtubeRateLimitCooldownActive) {
      return;
    }
    final top = tracks.take(_prefetchCount).toList();
    if (top.isEmpty) return;
    final signature =
        '${category.label}|${top.map((track) => track.sourceKey).join(',')}';
    if (signature == _prefetchedSignature) return;
    _prefetchedSignature = signature;
    // Supersede any loop still running for an older top 3.
    final generation = ++_prefetchGeneration;
    bool cancelled() =>
        !mounted ||
        youtubeRateLimitCooldownActive ||
        generation != _prefetchGeneration ||
        _category.label != category.label ||
        !phonkOnly.value ||
        offlineMode.value;

    unawaited(() async {
      await Future<void>.delayed(const Duration(seconds: 3));
      for (final track in top) {
        if (cancelled()) return;
        try {
          final song = await _resolveFullSong(track);
          final ytid = song?['ytid']?.toString() ?? '';
          if (ytid.isNotEmpty && !cancelled()) {
            // Warms the stream-URL cache; manifest only, and
            // low priority so it yields to a user tap instead
            // of queueing ahead of it in the pacing gate.
            await fetchSongStreamUrl(
              ytid,
              song?['isLive'] == true,
              lowPriority: true,
            );
          }
        } catch (_) {
          // Prefetch failure is silent; tapping resolves again.
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }());
  }

  /// Idle-prefetch the other categories (staggered, deduped) so chip
  /// taps are instant after the first feed loads.
  bool _prefetchStarted = false;
  void _prefetchOtherCategories() {
    if (_prefetchStarted) return;
    _prefetchStarted = true;
    var delay = 4;
    for (final category in PhonkCategories.all) {
      if (category.label == _category.label) continue;
      final target = category;
      unawaited(
        Future<void>.delayed(Duration(seconds: delay), () async {
          final existing = _feedCache[target.label];
          if (!mounted ||
              (existing != null &&
                  DateTime.now().difference(existing.at) < _feedTtl)) {
            return;
          }
          try {
            await _fetchFeed(target);
          } catch (_) {
            // Prefetch failure is silent; tapping the chip retries.
          }
        }),
      );
      delay += 3;
    }
  }

  void _retry() {
    _prefetchedSignature = null;
    unawaited(_loadCategory(_category, forceRefresh: true));
  }

  @override
  Widget build(BuildContext context) {
    // Cube shelf height follows the window but capped, so a tall
    // desktop window does not get oversized cubes.
    final playlistHeight = (MediaQuery.sizeOf(context).height * 0.25 / 1.1)
        .clamp(150.0, 210.0);
    final width = MediaQuery.sizeOf(context).width;
    // Same centred 880 content column as Settings/Library (the
    // old formula ignored the rail, so home sat narrower and
    // further from the edges than the other tab pages).
    final sidePadding = NeonBellSpacing.contentSidePadding(width);
    final isPhonkOnly = phonkOnly.value;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NeonBellBackground(
        child: SafeArea(
          bottom: false,
          // Title band fixed above the scroll view (like Settings):
          // NEONBELL title stays sticky, content scrolls below it and
          // never under / over the title.
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: sidePadding),
                child: _NeonBellHeader(phonkOnly: isPhonkOnly),
              ),
              Expanded(
                // Lazy slivers: only visible track rows are built.
                child: CustomScrollView(
                  slivers: [
                    if (isPhonkOnly) ...[
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: sidePadding),
                        sliver: SliverToBoxAdapter(
                          child: _buildCategoryChips(),
                        ),
                      ),
                      ..._buildPhonkFeedSlivers(sidePadding),
                    ] else ...[
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: sidePadding),
                        sliver: SliverToBoxAdapter(
                          child: _buildSuggestedPlaylists(playlistHeight),
                        ),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: sidePadding),
                        sliver: SliverToBoxAdapter(
                          child: _buildRecommendedSongs(),
                        ),
                      ),
                    ],
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: sidePadding),
                      sliver: SliverToBoxAdapter(
                        child: _buildFavorites(playlistHeight),
                      ),
                    ),
                    const SliverMiniPlayerBottomSpace(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryChips() {
    return DynamicAccentBuilder(
      builder: (context, accent) => SizedBox(
        height: 44,
        child: HorizontalWheelScroll(
          builder: (controller) => ListView.separated(
            controller: controller,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: PhonkCategories.all.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final category = PhonkCategories.all[index];
              final selected = category.label == _category.label;
              return ChoiceChip(
                label: Text(category.label),
                selected: selected,
                showCheckmark: false,
                labelStyle: TextStyle(
                  color: selected
                      ? (accent.computeLuminance() > 0.35
                            ? Colors.black
                            : Colors.white)
                      : NeonBellColors.onSurface,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
                selectedColor: accent,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                side: BorderSide(
                  color: selected
                      ? accent
                      : Colors.white.withValues(alpha: 0.18),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
                onSelected: (_) => unawaited(_loadCategory(category)),
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _buildPhonkFeedSlivers(double sidePadding) {
    if (_feedLoading) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 56),
            child: Center(
              child: ValueListenableBuilder<Color>(
                valueListenable: DynamicAccent.instance.accent,
                builder: (context, accent, _) =>
                    CircularProgressIndicator(color: accent),
              ),
            ),
          ),
        ),
      ];
    }
    final tracks = _tracks ?? const <NeonBellTrack>[];
    if (_feedError || tracks.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: 0.16),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: const Icon(
                    FluentIcons.music_note_2_24_regular,
                    color: Colors.white,
                    size: 40,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Phonk feed eka load karanna bari una.\n'
                  'Internet check karala aye try karanna.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: NeonBellColors.neutral),
                ),
                const SizedBox(height: 16),
                DynamicAccentBuilder(
                  builder: (context, accent) => FilledButton(
                    onPressed: _retry,
                    style: FilledButton.styleFrom(
                      backgroundColor: accent.withValues(alpha: 0.42),
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.28),
                      ),
                    ),
                    child: const Text('Retry'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(sidePadding, 8, sidePadding, 0),
        sliver: SliverList.builder(
          itemCount: tracks.length,
          itemBuilder: (context, index) {
            final track = tracks[index];
            final isCurrent =
                _currentTitle != null &&
                _currentTitle!.contains(track.title.toLowerCase());
            return _TrackRow(
              key: ValueKey(track.sourceKey),
              track: track,
              isCurrent: isCurrent,
              isResolving: _resolvingId == track.sourceKey,
              onTap: () => _playTrack(track),
            );
          },
        ),
      ),
    ];
  }

  /// Stable cache key for a Deezer track's resolved song.
  String _resolveKey(NeonBellTrack track) {
    final raw = '${track.artist}|${track.title}'.toLowerCase();
    var hash = 0x811c9dc5;
    for (final unit in raw.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return 'nbResolve_${hash.toRadixString(16)}';
  }

  Future<Map?> _resolveFullSong(NeonBellTrack track) {
    final key = _resolveKey(track);
    final memoryHit = _resolvedCache[key];
    if (memoryHit != null) return Future.value(memoryHit);
    // Share one search between prefetch and a tap on the same track.
    return _resolveInFlight.putIfAbsent(
      key,
      () => _resolveFullSongUncached(track, key).whenComplete(() {
        _resolveInFlight.remove(key);
      }),
    );
  }

  Future<Map?> _resolveFullSongUncached(NeonBellTrack track, String key) async {
    try {
      final stored = await getData(
        'cache',
        key,
        cachingDuration: const Duration(days: 7),
      );
      if (stored is Map && (stored['ytid']?.toString().isNotEmpty ?? false)) {
        final song = Map<String, dynamic>.from(stored);
        _resolvedCache[key] = song;
        return song;
      }
    } catch (_) {
      // Cache read failure just means a fresh resolve.
    }
    final results = await fetchSongsList('${track.artist} ${track.title}')
        .timeout(const Duration(seconds: 6));
    Map? best;
    for (final result in results.whereType<Map>()) {
      final title = result['title']?.toString().toLowerCase() ?? '';
      if (title.contains(track.title.toLowerCase())) {
        best = result;
        break;
      }
      best ??= result;
    }
    if (best != null) {
      _resolvedCache[key] = best;
      unawaited(addOrUpdateData('cache', key, Map<String, dynamic>.from(best)));
    }
    return best;
  }

  String _playFailureMessage() => youtubeRateLimitCooldownActive
      ? 'YouTube rate limit — winadi '
            '${youtubeRateLimitCooldownRemaining.inMinutes + 1}k inna, '
            'nathnam VPN ekak use karanna'
      : 'Song eka play karanna bari una — aye tap karala try karanna';

  Future<void> _playTrack(NeonBellTrack track) async {
    // A newer tap wins: bump the generation and move the spinner to
    // the newly tapped row; stale resolves are dropped. (The
    // generation only ever invalidates older taps — prefetch and
    // category loads use their own counters and cannot cancel a
    // tap; the audio handler's transition counter guards the
    // queue load itself.)
    final generation = ++_playGeneration;
    // Stop the top-3 prefetch loop: its manifest sweeps must not
    // compete with the tapped song for bandwidth or YouTube
    // rate-limit budget. Signature reset lets a later category
    // load warm the cache again.
    _prefetchGeneration++;
    _prefetchedSignature = null;
    setState(() => _resolvingId = track.sourceKey);
    bool stale() => generation != _playGeneration;
    try {
      Map? best;
      try {
        best = await _resolveFullSong(track);
      } catch (_) {
        best = null; // timeout/error -> preview fallback below
      }
      if (stale()) return;
      if (best != null) {
        final played = await audioHandler.playPlaylistSong(
          playlist: {
            'title': 'NEONBELL ${_category.label}',
            'list': [best],
          },
          songIndex: 0,
        );
        if (played || stale()) return;
        // Full-song playback failed. One alternative-upload
        // retry (different video match) before preview: helps
        // when that upload is unavailable/region-blocked or its
        // minting client 403s. Capped at ONE extra attempt —
        // under an IP rate-limit (build4/5 log pattern) repeated
        // sweeps only deepen the block, so then preview plays.
        final triedId = best['ytid']?.toString() ?? '';
        forgetClientForSong(triedId);
        // Rate-limited: no alternative-upload retry either;
        // more requests only extend the block.
        if (!youtubeRateLimitCooldownActive)
          try {
            final results = await fetchSongsList(
              '${track.artist} ${track.title}',
            ).timeout(const Duration(seconds: 6));
            Map? alternative;
            for (final result in results.whereType<Map>()) {
              final id = result['ytid']?.toString() ?? '';
              if (id.isEmpty || id == triedId) continue;
              final title = result['title']?.toString().toLowerCase() ?? '';
              if (title.contains(track.title.toLowerCase())) {
                alternative = result;
                break;
              }
              alternative ??= result;
            }
            if (alternative != null && !stale()) {
              final altPlayed = await audioHandler.playPlaylistSong(
                playlist: {
                  'title': 'NEONBELL ${_category.label}',
                  'list': [alternative],
                },
                songIndex: 0,
              );
              if (altPlayed) {
                // Remember the upload that actually plays.
                final key = _resolveKey(track);
                _resolvedCache[key] = alternative;
                unawaited(
                  addOrUpdateData(
                    'cache',
                    key,
                    Map<String, dynamic>.from(alternative),
                  ),
                );
                return;
              }
              forgetClientForSong(alternative['ytid']?.toString() ?? '');
            }
          } catch (_) {
            // Alternative resolve failed too; preview below.
          }
        if (stale()) return;
      }
      // No preview fallback (user direction): clear error,
      // user taps again to retry.
      if (!stale() && mounted) {
        showToast(context, _playFailureMessage());
      }
    } catch (_) {
      if (!stale() && mounted) {
        showToast(context, _playFailureMessage());
      }
    } finally {
      if (mounted && !stale()) setState(() => _resolvingId = null);
    }
  }

  // All-songs mode (Phonk Only OFF): suggested playlists +
  // recommended songs under the NEONBELL header. With a known
  // country they reflect that country (country playlist search +
  // country chart); otherwise the generic Musify lists. Same
  // sections either way — no separate trending section.
  String? get _countryCode => CountryService.instance.effectiveCode.value;
  String? get _countryName => CountryService.instance.effectiveName;

  Future<List> _loadSuggestedPlaylists() async {
    final code = _countryCode;
    final name = _countryName;
    if (code != null && name != null) {
      // One YouTube playlist search per country per day (Hive
      // cached) — home loads must not burn rate-limit budget.
      final cacheKey = 'nbCountryPlaylists_$code';
      try {
        final cached = await getData(
          'cache',
          cacheKey,
          cachingDuration: const Duration(hours: 24),
        );
        if (cached is List && cached.isNotEmpty) return cached;
      } catch (_) {
        // cache miss just means a fresh search
      }
      try {
        final results = await getPlaylists(query: 'top songs $name')
            .timeout(const Duration(seconds: 15));
        if (results.isNotEmpty) {
          unawaited(
            addOrUpdateData(
              'cache',
              cacheKey,
              results.whereType<Map>().map(Map<String, dynamic>.from).toList(),
            ),
          );
          return results;
        }
      } catch (_) {
        // fall through to generic suggested
      }
    }
    return getPlaylists(playlistsNum: recommendedCubesNumber);
  }

  Widget _buildSuggestedPlaylists(double playlistHeight) {
    if (_allSongsCountryCode != _countryCode) {
      _allSongsCountryCode = _countryCode;
      _suggestedPlaylistsFuture = null;
      _countryTracksFuture = null;
    }
    _suggestedPlaylistsFuture ??= _loadSuggestedPlaylists();
    final name = _countryName;
    return AsyncLoader<List<dynamic>>(
      future: _suggestedPlaylistsFuture!,
      // Single home spinner: recommended section shows it.
      loadingWidget: const SizedBox.shrink(),
      builder: (context, playlists) {
        if (playlists.isEmpty) return const SizedBox.shrink();
        return Column(
          children: [
            SectionHeader(
              title: name == null
                  ? context.l10n!.suggestedPlaylists
                  : '${context.l10n!.suggestedPlaylists} · $name',
              icon: FluentIcons.list_24_filled,
            ),
            _buildPlaylistCubes(playlists, playlistHeight),
          ],
        );
      },
    );
  }

  Widget _buildRecommendedSongs() {
    final code = _countryCode;
    final name = _countryName;
    if (code != null) {
      // Country chart rows resolve on tap (like the phonk feed),
      // so showing them costs no YouTube requests.
      _countryTracksFuture ??= CountryService.instance.countryTopTracks(code);
      return AsyncLoader<List<NeonBellTrack>>(
        future: _countryTracksFuture!,
        builder: (context, tracks) {
          if (tracks.isEmpty) return _buildGenericRecommended();
          final shown = tracks.take(15).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: name == null
                    ? context.l10n!.recommendedForYou
                    : '${context.l10n!.recommendedForYou} · $name',
                icon: FluentIcons.music_note_2_24_filled,
              ),
              for (final track in shown)
                _TrackRow(
                  key: ValueKey('country_${track.sourceKey}'),
                  track: track,
                  isCurrent:
                      _currentTitle != null &&
                      _currentTitle!.contains(track.title.toLowerCase()),
                  isResolving: _resolvingId == track.sourceKey,
                  onTap: () => _playTrack(track),
                ),
            ],
          );
        },
      );
    }
    return _buildGenericRecommended();
  }

  Widget _buildGenericRecommended() {
    _recommendedSongsFuture ??= getRecommendedSongs();
    return AsyncLoader<List<dynamic>>(
      future: _recommendedSongsFuture!,
      builder: (context, data) {
        if (data.isEmpty) return const SizedBox.shrink();
        return RecommendedSongsSection(
          title: context.l10n!.recommendedForYou,
          songs: data,
          listKeyPrefix: 'home_recommended',
        );
      },
    );
  }

  Widget _buildPlaylistCubes(List<dynamic> playlists, double playlistHeight) {
    final itemsNumber = playlists.length.clamp(0, recommendedCubesNumber);
    final isLargeScreen = MediaQuery.of(context).size.width > 480;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: playlistHeight),
      child: isLargeScreen
          ? HorizontalWheelScroll(
              builder: (controller) => ListView.builder(
                controller: controller,
                scrollDirection: Axis.horizontal,
                itemCount: itemsNumber,
                itemBuilder: (context, index) {
                  final playlist = playlists[index];
                  return Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: GestureDetector(
                      onTap: () =>
                          context.push('/home/playlist/${playlist['ytid']}'),
                      child: PlaylistCube(playlist, size: playlistHeight),
                    ),
                  );
                },
              ),
            )
          : CarouselView.weighted(
              flexWeights: const <int>[3, 2, 1],
              itemSnapping: true,
              onTap: (index) =>
                  context.push('/home/playlist/${playlists[index]['ytid']}'),
              children: List.generate(itemsNumber, (index) {
                return PlaylistCube(playlists[index], size: playlistHeight * 2);
              }),
            ),
    );
  }

  // Favorites: hearted songs + liked playlists, both modes,
  // hidden entirely when the user has none.
  Widget _buildFavorites(double playlistHeight) {
    return ValueListenableBuilder<List>(
      valueListenable: userLikedSongsList,
      builder: (_, likedSongs, __) {
        return ValueListenableBuilder<List<Map>>(
          valueListenable: userLikedPlaylists,
          builder: (_, likedPlaylists, __) {
            final songs = likedSongs.whereType<Map>().toList();
            final playlists = likedPlaylists
                .where((playlist) => !isArtistPlaylist(playlist))
                .take(recommendedCubesNumber)
                .toList();
            if (songs.isEmpty && playlists.isEmpty) {
              return const SizedBox.shrink();
            }
            final shownSongs = songs.take(10).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  title: 'Favorites',
                  icon: FluentIcons.heart_24_filled,
                ),
                for (var index = 0; index < shownSongs.length; index++)
                  SongBar(
                    shownSongs[index],
                    true,
                    borderRadius: getItemBorderRadius(index, shownSongs.length),
                    isFromLikedSongs: true,
                    onPlay: () => audioHandler.playPlaylistSong(
                      playlist: {'title': 'Favorites', 'list': songs},
                      songIndex: index,
                    ),
                  ),
                if (playlists.isNotEmpty) ...[
                  if (shownSongs.isNotEmpty) const SizedBox(height: 12),
                  _buildPlaylistCubes(playlists, playlistHeight),
                ],
              ],
            );
          },
        );
      },
    );
  }
}

class _NeonBellHeader extends StatelessWidget {
  const _NeonBellHeader({required this.phonkOnly});

  final bool phonkOnly;

  @override
  Widget build(BuildContext context) {
    // Home starts lower than it used to (24): 40 on desktop, where
    // it lines up with the navigation rail's Home destination
    // (see the rail leading spacer), 32 on phones. The title
    // band on the other tab pages is 96 tall, so this also puts
    // the first home content at a similar depth to theirs.
    final topPadding = MediaQuery.sizeOf(context).width >= 600 ? 40.0 : 32.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(0, topPadding, 0, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // White wordmark, subtle accent glow only (no gradient text).
          DynamicAccentBuilder(
            builder: (context, accent) => Text(
              'NEONBELL',
              style: TextStyle(
                fontFamily: 'paytoneOne',
                fontSize: 40,
                letterSpacing: 1.5,
                color: Colors.white,
                shadows: [
                  Shadow(color: accent.withValues(alpha: 0.65), blurRadius: 22),
                ],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  phonkOnly
                      ? 'PHONK ONLY · COWBELL LOUD'
                      : 'ALL SONGS · COWBELL LOUD',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    letterSpacing: 3,
                    color: NeonBellColors.neutral,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    super.key,
    required this.track,
    required this.isCurrent,
    required this.isResolving,
    required this.onTap,
  });

  final NeonBellTrack track;
  final bool isCurrent;
  final bool isResolving;
  final VoidCallback onTap;

  String get _durationLabel {
    final duration = track.duration;
    if (duration == null || duration == Duration.zero) return '';
    final minutes = duration.inMinutes;
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Color>(
      valueListenable: DynamicAccent.instance.accent,
      builder: (context, accent, _) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Material(
          color: Colors.white.withValues(alpha: isCurrent ? 0.14 : 0.08),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isCurrent
                  ? accent.withValues(alpha: 0.65)
                  : Colors.white.withValues(alpha: 0.18),
            ),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(NeonBellShape.radiusSm),
                    child: track.artworkUrl == null
                        ? Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.18),
                              ),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.white.withValues(alpha: 0.16),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                            child: Icon(
                              FluentIcons.music_note_2_24_filled,
                              color: accent,
                            ),
                          )
                        : CachedNetworkImage(
                            width: 52,
                            height: 52,
                            fit: BoxFit.cover,
                            imageUrl: track.artworkUrl!,
                            // Decode near thumb size, not full cover.
                            memCacheWidth: 160,
                            memCacheHeight: 160,
                            fadeInDuration: const Duration(milliseconds: 250),
                            placeholder: (_, _) => const ArtworkShimmer(
                              size: 52,
                              radius: NeonBellShape.radiusSm,
                            ),
                            errorWidget: (_, _, _) => Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.18),
                                ),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white.withValues(alpha: 0.16),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                              child: Icon(
                                FluentIcons.music_note_2_24_filled,
                                color: accent,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isCurrent
                                ? accent
                                : NeonBellColors.onSurface,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: NeonBellColors.neutral,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_durationLabel.isNotEmpty)
                    Text(
                      _durationLabel,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: NeonBellColors.neutral,
                      ),
                    ),
                  const SizedBox(width: 10),
                  if (isResolving)
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: accent,
                      ),
                    )
                  else
                    Icon(
                      isCurrent
                          ? FluentIcons.speaker_2_24_filled
                          : FluentIcons.play_circle_24_filled,
                      color: isCurrent ? accent : accent,
                      size: 30,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
