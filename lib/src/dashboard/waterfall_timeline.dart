// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/api_event.dart';
import '../utils/duration_formatter.dart';
import 'inspector_theme.dart';

/// Visual Network Waterfall Timeline displaying chronological request start
/// offsets, execution bars, parallel concurrency overlaps, and slow bottlenecks.
class InspectorWaterfallTimeline extends StatefulWidget {
  const InspectorWaterfallTimeline({
    super.key,
    required this.events,
    required this.availableScreens,
    required this.palette,
    required this.slowThreshold,
    required this.onSelect,
    this.selectedEventId,
  });

  final List<ApiEvent> events;
  final List<String> availableScreens;
  final InspectorPalette palette;
  final Duration slowThreshold;
  final ValueChanged<ApiEvent> onSelect;
  final String? selectedEventId;

  @override
  State<InspectorWaterfallTimeline> createState() =>
      _InspectorWaterfallTimelineState();
}

class _InspectorWaterfallTimelineState
    extends State<InspectorWaterfallTimeline> {
  String? _selectedScreen;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final activeScreen = _selectedScreen != null &&
            widget.availableScreens.contains(_selectedScreen)
        ? _selectedScreen
        : null;

    // Order chronologically (oldest first) for standard DevTools waterfall flow.
    final filtered = widget.events
        .where((e) => activeScreen == null || e.screenName == activeScreen)
        .toList()
        .reversed
        .toList(growable: false);

    if (filtered.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.view_timeline_outlined, size: 40, color: p.textMuted),
              const SizedBox(height: 10),
              Text(
                'No network timeline yet',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Trigger API calls to visualize parallel vs sequential network timing.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
            ],
          ),
        ),
      );
    }

    final now = DateTime.now();
    final timelineStart = filtered.first.timestamp;
    var maxEndMs = 1;

    final entries = <_TimelineEntry>[];
    for (final event in filtered) {
      final startMs = event.timestamp
          .difference(timelineStart)
          .inMilliseconds
          .clamp(0, 1 << 30);
      final durMs = event.duration?.inMilliseconds ??
          now.difference(event.timestamp).inMilliseconds.clamp(1, 30000);
      final endMs = startMs + (durMs <= 0 ? 1 : durMs);
      if (endMs > maxEndMs) maxEndMs = endMs;
      entries.add(
        _TimelineEntry(
          event: event,
          startMs: startMs,
          durationMs: durMs <= 0 ? 1 : durMs,
          endMs: endMs,
        ),
      );
    }

    final maxParallel = _computeMaxConcurrency(entries);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Top filter + summary toolbar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                if (widget.availableScreens.isNotEmpty) ...<Widget>[
                  Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: activeScreen != null
                          ? p.purple.withValues(alpha: 0.16)
                          : p.surfaceElevated,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: activeScreen != null ? p.purple : p.border,
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        value: activeScreen,
                        dropdownColor: p.surface,
                        style: TextStyle(fontSize: 11, color: p.textPrimary),
                        iconSize: 16,
                        items: <DropdownMenuItem<String?>>[
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              'All Screens',
                              style: TextStyle(color: p.textSecondary),
                            ),
                          ),
                          ...widget.availableScreens.map(
                            (s) => DropdownMenuItem<String?>(
                              value: s,
                              child: Text(s),
                            ),
                          ),
                        ],
                        onChanged: (val) =>
                            setState(() => _selectedScreen = val),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                _SummaryTag(
                  icon: Icons.swap_vert,
                  text: '${entries.length} calls',
                  color: p.accent,
                  palette: p,
                ),
                const SizedBox(width: 6),
                _SummaryTag(
                  icon: Icons.timelapse,
                  text:
                      'Span: ${DurationFormatter.formatDuration(Duration(milliseconds: maxEndMs))}',
                  color: p.teal,
                  palette: p,
                ),
                const SizedBox(width: 6),
                _SummaryTag(
                  icon: Icons.call_split_rounded,
                  text: 'Max Parallel: $maxParallel',
                  color: p.purple,
                  palette: p,
                ),
              ],
            ),
          ),
        ),
        // Time-axis ruler
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: p.surfaceElevated,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              _AxisLabel('0ms', p),
              _AxisLabel(
                DurationFormatter.formatDuration(
                  Duration(milliseconds: (maxEndMs * 0.25).round()),
                ),
                p,
              ),
              _AxisLabel(
                DurationFormatter.formatDuration(
                  Duration(milliseconds: (maxEndMs * 0.5).round()),
                ),
                p,
              ),
              _AxisLabel(
                DurationFormatter.formatDuration(
                  Duration(milliseconds: (maxEndMs * 0.75).round()),
                ),
                p,
              ),
              _AxisLabel(
                DurationFormatter.formatDuration(
                  Duration(milliseconds: maxEndMs),
                ),
                p,
              ),
            ],
          ),
        ),
        // Virtualized waterfall rows
        Expanded(
          child: ListView.separated(
            itemCount: entries.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              color: p.border.withValues(alpha: 0.5),
            ),
            itemBuilder: (context, index) {
              final entry = entries[index];
              return _WaterfallRow(
                entry: entry,
                totalSpanMs: maxEndMs,
                selected: entry.event.id == widget.selectedEventId,
                slowThreshold: widget.slowThreshold,
                palette: p,
                onTap: () => widget.onSelect(entry.event),
              );
            },
          ),
        ),
      ],
    );
  }

  static int _computeMaxConcurrency(List<_TimelineEntry> entries) {
    final points = <(int, int)>[];
    for (final e in entries) {
      points.add((e.startMs, 1));
      points.add((e.endMs, -1));
    }
    points.sort((a, b) {
      final cmp = a.$1.compareTo(b.$1);
      return cmp != 0 ? cmp : a.$2.compareTo(b.$2);
    });
    var active = 0;
    var best = 0;
    for (final pt in points) {
      active += pt.$2;
      if (active > best) best = active;
    }
    return best;
  }
}

