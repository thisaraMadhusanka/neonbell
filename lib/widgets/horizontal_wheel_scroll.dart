// NEONBELL desktop scrolling: mouse/trackpad drag everywhere, and
// vertical mouse-wheel over a horizontal row scrolls that row
// sideways (at the row's edge the wheel falls through to the page).

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// App-wide scroll behaviour. Flutter's default only lets touch and
/// stylus drag scrollables, so on Windows/Linux a mouse could not
/// swipe the suggested-playlists row (or any list) by dragging.
class NeonBellScrollBehavior extends MaterialScrollBehavior {
  const NeonBellScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  };
}

/// Wraps a horizontal scrollable so the mouse wheel scrolls it
/// horizontally while hovering it. The scrollable must use the
/// controller handed to [builder]. When the row is already at the
/// edge the wheel is heading to, the nearest ancestor (page)
/// scrollable is scrolled instead, so the page is never trapped
/// behind the row.
class HorizontalWheelScroll extends StatefulWidget {
  const HorizontalWheelScroll({super.key, required this.builder});

  final Widget Function(ScrollController controller) builder;

  @override
  State<HorizontalWheelScroll> createState() => _HorizontalWheelScrollState();
}

class _HorizontalWheelScrollState extends State<HorizontalWheelScroll> {
  final ScrollController controller = ScrollController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _onPointerSignal(BuildContext context, PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final delta = event.scrollDelta.dy + event.scrollDelta.dx;
    if (delta == 0 || !controller.hasClients) return;

    final position = controller.position;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target != position.pixels) {
      controller.animateTo(
        target,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
      return;
    }

    // Row is at its edge: hand the wheel to the page scrollable.
    final page = Scrollable.maybeOf(context);
    if (page == null) return;
    final pagePosition = page.position;
    if (pagePosition.axis != Axis.vertical) return;
    final pageTarget = (pagePosition.pixels + delta).clamp(
      pagePosition.minScrollExtent,
      pagePosition.maxScrollExtent,
    );
    if (pageTarget != pagePosition.pixels) {
      pagePosition.animateTo(
        pageTarget,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: (event) => _onPointerSignal(context, event),
      child: widget.builder(controller),
    );
  }
}
