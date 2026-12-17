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

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

/// Horizontal marquee for single-line text that may overflow.
///
/// NEONBELL v6 fixes over the old implementation, which left long
/// now-playing titles clipped:
/// - the scroll loop no longer dies forever when an animation is
///   interrupted (manual drag, rebuild, resize): it pauses and
///   resumes instead of breaking;
/// - scroll speed is distance-based (~42px/s) instead of a fixed
///   duration, so very long titles are readable, not rushed;
/// - a real start pause ([pauseDuration]) before the first scroll
///   and at each end, so the beginning of the title can be read;
/// - content that fits is aligned with [alignment] across the full
///   available width instead of hugging the left edge, and never
///   scrolls;
/// - if the viewport grows so the text fits again, the offset is
///   reset instead of leaving the title shifted/clipped.
///
/// Give the widget a [ValueKey] on the text (as MarqueeTextWidget
/// does) so a song change restarts from the beginning.
class MarqueeWidget extends StatefulWidget {
  const MarqueeWidget({
    super.key,
    required this.child,
    this.direction = Axis.horizontal,
    this.animationDuration,
    this.backDuration = const Duration(milliseconds: 800),
    this.pauseDuration = const Duration(milliseconds: 1600),
    this.manualScrollEnabled = true,
    this.alignment = Alignment.centerLeft,
  });

  final Widget child;
  final Axis direction;

  /// Fixed scroll duration; when null, duration is derived from the
  /// overflow distance at a readable speed.
  final Duration? animationDuration;
  final Duration backDuration;
  final Duration pauseDuration;
  final bool manualScrollEnabled;

  /// Alignment used when the content fits without scrolling.
  final Alignment alignment;

  @override
  State<MarqueeWidget> createState() => _MarqueeWidgetState();
}

class _MarqueeWidgetState extends State<MarqueeWidget>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final ScrollController _scrollController;
  bool _isAnimating = false;
  bool _isDisposed = false;

  /// Auto-scroll stays out of the way until this time after the user
  /// drags the text manually.
  DateTime _manualPauseUntil = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startAnimation());
  }

  @override
  void dispose() {
    _isDisposed = true;
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewportWidth = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : 0.0;
          return NotificationListener<UserScrollNotification>(
            onNotification: (notification) {
              if (notification.direction != ScrollDirection.idle) {
                _manualPauseUntil = DateTime.now().add(
                  const Duration(seconds: 4),
                );
              }
              return false;
            },
            child: SingleChildScrollView(
              scrollDirection: widget.direction,
              controller: _scrollController,
              physics: widget.manualScrollEnabled
                  ? const AlwaysScrollableScrollPhysics()
                  : const NeverScrollableScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: viewportWidth),
                child: Align(
                  alignment: widget.alignment,
                  widthFactor: 1,
                  child: widget.child,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  bool get _alive => !_isDisposed && mounted && _scrollController.hasClients;

  double get _maxExtent => _scrollController.hasClients
      ? _scrollController.position.maxScrollExtent
      : 0;

  /// Waits [duration], also waiting out any manual-scroll pause.
  Future<void> _wait(Duration duration) async {
    final until = DateTime.now().add(duration);
    while (_alive) {
      final now = DateTime.now();
      final target = _manualPauseUntil.isAfter(until)
          ? _manualPauseUntil
          : until;
      if (!now.isBefore(target)) return;
      final remaining = target.difference(now);
      await Future<void>.delayed(
        remaining < const Duration(milliseconds: 250)
            ? remaining
            : const Duration(milliseconds: 250),
      );
    }
  }

  Duration _scrollDuration(double distance) {
    if (widget.animationDuration != null) return widget.animationDuration!;
    // ~42px/s, clamped so short overflows still feel deliberate and
    // very long titles do not take forever.
    final seconds = (distance / 42).clamp(2.5, 14.0);
    return Duration(milliseconds: (seconds * 1000).round());
  }

  Future<void> _startAnimation() async {
    if (_isDisposed || _isAnimating) return;
    _isAnimating = true;
    try {
      while (_alive) {
        try {
          final extent = _maxExtent;
          if (extent <= 0.5) {
            // Fits (or layout not settled yet): stay at the start
            // and re-check, so a later resize/text change that
            // overflows starts scrolling without a restart.
            if (_scrollController.offset != 0) {
              _scrollController.jumpTo(0);
            }
            await Future<void>.delayed(const Duration(milliseconds: 800));
            continue;
          }

          // Start pause: let the beginning of the title be read.
          await _wait(widget.pauseDuration);
          if (!_alive) break;

          final currentExtent = math.max<double>(_maxExtent, 0);
          if (currentExtent <= 0.5) continue;
          if (_scrollController.offset < currentExtent - 0.5) {
            await _scrollController.animateTo(
              currentExtent,
              duration: _scrollDuration(
                currentExtent - _scrollController.offset,
              ),
              curve: Curves.linear,
            );
          }
          if (!_alive) break;

          // End pause, then glide back to the start.
          await _wait(widget.pauseDuration);
          if (!_alive) break;
          if (_maxExtent > 0.5 && _scrollController.offset > 0.5) {
            await _scrollController.animateTo(
              0,
              duration: widget.backDuration,
              curve: Curves.easeOut,
            );
          }
        } catch (_) {
          // Interrupted animation (drag, detach, resize): wait a
          // moment and resume the loop instead of dying clipped.
          await Future<void>.delayed(const Duration(milliseconds: 600));
        }
      }
    } finally {
      _isAnimating = false;
    }
  }
}
