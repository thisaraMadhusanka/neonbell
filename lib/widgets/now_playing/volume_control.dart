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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/widgets/glass_container.dart';

/// Speaker icon for an app-volume level (0..1).
IconData volumeIconFor(double volume) {
  if (volume <= 0) return FluentIcons.speaker_mute_24_regular;
  if (volume < 0.34) return FluentIcons.speaker_0_24_regular;
  if (volume < 0.67) return FluentIcons.speaker_1_24_regular;
  return FluentIcons.speaker_2_24_regular;
}

/// NEONBELL app-volume slider bar. Shown above the bottom action
/// pill (Download / Like / Add / Queue / Sound) when the Sound
/// icon in that pill is tapped. App volume only — system volume
/// untouched. Persisted in Hive `settings/appVolume` by
/// MusifyAudioHandler.setVolume and restored on startup.
class VolumeSliderBar extends StatelessWidget {
  const VolumeSliderBar({
    super.key,
    required this.volume,
    required this.onToggleMute,
  });

  final double volume;
  final VoidCallback onToggleMute;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      radius: 999,
      fillAlpha: 0.08,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            IconButton(
              tooltip: volume <= 0 ? 'Unmute' : 'Mute',
              // Inside the glass volume pill: no second disc.
              style: IconButton.styleFrom(
                backgroundColor: Colors.transparent,
                side: BorderSide.none,
              ),
              visualDensity: VisualDensity.compact,
              iconSize: 20,
              color: Colors.white,
              icon: Icon(volumeIconFor(volume)),
              onPressed: onToggleMute,
            ),
            Expanded(
              child: ValueListenableBuilder<DynamicPalette>(
                valueListenable: DynamicAccent.instance.palette,
                builder: (context, palette, _) => SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    activeTrackColor: palette.accent,
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                    thumbColor: Colors.white,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14,
                    ),
                  ),
                  child: Slider(
                    value: volume,
                    onChanged: (value) => audioHandler.setVolume(value),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 42,
              child: Text(
                '${(volume * 100).round()}%',
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}
