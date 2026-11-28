// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/api_error.dart';
import '../models/api_event.dart';
import '../utils/duration_formatter.dart';
import '../utils/json_formatter.dart';
import 'inspector_theme.dart';

/// Virtualized list of captured [ApiEvent] tiles.
class InspectorRequestList extends StatelessWidget {
  const InspectorRequestList({
    super.key,
    required this.events,
    required this.palette,
    required this.slowThreshold,
    required this.onSelect,
    this.selectedEventId,
    this.showScreenBadge = true,
    this.emptyTitle = 'No API requests captured yet',
    this.emptySubtitle =
        'Navigate screens and trigger network calls to inspect them live.',
  });

  final List<ApiEvent> events;
  final InspectorPalette palette;
  final Duration slowThreshold;
  final ValueChanged<ApiEvent> onSelect;
  final String? selectedEventId;
  final bool showScreenBadge;
  final String emptyTitle;
  final String emptySubtitle;

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.wifi_tethering_off,
                  size: 40, color: palette.textMuted),
              const SizedBox(height: 10),
              Text(
                emptyTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                emptySubtitle,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: palette.textMuted),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: events.length,
      separatorBuilder: (_, __) => Divider(
        height: 1,
        color: palette.border.withValues(alpha: 0.6),
      ),
      itemBuilder: (context, index) {
        final event = events[index];
        return InspectorRequestTile(
          event: event,
          palette: palette,
          slowThreshold: slowThreshold,
          selected: event.id == selectedEventId,
          showScreenBadge: showScreenBadge,
          onTap: () => onSelect(event),
        );
      },
    );
  }
}

/// Compact, high-information row representing a single [ApiEvent].
class InspectorRequestTile extends StatelessWidget {
  const InspectorRequestTile({
    super.key,
    required this.event,
    required this.palette,
    required this.slowThreshold,
    required this.onTap,
    this.selected = false,
    this.showScreenBadge = true,
  });

  final ApiEvent event;
  final InspectorPalette palette;
  final Duration slowThreshold;
  final VoidCallback onTap;
  final bool selected;
  final bool showScreenBadge;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final statusColor = p.statusColor(event);
    final methodColor = p.methodColor(event.method);
    final isSlow = event.isSlow(slowThreshold);

    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color:
              selected ? p.accent.withValues(alpha: 0.12) : Colors.transparent,
          border: Border(
            left: BorderSide(
              color: selected ? p.accent : statusColor,
              width: selected ? 4 : 3,
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: methodColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    event.method,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: methodColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    event.request.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    event.isPending
                        ? '...'
                        : event.isCancelled
                            ? 'CANCEL'
                            : (event.statusCode?.toString() ?? 'ERR'),
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (showScreenBadge)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: p.purple.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      event.screenName,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: p.purple,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (event.isPrefetched)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: p.teal.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Prefetched from ${event.triggeredFromScreen}',
                      style: TextStyle(
                        fontSize: 10,
                        color: p.teal,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (event.caller != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.code_rounded, size: 11, color: p.accent),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            event.caller!.badgeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: InspectorPalette.monoStyle.copyWith(
                              fontSize: 10,
                              color: p.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (event.caller?.uiDisplayLabel != null &&
                    event.caller!.uiDisplayLabel != event.caller!.displayLabel)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: p.border.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Text(
                      'UI: ${event.caller!.uiDisplayLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 9.5,
                        color: p.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                Text(
                  event.error != null
                      ? event.error!.category.label
                      : event.request.host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: event.error != null ? p.error : p.textMuted,
                  ),
                ),
                if (isSlow) Icon(Icons.speed, size: 12, color: p.warning),
                Text(
                  DurationFormatter.formatDuration(event.duration),
                  style: InspectorPalette.monoStyle.copyWith(
                    fontSize: 11,
                    color: isSlow ? p.warning : p.textSecondary,
                    fontWeight: isSlow ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
                if (event.response?.sizeBytes != null)
                  Text(
                    JsonFormatter.formatBytes(event.response!.sizeBytes),
                    style: TextStyle(fontSize: 10.5, color: p.textMuted),
                  ),
                Text(
                  DurationFormatter.formatTime(event.timestamp),
                  style: TextStyle(fontSize: 10.5, color: p.textMuted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
