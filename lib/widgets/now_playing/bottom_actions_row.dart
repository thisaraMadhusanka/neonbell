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
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/equalizer_page.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/local_files_service.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/playlist_dialogs.dart';
import 'package:musify/widgets/glass_container.dart';
import 'package:musify/widgets/now_playing/volume_control.dart';
import 'package:musify/widgets/queue_list_view.dart';
import 'package:share_plus/share_plus.dart';

class BottomActionsRow extends StatefulWidget {
  const BottomActionsRow({
    super.key,
    required this.metadata,
    required this.iconSize,
    required this.isLargeScreen,
    required this.lyricsController,
    this.onQueueTap,
  });
  final MediaItem metadata;
  final double iconSize;
  final bool isLargeScreen;
  final dynamic lyricsController;

  /// Desktop: toggles the side queue panel. Null on mobile, where
  /// Queue opens a modal sheet (tap outside dismisses it).
  final VoidCallback? onQueueTap;

  @override
  State<BottomActionsRow> createState() => _BottomActionsRowState();
}

class _BottomActionsRowState extends State<BottomActionsRow> {
  bool _volumeExpanded = false;
  double _lastAudibleVolume = 1;
  late final ValueNotifier<bool> _songLikeStatus;
  late final ValueNotifier<bool> _songOfflineStatus;
  String? get audioId => widget.metadata.extras?['ytid']?.toString();
  bool get isRadioStation => widget.metadata.extras?['isLive'] == true;
  bool get isLocalFile => isLocalSongId(audioId);

  @override
  void initState() {
    super.initState();
    if (isRadioStation) {
      _songLikeStatus = ValueNotifier<bool>(isRadioStationLiked(audioId ?? ''));
      userLikedRadioStations.addListener(_syncRadioLikeStatus);
    } else {
      _songLikeStatus = ValueNotifier<bool>(isSongAlreadyLiked(audioId));
      userLikedSongsList.addListener(_syncLikeStatus);
    }
    _songOfflineStatus = ValueNotifier<bool>(isSongAlreadyOffline(audioId));
    userOfflineSongs.addListener(_syncOfflineStatus);
  }

  void _syncLikeStatus() {
    final newStatus = isSongAlreadyLiked(audioId);
    if (_songLikeStatus.value != newStatus) {
      _songLikeStatus.value = newStatus;
    }
  }

  void _syncRadioLikeStatus() {
    final newStatus = isRadioStationLiked(audioId ?? '');
    if (_songLikeStatus.value != newStatus) {
      _songLikeStatus.value = newStatus;
    }
  }

  void _syncOfflineStatus() {
    final newStatus = isSongAlreadyOffline(audioId);
    if (_songOfflineStatus.value != newStatus) {
      _songOfflineStatus.value = newStatus;
    }
  }

  @override
  void didUpdateWidget(BottomActionsRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldAudioId = oldWidget.metadata.extras?['ytid']?.toString();
    final oldIsRadioStation = oldWidget.metadata.extras?['isLive'] == true;
    final likeSourceChanged = oldIsRadioStation != isRadioStation;

    if (likeSourceChanged) {
      if (oldIsRadioStation) {
        userLikedRadioStations.removeListener(_syncRadioLikeStatus);
      } else {
        userLikedSongsList.removeListener(_syncLikeStatus);
      }

      if (isRadioStation) {
        userLikedRadioStations.addListener(_syncRadioLikeStatus);
      } else {
        userLikedSongsList.addListener(_syncLikeStatus);
      }
    }

    if (likeSourceChanged || oldAudioId != audioId) {
      _songLikeStatus.value = isRadioStation
          ? isRadioStationLiked(audioId ?? '')
          : isSongAlreadyLiked(audioId);
    }
    if (oldAudioId != audioId) {
      _songOfflineStatus.value = isSongAlreadyOffline(audioId);
    }
  }

