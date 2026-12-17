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

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/neonbell/deezer_service.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/services/neonbell/neonbell_track.dart';
import 'package:musify/services/neonbell/phonk_filter.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/utilities/async_loader.dart';
import 'package:musify/utilities/flutter_toast.dart';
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
  final _feedCache = <String, Future<List<NeonBellTrack>>>{};
  PhonkCategory _category = PhonkCategories.all.first;
  String? _resolvingId;

  // All-songs (Phonk Only OFF) data, loaded lazily on first use and
  // cached so toggling back and forth does not refetch.
  Future<List>? _suggestedPlaylistsFuture;
  Future<List>? _recommendedSongsFuture;

  @override
  void initState() {
    super.initState();
    externalRecommendations.addListener(_refreshRecommendedSongs);
  }

  @override
  void dispose() {
    externalRecommendations.removeListener(_refreshRecommendedSongs);
    super.dispose();
  }

  void _refreshRecommendedSongs() {
    if (!mounted || _recommendedSongsFuture == null) return;
    setState(() {
      _recommendedSongsFuture = getRecommendedSongs();
    });
  }

  Future<List<NeonBellTrack>> _feedFor(PhonkCategory category) {
    return _feedCache.putIfAbsent(
      category.label,
      () => _deezer.categoryFeed(category),
    );
  }

  void _retry() {
    setState(() {
      _feedCache.remove(_category.label);
    });
  }

  @override
  Widget build(BuildContext context) {
    final playlistHeight = MediaQuery.sizeOf(context).height * 0.25 / 1.1;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NeonBellBackground(
        child: SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            padding: commonSingleChildScrollViewPadding,
            // Centered max-width column on desktop/wide screens;
            // phones are narrower than this, so mobile is unchanged.
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: ValueListenableBuilder<bool>(
                  valueListenable: phonkOnly,
                  builder: (_, isPhonkOnly, __) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _NeonBellHeader(phonkOnly: isPhonkOnly),
                        if (isPhonkOnly) ...[
                          _buildCategoryChips(),
                          _buildPhonkFeed(),
                        ] else ...[
                          _buildSuggestedPlaylists(playlistHeight),
                          _buildRecommendedSongs(),
                        ],
                        _buildFavorites(playlistHeight),
                        const MiniPlayerBottomSpace(),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryChips() {
    return DynamicAccentBuilder(
      builder: (context, accent) => SizedBox(
        height: 44,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
                color: selected ? accent : Colors.white.withValues(alpha: 0.18),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
              onSelected: (_) => setState(() => _category = category),
            );
          },
        ),
      ),
    );
  }

  Widget _buildPhonkFeed() {
    return FutureBuilder<List<NeonBellTrack>>(
      future: _feedFor(_category),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 56),
            child: Center(
              child: CircularProgressIndicator(color: NeonBellColors.primary),
            ),
          );
        }
        if (snapshot.hasError || (snapshot.data?.isEmpty ?? true)) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
            child: Column(
              children: [
                const Icon(
                  FluentIcons.music_note_2_24_regular,
                  color: NeonBellColors.neutral,
                  size: 36,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Phonk feed eka load karanna bari una.\n'
                  'Internet check karala aye try karanna.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: NeonBellColors.neutral),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _retry,
                  style: FilledButton.styleFrom(
                    backgroundColor: NeonBellColors.primary,
                    foregroundColor: Colors.black,
                  ),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }
        final tracks = snapshot.data!;
        return StreamBuilder<MediaItem?>(
          stream: audioHandler.mediaItem,
          builder: (context, mediaSnapshot) {
            final currentTitle = mediaSnapshot.data?.title.toLowerCase();
            return ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final track = tracks[index];
                final isCurrent =
                    currentTitle != null &&
                    currentTitle.contains(track.title.toLowerCase());
                return _TrackRow(
                  track: track,
                  isCurrent: isCurrent,
                  isResolving: _resolvingId == track.sourceKey,
                  onTap: () => _playTrack(track),
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _playTrack(NeonBellTrack track) async {
    if (_resolvingId != null) return;
    setState(() => _resolvingId = track.sourceKey);
    try {
      // Full-song path: resolve through the existing Musify search/player.
      final results = await fetchSongsList('${track.artist} ${track.title}');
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
        await audioHandler.playPlaylistSong(
          playlist: {
            'title': 'NEONBELL ${_category.label}',
            'list': [best],
          },
          songIndex: 0,
        );
        return;
      }
      // Fallback: real Deezer 30s preview through the same handler.
      final preview = track.previewUrl;
      if (preview != null && preview.isNotEmpty) {
        final played = await audioHandler.playRadioStream(
          id: 'deezer:${track.id}',
          name: track.title,
          streamUrl: preview,
          image: track.artworkUrl ?? '',
          genre: '${track.artist} · 30s preview',
        );
        if (played && mounted) {
          showToast(context, 'Preview ekak play wenne (30s)');
        }
        return;
      }
      if (mounted) showToast(context, 'Me song eka play karanna bari una');
    } catch (_) {
      if (mounted) showToast(context, 'Me song eka play karanna bari una');
    } finally {
      if (mounted) setState(() => _resolvingId = null);
    }
  }

  // All-songs mode (Phonk Only OFF): original Musify suggested
  // playlists + recommended songs, under the NEONBELL header.
  Widget _buildSuggestedPlaylists(double playlistHeight) {
    _suggestedPlaylistsFuture ??= getPlaylists(
      playlistsNum: recommendedCubesNumber,
    );
    return AsyncLoader<List<dynamic>>(
      future: _suggestedPlaylistsFuture!,
      builder: (context, playlists) {
        if (playlists.isEmpty) return const SizedBox.shrink();
        return Column(
          children: [
            SectionHeader(
              title: context.l10n!.suggestedPlaylists,
              icon: FluentIcons.list_24_filled,
            ),
            _buildPlaylistCubes(playlists, playlistHeight),
          ],
        );
      },
    );
  }

  Widget _buildRecommendedSongs() {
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
          ? ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: itemsNumber,
              itemBuilder: (context, index) {
                final playlist = playlists[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: GestureDetector(
                    onTap: () =>
                        context.push('/home/playlist/${playlist['ytid']}'),
                    child: PlaylistCube(playlist, size: playlistHeight),
                  ),
                );
              },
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
                    isFromLikedSongs: true,
                    onPlay: () => audioHandler.playPlaylistSong(
                      playlist: {'title': 'Favorites', 'list': songs},
                      songIndex: index,
                    ),
                  ),
                if (playlists.isNotEmpty)
                  _buildPlaylistCubes(playlists, playlistHeight),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 18, 10, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DynamicAccentBuilder(
            builder: (context, accent) => ShaderMask(
              shaderCallback: (bounds) => LinearGradient(
                colors: [accent, NeonBellColors.secondary, Colors.white],
              ).createShader(bounds),
              child: Text(
                'NEONBELL',
                style: TextStyle(
                  fontFamily: 'paytoneOne',
                  fontSize: 40,
                  letterSpacing: 1.5,
                  color: Colors.white,
                  shadows: [Shadow(color: accent, blurRadius: 22)],
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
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
        ],
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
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
    if (duration == null) return '--:--';
    final minutes = duration.inMinutes;
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Color>(
      valueListenable: DynamicAccent.instance.accent,
      builder: (context, accent, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Material(
          color: Colors.white.withValues(alpha: isCurrent ? 0.14 : 0.07),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NeonBellShape.radiusMd),
            side: BorderSide(
              color: isCurrent
                  ? accent.withValues(alpha: 0.65)
                  : Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(NeonBellShape.radiusMd),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(NeonBellShape.radiusSm),
                    child: track.artworkUrl == null
                        ? Container(
                            width: 54,
                            height: 54,
                            color: NeonBellColors.sheet,
                            child: Icon(
                              FluentIcons.music_note_2_24_filled,
                              color: accent,
                            ),
                          )
                        : CachedNetworkImage(
                            width: 54,
                            height: 54,
                            fit: BoxFit.cover,
                            imageUrl: track.artworkUrl!,
                            placeholder: (_, _) => Container(
                              width: 54,
                              height: 54,
                              color: NeonBellColors.sheet,
                            ),
                            errorWidget: (_, _, _) => Container(
                              width: 54,
                              height: 54,
                              color: NeonBellColors.sheet,
                              child: Icon(
                                FluentIcons.music_note_2_24_filled,
                                color: accent,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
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
