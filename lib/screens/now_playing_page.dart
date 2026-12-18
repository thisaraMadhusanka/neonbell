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

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/widgets/flip_card.dart';
import 'package:musify/widgets/glass_container.dart';
import 'package:musify/widgets/neonbell_background.dart';
import 'package:musify/widgets/now_playing/bottom_actions_row.dart';
import 'package:musify/widgets/now_playing/now_playing_artwork.dart';
import 'package:musify/widgets/now_playing/now_playing_controls.dart';
import 'package:musify/widgets/queue_list_view.dart';
import 'package:musify/widgets/spinner.dart';

class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key});

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  final _lyricsController = FlipCardController();

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLargeScreen = size.width > 800 && size.height > 600;
    final screenWidth = size.width;
    final baseIconSize = screenWidth < 360
        ? 36.0
        : screenWidth < 400
        ? 40.0
        : 44.0;
    final miniIconSize = screenWidth < 360 ? 18.0 : 22.0;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NeonBellBackground(
        child: SafeArea(
          child: StreamBuilder<MediaItem?>(
            stream: audioHandler.mediaItem,
            builder: (context, snapshot) {
              if (snapshot.data == null || !snapshot.hasData) {
                return const Spinner();
              }
              final metadata = snapshot.data!;
              return Column(
                children: [
                  // Desktop hosts its own shared top row (down / ⋮ /
                  // Queue / shuffle / Clear on one line).
                  if (!isLargeScreen) _buildAppBar(context, metadata),
                  Expanded(
                    child: isLargeScreen
                        ? _DesktopLayout(
                            metadata: metadata,
                            size: size,
                            adjustedIconSize: baseIconSize,
                            adjustedMiniIconSize: miniIconSize,
                            lyricsController: _lyricsController,
                          )
                        : _MobileLayout(
                            metadata: metadata,
                            size: size,
                            adjustedIconSize: baseIconSize,
                            adjustedMiniIconSize: miniIconSize,
                            isLargeScreen: isLargeScreen,
                            lyricsController: _lyricsController,
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAppBar(
    BuildContext context,
    MediaItem metadata, {
    bool showMore = true,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          GlassIconButton(
            icon: FluentIcons.chevron_down_24_regular,
            size: 46,
            iconSize: 26,
            tooltip: 'Close player',
            onPressed: () => Navigator.pop(context),
          ),
          const Spacer(),
          // Desktop: ⋮ lives at the top-right of the player column
          // (above the Repeat button), not over the queue panel.
          if (showMore)
            PlayerMoreMenu(
              metadata: metadata,
              lyricsController: _lyricsController,
            ),
        ],
      ),
    );
  }
}

class _DesktopLayout extends StatefulWidget {
  const _DesktopLayout({
    required this.metadata,
    required this.size,
    required this.adjustedIconSize,
    required this.adjustedMiniIconSize,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final Size size;
  final double adjustedIconSize;
  final double adjustedMiniIconSize;
  final FlipCardController lyricsController;

  @override
  State<_DesktopLayout> createState() => _DesktopLayoutState();
}

class _DesktopLayoutState extends State<_DesktopLayout> {
  bool _queueVisible = true;
  final _queueKey = GlobalKey<QueueWidgetState>();

  @override
  Widget build(BuildContext context) {
    final metadata = widget.metadata;
    final size = widget.size;
    final adjustedIconSize = widget.adjustedIconSize;
    final adjustedMiniIconSize = widget.adjustedMiniIconSize;
    final lyricsController = widget.lyricsController;
    return Column(
      children: [
        // One shared header line (Spotify-style): down arrow, ⋮,
        // Queue title, shuffle and Clear all centre on this row.
        SizedBox(
          height: 62,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      GlassIconButton(
                        icon: FluentIcons.chevron_down_24_regular,
                        size: 46,
                        iconSize: 26,
                        tooltip: 'Close player',
                        onPressed: () => Navigator.pop(context),
                      ),
                      const Spacer(),
                      PlayerMoreMenu(
                        metadata: metadata,
                        lyricsController: lyricsController,
                      ),
                      const SizedBox(width: 12),
                    ],
                  ),
                ),
                if (_queueVisible)
                  Expanded(
                    child: QueueHeaderBar.live(
                      onShuffle: () async {
                        await audioHandler.shuffleQueue();
                        _queueKey.currentState?.scrollToCurrentSong();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: Colors.white.withValues(alpha: 0.12),
          indent: 16,
          endIndent: 16,
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                // Tap outside the queue (anywhere on the player
                // side) auto-hides the queue panel.
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _queueVisible
                      ? () => setState(() => _queueVisible = false)
                      : null,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // One Spotify-style group: cover, title,
                      // artist, progress + times, controls, bottom
                      // bar — tight spacing, cover sized to fill
                      // the height left by the rest of the group
                      // (no huge empty gaps). Cover top stays at
                      // content top + 16, aligned with the queue
                      // current-row card top.
                      const reserved = 372.0;
                      final coverSize = (constraints.maxHeight - reserved)
                          .clamp(200.0, 460.0)
                          .clamp(0.0, constraints.maxWidth - 48);
                      return Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: SizedBox(
                              height: constraints.maxHeight,
                              child: Column(
                                children: [
                                  const SizedBox(height: 16),
                                  // Cover shrinks (FittedBox) when the
                                  // volume bar opens above the bottom
                                  // pill, instead of overflowing.
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: NowPlayingArtwork(
                                          size: size,
                                          metadata: metadata,
                                          lyricsController: lyricsController,
                                          sizeOverride: coverSize,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  if (!(metadata.extras?['isLive'] ?? false))
                                    NowPlayingControls(
                                      size: size,
                                      audioId: metadata.extras?['ytid'],
                                      adjustedIconSize: adjustedIconSize,
                                      adjustedMiniIconSize:
                                          adjustedMiniIconSize,
                                      metadata: metadata,
                                      grouped: true,
                                    ),
                                  const SizedBox(height: 16),
                                  BottomActionsRow(
                                    metadata: metadata,
                                    iconSize: adjustedMiniIconSize,
                                    isLargeScreen: true,
                                    lyricsController: lyricsController,
                                    onQueueTap: () => setState(
                                      () => _queueVisible = !_queueVisible,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (_queueVisible)
                Expanded(child: QueueWidget(key: _queueKey, showHeader: false)),
            ],
          ),
        ),
      ],
    );
  }
}

class _MobileLayout extends StatelessWidget {
  const _MobileLayout({
    required this.metadata,
    required this.size,
    required this.adjustedIconSize,
    required this.adjustedMiniIconSize,
    required this.isLargeScreen,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final Size size;
  final double adjustedIconSize;
  final double adjustedMiniIconSize;
  final bool isLargeScreen;
  final FlipCardController lyricsController;

  @override
  Widget build(BuildContext context) {
    final isLandscape = size.width > size.height;

    if (isLandscape) {
      return _buildLandscapeLayout(context);
    }
    return _buildPortraitLayout(context);
  }

  Widget _buildPortraitLayout(BuildContext context) {
    final isLive = metadata.extras?['isLive'] ?? false;

    return Padding(
      // 16 to line up with the app-bar row above it.
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          const SizedBox(height: 8),
          Expanded(
            flex: 5,
            child: Center(
              child: NowPlayingArtwork(
                size: size,
                metadata: metadata,
                lyricsController: lyricsController,
              ),
            ),
          ),
          if (!isLive)
            Expanded(
              flex: 4,
              child: NowPlayingControls(
                size: size,
                audioId: metadata.extras?['ytid'],
                adjustedIconSize: adjustedIconSize,
                adjustedMiniIconSize: adjustedMiniIconSize,
                metadata: metadata,
              ),
            ),
          BottomActionsRow(
            metadata: metadata,
            iconSize: adjustedMiniIconSize,
            isLargeScreen: isLargeScreen,
            lyricsController: lyricsController,
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _buildLandscapeLayout(BuildContext context) {
    final isLive = metadata.extras?['isLive'] ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Center(
              child: NowPlayingArtwork(
                size: size,
                metadata: metadata,
                lyricsController: lyricsController,
              ),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!isLive)
                  Expanded(
                    child: NowPlayingControls(
                      size: size,
                      audioId: metadata.extras?['ytid'],
                      adjustedIconSize: adjustedIconSize,
                      adjustedMiniIconSize: adjustedMiniIconSize,
                      metadata: metadata,
                    ),
                  ),
                BottomActionsRow(
                  metadata: metadata,
                  iconSize: adjustedMiniIconSize,
                  isLargeScreen: isLargeScreen,
                  lyricsController: lyricsController,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
