// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/json_formatter.dart';
import 'inspector_theme.dart';

enum _FlatNodeKind {
  objectHeader,
  objectFooter,
  arrayHeader,
  arrayFooter,
  leaf,
}

class _JsonFlatRow {
  const _JsonFlatRow({
    required this.kind,
    required this.path,
    required this.depth,
    this.keyName,
    this.leafValue,
    this.childCount = 0,
    this.expanded = false,
  });

  final _FlatNodeKind kind;
  final String path;
  final int depth;
  final String? keyName;
  final dynamic leafValue;
  final int childCount;
  final bool expanded;
}

/// High-performance, virtualized JSON viewer using `ListView.builder` so even
/// multi-thousand-line responses open and scroll at 60–120 FPS with zero jank.
class InspectorJsonViewer extends StatefulWidget {
  const InspectorJsonViewer({
    super.key,
    required this.data,
    required this.palette,
    this.initialExpandedDepth = 3,
  });

  final dynamic data;
  final InspectorPalette palette;
  final int initialExpandedDepth;

  @override
  State<InspectorJsonViewer> createState() => _InspectorJsonViewerState();
}

class _InspectorJsonViewerState extends State<InspectorJsonViewer> {
  final TextEditingController _searchController = TextEditingController();
  final Map<String, bool> _expandedNodes = <String, bool>{};
  bool _showRaw = false;
  bool _copied = false;
  String? _copiedValueHint;
  String _searchQuery = '';
  bool? _forceExpanded;

  late dynamic _decoded;
  List<_JsonFlatRow>? _cachedRows;
  List<String>? _cachedRawLines;
  int _cachedMatchCount = 0;

  @override
  void initState() {
    super.initState();
    _decoded = JsonFormatter.tryDecode(widget.data);
  }

