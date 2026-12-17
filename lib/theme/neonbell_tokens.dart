import 'package:material_ui/material_ui.dart';

/// NEONBELL identity tokens — from DESIGN.md (Arcade Night fork,
/// magenta + volt, Anton/Archivo/Space Mono, chosen 2026-12-17).
/// Contrast on surface: onSurface 18.15:1, neutral 8.28:1,
/// primary 6.61:1, tertiary 16.67:1, secondary 4.77:1.
abstract final class NeonBellColors {
  static const surface = Color(0xFF07060B);
  static const card = Color(0xFF171423);
  static const sheet = Color(0xFF211C33);
  static const onSurface = Color(0xFFF4F1FF);
  static const neutral = Color(0xFFA7A3BC);
  static const primary = Color(0xFFFF3FD0); // neon magenta
  static const secondary = Color(0xFF8B5CF6); // violet
  static const tertiary = Color(0xFFB6FF2E); // volt — active/playing only
  static const error = Color(0xFFFF2A1F);
}

abstract final class NeonBellType {
  static const display = 'Anton'; // headlines / category heroes only
  static const body = 'Archivo'; // UI + song titles
  static const mono = 'Space Mono'; // BPM / duration / labels
}

abstract final class NeonBellShape {
  static const radiusSm = 8.0;
  static const radiusMd = 14.0;
  static const radiusLg = 20.0;
  static const radiusXl = 28.0;
}
