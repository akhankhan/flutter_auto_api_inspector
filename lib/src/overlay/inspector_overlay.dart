// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/api_inspector.dart';
import '../dashboard/floating_button.dart';
import '../dashboard/inspector_dashboard.dart';
import '../dashboard/inspector_theme.dart';
import 'overlay_controller.dart';

/// Root wrapper widget that renders the draggable floating API Inspector button
/// and the responsive In-App Inspector Dashboard above your application UI.
///
/// Recommended integration via `MaterialApp.builder`:
/// ```dart
/// MaterialApp(
///   builder: ApiInspector.builder,
///   navigatorObservers: [ApiInspector.navigatorObserver],
///   home: const HomeScreen(),
/// );
/// ```
class ApiInspectorOverlay extends StatefulWidget {
  const ApiInspectorOverlay({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<ApiInspectorOverlay> createState() => _ApiInspectorOverlayState();
}

class _ApiInspectorOverlayState extends State<ApiInspectorOverlay> {
  final OverlayController _overlayController = OverlayController();

  @override
  void dispose() {
    _overlayController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = ApiInspector.config;
    // Zero-overhead passthrough when inspector or dashboard is disabled.
    if (!config.enabled || !config.enableDashboard) {
      return widget.child;
    }

    final controller = ApiInspector.controller;
    final listenable = Listenable.merge(<Listenable>[
      controller,
      _overlayController,
    ]);

    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(
            constraints.maxWidth.isFinite ? constraints.maxWidth : 400,
            constraints.maxHeight.isFinite ? constraints.maxHeight : 800,
          );
          final isDesktopWide = size.width >= 960;

          return Stack(
            children: <Widget>[
              Positioned.fill(child: widget.child),
              ListenableBuilder(
                listenable: listenable,
                builder: (context, _) {
                  final palette = InspectorPalette.of(controller.darkMode);
                  final isOpen = controller.isOpen;
                  final isMinimized = controller.isMinimized;
                  final showFab =
                      ApiInspector.config.showFloatingButton && !isOpen;

                  return Stack(
                    children: <Widget>[
                      // Draggable floating trigger when dashboard is closed
                      if (showFab)
                        Builder(
                          builder: (context) {
                            final pos =
                                _overlayController.resolvePosition(size);
                            return Positioned(
                              left: pos.dx,
                              top: pos.dy,
                              child: InspectorFloatingButton(
                                palette: palette,
                                onTap: controller.open,
                                onPanUpdate: (details) => _overlayController
                                    .updatePosition(details.delta, size),
                                onPanEnd: (_) =>
                                    _overlayController.snapToEdge(size),
                              ),
                            );
                          },
                        ),

                      // Minimized restore pill bar (live reactive to new API events)
                      if (isOpen && isMinimized)
                        Positioned(
                          right: 14,
                          bottom: 24,
                          child: ListenableBuilder(
                            listenable: Listenable.merge(<Listenable>[
                              ApiInspector.storage,
                              ApiInspector.isPausedNotifier,
                            ]),
                            builder: (context, _) {
                              final storage = ApiInspector.storage;
                              final totalCount = storage.eventCount;
                              final failedCount = storage.failedCount;
                              final countLabel = failedCount > 0
                                  ? '$totalCount • $failedCount!'
                                  : '$totalCount';
                              return Material(
                                color: Colors.transparent,
                                elevation: 8,
                                borderRadius: BorderRadius.circular(24),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.surface,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                      color: failedCount > 0
                                          ? palette.error
                                          : palette.accent,
                                      width: 1.4,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      InkWell(
                                        onTap: controller.restore,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: <Widget>[
                                            Icon(
                                              Icons.radar,
                                              size: 16,
                                              color: failedCount > 0
                                                  ? palette.error
                                                  : palette.accent,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              'Restore Inspector ($countLabel)',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: palette.textPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: controller.close,
                                        child: Icon(
                                          Icons.close,
                                          size: 16,
                                          color: palette.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),

                      // Active Inspector Dashboard (docked side panel on wide
                      // Web/Desktop so the host app stays interactive on the
                      // left; full screen on mobile or when expanded).
                      if (isOpen && !isMinimized)
                        _buildPanelPositioned(
                          isDesktopWide: isDesktopWide,
                          expandedFullScreen:
                              _overlayController.expandedFullScreen,
                          palette: palette,
                          size: size,
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPanelPositioned({
    required bool isDesktopWide,
    required bool expandedFullScreen,
    required InspectorPalette palette,
    required Size size,
  }) {
    final dashboard = RepaintBoundary(
      child: HeroControllerScope.none(
        child: Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, __, ___) => ListenableBuilder(
              listenable: _overlayController,
              builder: (_, __) => InspectorDashboard(
                onClose: ApiInspector.closeDashboard,
                onMinimize: ApiInspector.controller.minimize,
                isExpandedFullScreen: isDesktopWide
                    ? _overlayController.expandedFullScreen
                    : null,
                onToggleExpandFullScreen: isDesktopWide
                    ? _overlayController.toggleExpandedFullScreen
                    : null,
              ),
            ),
          ),
        ),
      ),
    );

    if (!isDesktopWide || expandedFullScreen) {
      return Positioned.fill(child: dashboard);
    }

    final panelWidth = (size.width * 0.54).clamp(520.0, 920.0);
    return Positioned(
      top: 0,
      right: 0,
      bottom: 0,
      width: panelWidth,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: palette.border, width: 1.5)),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(-6, 0),
            ),
          ],
        ),
        child: dashboard,
      ),
    );
  }
}
