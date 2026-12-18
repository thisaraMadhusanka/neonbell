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

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:musify/theme/neonbell_tokens.dart';

PersistentBottomSheetController? _currentBottomSheetController;

/// Liquid-glass sheet shell: real [BackdropFilter] blur behind a
/// translucent dark fill (alpha ~0.68, dynamic-accent tinted) with a
/// white rim on the top/side edges and a top sheen. Used by the
/// settings pickers (accent / theme / language / audio quality),
/// local sync and now-playing sheets via [showCustomBottomSheet].
Widget _glassSheet(BuildContext context, Widget child) {
  final colorScheme = Theme.of(context).colorScheme;
  const radius = BorderRadius.vertical(
    top: Radius.circular(NeonBellGlass.radiusSheet),
  );
  final rim = NeonBellGlass.rimColor(colorScheme);
  return ClipRRect(
    borderRadius: radius,
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(
        sigmaX: NeonBellGlass.blurSigma,
        sigmaY: NeonBellGlass.blurSigma,
      ),
      child: Container(
        decoration: NeonBellGlass.decoration(
          colorScheme,
          borderRadius: radius,
          border: Border(
            top: BorderSide(color: rim),
            left: BorderSide(color: rim),
            right: BorderSide(color: rim),
          ),
        ),
        // One content inset for every sheet (20). Callers must not
        // add their own outer panel/padding on top of this: stacked
        // insets (12 shell + 8 panel + 4 row) were what made picker
        // and queue rows sit at uneven distances from the edge.
        padding: const EdgeInsets.symmetric(horizontal: NeonBellGlass.padSheet),
        child: child,
      ),
    ),
  );
}

/// Drag handle shared by the persistent and modal glass sheets:
/// 12 above, 12 below, matching the themed modal handle (44x5).
Widget _sheetHandle(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 6),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.pop(context),
      // 44x5 visual handle inside a 44x29 tap target.
      child: Container(
        width: 44,
        height: 29,
        alignment: Alignment.center,
        child: Container(
          width: 44,
          height: 5,
          decoration: BoxDecoration(
            color: colorScheme.onSurface.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    ),
  );
}

PersistentBottomSheetController? showCustomBottomSheet(
  BuildContext context,
  Widget content,
) {
  final size = MediaQuery.sizeOf(context);

  final controller = showBottomSheet(
    enableDrag: true,
    // Cap + centre on desktop instead of a full-width slab.
    constraints: const BoxConstraints(maxWidth: 640),
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(NeonBellGlass.radiusSheet),
      ),
    ),
    builder: (context) => _glassSheet(
      context,
      SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _sheetHandle(context),
            // No outer SingleChildScrollView: callers bring their own
            // scrolling list/grid, and wrapping it in a second
            // same-axis scroll view clipped the queue and stacked
            // bottom padding (16 shell + 8 panel + 8 list + 2 row).
            // The cap is 80% so header + list fit without clipping;
            // long picker lists scroll inside it.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 560,
                maxHeight: size.height * 0.80,
              ),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: content,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  _currentBottomSheetController = controller;
  controller.closed.whenComplete(() {
    if (_currentBottomSheetController == controller) {
      _currentBottomSheetController = null;
    }
  });

  return controller;
}

/// Modal variant of the glass sheet (real blur + rim) for callers
/// that need a barrier; [showCustomBottomSheet] stays the default.
Future<T?> showGlassModalBottomSheet<T>(BuildContext context, Widget content) {
  return showModalBottomSheet<T>(
    constraints: const BoxConstraints(maxWidth: 640),
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(NeonBellGlass.radiusSheet),
      ),
    ),
    builder: (context) => _glassSheet(
      context,
      SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetHandle(context),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: content,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void closeCurrentBottomSheet() {
  try {
    _currentBottomSheetController?.close();
  } catch (_) {}
  _currentBottomSheetController = null;
}
