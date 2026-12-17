// NEONBELL dynamic artwork colour.
//
// Extracts a vibrant dominant colour from the currently playing
// track's artwork and exposes it app-wide so the background gradient,
// chips, play buttons, progress and navigation follow the song
// (reference-image mechanism: red artwork -> red app, blue -> blue).
// No new dependency: artwork bytes are downscaled to 48px with
// dart:ui, pixels are quantised into 4-bit-per-channel buckets and
// scored by population x saturation. Results are cached per URL.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:musify/utilities/mediaitem.dart';

class DynamicAccent {
  DynamicAccent._();

  static final DynamicAccent instance = DynamicAccent._();

  /// Neon blue/violet base shown when nothing is playing.
  static const Color defaultAccent = Color(0xFF3B5BFF);
  static const Color defaultSecondary = Color(0xFF8B5CF6);

  /// Current artwork accent (normalised for visibility on dark).
  final ValueNotifier<Color> accent = ValueNotifier<Color>(defaultAccent);

  final Map<String, Color> _cache = <String, Color>{};
  // App-lifetime singleton; subscription intentionally never cancelled.
  // ignore: cancel_subscriptions
  StreamSubscription<MediaItem?>? _subscription;
  String? _currentKey;
  int _token = 0;

  /// Start following the player's current track. Call once after the
  /// audio handler exists.
  void attach(Stream<MediaItem?> mediaItemStream) {
    _subscription ??= mediaItemStream.listen(_onMediaItem);
  }

  Future<void> _onMediaItem(MediaItem? item) async {
    final source = item == null ? null : mediaItemArtworkSource(item);
    if (source == _currentKey) return;
    _currentKey = source;
    final token = ++_token;
    if (source == null || source.isEmpty) {
      accent.value = defaultAccent;
      return;
    }
    final cached = _cache[source];
    if (cached != null) {
      accent.value = cached;
      return;
    }
    final extracted = await _extract(source);
    if (token != _token) return; // a newer track took over
    if (extracted != null) {
      if (_cache.length >= 60) _cache.remove(_cache.keys.first);
      _cache[source] = extracted;
      accent.value = extracted;
    }
  }

  Future<Color?> _extract(String source) async {
    try {
      final List<int> bytes;
      if (source.startsWith('http://') || source.startsWith('https://')) {
        // Colour extraction downscales to 48px anyway: fetch the
        // smaller YouTube thumbnail instead of maxresdefault.
        final fetchUrl = source
            .replaceAll('maxresdefault', 'hqdefault')
            .replaceAll('/1000x1000', '/250x250');
        final response = await http
            .get(Uri.parse(fetchUrl))
            .timeout(const Duration(seconds: 6));
        if (response.statusCode != 200) return null;
        bytes = response.bodyBytes;
      } else {
        bytes = await File(source).readAsBytes();
      }
      final codec = await ui.instantiateImageCodec(
        Uint8List.fromList(bytes),
        targetWidth: 48,
        targetHeight: 48,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData();
      frame.image.dispose();
      codec.dispose();
      if (data == null) return null;
      return _vibrantDominant(data);
    } catch (_) {
      return null; // keep previous/default accent on any failure
    }
  }

  /// Bucket pixels (4 bits/channel), score by count weighted toward
  /// saturated mid-lightness colours, return the winning bucket's
  /// average normalised to a usable accent lightness/saturation.
  Color? _vibrantDominant(ByteData data) {
    final buckets = <int, List<int>>{}; // key -> [count, rSum, gSum, bSum]
    for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
      final a = data.getUint8(i + 3);
      if (a < 200) continue;
      final r = data.getUint8(i);
      final g = data.getUint8(i + 1);
      final b = data.getUint8(i + 2);
      final key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
      final bucket = buckets.putIfAbsent(key, () => [0, 0, 0, 0]);
      bucket[0]++;
      bucket[1] += r;
      bucket[2] += g;
      bucket[3] += b;
    }
    if (buckets.isEmpty) return null;

    Color? best;
    var bestScore = -1.0;
    for (final bucket in buckets.values) {
      final count = bucket[0];
      final color = Color.fromARGB(
        255,
        bucket[1] ~/ count,
        bucket[2] ~/ count,
        bucket[3] ~/ count,
      );
      final hsl = HSLColor.fromColor(color);
      // Prefer colourful, mid-lightness pixels; near-black/white/grey
      // artwork areas should not wash the app out.
      final lightnessFit = 1 - (hsl.lightness - 0.5).abs() * 1.4;
      final score =
          count * (0.25 + hsl.saturation) * lightnessFit.clamp(0.05, 1);
      if (score > bestScore) {
        bestScore = score;
        best = color;
      }
    }
    if (best == null) return null;
    final hsl = HSLColor.fromColor(best);
    return hsl
        .withSaturation(hsl.saturation.clamp(0.45, 0.95))
        .withLightness(hsl.lightness.clamp(0.45, 0.62))
        .toColor();
  }
}

/// Tweened accent for widgets: rebuilds with an ~800ms colour tween
/// whenever the playing track's artwork colour changes.
class DynamicAccentBuilder extends StatelessWidget {
  const DynamicAccentBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, Color accent) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Color>(
      valueListenable: DynamicAccent.instance.accent,
      builder: (context, accent, _) {
        return TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: accent),
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeInOut,
          builder: (context, color, _) => builder(context, color ?? accent),
        );
      },
    );
  }
}
