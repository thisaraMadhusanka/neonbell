// NEONBELL dynamic artwork colour (v6).
//
// Extracts the top 2-3 hue-separated colours from the currently
// playing track's artwork, neon-boosts them, and exposes them
// app-wide as a [DynamicPalette]: one accent (theme primary, chips,
// buttons, progress, sliders) plus a 3-colour gradient list (aurora
// background beams/washes). Red artwork -> red app, blue -> blue.
//
// Behaviour contract:
// - On track change the palette RESETS to idle neon blue immediately,
//   so a previous song's colour never lingers while extraction runs.
//   A cache hit publishes the cached palette immediately instead.
// - Extraction failure retries once, then stays idle (never stale).
// - Results are cached per artwork URL/path (FIFO, 60 entries).
// - [DynamicAccent.palette] only notifies when the palette actually
//   changes, so theme rebuilds happen on colour change only — never
//   per animation/pulse frame.
//
// No new dependency: artwork bytes are downscaled to 64px with
// dart:ui, pixels are quantised into 4-bit-per-channel buckets and
// scored by population x saturation x lightness fit.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:musify/utilities/mediaitem.dart';

/// Immutable colour set derived from one artwork (or the idle set).
class DynamicPalette {
  const DynamicPalette({
    required this.accent,
    required this.gradientColors,
    this.isIdle = false,
  });

  /// Primary accent: theme primary, selected chips, play buttons,
  /// progress and slider active tracks.
  final Color accent;

  /// Three neon-boosted cover colours for background beams/washes.
  /// `gradientColors.first == accent`; entries are hue-separated by
  /// more than 30 degrees where the cover allows it (missing hues
  /// are filled with hue-shifted derivatives of the accent).
  final List<Color> gradientColors;

  /// True for the idle/loading neon-blue palette.
  final bool isIdle;

  Color get secondary => gradientColors.length > 1 ? gradientColors[1] : accent;

  Color get tertiary => gradientColors.length > 2 ? gradientColors[2] : accent;

  static const DynamicPalette idle = DynamicPalette(
    accent: DynamicAccent.defaultAccent,
    gradientColors: <Color>[
      DynamicAccent.defaultAccent,
      DynamicAccent.defaultSecondary,
      Color(0xFF00C2FF),
    ],
    isIdle: true,
  );

