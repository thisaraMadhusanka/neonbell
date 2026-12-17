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

import 'dart:math' as math;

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
            _WaveformSeekBar(
              progress: maxDuration <= 0
                  ? 0
                  : (currentValue / maxDuration).clamp(0.0, 1.0),
              seed: _currentMediaId?.hashCode ?? 0,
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

  static const _textStyle = TextStyle(fontSize: 15);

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
          Text(durationText, style: _textStyle),
        ],
      ),
    );
  }
}

/// Waveform-style progress: deterministic bars (seeded by track id,
/// not real audio analysis), played portion in the artwork accent,
/// tap or drag to seek.
class _WaveformSeekBar extends StatelessWidget {
  const _WaveformSeekBar({
    required this.progress,
    required this.seed,
    required this.onSeekFraction,
    required this.onSeekEnd,
  });

  final double progress;
  final int seed;
  final ValueChanged<double> onSeekFraction;
  final ValueChanged<double> onSeekEnd;

  static const int _barCount = 48;

  double _fraction(Offset local, double width) =>
      width <= 0 ? 0 : (local.dx / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final random = math.Random(seed);
    final heights = List<double>.generate(_barCount, (i) {
      final wave = 0.45 + 0.35 * math.sin(i * 0.55) + random.nextDouble() * 0.3;
      return wave.clamp(0.18, 1.0);
    });
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => onSeekEnd(_fraction(d.localPosition, width)),
            onHorizontalDragUpdate: (d) =>
                onSeekFraction(_fraction(d.localPosition, width)),
            onHorizontalDragEnd: (_) => onSeekEnd(progress),
            child: SizedBox(
              height: 44,
              child: DynamicAccentBuilder(
                builder: (context, accent) => Row(
                  children: [
                    for (var i = 0; i < _barCount; i++) ...[
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          height: 6 + heights[i] * 30,
                          decoration: BoxDecoration(
                            color: (i + 0.5) / _barCount <= progress
                                ? accent
                                : Colors.white.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      if (i != _barCount - 1) const SizedBox(width: 2.5),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
