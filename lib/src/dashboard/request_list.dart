// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/api_error.dart';
import '../models/api_event.dart';
import '../models/graphql_info.dart';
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
    final isGraphQl = event.isGraphQl;
    final gqlType = event.graphQl?.operationType;
    final methodColor = isGraphQl
        ? (gqlType == GraphQlOperationType.mutation
            ? p.purple
            : gqlType == GraphQlOperationType.subscription
                ? p.warning
                : p.teal)
        : p.methodColor(event.method);
    final badgeText = isGraphQl ? 'GQL' : event.method;
    final isSlow = event.isSlow(slowThreshold);

    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color:
              selected ? p.accent.withValues(alpha: 0.12) : Colors.transparent,
          border: Border(
            left: BorderSide(
              color: selected
                  ? p.accent
                  : (event.isDuplicate && !event.isError
                      ? p.warning
                      : statusColor),
              width: selected ? 4 : 3,
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // Row 1: Method + Endpoint Path + Duration + Status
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
                    badgeText,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: methodColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    event.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (isSlow) ...<Widget>[
                  Icon(Icons.speed, size: 13, color: p.warning),
                  const SizedBox(width: 3),
                ],
                Text(
                  DurationFormatter.formatDuration(event.duration),
                  style: InspectorPalette.monoStyle.copyWith(
                    fontSize: 11,
                    color: isSlow ? p.warning : p.textSecondary,
                    fontWeight: isSlow ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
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
            const SizedBox(height: 7),

            // Row 2: Clean, human-readable Source Origin strip (UI Screen › Controller.method()  file:line)
            if (showScreenBadge || event.caller != null)
              _buildReadableOriginStrip(p),

            const SizedBox(height: 6),

            // Row 3: Subtle network metadata (Duplicate/Replayed/Prefetch badges, Host/Error, Size, Time)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (event.isMocked)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: p.purple.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                      border:
                          Border.all(color: p.purple.withValues(alpha: 0.55)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.science_outlined,
                          size: 10.5,
                          color: p.purple,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          event.mockInfo!.summaryBadge,
                          style: TextStyle(
                            fontSize: 10,
                            color: p.purple,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (event.isDuplicate)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: p.warning.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                      border:
                          Border.all(color: p.warning.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.content_copy_rounded,
                          size: 10.5,
                          color: p.warning,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            '${event.duplicateInfo!.badgeLabel} • +${DurationFormatter.formatDuration(event.duplicateInfo!.deltaFromPrevious)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              color: p.warning,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (event.isReplayed)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border:
                          Border.all(color: p.accent.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.replay_rounded, size: 10.5, color: p.accent),
                        const SizedBox(width: 3),
                        Text(
                          'Replayed',
                          style: TextStyle(
                            fontSize: 10,
                            color: p.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (isGraphQl && event.graphQl!.hasErrors)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: p.error.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.error.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(Icons.error_outline, size: 10.5, color: p.error),
                        const SizedBox(width: 3),
                        Text(
                          'GQL Error (${event.graphQl!.graphQlErrors.length})',
                          style: TextStyle(
                            fontSize: 10,
                            color: p.error,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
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
                Text(
                  event.error != null
                      ? event.error!.category.label
                      : (isGraphQl
                          ? '${event.request.host}${event.request.path}'
                          : event.request.host),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: event.error != null ? p.error : p.textMuted,
                  ),
                ),
                if (event.response?.sizeBytes != null)
                  Text(
                    '• ${JsonFormatter.formatBytes(event.response!.sizeBytes)}',
                    style: TextStyle(fontSize: 10.5, color: p.textMuted),
                  ),
                Text(
                  '• ${DurationFormatter.formatTime(event.timestamp)}',
                  style: TextStyle(fontSize: 10.5, color: p.textMuted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReadableOriginStrip(InspectorPalette p) {
    final caller = event.caller;
    final isStartup = event.screenName == 'AppStartup';
    final uiScreenLabel =
        caller?.uiFrame?.cleanClassName.isNotEmpty == true && isStartup
            ? caller!.uiFrame!.cleanClassName
            : event.screenName;

    String? callerMethodLabel;
    if (caller != null) {
      final cls = caller.primary.cleanClassName;
      final fn = caller.primary.methodName;
      if (cls.isNotEmpty && cls == uiScreenLabel && fn.isNotEmpty) {
        callerMethodLabel = '$fn()';
      } else if (fn.isNotEmpty && cls.isNotEmpty) {
        callerMethodLabel = '$cls.$fn()';
      } else {
        callerMethodLabel = caller.displayLabel;
      }
    }

    final fileLoc = caller?.shortLocation ?? '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: p.surfaceElevated.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.border.withValues(alpha: 0.65)),
      ),
      child: Wrap(
        spacing: 5,
        runSpacing: 3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          if (showScreenBadge) ...<Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  isStartup
                      ? Icons.rocket_launch_outlined
                      : Icons.phone_iphone_rounded,
                  size: 12,
                  color: isStartup ? p.teal : p.purple,
                ),
                const SizedBox(width: 4),
                Text(
                  uiScreenLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isStartup ? p.teal : p.purple,
                  ),
                ),
              ],
            ),
          ],
          if (showScreenBadge && callerMethodLabel != null)
            Icon(Icons.chevron_right, size: 14, color: p.textMuted),
          if (callerMethodLabel != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.bolt_rounded, size: 13, color: p.accent),
                const SizedBox(width: 2),
                Flexible(
                  child: Text(
                    callerMethodLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          if (fileLoc.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: p.background.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                fileLoc,
                style: InspectorPalette.monoStyle.copyWith(
                  fontSize: 10,
                  color: p.textMuted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
