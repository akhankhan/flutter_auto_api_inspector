// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/json_formatter.dart';
import 'inspector_theme.dart';

/// Interactive JSON viewer supporting pretty tree rendering, expand/collapse
/// of nested objects & arrays, live key/value search, copy JSON, and raw view.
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
  String _searchQuery = '';
  int _generation = 0;
  bool? _forceExpanded;

  late dynamic _decoded;

  @override
  void initState() {
    super.initState();
    _decoded = JsonFormatter.tryDecode(widget.data);
  }

  @override
  void didUpdateWidget(covariant InspectorJsonViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _decoded = JsonFormatter.tryDecode(widget.data);
      _expandedNodes.clear();
      _forceExpanded = null;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _isNodeExpanded(String path, int depth) {
    if (_searchQuery.isNotEmpty) return true;
    final override = _expandedNodes[path];
    if (override != null) return override;
    if (_forceExpanded != null) return _forceExpanded!;
    return depth < widget.initialExpandedDepth;
  }

  void _toggleNode(String path, int depth) {
    final current = _isNodeExpanded(path, depth);
    setState(() {
      _expandedNodes[path] = !current;
    });
  }

  void _expandAll() {
    setState(() {
      _expandedNodes.clear();
      _forceExpanded = true;
      _generation++;
    });
  }

  void _collapseAll() {
    setState(() {
      _expandedNodes.clear();
      _forceExpanded = false;
      _generation++;
    });
  }

  Future<void> _copyJson() async {
    final text = JsonFormatter.prettyPrint(_decoded);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  int _countMatches(dynamic node, String query) {
    if (query.isEmpty) return 0;
    var count = 0;
    if (node is Map) {
      node.forEach((k, v) {
        if (k.toString().toLowerCase().contains(query)) count++;
        count += _countMatches(v, query);
      });
    } else if (node is List) {
      for (final item in node) {
        count += _countMatches(item, query);
      }
    } else if (node != null && node.toString().toLowerCase().contains(query)) {
      count++;
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final query = _searchQuery.trim().toLowerCase();
    final matchCount = query.isEmpty ? 0 : _countMatches(_decoded, query);
    final prettyString = JsonFormatter.prettyPrint(_decoded);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Toolbar: Search + Expand/Collapse + Raw/Tree + Copy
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
                width: 220,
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
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  ),
                  onChanged: (value) => setState(() => _searchQuery = value),
                ),
              ),
              if (query.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (matchCount > 0 ? p.accent : p.error)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$matchCount matches',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: matchCount > 0 ? p.accent : p.error,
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
            ],
          ),
        ),
        // Body view
        Expanded(
          child: Container(
            color: p.codeBackground,
            child: _showRaw
                ? SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(
                      prettyString,
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 12,
                        height: 1.5,
                        color: p.textPrimary,
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    key: ValueKey<int>(_generation),
                    padding: const EdgeInsets.all(12),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 300),
                        child: _buildNode(
                          keyName: null,
                          value: _decoded,
                          path: r'$',
                          depth: 0,
                          query: query,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildNode({
    required String? keyName,
    required dynamic value,
    required String path,
    required int depth,
    required String query,
  }) {
    final p = widget.palette;
    final indent = depth * 16.0;

    if (value is Map) {
      final entries = value.entries.toList(growable: false);
      final expanded = _isNodeExpanded(path, depth);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: () => _toggleNode(path, depth),
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding:
                  EdgeInsets.only(left: indent, top: 2, bottom: 2, right: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_right,
                    size: 16,
                    color: p.textMuted,
                  ),
                  if (keyName != null) ...<Widget>[
                    _HighlightedText(
                      text: '"$keyName"',
                      query: query,
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 12,
                        color: p.accent,
                        fontWeight: FontWeight.w500,
                      ),
                      palette: p,
                    ),
                    Text(
                      ': ',
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 12,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                  Text(
                    expanded
                        ? '{'
                        : '{ ${entries.length} ${entries.length == 1 ? 'key' : 'keys'} }',
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 12,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...<Widget>[
            for (var i = 0; i < entries.length; i++)
              _buildNode(
                keyName: entries[i].key.toString(),
                value: entries[i].value,
                path: '$path.${entries[i].key}',
                depth: depth + 1,
                query: query,
              ),
            Padding(
              padding: EdgeInsets.only(left: indent + 16, top: 1, bottom: 1),
              child: Text(
                '}',
                style: InspectorPalette.monoStyle.copyWith(
                  fontSize: 12,
                  color: p.textMuted,
                ),
              ),
            ),
          ],
        ],
      );
    }

    if (value is List) {
      final expanded = _isNodeExpanded(path, depth);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: () => _toggleNode(path, depth),
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding:
                  EdgeInsets.only(left: indent, top: 2, bottom: 2, right: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_right,
                    size: 16,
                    color: p.textMuted,
                  ),
                  if (keyName != null) ...<Widget>[
                    _HighlightedText(
                      text: '"$keyName"',
                      query: query,
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 12,
                        color: p.accent,
                        fontWeight: FontWeight.w500,
                      ),
                      palette: p,
                    ),
                    Text(
                      ': ',
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 12,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                  Text(
                    expanded
                        ? '['
                        : '[ ${value.length} ${value.length == 1 ? 'item' : 'items'} ]',
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 12,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...<Widget>[
            for (var i = 0; i < value.length; i++)
              _buildNode(
                keyName: '[$i]',
                value: value[i],
                path: '$path[$i]',
                depth: depth + 1,
                query: query,
              ),
            Padding(
              padding: EdgeInsets.only(left: indent + 16, top: 1, bottom: 1),
              child: Text(
                ']',
                style: InspectorPalette.monoStyle.copyWith(
                  fontSize: 12,
                  color: p.textMuted,
                ),
              ),
            ),
          ],
        ],
      );
    }

    // Primitive leaf node
    final valueDisplay = _formatLeaf(value);
    final valueColor = _leafColor(value, p);

    return Padding(
      padding: EdgeInsets.only(left: indent + 16, top: 2, bottom: 2, right: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (keyName != null) ...<Widget>[
            _HighlightedText(
              text: keyName.startsWith('[') ? keyName : '"$keyName"',
              query: query,
              style: InspectorPalette.monoStyle.copyWith(
                fontSize: 12,
                color: keyName.startsWith('[') ? p.textMuted : p.accent,
                fontWeight: FontWeight.w500,
              ),
              palette: p,
            ),
            Text(
              ': ',
              style: InspectorPalette.monoStyle.copyWith(
                fontSize: 12,
                color: p.textMuted,
              ),
            ),
          ],
          _HighlightedText(
            text: valueDisplay,
            query: query,
            style: InspectorPalette.monoStyle.copyWith(
              fontSize: 12,
              color: valueColor,
              fontStyle: value == null ? FontStyle.italic : FontStyle.normal,
            ),
            palette: p,
          ),
        ],
      ),
    );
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

class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.text,
    required this.query,
    required this.style,
    required this.palette,
  });

  final String text;
  final String query;
  final TextStyle style;
  final InspectorPalette palette;

  @override
  Widget build(BuildContext context) {
    if (query.isEmpty) {
      return SelectableText(text, style: style);
    }

    final lower = text.toLowerCase();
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

    return SelectableText.rich(TextSpan(children: spans));
  }
}
