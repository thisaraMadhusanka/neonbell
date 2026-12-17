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
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: child,
      ),
    ),
  );
}

PersistentBottomSheetController? showCustomBottomSheet(
  BuildContext context,
  Widget content,
) {
  final size = MediaQuery.sizeOf(context);
  final colorScheme = Theme.of(context).colorScheme;

  final controller = showBottomSheet(
    enableDrag: true,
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
      Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 8),
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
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
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: size.width * 0.92,
              maxHeight: size.height * 0.65,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 16),
              child: content,
            ),
          ),
        ],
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
        child: Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 16),
          child: content,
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