  @override
  void dispose() {
    if (isRadioStation) {
      userLikedRadioStations.removeListener(_syncRadioLikeStatus);
    } else {
      userLikedSongsList.removeListener(_syncLikeStatus);
    }
    userOfflineSongs.removeListener(_syncOfflineStatus);
    _songLikeStatus.dispose();
    _songOfflineStatus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final screenWidth = MediaQuery.sizeOf(context).width;
    final responsiveIconSize = screenWidth < 360
        ? widget.iconSize * 0.85
        : widget.iconSize;

    return StreamBuilder<List<Map>>(
      stream: audioHandler.queueAsMapStream,
      builder: (context, snapshot) {
        final queue = snapshot.data ?? [];

        // Liquid-glass pill: Download / Like / Add / Queue / Volume,
        // all labelled the same way. Tapping Sound opens the
        // volume slider bar above the pill. Sleep/EQ/Share/Lyrics
        // live in the top-right ⋮ menu (PlayerMoreMenu).
        final actions = <Widget>[
          if (!isRadioStation && !isLocalFile)
            _labelled(
              context,
              icon: FluentIcons.arrow_download_24_regular,
              activeIcon: FluentIcons.arrow_download_24_filled,
              label: 'Download',
              size: responsiveIconSize,
              statusNotifier: _songOfflineStatus,
              activeColor: colorScheme.primary,
              onPressed: audioId == null
                  ? null
                  : () => _toggleOffline(
                      context,
                      _songOfflineStatus,
                      audioId,
                      widget.metadata,
                    ),
            ),
          if (!offlineMode.value && !isLocalFile)
            _labelled(
              context,
              icon: FluentIcons.heart_24_regular,
              activeIcon: FluentIcons.heart_24_filled,
              label: 'Like',
              size: responsiveIconSize,
              statusNotifier: _songLikeStatus,
              activeColor: colorScheme.primary,
              onPressed: () async {
                final id = audioId;
                if (id == null) return;
                final originalValue = _songLikeStatus.value;
                _songLikeStatus.value = !originalValue;
                try {
                  if (isRadioStation) {
                    if (originalValue) {
                      await removeRadioStationFromLiked(id);
                    } else {
                      await addRadioStationToLiked(id);
                    }
                  } else {
                    await updateSongLikeStatus(
                      audioId,
                      !originalValue,
                      songData: mediaItemToMap(widget.metadata),
                    );
                  }
                } catch (e) {
                  _songLikeStatus.value = originalValue;
                  logger.log('Error toggling like status', error: e);
                }
              },
            ),
          if (!offlineMode.value && !isRadioStation && !isLocalFile)
            _labelled(
              context,
              icon: FluentIcons.add_24_regular,
              label: 'Add',
              size: responsiveIconSize,
              onPressed: () => showAddToPlaylistDialog(
                context,
                song: mediaItemToMap(widget.metadata),
              ),
            ),
          if (queue.isNotEmpty && !isRadioStation)
            _labelled(
              context,
              icon: FluentIcons.apps_list_24_regular,
              label: 'Queue',
              size: responsiveIconSize,
              onPressed:
                  widget.onQueueTap ??
                  () => showGlassModalBottomSheet(
                    context,
                    const QueueWidget(isBottomSheet: true),
                  ),
            ),
        ];

        return StreamBuilder<double>(
          stream: audioHandler.volumeStream,
          initialData: audioHandler.volume,
          builder: (context, volumeSnapshot) {
            final volume = (volumeSnapshot.data ?? 1).clamp(0.0, 1.0);
            if (volume > 0) _lastAudibleVolume = volume;
            final reduceMotion = MediaQuery.disableAnimationsOf(context);
            return TapRegion(
              onTapOutside: (_) {
                if (_volumeExpanded) {
                  setState(() => _volumeExpanded = false);
                }
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSize(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.bottomCenter,
                    child: _volumeExpanded
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: VolumeSliderBar(
                              volume: volume,
                              onToggleMute: () => audioHandler.setVolume(
                                volume <= 0 ? _lastAudibleVolume : 0,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  GlassContainer(
                    radius: 26,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        ...actions,
                        _soundAction(
                          context,
                          volume: volume,
                          size: responsiveIconSize,
                          activeColor: colorScheme.primary,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _labelled(
    BuildContext context, {
    required IconData icon,
    IconData? activeIcon,
    required String label,
    required double size,
    ValueNotifier<bool>? statusNotifier,
    Color? activeColor,
    required VoidCallback? onPressed,
  }) {
    Widget build(bool isActive) => InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isActive && activeIcon != null ? activeIcon : icon,
              size: size,
              color: isActive && activeColor != null
                  ? activeColor
                  : Colors.white,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: isActive && activeColor != null
                    ? activeColor
                    : Colors.white,
                fontSize: 11,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
    if (statusNotifier == null) return build(false);
    return ValueListenableBuilder<bool>(
      valueListenable: statusNotifier,
      builder: (_, isActive, __) => build(isActive),
    );
  }

  /// Fifth pill item: Volume, labelled like the others. Tap opens
  /// / closes the volume slider bar above the pill; long-press
  /// mutes / unmutes.
  Widget _soundAction(
    BuildContext context, {
    required double volume,
    required double size,
    required Color activeColor,
  }) {
    final color = _volumeExpanded ? activeColor : Colors.white;
    return Semantics(
      button: true,
      label: 'Volume',
      child: InkWell(
        onTap: () => setState(() => _volumeExpanded = !_volumeExpanded),
        onLongPress: () =>
            audioHandler.setVolume(volume <= 0 ? _lastAudibleVolume : 0),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(volumeIconFor(volume), size: size, color: color),
              const SizedBox(height: 2),
              Text(
                'Volume',
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: _volumeExpanded
                      ? FontWeight.w600
                      : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _toggleOffline(
  BuildContext context,
  ValueNotifier<bool> status,
  String? audioId,
  MediaItem metadata,
) async {
  final originalValue = status.value;
  status.value = !originalValue;

  try {
    final bool success;
    if (originalValue) {
      success =
          !(audioId == null) &&
          await OfflinePlaylistService().removeSongFromOfflineAndResync(
            audioId,
          );
    } else {
      success = await makeSongOffline(mediaItemToMap(metadata));
    }
    if (!success) {
      status.value = originalValue;
      if (context.mounted) {
        showToast(context, 'Download failed — check connection and retry');
      }
    } else if (context.mounted) {
      showToast(
        context,
        originalValue ? 'Removed from offline' : 'Downloaded for offline',
      );
    }
  } catch (e) {
    status.value = originalValue;
    logger.log('Error toggling offline status', error: e);
  }
}

void _showSleepTimerDialog(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;

  showDialog(
    context: context,
    builder: (context) {
      final duration = sleepTimerNotifier.value ?? Duration.zero;
      var hours = duration.inMinutes ~/ 60;
      var minutes = duration.inMinutes % 60;

      return StatefulBuilder(
        builder: (context, setState) {
          return GlassDialog(
            icon: const GlassDialogIcon(icon: FluentIcons.timer_24_regular),
            title: Text(
              context.l10n!.sleepTimer,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.l10n!.selectDuration,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 16),
                _buildTimeSelector(
                  context: context,
                  label: context.l10n!.hours,
                  value: hours,
                  colorScheme: colorScheme,
                  onDecrement: () {
                    if (hours > 0) setState(() => hours--);
                  },
                  onIncrement: () => setState(() => hours++),
                ),
                const SizedBox(height: 12),
                _buildTimeSelector(
                  context: context,
                  label: context.l10n!.minutes,
                  value: minutes,
                  colorScheme: colorScheme,
                  onDecrement: () {
                    if (minutes > 0) setState(() => minutes--);
                  },
                  onIncrement: () {
                    if (minutes < 59) setState(() => minutes++);
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    ...[15, 30, 45, 60].map((mins) {
                      return ActionChip(
                        label: Text('$mins min'),
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                        labelStyle: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.18),
                          ),
                        ),
                        onPressed: () {
                          setState(() {
                            hours = mins ~/ 60;
                            minutes = mins % 60;
                          });
                        },
                      );
                    }),
                    ActionChip(
                      label: Text(context.l10n!.endOfSong),
                      backgroundColor: Colors.white.withValues(alpha: 0.08),
                      labelStyle: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.18),
                        ),
                      ),
                      onPressed: () {
                        audioHandler.setSleepTimerEndOfSong();
                        showToast(
                          context,
                          context.l10n!.sleepTimerSet,
                          duration: const Duration(
                            seconds: 1,
                            milliseconds: 500,
                          ),
                        );
                        Navigator.pop(context);
                      },
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: NeonBellGlass.outlinedStyle(colorScheme),
                child: Text(context.l10n!.cancel),
              ),
              FilledButton(
                onPressed: () {
                  final duration = Duration(hours: hours, minutes: minutes);
                  if (duration.inSeconds > 0) {
                    audioHandler.setSleepTimer(duration);
                    showToast(
                      context,
                      context.l10n!.sleepTimerSet,
                      duration: const Duration(seconds: 1, milliseconds: 500),
                    );
                  }
                  Navigator.pop(context);
                },
                style: NeonBellGlass.filledStyle(colorScheme),
                child: Text(context.l10n!.setTimer),
              ),
            ],
          );
        },
      );
    },
  );
}

Widget _buildTimeSelector({
  required BuildContext context,
  required String label,
  required int value,
  required ColorScheme colorScheme,
  required VoidCallback onDecrement,
  required VoidCallback onIncrement,
}) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(NeonBellGlass.radiusRow),
      border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.14),
          Colors.white.withValues(alpha: 0.02),
          Colors.transparent,
        ],
        stops: const [0, 0.35, 1],
      ),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w500,
            fontSize: 16,
          ),
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Decrease',
              icon: const Icon(
                FluentIcons.line_horizontal_1_24_regular,
                color: Colors.white,
              ),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.12),
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: onDecrement,
            ),
            Container(
              width: 48,
              alignment: Alignment.center,
              child: Text(
                '$value',
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Increase',
              icon: const Icon(FluentIcons.add_24_regular, color: Colors.white),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.12),
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: onIncrement,
            ),
          ],
        ),
      ],
    ),
  );
}

