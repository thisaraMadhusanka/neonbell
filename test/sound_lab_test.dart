import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/neonbell/sound_lab.dart';

void main() {
  test('crossfade off is unity gain', () {
    expect(crossfadeGain(remaining: Duration.zero, fadeSeconds: 0), 1);
    expect(fadeInGain(elapsed: Duration.zero, fadeSeconds: 0), 1);
  });
  test('crossfade eases out at track end', () {
    expect(crossfadeGain(remaining: const Duration(seconds: 6), fadeSeconds: 6), 1);
    final mid = crossfadeGain(remaining: const Duration(seconds: 3), fadeSeconds: 6);
    expect(mid, closeTo(0.5, 0.01));
    expect(crossfadeGain(remaining: Duration.zero, fadeSeconds: 6), closeTo(0, 0.01));
  });
  test('speed labels', () {
    expect(speedLabel(0.75), contains('Slowed'));
    expect(speedLabel(1.25), contains('Sped'));
  });
  test('playlist source detection', () {
    expect(detectPlaylistSource('https://open.spotify.com/playlist/x'),
        PlaylistSource.spotify);
    expect(detectPlaylistSource('https://music.apple.com/lk/playlist/x'),
        PlaylistSource.appleMusic);
    expect(detectPlaylistSource('https://example.com'), PlaylistSource.unknown);
  });
  test('archive FLAC parse', () {
    final items = parseArchiveFlacResults(
        '{"response":{"docs":[{"identifier":"a1","title":"Live","creator":"Band"}]}}');
    expect(items.single.identifier, 'a1');
    expect(parseArchiveFlacResults('not json'), isEmpty);
    expect(archiveFlacSearchUri('phonk').host, 'archive.org');
  });
  test('8D strength sweeps 0..1, desktop filter is true pan', () {
    expect(swayStrength(Duration.zero), closeTo(0.5, 0.01));
    expect(swayStrength(const Duration(seconds: 2)), closeTo(1, 0.01));
    expect(swayStrength(const Duration(seconds: 6)), closeTo(0, 0.01));
    expect(desktop8dFilter, contains('apulsator'));
  });
  test('headphone profiles are 10-band', () {
    for (final gains in headphoneProfiles.values) {
      expect(gains.length, 10);
    }
  });
}
