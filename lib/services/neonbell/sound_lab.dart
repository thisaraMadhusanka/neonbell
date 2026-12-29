/*
 * NEONBELL Sound Lab — 1-wave inspired features, reimplemented
 * for Flutter/just_audio (no code copied; 1-wave is Kotlin).
 * Pure logic only, unit-tested in test/sound_lab_test.dart.
 */
import 'dart:convert';
import 'dart:math' as math;

/// Crossfade lengths offered in Settings (seconds). 0 = off.
const crossfadeOptions = <int>[0, 3, 6, 9, 12];

/// Slowed / normal / sped presets (phonk culture: slowed is king).
const speedPresets = <double>[0.75, 0.85, 1, 1.1, 1.25];

String speedLabel(double speed) {
  if (speed < 0.8) return 'Slowed ${speed.toStringAsFixed(2)}x';
  if (speed < 1.0) return 'Chill ${speed.toStringAsFixed(2)}x';
  if (speed == 1.0) return 'Normal 1.00x';
  return 'Sped up ${speed.toStringAsFixed(2)}x';
}

/// Volume multiplier during a fade. remaining is time left in
/// the track, fadeSeconds the configured crossfade length. Returns
/// 1.0 outside the fade window, easing to 0 at the very end.
/// Single-player fade (just_audio has one player here); the next
/// track fades back in, so transitions feel continuous without a
/// second decoder or extra stream requests.
double crossfadeGain({required Duration remaining, required int fadeSeconds}) {
  if (fadeSeconds <= 0) return 1;
  final fade = Duration(seconds: fadeSeconds);
  if (remaining >= fade || remaining.isNegative) return 1;
  final t = remaining.inMilliseconds / fade.inMilliseconds;
  // Cosine ease: gentle start, gentle landing.
  return 0.5 - 0.5 * math.cos(math.pi * t.clamp(0.0, 1.0));
}

/// Fade-in gain for a track that just started.
double fadeInGain({required Duration elapsed, required int fadeSeconds}) {
  if (fadeSeconds <= 0) return 1;
  final fade = Duration(seconds: fadeSeconds);
  if (elapsed >= fade) return 1;
  final t = elapsed.inMilliseconds / fade.inMilliseconds;
  return 0.5 - 0.5 * math.cos(math.pi * t.clamp(0.0, 1.0));
}

/// 8D spatial strength 0..1, slow sine (8s period). Android
/// drives the native Virtualizer strength with this (no volume
/// dip — the old volume LFO just sounded lofi); desktop uses
/// [desktop8dFilter], a true left/right apulsator pan.
double swayStrength(Duration elapsed) {
  final seconds = elapsed.inMilliseconds / 1000;
  return 0.5 + 0.5 * math.sin(seconds * 2 * math.pi / 8);
}

/// mpv lavfi true stereo pan for desktop 8D (0.125 Hz = 8s).
const desktop8dFilter = 'apulsator=hz=0.125:amount=0.9';

/// Generic headphone correction profiles (10-band, dB).
/// Not per-model measurements (1-wave ships 8,800 measured
/// curves); these tame common headphone signatures.
const headphoneProfiles = <String, List<double>>{
  'Flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  'Bass-heavy headphones': [-4, -3, -2, -1, 0, 0, 1, 1, 0, -1],
  'Bright / harsh treble': [1, 1, 0, 0, 0, -1, -2, -3, -3, -2],
  'Warm / muddy': [-2, -2, -3, -2, 0, 1, 2, 2, 1, 0],
  'Vocal forward': [-1, -1, 0, 1, 3, 3, 2, 1, 0, 0],
  'Studio reference': [2, 1, 0, -1, -1, 0, 1, 2, 2, 1],
};

enum PlaylistSource { spotify, appleMusic, deezer, tidal, youtube, jiosaavn, unknown }

/// Detect which service a pasted playlist link belongs to, so
/// import can route it (Spotify import already exists; others
/// are recognised and reported instead of failing silently).
PlaylistSource detectPlaylistSource(String url) {
  final u = url.trim().toLowerCase();
  if (u.contains('spotify.com') || u.startsWith('spotify:')) {
    return PlaylistSource.spotify;
  }
  if (u.contains('music.apple.com')) return PlaylistSource.appleMusic;
  if (u.contains('deezer.com')) return PlaylistSource.deezer;
  if (u.contains('tidal.com')) return PlaylistSource.tidal;
  if (u.contains('youtube.com') || u.contains('youtu.be') ||
      u.contains('music.youtube.com')) {
    return PlaylistSource.youtube;
  }
  if (u.contains('jiosaavn.com')) return PlaylistSource.jiosaavn;
  return PlaylistSource.unknown;
}

/// Internet Archive lossless search (free, no key). Returns the
/// advancedsearch URL for FLAC audio items matching [query].
Uri archiveFlacSearchUri(String query, {int rows = 20}) {
  final q = '(${query.trim()}) AND mediatype:(audio) AND format:(FLAC)';
  return Uri.https('archive.org', '/advancedsearch.php', {
    'q': q,
    'fl[]': ['identifier', 'title', 'creator'],
    'rows': '$rows',
    'output': 'json',
  });
}

class ArchiveFlacItem {
  const ArchiveFlacItem(this.identifier, this.title, this.creator);
  final String identifier;
  final String title;
  final String creator;
  String get detailsUrl => 'https://archive.org/details/$identifier';
}

/// Parse advancedsearch JSON into items; malformed input -> [].
List<ArchiveFlacItem> parseArchiveFlacResults(String body) {
  try {
    final decoded = jsonDecode(body);
    final docs = (decoded as Map)['response']?['docs'];
    if (docs is! List) return const [];
    return [
      for (final d in docs)
        if (d is Map && d['identifier'] is String)
          ArchiveFlacItem(
            d['identifier'] as String,
            (d['title'] ?? d['identifier']).toString(),
            (d['creator'] ?? 'Unknown').toString(),
          ),
    ];
  } catch (_) {
    return const [];
  }
}
