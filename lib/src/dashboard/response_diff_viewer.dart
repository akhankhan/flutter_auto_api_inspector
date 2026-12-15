import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/api_event.dart';
import '../utils/duration_formatter.dart';
import '../utils/json_diff.dart';
import '../utils/json_formatter.dart';
import 'inspector_theme.dart';

/// Interactive Response Diff Viewer allowing developers to compare any two
/// captured [ApiEvent] responses (auto-pairing the same REST endpoint or
/// GraphQL operation) with color-highlighted Added, Removed, and Changed JSON
/// fields plus status, latency, and size deltas.
class InspectorResponseDiffViewer extends StatefulWidget {
  const InspectorResponseDiffViewer({
    super.key,
    required this.initialEvent,
    required this.allEvents,
    required this.palette,
    this.initialCompareEvent,
  });

  final ApiEvent initialEvent;
  final List<ApiEvent> allEvents;
  final InspectorPalette palette;
  final ApiEvent? initialCompareEvent;

  @override
  State<InspectorResponseDiffViewer> createState() =>
      _InspectorResponseDiffViewerState();
}

class _InspectorResponseDiffViewerState
    extends State<InspectorResponseDiffViewer> {
  final TextEditingController _searchController = TextEditingController();

  late List<ApiEvent> _orderedCandidates;
  late ApiEvent _beforeEvent;
  ApiEvent? _afterEvent;

  late JsonDiffResult _diffResult;
  bool _changesOnly = true;
  JsonDiffKind? _kindFilter;
  String _searchQuery = '';
  String? _copiedHint;
  Timer? _copiedTimer;

  @override
  void initState() {
    super.initState();
    _initSelection();
    _recomputeDiff();
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _initSelection() {
    final target = widget.initialEvent;
    final others = widget.allEvents
        .where((e) => e.id != target.id)
        .toList(growable: false);

    // Prioritize same-endpoint (or same GraphQL operation) calls first.
    final sameEndpoint = <ApiEvent>[];
    final otherEndpoints = <ApiEvent>[];
    for (final e in others) {
      if (e.endpointKey == target.endpointKey) {
        sameEndpoint.add(e);
      } else {
        otherEndpoints.add(e);
      }
    }

    _orderedCandidates = <ApiEvent>[
      target,
      ...sameEndpoint,
      ...otherEndpoints,
    ];

    ApiEvent? peer = widget.initialCompareEvent;
    if (peer == null && target.isReplayed) {
      for (final e in others) {
        if (e.id == target.replayedFromEventId) {
          peer = e;
          break;
        }
      }
    }
    if (peer == null && target.isDuplicate) {
      for (final e in others) {
        if (e.id == target.duplicateInfo!.previousEventId ||
            e.id == target.duplicateInfo!.firstEventId) {
          peer = e;
          break;
        }
      }
    }
    peer ??= sameEndpoint.isNotEmpty
        ? sameEndpoint.first
        : (otherEndpoints.isNotEmpty ? otherEndpoints.first : null);

    if (peer == null) {
      _beforeEvent = target;
      _afterEvent = null;
      return;
    }

    // Order chronologically so older = Before (A) and newer = After (B).
    if (peer.timestamp.isBefore(target.timestamp) ||
        (peer.timestamp.isAtSameMomentAs(target.timestamp) &&
            peer.id.compareTo(target.id) < 0)) {
      _beforeEvent = peer;
      _afterEvent = target;
    } else {
      _beforeEvent = target;
      _afterEvent = peer;
    }
  }

  void _recomputeDiff() {
    if (_afterEvent == null) {
      _diffResult = const JsonDiffResult(
        entries: <JsonDiffEntry>[],
        addedCount: 0,
        removedCount: 0,
        changedCount: 0,
        unchangedCount: 0,
      );
      return;
    }
    _diffResult = JsonDiffEngine.compare(
      _beforeEvent.responseBody,
      _afterEvent!.responseBody,
    );
  }

  void _swapEvents() {
    final after = _afterEvent;
    if (after == null) return;
    setState(() {
      _afterEvent = _beforeEvent;
      _beforeEvent = after;
      _recomputeDiff();
    });
  }

  void _selectBefore(String? id) {
    if (id == null) return;
    final found = _findById(id);
    if (found == null || found.id == _beforeEvent.id) return;
    setState(() {
      _beforeEvent = found;
      _recomputeDiff();
    });
  }

  void _selectAfter(String? id) {
    if (id == null) return;
    final found = _findById(id);
    if (found == null || found.id == _afterEvent?.id) return;
    setState(() {
      _afterEvent = found;
      _recomputeDiff();
    });
  }

  ApiEvent? _findById(String id) {
    for (final e in _orderedCandidates) {
      if (e.id == id) return e;
    }
    return null;
  }

  Future<void> _copyText(String text, String hint) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copiedHint = hint);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _copiedHint == hint) {
        setState(() => _copiedHint = null);
      }
    });
  }

  List<JsonDiffEntry> _filteredEntries() {
    final q = _searchQuery.trim().toLowerCase();
    return _diffResult.entries.where((entry) {
      if (_kindFilter != null && entry.kind != _kindFilter) {
        return false;
      }
      if (_changesOnly &&
          _kindFilter == null &&
          entry.kind == JsonDiffKind.unchanged) {
        return false;
      }
      if (q.isNotEmpty) {
        final inPath = entry.path.toLowerCase().contains(q);
        final inBefore = entry.beforeValue != null &&
            JsonDiffEngine.formatValue(entry.beforeValue)
                .toLowerCase()
                .contains(q);
        final inAfter = entry.afterValue != null &&
            JsonDiffEngine.formatValue(entry.afterValue)
                .toLowerCase()
                .contains(q);
        if (!inPath && !inBefore && !inAfter) return false;
      }
      return true;
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final visibleEntries = _filteredEntries();
    final sameEndpointCount = _orderedCandidates
        .where((e) => e.endpointKey == widget.initialEvent.endpointKey)
        .length;

    return Theme(
      data: p.toThemeData(),
      child: Material(
        color: p.background,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header bar
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(bottom: BorderSide(color: p.border)),
                ),
                child: Row(
                  children: <Widget>[
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Back',
                      icon: Icon(Icons.arrow_back,
                          size: 18, color: p.textPrimary),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Response Diff',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            sameEndpointCount > 1
                                ? '$sameEndpointCount calls for ${widget.initialEvent.displayTitle}'
                                : 'Compare any 2 captured responses',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    if (_afterEvent != null) ...<Widget>[
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Swap Before & After',
                        icon: Icon(
                          Icons.swap_horiz_rounded,
                          size: 19,
                          color: p.accent,
                        ),
                        onPressed: _swapEvents,
                      ),
                      const SizedBox(width: 4),
                      _SmallActionChip(
                        icon: _copiedHint == 'diff'
                            ? Icons.check
                            : Icons.copy_rounded,
                        label: _copiedHint == 'diff' ? 'Copied' : 'Copy Diff',
                        palette: p,
                        onTap: () => _copyText(
                          JsonDiffEngine.formatAsText(
                            _diffResult,
                            beforeEvent: _beforeEvent,
                            afterEvent: _afterEvent,
                            changesOnly: _changesOnly,
                          ),
                          'diff',
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              if (_afterEvent == null)
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.compare_arrows_rounded,
                            size: 40,
                            color: p.textMuted,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Need at least 2 calls to compare',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Trigger this endpoint again or tap "Replay" in Request Details to compare two responses side by side.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...<Widget>[
                // Event selector + metadata delta bar
                _buildSelectorCard(p),
                // Summary counters & search
                _buildFilterToolbar(p),
                if (_diffResult.isTruncated)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    color: p.warning.withValues(alpha: 0.14),
                    child: Text(
                      'Large response diff capped at ${_diffResult.entries.length} fields for smooth scrolling.',
                      style: TextStyle(fontSize: 11, color: p.warning),
                    ),
                  ),
                Expanded(
                  child: _buildDiffBody(p, visibleEntries),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSelectorCard(InspectorPalette p) {
    final after = _afterEvent!;
    final sameStatus = _beforeEvent.statusCode == after.statusCode;

    final dBefore = _beforeEvent.duration;
    final dAfter = after.duration;
    String? latencyDeltaText;
    Color latencyColor = p.textMuted;
    if (dBefore != null && dAfter != null) {
      final deltaMs = dAfter.inMilliseconds - dBefore.inMilliseconds;
      final sign = deltaMs > 0 ? '+' : '';
      latencyDeltaText =
          '${DurationFormatter.formatDuration(dBefore)} → ${DurationFormatter.formatDuration(dAfter)} ($sign${deltaMs}ms)';
      latencyColor = deltaMs < 0
          ? p.success
          : deltaMs > 0
              ? p.warning
              : p.textMuted;
    }

    final sizeA = _beforeEvent.response?.sizeBytes;
    final sizeB = after.response?.sizeBytes;
    String? sizeDeltaText;
    if (sizeA != null && sizeB != null) {
      final diffBytes = sizeB - sizeA;
      final sign = diffBytes > 0 ? '+' : '';
      sizeDeltaText =
          '${JsonFormatter.formatBytes(sizeA)} → ${JsonFormatter.formatBytes(sizeB)} ($sign${diffBytes}B)';
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 560;
          final pickerA = _EventPickerBox(
            badge: 'BEFORE (A)',
            badgeColor: p.error,
            selectedId: _beforeEvent.id,
            events: _orderedCandidates,
            referenceEndpointKey: widget.initialEvent.endpointKey,
            palette: p,
            onChanged: _selectBefore,
          );
          final pickerB = _EventPickerBox(
            badge: 'AFTER (B)',
            badgeColor: p.success,
            selectedId: after.id,
            events: _orderedCandidates,
            referenceEndpointKey: widget.initialEvent.endpointKey,
            palette: p,
            onChanged: _selectAfter,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (isWide)
                Row(
                  children: <Widget>[
                    Expanded(child: pickerA),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: p.textMuted,
                      ),
                    ),
                    Expanded(child: pickerB),
                  ],
                )
              else ...<Widget>[
                pickerA,
                const SizedBox(height: 6),
                pickerB,
              ],
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    _DeltaPill(
                      icon: Icons.http,
                      text:
                          'Status: ${_beforeEvent.statusCode ?? '-'} → ${after.statusCode ?? '-'}',
                      color: sameStatus ? p.textSecondary : p.warning,
                      palette: p,
                    ),
                    if (latencyDeltaText != null) ...<Widget>[
                      const SizedBox(width: 6),
                      _DeltaPill(
                        icon: Icons.timer_outlined,
                        text: latencyDeltaText,
                        color: latencyColor,
                        palette: p,
                      ),
                    ],
                    if (sizeDeltaText != null) ...<Widget>[
                      const SizedBox(width: 6),
                      _DeltaPill(
                        icon: Icons.data_usage,
                        text: sizeDeltaText,
                        color: p.teal,
                        palette: p,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFilterToolbar(InspectorPalette p) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            height: 34,
            child: TextField(
              controller: _searchController,
              style: TextStyle(color: p.textPrimary, fontSize: 12),
              decoration: InputDecoration(
                hintText: 'Filter by JSON path or value...',
                prefixIcon: Icon(Icons.search, size: 16, color: p.textMuted),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        padding: EdgeInsets.zero,
                        icon: Icon(Icons.close, size: 14, color: p.textMuted),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                _DiffFilterChip(
                  label: '+${_diffResult.addedCount} Added',
                  selected: _kindFilter == JsonDiffKind.added,
                  color: p.success,
                  palette: p,
                  onTap: () => setState(() {
                    _kindFilter = _kindFilter == JsonDiffKind.added
                        ? null
                        : JsonDiffKind.added;
                  }),
                ),
                const SizedBox(width: 6),
                _DiffFilterChip(
                  label: '-${_diffResult.removedCount} Removed',
                  selected: _kindFilter == JsonDiffKind.removed,
                  color: p.error,
                  palette: p,
                  onTap: () => setState(() {
                    _kindFilter = _kindFilter == JsonDiffKind.removed
                        ? null
                        : JsonDiffKind.removed;
                  }),
                ),
                const SizedBox(width: 6),
                _DiffFilterChip(
                  label: '~${_diffResult.changedCount} Changed',
                  selected: _kindFilter == JsonDiffKind.changed,
                  color: p.warning,
                  palette: p,
                  onTap: () => setState(() {
                    _kindFilter = _kindFilter == JsonDiffKind.changed
                        ? null
                        : JsonDiffKind.changed;
                  }),
                ),
                const SizedBox(width: 8),
                _DiffFilterChip(
                  label: _changesOnly
                      ? 'Changes Only'
                      : 'All (${_diffResult.entries.length})',
                  selected: _changesOnly && _kindFilter == null,
                  color: p.accent,
                  palette: p,
                  onTap: () => setState(() {
                    _kindFilter = null;
                    _changesOnly = !_changesOnly;
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiffBody(
    InspectorPalette p,
    List<JsonDiffEntry> visibleEntries,
  ) {
    if (_diffResult.isIdentical && _changesOnly && _kindFilter == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.check_circle_outline, size: 40, color: p.success),
              const SizedBox(height: 10),
              Text(
                'Responses are identical',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${_diffResult.unchangedCount} fields matched with zero differences.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
              if (_diffResult.unchangedCount > 0) ...<Widget>[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => setState(() => _changesOnly = false),
                  child: Text('Show all ${_diffResult.unchangedCount} fields'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (visibleEntries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No diff entries match the active filter.',
            style: TextStyle(fontSize: 12.5, color: p.textMuted),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: visibleEntries.length,
      separatorBuilder: (_, __) => Divider(
        height: 1,
        color: p.border.withValues(alpha: 0.5),
      ),
      itemBuilder: (context, index) {
        final entry = visibleEntries[index];
        return _DiffRowTile(
          entry: entry,
          palette: p,
          onCopy: () {
            final line = entry.kind == JsonDiffKind.changed
                ? '${entry.path}: ${JsonDiffEngine.formatValue(entry.beforeValue)} -> ${JsonDiffEngine.formatValue(entry.afterValue)}'
                : '${entry.kind.symbol} ${entry.path}: ${JsonDiffEngine.formatValue(entry.kind == JsonDiffKind.removed ? entry.beforeValue : entry.afterValue)}';
            _copyText(line, entry.path);
          },
        );
      },
    );
  }
}

class _DiffRowTile extends StatelessWidget {
  const _DiffRowTile({
    required this.entry,
    required this.palette,
    required this.onCopy,
  });

  final JsonDiffEntry entry;
  final InspectorPalette palette;
  final VoidCallback onCopy;

  Color _accentColor() {
    switch (entry.kind) {
      case JsonDiffKind.added:
        return palette.success;
      case JsonDiffKind.removed:
        return palette.error;
      case JsonDiffKind.changed:
        return palette.warning;
      case JsonDiffKind.unchanged:
        return palette.textMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final color = _accentColor();
    final bgTint = entry.kind == JsonDiffKind.unchanged
        ? Colors.transparent
        : color.withValues(alpha: 0.07);

    return InkWell(
      onTap: onCopy,
      child: Container(
        decoration: BoxDecoration(
          color: bgTint,
          border: Border(left: BorderSide(color: color, width: 3)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    entry.kind.symbol,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    entry.path,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  entry.kind.label.toUpperCase(),
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: color,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            if (entry.kind == JsonDiffKind.added)
              _ValueLine(
                prefix: '+',
                value: JsonDiffEngine.formatValue(entry.afterValue),
                color: p.success,
                palette: p,
              )
            else if (entry.kind == JsonDiffKind.removed)
              _ValueLine(
                prefix: '-',
                value: JsonDiffEngine.formatValue(entry.beforeValue),
                color: p.error,
                palette: p,
                strikeThrough: true,
              )
            else if (entry.kind == JsonDiffKind.changed) ...<Widget>[
              _ValueLine(
                prefix: '-',
                value: JsonDiffEngine.formatValue(entry.beforeValue),
                color: p.error,
                palette: p,
              ),
              const SizedBox(height: 3),
              _ValueLine(
                prefix: '+',
                value: JsonDiffEngine.formatValue(entry.afterValue),
                color: p.success,
                palette: p,
              ),
            ] else
              _ValueLine(
                prefix: '=',
                value: JsonDiffEngine.formatValue(entry.afterValue),
                color: p.textMuted,
                palette: p,
              ),
          ],
        ),
      ),
    );
  }
}

class _ValueLine extends StatelessWidget {
  const _ValueLine({
    required this.prefix,
    required this.value,
    required this.color,
    required this.palette,
    this.strikeThrough = false,
  });

  final String prefix;
  final String value;
  final Color color;
  final InspectorPalette palette;
  final bool strikeThrough;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        '$prefix $value',
        style: InspectorPalette.monoStyle.copyWith(
          fontSize: 11.5,
          color: color == palette.textMuted ? palette.textSecondary : color,
          decoration:
              strikeThrough ? TextDecoration.lineThrough : TextDecoration.none,
        ),
      ),
    );
  }
}

class _EventPickerBox extends StatelessWidget {
  const _EventPickerBox({
    required this.badge,
    required this.badgeColor,
    required this.selectedId,
    required this.events,
    required this.referenceEndpointKey,
    required this.palette,
    required this.onChanged,
  });

  final String badge;
  final Color badgeColor;
  final String selectedId;
  final List<ApiEvent> events;
  final String referenceEndpointKey;
  final InspectorPalette palette;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            badge,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: badgeColor,
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              isDense: true,
              value: events.any((e) => e.id == selectedId)
                  ? selectedId
                  : events.first.id,
              dropdownColor: p.surface,
              style: InspectorPalette.monoStyle.copyWith(
                fontSize: 11.5,
                color: p.textPrimary,
              ),
              items: events.map((e) {
                final isSame = e.endpointKey == referenceEndpointKey;
                final statusStr =
                    e.statusCode?.toString() ?? (e.isPending ? '...' : 'ERR');
                final tag = isSame ? '' : '[other] ';
                return DropdownMenuItem<String>(
                  value: e.id,
                  child: Text(
                    '$tag${e.id} • ${e.displayTitle} • $statusStr • ${DurationFormatter.formatTime(e.timestamp)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 11,
                      color: isSame ? p.textPrimary : p.textMuted,
                    ),
                  ),
                );
              }).toList(growable: false),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeltaPill extends StatelessWidget {
  const _DeltaPill({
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: palette.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 11.5, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: InspectorPalette.monoStyle.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _DiffFilterChip extends StatelessWidget {
  const _DiffFilterChip({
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

class _SmallActionChip extends StatelessWidget {
  const _SmallActionChip({
    required this.icon,
    required this.label,
    required this.palette,
    required this.onTap,
  });

  final IconData icon;
  final String label;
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
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 12.5, color: palette.accent),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: palette.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
