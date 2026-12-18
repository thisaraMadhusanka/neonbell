/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/neonbell_app_bar.dart';
import 'package:musify/widgets/neonbell_background.dart';

/// Weekly listening report, Game-Space-style: total time ring,
/// Today/Week toggle, top artists with % share, top song, and
/// this week vs last week. All data is local (daily buckets in
/// ListeningStatsService) — no account, no login.
class WeeklyReportPage extends StatefulWidget {
  const WeeklyReportPage({super.key});

  @override
  State<WeeklyReportPage> createState() => _WeeklyReportPageState();
}

class _WeeklyReportPageState extends State<WeeklyReportPage> {
  bool _week = true;

  @override
  Widget build(BuildContext context) {
    final report = _week
        ? listeningStatsService.weekReport
        : listeningStatsService.todayReport;
    final totalSeconds = report['totalSeconds'] as int;
    final artists = (report['artists'] as List).cast<Map<String, dynamic>>();
    final songs = (report['songs'] as List).cast<Map<String, dynamic>>();
    final weekStart = listeningStatsService.weekStart;
    final weekEnd = weekStart.add(const Duration(days: 6));
    final fmt = DateFormat('d MMM');
    final rangeLabel = _week
        ? 'This week · ${fmt.format(weekStart)} – ${fmt.format(weekEnd)}'
        : 'Today · ${fmt.format(DateTime.now())}';
    final lastWeek = listeningStatsService.lastWeekTotalSeconds;
    final weekTotal = listeningStatsService.weekReport['totalSeconds'] as int;

    return NeonBellBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: neonBellAppBar(context, title: 'Weekly report'),
        body: DynamicAccentBuilder(
          builder: (context, accent) {
            final margin = NeonBellSpacing.contentSidePadding(
              MediaQuery.sizeOf(context).width,
            );
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: margin),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 4),
                      // Segmented toggle capped like other button
                      // rows; it stretched the full 880 column.
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: _toggle(accent),
                        ),
                      ),
                      const SizedBox(height: 20),
                      _glassCard(
                        accent,
                        child: Column(
                          children: [
                            Text(
                              rangeLabel,
                              style: const TextStyle(
                                color: NeonBellColors.neutral,
                                fontSize: 13,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 16),
                            _ring(accent, totalSeconds),
                            if (_week) ...[
                              const SizedBox(height: 16),
                              _vsLastWeek(weekTotal, lastWeek),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (totalSeconds <= 0 && artists.isEmpty)
                        _glassCard(
                          accent,
                          child: const Text(
                            'No listening counted yet for this period. '
                            'Play some songs and your report builds up '
                            'here — counting is stored only on this '
                            'device, no account needed.',
                            style: TextStyle(
                              color: NeonBellColors.neutral,
                              height: 1.45,
                            ),
                          ),
                        )
                      else ...[
                        _sectionTitle('Top artists'),
                        _glassCard(
                          accent,
                          child: Column(
                            children: [
                              for (var i = 0; i < artists.length; i++) ...[
                                if (i > 0) const SizedBox(height: 14),
                                _artistRow(accent, artists[i], i),
                              ],
                              if (artists.isEmpty)
                                const Text(
                                  'Artist share appears after a song '
                                  'plays for 30 seconds.',
                                  style: TextStyle(
                                    color: NeonBellColors.neutral,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (songs.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          _sectionTitle('Top song'),
                          _glassCard(accent, child: _topSong(songs.first)),
                        ],
                      ],
                      const MiniPlayerBottomSpace(),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _toggle(Color accent) {
    Widget segment(String label, bool week) {
      final selected = _week == week;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _week = week),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: selected
                  ? accent.withValues(alpha: 0.42)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(alpha: selected ? 0.35 : 0.10),
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: selected ? 1 : 0.65),
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(children: [segment('Today', false), segment('Week', true)]),
    );
  }

  Widget _ring(Color accent, int totalSeconds) {
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    // Ring fills toward a 10-hour week (full circle at 10h+).
    final fraction = (totalSeconds / (10 * 3600)).clamp(0.0, 1.0);
    return SizedBox(
      width: 220,
      height: 220,
      child: CustomPaint(
        painter: _RingPainter(accent: accent, fraction: fraction),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Total time',
                style: TextStyle(color: NeonBellColors.neutral, fontSize: 13),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '$hours',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 44,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Text(
                    ' h  ',
                    style: TextStyle(color: NeonBellColors.neutral),
                  ),
                  Text(
                    '$minutes',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 44,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Text(
                    ' m',
                    style: TextStyle(color: NeonBellColors.neutral),
                  ),
                ],
              ),
              if (totalSeconds < 60)
                Text(
                  '$totalSeconds sec',
                  style: const TextStyle(
                    color: NeonBellColors.neutral,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vsLastWeek(int weekTotal, int lastWeek) {
    final String text;
    if (lastWeek <= 0) {
      text = 'Last week: no counted listening yet';
    } else {
      final diff = weekTotal - lastWeek;
      final pct = (diff.abs() * 100 / lastWeek).round();
      text = diff >= 0
          ? '▲ $pct% more than last week (${_fmtDuration(lastWeek)})'
          : '▼ $pct% less than last week (${_fmtDuration(lastWeek)})';
    }
    return Text(
      text,
      style: const TextStyle(color: NeonBellColors.neutral, fontSize: 13),
    );
  }

  Widget _artistRow(Color accent, Map<String, dynamic> artist, int index) {
    final percent = (artist['percent'] as num).toDouble();
    final colors = [
      accent,
      NeonBellColors.secondary,
      const Color(0xFF38BDF8),
      NeonBellColors.tertiary,
      const Color(0xFFFFB020),
    ];
    final color = colors[index % colors.length];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                artist['artist']?.toString() ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '${percent.toStringAsFixed(percent >= 10 ? 0 : 1)}%',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _fmtDuration(artist['seconds'] as int),
              style: const TextStyle(color: NeonBellColors.neutral),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: (percent / 100).clamp(0.0, 1.0),
            minHeight: 7,
            backgroundColor: Colors.white.withValues(alpha: 0.10),
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
      ],
    );
  }

  Widget _topSong(Map<String, dynamic> song) {
    return Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: const Icon(
            FluentIcons.music_note_2_24_filled,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song['title']?.toString() ?? '',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                song['artist']?.toString() ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: NeonBellColors.neutral),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${song['playCount']} plays\n${_fmtDuration(song['seconds'] as int)}',
          textAlign: TextAlign.right,
          style: const TextStyle(color: NeonBellColors.neutral, fontSize: 12),
        ),
      ],
    );
  }

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      title,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  Widget _glassCard(Color accent, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(NeonBellGlass.radiusCard),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0.04),
          ],
        ),
      ),
      child: child,
    );
  }

  String _fmtDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m';
    return '${seconds}s';
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.accent, required this.fraction});

  final Color accent;
  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 14;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..color = Colors.white.withValues(alpha: 0.10);
    canvas.drawCircle(center, radius, track);
    if (fraction <= 0) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: [accent, NeonBellColors.secondary, accent],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * fraction,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.accent != accent || old.fraction != fraction;
}