  /// Colour-by-colour interpolation, for background transitions.
  DynamicPalette lerpTo(DynamicPalette other, double t) {
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? b;
    return DynamicPalette(
      accent: mix(accent, other.accent),
      gradientColors: <Color>[
        for (var i = 0; i < 3; i++)
          mix(
            gradientColors[i % gradientColors.length],
            other.gradientColors[i % other.gradientColors.length],
          ),
      ],
      isIdle: t < 0.5 ? isIdle : other.isIdle,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DynamicPalette &&
      other.accent == accent &&
      other.isIdle == isIdle &&
      other.gradientColors.length == gradientColors.length &&
      _colorsEqual(other.gradientColors, gradientColors);

  static bool _colorsEqual(List<Color> a, List<Color> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(accent, isIdle, Object.hashAll(gradientColors));
}

class DynamicAccent {
  DynamicAccent._();

  static final DynamicAccent instance = DynamicAccent._();

  /// Neon blue idle/loading accent (nothing playing, or extraction
  /// still running / failed).
  static const Color defaultAccent = Color(0xFF3B5BFF);
  static const Color defaultSecondary = Color(0xFF8B5CF6);

  /// Current palette. Notifies only on an actual colour change.
  final ValueNotifier<DynamicPalette> palette = ValueNotifier<DynamicPalette>(
    DynamicPalette.idle,
  );

  /// Current accent colour only. Kept for existing call sites;
  /// always in sync with `palette.value.accent`.
  final ValueNotifier<Color> accent = ValueNotifier<Color>(defaultAccent);

  List<Color> get gradientColors => palette.value.gradientColors;

  final Map<String, DynamicPalette> _cache = <String, DynamicPalette>{};
  // App-lifetime singleton; subscription intentionally never cancelled.
  // ignore: cancel_subscriptions
  StreamSubscription<MediaItem?>? _subscription;
  String? _currentKey;
  MediaItem? _lastItem;
  int _token = 0;

  /// 'Artwork colour' setting (Hive settings box, default true).
  /// Read via Hive directly to avoid an import cycle with
  /// settings_manager (which imports screens).
  bool get _artworkColorEnabled =>
      Hive.box('settings').get('artworkColorEnabled', defaultValue: true)
          as bool;

  /// Start following the player's current track. Call once after the
  /// audio handler exists.
  void attach(Stream<MediaItem?> mediaItemStream) {
    _subscription ??= mediaItemStream.listen(
      _onMediaItem,
      onError: (Object _) {},
    );
    // React to the Artwork colour toggle: OFF pins idle blue,
    // ON re-extracts from the current track.
    Hive.box('settings').watch(key: 'artworkColorEnabled').listen((_) {
      if (!_artworkColorEnabled) {
        _token++;
        _publish(DynamicPalette.idle);
      } else {
        _currentKey = null;
        unawaited(_onMediaItem(_lastItem));
      }
    });
  }

  void _publish(DynamicPalette next) {
    if (next == palette.value) return;
    palette.value = next;
    if (accent.value != next.accent) accent.value = next.accent;
  }

  Future<void> _onMediaItem(MediaItem? item) async {
    _lastItem = item;
    if (!_artworkColorEnabled) {
      _publish(DynamicPalette.idle);
      return;
    }
    final source = item == null ? null : mediaItemArtworkSource(item);
    if (source == _currentKey) return;
    _currentKey = source;
    final token = ++_token;
    if (source == null || source.isEmpty) {
      _publish(DynamicPalette.idle);
      return;
    }
    final cached = _cache[source];
    if (cached != null) {
      _publish(cached);
      return;
    }
    // No stale colour: reset to idle blue while extraction runs.
    _publish(DynamicPalette.idle);
    DynamicPalette? extracted;
    for (var attempt = 0; attempt < 2 && extracted == null; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (token != _token) return; // a newer track took over
      }
      extracted = await _extract(source);
    }
    if (token != _token || extracted == null) return; // stay idle
    if (_cache.length >= 60) _cache.remove(_cache.keys.first);
    _cache[source] = extracted;
    _publish(extracted);
  }

  Future<DynamicPalette?> _extract(String source) async {
    try {
      final List<int> bytes;
      if (source.startsWith('http://') || source.startsWith('https://')) {
        // Colour extraction downscales to 64px anyway: fetch the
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
        targetWidth: 64,
        targetHeight: 64,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData();
      frame.image.dispose();
      codec.dispose();
      if (data == null) return null;
      return _paletteFromPixels(data);
    } catch (_) {
      return null; // caller retries once, then stays idle
    }
  }

  /// Bucket pixels (4 bits/channel), score buckets by population
  /// weighted toward saturated mid-lightness colours, then greedily
  /// pick up to 3 winners separated by >30 degrees of hue.
  /// Grey/monochrome artwork yields the idle palette (a boosted
  /// arbitrary hue would look wrong); that result is cached.
  DynamicPalette _paletteFromPixels(ByteData data) {
    final buckets = <int, List<int>>{}; // key -> [count, rSum, gSum, bSum]
    for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
      if (data.getUint8(i + 3) < 200) continue;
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
    if (buckets.isEmpty) return DynamicPalette.idle;

    final candidates = <({double score, HSLColor hsl})>[];
    for (final bucket in buckets.values) {
      final count = bucket[0];
      final hsl = HSLColor.fromColor(
        Color.fromARGB(
          255,
          bucket[1] ~/ count,
          bucket[2] ~/ count,
          bucket[3] ~/ count,
        ),
      );
      // Near-grey buckets have no meaningful hue; near-black/white
      // areas must not wash the app out.
      if (hsl.saturation < 0.15) continue;
      final lightnessFit = (1 - (hsl.lightness - 0.5).abs() * 1.5).clamp(
        0.08,
        1.0,
      );
      final score =
          count * (0.12 + 1.7 * hsl.saturation * hsl.saturation) * lightnessFit;
      candidates.add((score: score, hsl: hsl));
    }
    if (candidates.isEmpty) return DynamicPalette.idle;
    candidates.sort((a, b) => b.score.compareTo(a.score));

    final picked = <HSLColor>[];
    for (final candidate in candidates) {
      if (picked.length >= 3) break;
      final separated = picked.every(
        (p) => _hueDistance(p.hue, candidate.hsl.hue) > 30,
      );
      if (separated) picked.add(candidate.hsl);
    }

    // Neon-boost: saturation normalised into a vivid band, lightness
    // normalised so white/black text and dark surfaces both work.
    // Secondary/tertiary sit slightly darker/brighter for depth.
    const lightnessOffsets = <double>[0, -0.05, 0.04];
    final colors = <Color>[
      for (var i = 0; i < picked.length; i++)
        _neonBoost(picked[i], lightnessOffsets[i]),
    ];
    // Fill missing hues with derivatives of the accent so the
    // background always has 3 beam colours from the cover's family.
    for (final shift in const <double>[42, -42, 84, -84]) {
      if (colors.length >= 3) break;
      final hue = (picked.first.hue + shift) % 360;
      final separated = colors.every(
        (c) => _hueDistance(HSLColor.fromColor(c).hue, hue) > 30,
      );
      if (!separated) continue;
      colors.add(
        _neonBoost(
          picked.first.withHue(hue < 0 ? hue + 360 : hue),
          lightnessOffsets[colors.length],
        ),
      );
    }
    while (colors.length < 3) {
      colors.add(colors.last);
    }
    return DynamicPalette(
      accent: colors.first,
      gradientColors: List<Color>.unmodifiable(colors),
    );
  }

  static double _hueDistance(double a, double b) {
    final diff = (a - b).abs() % 360;
    return math.min(diff, 360 - diff);
  }

  static Color _neonBoost(HSLColor hsl, double lightnessOffset) {
    final saturation = (0.45 + hsl.saturation * 0.55).clamp(0.62, 0.95);
    // Map cover lightness 0.25..0.75 onto 0.52..0.60.
    final mapped = 0.52 + (hsl.lightness.clamp(0.25, 0.75) - 0.25) / 0.5 * 0.08;
    final lightness = (mapped + lightnessOffset).clamp(0.47, 0.64);
    return hsl.withSaturation(saturation).withLightness(lightness).toColor();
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

/// Palette variant of [DynamicAccentBuilder] (no tween; consumers
/// that animate, like the background, lerp the palette themselves).
class DynamicPaletteBuilder extends StatelessWidget {
  const DynamicPaletteBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, DynamicPalette palette) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DynamicPalette>(
      valueListenable: DynamicAccent.instance.palette,
      builder: (context, palette, _) => builder(context, palette),
    );
  }
}