  @override
  void didUpdateWidget(covariant InspectorJsonViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data, widget.data)) {
      _decoded = JsonFormatter.tryDecode(widget.data);
      _expandedNodes.clear();
      _forceExpanded = null;
      _invalidateCaches();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _invalidateCaches() {
    _cachedRows = null;
    _cachedRawLines = null;
  }

  bool _isNodeExpanded(String path, int depth, int childCount) {
    if (_searchQuery.isNotEmpty) return true;
    final override = _expandedNodes[path];
    if (override != null) return override;
    if (_forceExpanded != null) return _forceExpanded!;
    // Keep giant arrays (> 40 items) collapsed at deeper levels by default so
    // initial view is clean and compact while still instant to expand.
    if (depth >= 1 && childCount > 40) return false;
    return depth < widget.initialExpandedDepth;
  }

  void _toggleNode(String path, int depth, int childCount) {
    final current = _isNodeExpanded(path, depth, childCount);
    setState(() {
      _expandedNodes[path] = !current;
      _cachedRows = null;
    });
  }

  void _expandAll() {
    setState(() {
      _expandedNodes.clear();
      _forceExpanded = true;
      _cachedRows = null;
    });
  }

  void _collapseAll() {
    setState(() {
      _expandedNodes.clear();
      _forceExpanded = false;
      _cachedRows = null;
    });
  }

  Future<void> _copyJson() async {
    final text = JsonFormatter.prettyPrint(_decoded);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _copyLeafValue(String label, dynamic value) async {
    final text = value?.toString() ?? 'null';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copiedValueHint = label);
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (mounted && _copiedValueHint == label) {
        setState(() => _copiedValueHint = null);
      }
    });
  }

  List<_JsonFlatRow> _ensureFlatRows(String query) {
    if (_cachedRows != null) return _cachedRows!;
    final rows = <_JsonFlatRow>[];
    var matches = 0;
    _flattenNode(
      keyName: null,
      value: _decoded,
      path: r'$',
      depth: 0,
      query: query,
      out: rows,
      onMatch: (c) => matches += c,
    );
    _cachedRows = rows;
    _cachedMatchCount = matches;
    return rows;
  }

  List<String> _ensureRawLines() {
    if (_cachedRawLines != null) return _cachedRawLines!;
    final pretty = JsonFormatter.prettyPrint(_decoded);
    _cachedRawLines = pretty.split('\n');
    return _cachedRawLines!;
  }

  void _flattenNode({
    required String? keyName,
    required dynamic value,
    required String path,
    required int depth,
    required String query,
    required List<_JsonFlatRow> out,
    required void Function(int) onMatch,
  }) {
    if (query.isNotEmpty &&
        keyName != null &&
        keyName.toLowerCase().contains(query)) {
      onMatch(1);
    }

    if (value is Map) {
      final len = value.length;
      final expanded = _isNodeExpanded(path, depth, len);
      out.add(
        _JsonFlatRow(
          kind: _FlatNodeKind.objectHeader,
          path: path,
          depth: depth,
          keyName: keyName,
          childCount: len,
          expanded: expanded,
        ),
      );
      if (expanded) {
        for (final entry in value.entries) {
          final k = entry.key.toString();
          _flattenNode(
            keyName: k,
            value: entry.value,
            path: '$path.$k',
            depth: depth + 1,
            query: query,
            out: out,
            onMatch: onMatch,
          );
        }
        out.add(
          _JsonFlatRow(
            kind: _FlatNodeKind.objectFooter,
            path: '$path.__end',
            depth: depth,
          ),
        );
      }
      return;
    }

    if (value is List) {
      final len = value.length;
      final expanded = _isNodeExpanded(path, depth, len);
      out.add(
        _JsonFlatRow(
          kind: _FlatNodeKind.arrayHeader,
          path: path,
          depth: depth,
          keyName: keyName,
          childCount: len,
          expanded: expanded,
        ),
      );
      if (expanded) {
        for (var i = 0; i < len; i++) {
          _flattenNode(
            keyName: '[$i]',
            value: value[i],
            path: '$path[$i]',
            depth: depth + 1,
            query: query,
            out: out,
            onMatch: onMatch,
          );
        }
        out.add(
          _JsonFlatRow(
            kind: _FlatNodeKind.arrayFooter,
            path: '$path.__end',
            depth: depth,
          ),
        );
      }
      return;
    }

    if (query.isNotEmpty &&
        value != null &&
        value.toString().toLowerCase().contains(query)) {
      onMatch(1);
    }

    out.add(
      _JsonFlatRow(
        kind: _FlatNodeKind.leaf,
        path: path,
        depth: depth,
        keyName: keyName,
        leafValue: value,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final query = _searchQuery.trim().toLowerCase();
    final rows = !_showRaw ? _ensureFlatRows(query) : const <_JsonFlatRow>[];
    final rawLines = _showRaw ? _ensureRawLines() : const <String>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              SizedBox(
                width: 210,
                height: 34,
                child: TextField(
                  controller: _searchController,
                  style: TextStyle(color: p.textPrimary, fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Search JSON keys or values...',
                    prefixIcon:
                        Icon(Icons.search, size: 16, color: p.textMuted),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            padding: EdgeInsets.zero,
                            icon:
                                Icon(Icons.close, size: 14, color: p.textMuted),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                                _cachedRows = null;
                              });
                            },
                          )
                        : null,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  ),
                  onChanged: (value) => setState(() {
                    _searchQuery = value;
                    _cachedRows = null;
                  }),
                ),
              ),
              if (query.isNotEmpty && !_showRaw)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (_cachedMatchCount > 0 ? p.accent : p.error)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$_cachedMatchCount matches',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _cachedMatchCount > 0 ? p.accent : p.error,
                    ),
                  ),
                ),
              if (!_showRaw) ...<Widget>[
                _ToolbarButton(
                  icon: Icons.unfold_more,
                  label: 'Expand',
                  palette: p,
                  onTap: _expandAll,
                ),
                _ToolbarButton(
                  icon: Icons.unfold_less,
                  label: 'Collapse',
                  palette: p,
                  onTap: _collapseAll,
                ),
              ],
              _ToolbarButton(
                icon: _showRaw ? Icons.account_tree_outlined : Icons.code,
                label: _showRaw ? 'Tree' : 'Raw',
                palette: p,
                active: _showRaw,
                onTap: () => setState(() => _showRaw = !_showRaw),
              ),
              _ToolbarButton(
                icon: _copied ? Icons.check : Icons.copy_rounded,
                label: _copied ? 'Copied' : 'Copy JSON',
                palette: p,
                active: _copied,
                onTap: _copyJson,
              ),
              if (_copiedValueHint != null)
                Text(
                  'Copied $_copiedValueHint',
                  style: TextStyle(
                    fontSize: 11,
                    color: p.success,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: p.codeBackground,
            child: _showRaw
                ? ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: rawLines.length,
                    itemExtent: 20,
                    itemBuilder: (context, index) {
                      return Text(
                        rawLines[index],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 12,
                          color: p.textPrimary,
                        ),
                      );
                    },
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    itemCount: rows.length,
                    itemExtent: 24,
                    itemBuilder: (context, index) => _buildFlatRow(
                      rows[index],
                      p,
                      query,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildFlatRow(
    _JsonFlatRow row,
    InspectorPalette p,
    String query,
  ) {
    final indent = row.depth * 14.0;

    switch (row.kind) {
      case _FlatNodeKind.objectHeader:
      case _FlatNodeKind.arrayHeader:
        final isObj = row.kind == _FlatNodeKind.objectHeader;
        final bracketOpen = isObj ? '{' : '[';
        final collapsedSummary = isObj
            ? '{ ${row.childCount} ${row.childCount == 1 ? 'key' : 'keys'} }'
            : '[ ${row.childCount} ${row.childCount == 1 ? 'item' : 'items'} ]';

        return InkWell(
          onTap: () => _toggleNode(row.path, row.depth, row.childCount),
          child: Padding(
            padding: EdgeInsets.only(left: indent),
            child: Row(
              children: <Widget>[
                Icon(
                  row.expanded
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_right,
                  size: 16,
                  color: p.textMuted,
                ),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        if (row.keyName != null) ...<InlineSpan>[
                          _highlightSpan(
                            text: row.keyName!.startsWith('[')
                                ? row.keyName!
                                : '"${row.keyName}"',
                            query: query,
                            style: InspectorPalette.monoStyle.copyWith(
                              fontSize: 12,
                              color: row.keyName!.startsWith('[')
                                  ? p.textMuted
                                  : p.accent,
                              fontWeight: FontWeight.w500,
                            ),
                            palette: p,
                          ),
                          TextSpan(
                            text: ': ',
                            style: InspectorPalette.monoStyle.copyWith(
                              fontSize: 12,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                        TextSpan(
                          text: row.expanded ? bracketOpen : collapsedSummary,
                          style: InspectorPalette.monoStyle.copyWith(
                            fontSize: 12,
                            color: p.textMuted,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );

      case _FlatNodeKind.objectFooter:
      case _FlatNodeKind.arrayFooter:
        final closing = row.kind == _FlatNodeKind.objectFooter ? '}' : ']';
        return Padding(
          padding: EdgeInsets.only(left: indent + 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              closing,
              style: InspectorPalette.monoStyle.copyWith(
                fontSize: 12,
                color: p.textMuted,
              ),
            ),
          ),
        );

      case _FlatNodeKind.leaf:
        final valueDisplay = _formatLeaf(row.leafValue);
        final valueColor = _leafColor(row.leafValue, p);
        final keyLabel = row.keyName ?? 'value';
        return InkWell(
          onTap: () => _copyLeafValue(keyLabel, row.leafValue),
          child: Padding(
            padding: EdgeInsets.only(left: indent + 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    if (row.keyName != null) ...<InlineSpan>[
                      _highlightSpan(
                        text: row.keyName!.startsWith('[')
                            ? row.keyName!
                            : '"${row.keyName}"',
                        query: query,
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 12,
                          color: row.keyName!.startsWith('[')
                              ? p.textMuted
                              : p.accent,
                          fontWeight: FontWeight.w500,
                        ),
                        palette: p,
                      ),
                      TextSpan(
                        text: ': ',
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 12,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                    _highlightSpan(
                      text: valueDisplay,
                      query: query,
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 12,
                        color: valueColor,
                        fontStyle: row.leafValue == null
                            ? FontStyle.italic
                            : FontStyle.normal,
                      ),
                      palette: p,
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        );
    }
  }

  InlineSpan _highlightSpan({
    required String text,
    required String query,
    required TextStyle style,
    required InspectorPalette palette,
  }) {
    if (query.isEmpty) {
      return TextSpan(text: text, style: style);
    }
    final lower = text.toLowerCase();
    if (!lower.contains(query)) {
      return TextSpan(text: text, style: style);
    }

    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final index = lower.indexOf(query, start);
      if (index < 0) {
        spans.add(TextSpan(text: text.substring(start), style: style));
        break;
      }
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index), style: style));
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + query.length),
          style: style.copyWith(
            backgroundColor: palette.warning.withValues(alpha: 0.35),
            color: palette.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      start = index + query.length;
    }
    return TextSpan(children: spans);
  }

  String _formatLeaf(dynamic value) {
    if (value == null) return 'null';
    if (value is String) return '"$value"';
    return value.toString();
  }

  Color _leafColor(dynamic value, InspectorPalette p) {
    if (value == null) return p.textMuted;
    if (value is String) {
      if (value == '***MASKED***') return p.warning;
      return p.success;
    }
    if (value is num) return p.warning;
    if (value is bool) return p.purple;
    return p.textPrimary;
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.icon,
    required this.label,
    required this.palette,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final InspectorPalette palette;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? palette.accent.withValues(alpha: 0.16)
              : palette.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active ? palette.accent : palette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: 14,
              color: active ? palette.accent : palette.textSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: active ? palette.accent : palette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
