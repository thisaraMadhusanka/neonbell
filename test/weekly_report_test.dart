import 'package:flutter_test/flutter_test.dart';
import 'package:musify/utilities/listening_stats_utils.dart';

void main() {
  test('daily buckets aggregate into a Mon-Sun weekly report', () {
    // Friday 2026-12-18; week starts Monday 2026-12-14.
    var stats = createEmptyListeningStats(2026);
    final fri = DateTime(2026, 12, 18, 20);
    final song = {
      'ytid': 'abc',
      'title': 'Song A',
      'artist': 'Artist A',
      'image': '',
    };
    stats = applyListeningTimeDelta(
      stats,
      listenedDuration: const Duration(minutes: 10),
      listenedAt: fri,
    );
    stats = applyListeningStatsDelta(
      stats,
      song: song,
      listenedDuration: const Duration(minutes: 10),
      listenedAt: fri,
      incrementPlayCount: true,
      countTotalSeconds: false,
    );

    final start = listeningStatsWeekStart(fri);
    expect(start, DateTime(2026, 12, 14));
    final report = listeningReportForRange(
      stats,
      start: start,
      endExclusive: start.add(const Duration(days: 7)),
    );
    expect(report['totalSeconds'], 600);
    final artists = report['artists'] as List;
    expect(artists.single['artist'], 'Artist A');
    expect(artists.single['percent'], 100.0);
    expect((report['songs'] as List).single['title'], 'Song A');
    // Month total unchanged (no double count).
    expect(monthTotalSeconds(stats['currentMonth']), 600);
  });
}