class _WaterfallRow extends StatelessWidget {
  const _WaterfallRow({
    required this.entry,
    required this.totalSpanMs,
    required this.selected,
    required this.slowThreshold,
    required this.palette,
    required this.onTap,
  });

  final _TimelineEntry entry;
  final int totalSpanMs;
  final bool selected;
  final Duration slowThreshold;
  final InspectorPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final event = entry.event;
    final isSlow = event.isSlow(slowThreshold);
    final barColor = event.isMocked
        ? p.purple
        : event.isError
            ? p.error
            : isSlow || event.isDuplicate
                ? p.warning
                : event.isPending
                    ? p.accent
                    : p.success;
    final methodColor = event.isGraphQl ? p.teal : p.methodColor(event.method);

    return InkWell(
      onTap: onTap,
      child: Container(
        color: selected ? p.accent.withValues(alpha: 0.12) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: methodColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    event.isGraphQl ? 'GQL' : event.method,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: methodColor,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    event.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '@+${DurationFormatter.formatDuration(Duration(milliseconds: entry.startMs))} • '
                  '${DurationFormatter.formatDuration(event.duration)}',
                  style: InspectorPalette.monoStyle.copyWith(
                    fontSize: 10.5,
                    color: isSlow ? p.warning : p.textMuted,
                    fontWeight: isSlow ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  event.isPending
                      ? '...'
                      : (event.statusCode?.toString() ?? 'ERR'),
                  style: InspectorPalette.monoStyle.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: p.statusColor(event),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Gantt Waterfall bar track
            SizedBox(
              height: 14,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final totalW = constraints.maxWidth;
                  final safeSpan = totalSpanMs <= 0 ? 1 : totalSpanMs;
                  final leftPx = (entry.startMs / safeSpan) * totalW;
                  final rawBarW = (entry.durationMs / safeSpan) * totalW;
                  final barW =
                      rawBarW.clamp(6.0, (totalW - leftPx).clamp(6.0, totalW));
                  final clampedLeft = leftPx.clamp(0.0, totalW - barW);

                  return Stack(
                    children: <Widget>[
                      Container(
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      for (final frac in const <double>[0.25, 0.5, 0.75])
                        Positioned(
                          left: totalW * frac,
                          top: 0,
                          bottom: 0,
                          child: Container(
                            width: 1,
                            color: p.border.withValues(alpha: 0.45),
                          ),
                        ),
                      Positioned(
                        left: clampedLeft,
                        top: 2,
                        bottom: 2,
                        width: barW,
                        child: Container(
                          decoration: BoxDecoration(
                            color: barColor.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineEntry {
  const _TimelineEntry({
    required this.event,
    required this.startMs,
    required this.durationMs,
    required this.endMs,
  });

  final ApiEvent event;
  final int startMs;
  final int durationMs;
  final int endMs;
}

class _AxisLabel extends StatelessWidget {
  const _AxisLabel(this.text, this.p);

  final String text;
  final InspectorPalette p;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: InspectorPalette.monoStyle.copyWith(
        fontSize: 9.5,
        color: p.textMuted,
      ),
    );
  }
}

class _SummaryTag extends StatelessWidget {
  const _SummaryTag({
    required this.icon,
    required this.text,
    required this.color,
    required this.palette,
  });

  final IconData icon;
  final String text;
  final Color color;
  final InspectorPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: InspectorPalette.monoStyle.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
