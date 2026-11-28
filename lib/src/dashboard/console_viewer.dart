// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/console_log_entry.dart';
import '../utils/duration_formatter.dart';
import 'inspector_theme.dart';

/// Live In-App Debug Console displaying structured API logs, screen navigation
/// events, `print()` / `debugPrint()` output, and captured Flutter errors.
class InspectorConsoleViewer extends StatefulWidget {
  const InspectorConsoleViewer({
    super.key,
    required this.logs,
    required this.palette,
    required this.searchQuery,
    required this.levelFilter,
    required this.autoScroll,
    required this.onSearchChanged,
    required this.onLevelFilterChanged,
    required this.onToggleAutoScroll,
    required this.onClear,
    this.onInspectEvent,
  });

  final List<ConsoleLogEntry> logs;
  final InspectorPalette palette;
  final String searchQuery;
  final ConsoleLogLevel? levelFilter;
  final bool autoScroll;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<ConsoleLogLevel?> onLevelFilterChanged;
  final VoidCallback onToggleAutoScroll;
  final VoidCallback onClear;
  final ValueChanged<String>? onInspectEvent;

  @override
  State<InspectorConsoleViewer> createState() => _InspectorConsoleViewerState();
}

class _InspectorConsoleViewerState extends State<InspectorConsoleViewer> {
  late final TextEditingController _searchController;
  final ScrollController _scrollController = ScrollController();
  bool _copiedAll = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.searchQuery);
    if (widget.autoScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant InspectorConsoleViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchQuery != _searchController.text) {
      _searchController.text = widget.searchQuery;
    }
    if (widget.autoScroll && widget.logs.length != oldWidget.logs.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  List<ConsoleLogEntry> _filteredLogs() {
    final query = widget.searchQuery.trim().toLowerCase();
    return widget.logs.where((entry) {
      if (widget.levelFilter != null && entry.level != widget.levelFilter) {
        return false;
      }
      if (query.isNotEmpty) {
        final inMsg = entry.message.toLowerCase().contains(query);
        final inTag = entry.tag.toLowerCase().contains(query);
        final inScreen = (entry.screenName ?? '').toLowerCase().contains(query);
        if (!inMsg && !inTag && !inScreen) return false;
      }
      return true;
    }).toList(growable: false);
  }

  Future<void> _copyAll(List<ConsoleLogEntry> entries) async {
    final text = entries.map((e) {
      final time = DurationFormatter.formatTime(e.timestamp);
      final screen = e.screenName != null ? ' (${e.screenName})' : '';
      return '[$time] [${e.level.label}] [${e.tag}]$screen\n${e.message}';
    }).join('\n\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copiedAll = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedAll = false);
    });
  }

  Color _levelColor(ConsoleLogLevel level, InspectorPalette p) {
    switch (level) {
      case ConsoleLogLevel.api:
        return p.accent;
      case ConsoleLogLevel.debug:
        return p.teal;
      case ConsoleLogLevel.info:
        return p.success;
      case ConsoleLogLevel.warning:
        return p.warning;
      case ConsoleLogLevel.error:
        return p.error;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final filtered = _filteredLogs();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Console toolbar
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: SizedBox(
                      height: 34,
                      child: TextField(
                        controller: _searchController,
                        style: TextStyle(color: p.textPrimary, fontSize: 12),
                        decoration: InputDecoration(
                          hintText: 'Filter console output...',
                          prefixIcon: Icon(Icons.terminal,
                              size: 16, color: p.textMuted),
                          suffixIcon: widget.searchQuery.isNotEmpty
                              ? IconButton(
                                  padding: EdgeInsets.zero,
                                  icon: Icon(
                                    Icons.close,
                                    size: 14,
                                    color: p.textMuted,
                                  ),
                                  onPressed: () {
                                    _searchController.clear();
                                    widget.onSearchChanged('');
                                  },
                                )
                              : null,
                        ),
                        onChanged: widget.onSearchChanged,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: widget.autoScroll
                        ? 'Auto-scroll ON'
                        : 'Auto-scroll OFF',
                    icon: Icon(
                      Icons.vertical_align_bottom,
                      size: 18,
                      color: widget.autoScroll ? p.accent : p.textMuted,
                    ),
                    onPressed: widget.onToggleAutoScroll,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _copiedAll ? 'Copied' : 'Copy visible logs',
                    icon: Icon(
                      _copiedAll ? Icons.check : Icons.copy_all,
                      size: 18,
                      color: _copiedAll ? p.success : p.textSecondary,
                    ),
                    onPressed:
                        filtered.isEmpty ? null : () => _copyAll(filtered),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Clear Console',
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: p.error,
                    ),
                    onPressed: widget.logs.isEmpty ? null : widget.onClear,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    _LevelChip(
                      label: 'All (${widget.logs.length})',
                      selected: widget.levelFilter == null,
                      color: p.accent,
                      palette: p,
                      onTap: () => widget.onLevelFilterChanged(null),
                    ),
                    const SizedBox(width: 6),
                    for (final level in ConsoleLogLevel.values) ...<Widget>[
                      _LevelChip(
                        label: level.label,
                        selected: widget.levelFilter == level,
                        color: _levelColor(level, p),
                        palette: p,
                        onTap: () => widget.onLevelFilterChanged(level),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        // Terminal output body
        Expanded(
          child: Container(
            color: p.codeBackground,
            child: filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.terminal_rounded,
                          size: 36,
                          color: p.textMuted,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Debug Console is empty',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'API logs, debugPrint(), print(), and Flutter errors appear here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.textMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      color: p.border.withValues(alpha: 0.35),
                    ),
                    itemBuilder: (context, index) {
                      final entry = filtered[index];
                      final color = _levelColor(entry.level, p);
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Text(
                                  DurationFormatter.formatTime(entry.timestamp),
                                  style: InspectorPalette.monoStyle.copyWith(
                                    fontSize: 10.5,
                                    color: p.textMuted,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    entry.tag,
                                    style: InspectorPalette.monoStyle.copyWith(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: color,
                                    ),
                                  ),
                                ),
                                if (entry.screenName != null) ...<Widget>[
                                  const SizedBox(width: 6),
                                  Text(
                                    entry.screenName!,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: p.purple,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                                const Spacer(),
                                if (entry.relatedEventId != null &&
                                    widget.onInspectEvent != null)
                                  InkWell(
                                    onTap: () => widget
                                        .onInspectEvent!(entry.relatedEventId!),
                                    borderRadius: BorderRadius.circular(4),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Text(
                                            'Inspect',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: p.accent,
                                            ),
                                          ),
                                          Icon(
                                            Icons.chevron_right,
                                            size: 14,
                                            color: p.accent,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              entry.message,
                              style: InspectorPalette.monoStyle.copyWith(
                                fontSize: 11.5,
                                height: 1.4,
                                color: entry.level == ConsoleLogLevel.error
                                    ? p.error
                                    : p.textPrimary,
                              ),
                            ),
                            if (entry.stackTrace != null &&
                                entry.stackTrace!.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 4),
                              Text(
                                entry.stackTrace!,
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                                style: InspectorPalette.monoStyle.copyWith(
                                  fontSize: 10.5,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _LevelChip extends StatelessWidget {
  const _LevelChip({
    required this.label,
    required this.selected,
    required this.color,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final InspectorPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.18)
              : palette.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: selected ? color : palette.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? color : palette.textSecondary,
          ),
        ),
      ),
    );
  }
}
