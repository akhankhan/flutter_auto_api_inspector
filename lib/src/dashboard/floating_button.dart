// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/api_inspector.dart';
import 'inspector_theme.dart';

/// Compact, draggable floating debug trigger reading O(1) counters from
/// [ApiInspector.storage] (ignores console log bursts completely).
class InspectorFloatingButton extends StatelessWidget {
  const InspectorFloatingButton({
    super.key,
    required this.palette,
    required this.onTap,
    required this.onPanUpdate,
    required this.onPanEnd,
  });

  final InspectorPalette palette;
  final VoidCallback onTap;
  final GestureDragUpdateCallback onPanUpdate;
  final GestureDragEndCallback onPanEnd;

  @override
  Widget build(BuildContext context) {
    final listenable = Listenable.merge(<Listenable>[
      ApiInspector.storage,
      ApiInspector.isPausedNotifier,
    ]);

    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) {
          final storage = ApiInspector.storage;
          final total = storage.eventCount;
          final failed = storage.failedCount;
          final pending = storage.pendingCount;
          final paused = ApiInspector.isPaused;
          final p = palette;

          final borderColor = paused
              ? p.warning
              : failed > 0
                  ? p.error
                  : pending > 0
                      ? p.accent
                      : p.border;

          return GestureDetector(
            onTap: onTap,
            onPanUpdate: onPanUpdate,
            onPanEnd: onPanEnd,
            child: Material(
              color: Colors.transparent,
              elevation: 8,
              shadowColor: Colors.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: p.surface.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: borderColor, width: 1.4),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (pending > 0 && !paused)
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.accent,
                        ),
                      )
                    else
                      Icon(
                        paused ? Icons.pause_circle_filled : Icons.radar,
                        size: 16,
                        color: paused
                            ? p.warning
                            : failed > 0
                                ? p.error
                                : p.accent,
                      ),
                    const SizedBox(width: 6),
                    Text(
                      'API',
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: (failed > 0 ? p.error : p.accent)
                            .withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        failed > 0 ? '$total • $failed!' : '$total',
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: failed > 0 ? p.error : p.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
