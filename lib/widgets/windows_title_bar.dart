// NEONBELL custom Windows title bar. The native runner is frameless
// (WM_NCCALCSIZE removes the white caption bar, resize borders and
// Aero snap stay native); this glass bar provides the title, window
// dragging and minimize/maximize/close through the 'neonbell/window'
// method channel implemented in windows/runner/flutter_window.cpp.
// Only built on Windows — other platforms keep their native chrome.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/theme/neonbell_tokens.dart';

class NeonBellWindowsTitleBar extends StatefulWidget {
  const NeonBellWindowsTitleBar({super.key});

  static const channel = MethodChannel('neonbell/window');

  @override
  State<NeonBellWindowsTitleBar> createState() =>
      _NeonBellWindowsTitleBarState();
}

class _NeonBellWindowsTitleBarState extends State<NeonBellWindowsTitleBar>
    with WidgetsBindingObserver {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NeonBellWindowsTitleBar.channel.setMethodCallHandler((call) async {
      if (call.method == 'maximizedChanged' && call.arguments is bool) {
        if (mounted) setState(() => _maximized = call.arguments as bool);
      }
      return null;
    });
    unawaited(_refreshMaximized());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NeonBellWindowsTitleBar.channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // Covers snap / Win+arrow / taskbar restore, which resize the
    // window without going through our buttons.
    unawaited(_refreshMaximized());
  }

  Future<void> _refreshMaximized() async {
    try {
      final value = await NeonBellWindowsTitleBar.channel.invokeMethod<bool>(
        'isMaximized',
      );
      if (mounted && value != null && value != _maximized) {
        setState(() => _maximized = value);
      }
    } on MissingPluginException {
      // Older runner without the channel: buttons simply no-op.
    } on PlatformException {
      // Ignore; the next metrics change retries.
    }
  }

  Future<void> _invoke(String method) async {
    try {
      await NeonBellWindowsTitleBar.channel.invokeMethod<void>(method);
    } on MissingPluginException {
      // See _refreshMaximized.
    } on PlatformException {
      // Ignore.
    }
    if (method == 'toggleMaximize') unawaited(_refreshMaximized());
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: NeonBellColors.surface.withValues(alpha: 0.92),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.10),
            Colors.white.withValues(alpha: 0.02),
            Colors.transparent,
          ],
          stops: const [0, 0.4, 1],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Native caption drag: moves the window, restores a
              // maximized window on drag, and keeps Aero snap.
              onPanStart: (_) => unawaited(_invoke('startDrag')),
              onDoubleTap: () => unawaited(_invoke('toggleMaximize')),
              child: Padding(
                padding: const EdgeInsets.only(left: 14),
                child: Row(
                  children: [
                    ValueListenableBuilder<Color>(
                      valueListenable: DynamicAccent.instance.accent,
                      builder: (_, accent, __) => Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.65),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'NEONBELL',
                      style: TextStyle(
                        color: NeonBellColors.onSurface,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.4,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'phonk only',
                      style: TextStyle(
                        color: NeonBellColors.neutral,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _TitleBarButton(
            icon: FluentIcons.line_horizontal_1_24_regular,
            tooltip: 'Minimize',
            onPressed: () => unawaited(_invoke('minimize')),
          ),
          _TitleBarButton(
            icon: _maximized
                ? FluentIcons.full_screen_minimize_16_regular
                : FluentIcons.square_16_regular,
            tooltip: _maximized ? 'Restore' : 'Maximize',
            onPressed: () => unawaited(_invoke('toggleMaximize')),
          ),
          _TitleBarButton(
            icon: FluentIcons.dismiss_16_regular,
            tooltip: 'Close',
            isClose: true,
            onPressed: () => unawaited(_invoke('close')),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

class _TitleBarButton extends StatefulWidget {
  const _TitleBarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isClose = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isClose;

  @override
  State<_TitleBarButton> createState() => _TitleBarButtonState();
}

class _TitleBarButtonState extends State<_TitleBarButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final background = !_hovered
        ? Colors.white.withValues(alpha: 0.06)
        : widget.isClose
        ? NeonBellColors.error.withValues(alpha: 0.85)
        : Colors.white.withValues(alpha: 0.16);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
      child: Tooltip(
        message: widget.tooltip,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Material(
            color: background,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: InkWell(
              onTap: widget.onPressed,
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 44,
                height: 32,
                child: Icon(
                  widget.icon,
                  size: 16,
                  color: NeonBellColors.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
