import 'package:material_ui/material_ui.dart';

/// NEONBELL identity tokens — v5: neon blue idle accent (pink removed
/// 2026-12-17), violet secondary, volt for active/playing only.
/// Dynamic artwork colour overrides the accent while a song plays.
abstract final class NeonBellColors {
  static const surface = Color(0xFF07060B);
  static const card = Color(0xFF171423);
  static const sheet = Color(0xFF211C33);
  static const onSurface = Color(0xFFF4F1FF);
  static const neutral = Color(0xFFA7A3BC);
  static const primary = Color(0xFF3B5BFF); // neon blue — idle accent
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