/// Top-right ⋮ glass menu: Sleep timer, Equalizer, Share, Lyrics.
///
/// The menu opens to the LEFT of the button: its right edge is
/// anchored to the button's right edge, so on desktop it never
/// spills right over the queue panel. The disc is accent-reactive
/// glass, same binding as the down arrow and the queue icon.
class PlayerMoreMenu extends StatelessWidget {
  const PlayerMoreMenu({
    super.key,
    required this.metadata,
    required this.lyricsController,
  });
  final MediaItem metadata;
  final dynamic lyricsController;

  static const double _menuWidth = 240;

  @override
  Widget build(BuildContext context) {
    return DynamicAccentBuilder(
      builder: (context, accent) => Semantics(
        button: true,
        label: 'More',
        child: Tooltip(
          message: 'More',
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => _openMenu(context),
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                // Accent wash over a dark base + accent rim: bound
                // to the song colour, still readable over the
                // bright background (glass-on-glass fix kept).
                color: Color.alphaBlend(
                  accent.withValues(alpha: 0.30),
                  Colors.black.withValues(alpha: 0.38),
                ),
                border: Border.all(
                  color: accent.withValues(alpha: 0.55),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(
                FluentIcons.more_vertical_24_regular,
                color: Colors.white,
                size: 26,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openMenu(BuildContext context) async {
    final isLive = metadata.extras?['isLive'] == true;
    final button = context.findRenderObject() as RenderBox?;
    final overlay =
        Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    if (button == null || overlay == null) return;
    final buttonRect = Rect.fromPoints(
      button.localToGlobal(Offset.zero, ancestor: overlay),
      button.localToGlobal(
        button.size.bottomRight(Offset.zero),
        ancestor: overlay,
      ),
    );
    // Right edge pinned to the button's right edge => the menu
    // body extends leftwards from the ⋮, clear of the queue.
    final position = RelativeRect.fromLTRB(
      buttonRect.right - _menuWidth,
      buttonRect.bottom + 8,
      overlay.size.width - buttonRect.right,
      0,
    );
    final value = await showMenu<String>(
      context: context,
      position: position,
      constraints: const BoxConstraints.tightFor(width: _menuWidth),
      items: [
        _item('sleep', FluentIcons.timer_24_regular, context.l10n!.sleepTimer),
        if (isAndroidPlatform || isDesktopPlatform)
          _item(
            'equalizer',
            FluentIcons.data_histogram_24_regular,
            context.l10n!.equalizer,
          ),
        _item('share', FluentIcons.share_24_regular, 'Share'),
        if (!isLive)
          _item(
            'lyrics',
            FluentIcons.text_quote_24_regular,
            context.l10n!.lyrics,
          ),
      ],
    );
    if (value == null || !context.mounted) return;
    switch (value) {
      case 'sleep':
        if (sleepTimerNotifier.value != null) {
          audioHandler.cancelSleepTimer();
          sleepTimerNotifier.value = null;
          showToast(context, context.l10n!.sleepTimerCancelled);
        } else {
          _showSleepTimerDialog(context);
        }
      case 'equalizer':
        // Direct Navigator push: go_router push from the
        // Navigator-pushed player landed behind it (EQ "not
        // working"). This opens on top, mobile + desktop.
        await Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const EqualizerPage()));
      case 'share':
        final ytid = metadata.extras?['ytid']?.toString();
        final link = (ytid != null && ytid.isNotEmpty && !isLive)
            ? '\nhttps://www.youtube.com/watch?v=$ytid'
            : '';
        await SharePlus.instance.share(
          ShareParams(
            text: '${metadata.title} — ${metadata.artist ?? ''}$link',
            subject: metadata.title,
          ),
        );
      case 'lyrics':
        lyricsController.flipcard();
    }
  }

  PopupMenuItem<String> _item(String value, IconData icon, String label) {
    return PopupMenuItem<String>(
      value: value,
      // 12 here + 8 themed menuPadding = 20 content inset.
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          DynamicAccentBuilder(
            builder: (context, accent) => Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: accent.withValues(alpha: 0.22),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }
}
