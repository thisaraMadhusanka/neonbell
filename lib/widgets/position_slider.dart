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

import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/utilities/formatter.dart';

PositionData _positionData = PositionData(
  Duration.zero,
  Duration.zero,
  Duration.zero,
);

class PositionSlider extends StatefulWidget {
  const PositionSlider({super.key});

  @override
  State<PositionSlider> createState() => _PositionSliderState();
}

class _PositionSliderState extends State<PositionSlider> {
  bool _isDragging = false;
  double _dragValue = 0;
  Object? _currentMediaId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PositionData>(
      stream: audioHandler.positionDataStream,
      initialData: audioHandler.currentPositionData,
      builder: (context, snapshot) {
        final mediaId = audioHandler.mediaItem.valueOrNull?.id;
        if (mediaId != _currentMediaId) {
          _currentMediaId = mediaId;
          _positionData = PositionData(
            Duration.zero,
            Duration.zero,
            Duration.zero,
          );
        }

        if (snapshot.data != null) {
          _positionData = snapshot.data!;
        }

        final maxDuration = _positionData.duration.inSeconds > 0
            ? _positionData.duration.inSeconds.toDouble()
            : 1.0;

        final currentValue = _isDragging
            ? _dragValue
            : _positionData.position.inSeconds.toDouble();

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _GlassSeekBar(
              progress: maxDuration <= 0
                  ? 0
                  : (currentValue / maxDuration).clamp(0.0, 1.0),
              buffered: maxDuration <= 0
                  ? 0
                  : (_positionData.bufferedPosition.inSeconds / maxDuration)
                        .clamp(0.0, 1.0),
              isDragging: _isDragging,
              onSeekFraction: (fraction) {
                setState(() {
                  _isDragging = true;
                  _dragValue = fraction * maxDuration;
                });
              },
              onSeekEnd: (fraction) {
                audioHandler.seek(
                  Duration(seconds: (fraction * maxDuration).round()),
                );
                setState(() => _isDragging = false);
              },
            ),
            _buildPositionRow(context, _positionData),
          ],
        );
      },
    );
  }

  static const _textStyle = TextStyle(
    fontSize: 13,
    fontFamily: 'monospace',
    color: Colors.white,
    fontWeight: FontWeight.w600,
  );
  static const _durationStyle = TextStyle(
    fontSize: 13,
    fontFamily: 'monospace',
    color: Color(0xFFA7A3BC),
  );

  Widget _buildPositionRow(BuildContext context, PositionData positionData) {
    final positionText = formatDuration(
      _isDragging ? _dragValue.toInt() : positionData.position.inSeconds,
    );
    final durationText = formatDuration(positionData.duration.inSeconds);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(positionText, style: _textStyle),
          Text(durationText, style: _durationStyle),
        ],
      ),
    );
  }
}

/// Liquid-glass timeline bar (v5, replaces the fake waveform):
/// translucent glass pill track, lighter buffered portion, accent
/// fill, glass thumb with accent glow. Tap or drag to seek.
class _GlassSeekBar extends StatelessWidget {
  const _GlassSeekBar({
    required this.progress,
    required this.buffered,
    required this.isDragging,
    required this.onSeekFraction,
    required this.onSeekEnd,
  });

  final double progress;
  final double buffered;
  final bool isDragging;
  final ValueChanged<double> onSeekFraction;
  final ValueChanged<double> onSeekEnd;

  double _fraction(Offset local, double width) =>
      width <= 0 ? 0 : (local.dx / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => onSeekEnd(_fraction(d.localPosition, width)),
            onHorizontalDragStart: (d) =>
                onSeekFraction(_fraction(d.localPosition, width)),
            onHorizontalDragUpdate: (d) =>
                onSeekFraction(_fraction(d.localPosition, width)),
            onHorizontalDragEnd: (_) => onSeekEnd(progress),
            child: SizedBox(
              height: 34,
              child: DynamicAccentBuilder(
                builder: (context, accent) {
                  final thumbSize = isDragging ? 24.0 : 19.0;
                  final fillWidth = (width * progress).clamp(0.0, width);
                  final bufferedWidth = (width * buffered).clamp(0.0, width);
                  return Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      // Glass track: translucent fill, hairline, sheen.
                      Container(
                        height: 14,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.white.withValues(alpha: 0.20),
                              Colors.white.withValues(alpha: 0.07),
                            ],
                          ),
                        ),
                      ),
                      // Buffered portion (lighter).
                      Container(
                        width: bufferedWidth,
                        height: 14,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                      // Played fill in the artwork accent, with glow.
                      Container(
                        width: fillWidth,
                        height: 14,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          gradient: LinearGradient(
                            colors: [
                              accent,
                              Colors.white.withValues(alpha: 0.85),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.65),
                              blurRadius: 12,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                      // Glass thumb.
                      Positioned(
                        left: (fillWidth - thumbSize / 2).clamp(
                          0.0,
                          width - thumbSize,
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: thumbSize,
                          height: thumbSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Colors.white.withValues(alpha: 0.95),
                                accent.withValues(alpha: 0.75),
                              ],
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.8),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(alpha: 0.8),
                                blurRadius: isDragging ? 20 : 12,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
