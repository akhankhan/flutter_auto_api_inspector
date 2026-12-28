import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/websocket_event.dart';
import '../utils/duration_formatter.dart';
import '../utils/json_formatter.dart';
import 'inspector_theme.dart';

enum _WsFilterMode { all, sent, received, lifecycle, errors }

/// Real-Time WebSocket & Socket.IO Traffic Inspector tab with direction
/// filtering, connection filtering, search, and expandable JSON payload viewer.
class InspectorWebSocketViewer extends StatefulWidget {
  const InspectorWebSocketViewer({
    super.key,
    required this.events,
    required this.urls,
    required this.palette,
    required this.onClear,
  });

  final List<WebSocketFrameEvent> events;
  final List<String> urls;
  final InspectorPalette palette;
  final VoidCallback onClear;

  @override
  State<InspectorWebSocketViewer> createState() =>
      _InspectorWebSocketViewerState();
}

class _InspectorWebSocketViewerState extends State<InspectorWebSocketViewer> {
  final TextEditingController _searchController = TextEditingController();
  _WsFilterMode _filterMode = _WsFilterMode.all;
  String? _selectedUrl;
  String _searchQuery = '';
  String? _expandedFrameId;
  String? _copiedId;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _copyPayload(WebSocketFrameEvent frame) async {
    final text = frame.payload != null
        ? JsonFormatter.prettyPrint(frame.payload)
        : (frame.errorMessage ?? frame.url);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copiedId = frame.id);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _copiedId == frame.id) {
        setState(() => _copiedId = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final activeUrl = _selectedUrl != null && widget.urls.contains(_selectedUrl)
        ? _selectedUrl
        : null;
    final q = _searchQuery.trim().toLowerCase();

    final filtered = widget.events.where((frame) {
      if (activeUrl != null && frame.url != activeUrl) return false;
      switch (_filterMode) {
        case _WsFilterMode.all:
          break;
        case _WsFilterMode.sent:
          if (!frame.isSent) return false;
        case _WsFilterMode.received:
          if (!frame.isReceived) return false;
        case _WsFilterMode.lifecycle:
          if (!frame.isLifecycle) return false;
        case _WsFilterMode.errors:
          if (!frame.isError) return false;
      }
      if (q.isNotEmpty) {
        final inUrl = frame.url.toLowerCase().contains(q);
        final inEvent = (frame.eventName?.toLowerCase() ?? '').contains(q);
        final inScreen = frame.screenName.toLowerCase().contains(q);
        final inError = (frame.errorMessage?.toLowerCase() ?? '').contains(q);
        final inPayload = frame.payload != null &&
            JsonFormatter.previewPrint(frame.payload, maxChars: 400)
                .toLowerCase()
                .contains(q);
        if (!inUrl && !inEvent && !inScreen && !inError && !inPayload) {
          return false;
        }
      }
      return true;
    }).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Filter & search bar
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
                          hintText:
                              'Search WebSocket URL, event name, or payload...',
                          prefixIcon:
                              Icon(Icons.search, size: 16, color: p.textMuted),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  padding: EdgeInsets.zero,
                                  icon: Icon(
                                    Icons.close,
                                    size: 14,
                                    color: p.textMuted,
                                  ),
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
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Clear WebSocket traffic',
                    icon: Icon(
                      Icons.delete_sweep_outlined,
                      size: 18,
                      color: p.textSecondary,
                    ),
                    onPressed: widget.events.isEmpty ? null : widget.onClear,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    if (widget.urls.length > 1) ...<Widget>[
                      Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: activeUrl != null
                              ? p.teal.withValues(alpha: 0.16)
                              : p.surfaceElevated,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: activeUrl != null ? p.teal : p.border,
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String?>(
                            value: activeUrl,
                            dropdownColor: p.surface,
                            style:
                                TextStyle(fontSize: 11, color: p.textPrimary),
                            iconSize: 15,
                            items: <DropdownMenuItem<String?>>[
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text(
                                  'All Sockets',
                                  style: TextStyle(color: p.textSecondary),
                                ),
                              ),
                              ...widget.urls.map(
                                (u) => DropdownMenuItem<String?>(
                                  value: u,
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 200),
                                    child: Text(
                                      u,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (v) => setState(() => _selectedUrl = v),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    _WsChip(
                      label: 'All',
                      selected: _filterMode == _WsFilterMode.all,
                      color: p.accent,
                      palette: p,
                      onTap: () =>
                          setState(() => _filterMode = _WsFilterMode.all),
                    ),
                    const SizedBox(width: 5),
                    _WsChip(
                      label: '↑ Sent',
                      selected: _filterMode == _WsFilterMode.sent,
                      color: p.purple,
                      palette: p,
                      onTap: () =>
                          setState(() => _filterMode = _WsFilterMode.sent),
                    ),
                    const SizedBox(width: 5),
                    _WsChip(
                      label: '↓ Received',
                      selected: _filterMode == _WsFilterMode.received,
                      color: p.teal,
                      palette: p,
                      onTap: () =>
                          setState(() => _filterMode = _WsFilterMode.received),
                    ),
                    const SizedBox(width: 5),
                    _WsChip(
                      label: 'Lifecycle',
                      selected: _filterMode == _WsFilterMode.lifecycle,
                      color: p.success,
                      palette: p,
                      onTap: () =>
                          setState(() => _filterMode = _WsFilterMode.lifecycle),
                    ),
                    const SizedBox(width: 5),
                    _WsChip(
                      label: 'Errors',
                      selected: _filterMode == _WsFilterMode.errors,
                      color: p.error,
                      palette: p,
                      onTap: () =>
                          setState(() => _filterMode = _WsFilterMode.errors),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.cable_rounded,
                          size: 40,
                          color: p.textMuted,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          widget.events.isEmpty
                              ? 'No WebSocket traffic captured yet'
                              : 'No WebSocket frames match filter',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Use ApiInspector.openWebSocketSession(url) or trackWebSocketSend / trackWebSocketReceive to inspect real-time frames live.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: p.border.withValues(alpha: 0.55),
                  ),
                  itemBuilder: (context, index) {
                    final frame = filtered[index];
                    final expanded = _expandedFrameId == frame.id;
                    return _WebSocketFrameTile(
                      frame: frame,
                      expanded: expanded,
                      copied: _copiedId == frame.id,
                      palette: p,
                      onToggleExpand: () => setState(() {
                        _expandedFrameId = expanded ? null : frame.id;
                      }),
                      onCopy: () => _copyPayload(frame),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _WebSocketFrameTile extends StatelessWidget {
  const _WebSocketFrameTile({
    required this.frame,
    required this.expanded,
    required this.copied,
    required this.palette,
    required this.onToggleExpand,
    required this.onCopy,
  });

  final WebSocketFrameEvent frame;
  final bool expanded;
  final bool copied;
  final InspectorPalette palette;
  final VoidCallback onToggleExpand;
  final VoidCallback onCopy;

  Color _typeColor() {
    switch (frame.type) {
      case WebSocketEventType.connected:
        return palette.success;
      case WebSocketEventType.sent:
        return palette.purple;
      case WebSocketEventType.received:
        return palette.teal;
      case WebSocketEventType.error:
        return palette.error;
      case WebSocketEventType.closed:
        return palette.textMuted;
    }
  }

  IconData _typeIcon() {
    switch (frame.type) {
      case WebSocketEventType.connected:
        return Icons.link_rounded;
      case WebSocketEventType.sent:
        return Icons.arrow_upward_rounded;
      case WebSocketEventType.received:
        return Icons.arrow_downward_rounded;
      case WebSocketEventType.error:
        return Icons.error_outline;
      case WebSocketEventType.closed:
        return Icons.link_off_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final color = _typeColor();
    final preview = frame.errorMessage ??
        (frame.type == WebSocketEventType.closed && frame.closeCode != null
            ? 'Closed (code ${frame.closeCode}${frame.closeReason != null && frame.closeReason!.isNotEmpty ? ': ${frame.closeReason}' : ''})'
            : (frame.payload != null
                ? JsonFormatter.previewPrint(frame.payload, maxChars: 160)
                : frame.url));

    return InkWell(
      onTap: onToggleExpand,
      child: Container(
        decoration: BoxDecoration(
          color:
              expanded ? p.accent.withValues(alpha: 0.08) : Colors.transparent,
          border: Border(left: BorderSide(color: color, width: 3)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(_typeIcon(), size: 11, color: color),
                      const SizedBox(width: 3),
                      Text(
                        frame.type.label,
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
                if (frame.eventName != null) ...<Widget>[
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      frame.eventName!,
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: p.accent,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    frame.shortUrl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 11.5,
                      color: p.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  DurationFormatter.formatTime(frame.timestamp),
                  style: TextStyle(fontSize: 10, color: p.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              preview,
              maxLines: expanded ? 3 : 1,
              overflow: TextOverflow.ellipsis,
              style: InspectorPalette.monoStyle.copyWith(
                fontSize: 11.5,
                color: frame.isError ? p.error : p.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                Text(
                  frame.screenName,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: p.purple,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (frame.sizeBytes != null)
                  Text(
                    '• ${JsonFormatter.formatBytes(frame.sizeBytes)}',
                    style: TextStyle(fontSize: 10.5, color: p.textMuted),
                  ),
                Text(
                  '• ${frame.connectionId}',
                  style: TextStyle(fontSize: 10.5, color: p.textMuted),
                ),
              ],
            ),
            if (expanded && frame.payload != null) ...<Widget>[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.codeBackground,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          'FRAME PAYLOAD',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                            color: p.textMuted,
                          ),
                        ),
                        const Spacer(),
                        InkWell(
                          onTap: onCopy,
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  copied ? Icons.check : Icons.copy_rounded,
                                  size: 12,
                                  color: copied ? p.success : p.accent,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  copied ? 'Copied' : 'Copy',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: copied ? p.success : p.accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      JsonFormatter.prettyPrint(frame.payload),
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 11.5,
                        height: 1.4,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WsChip extends StatelessWidget {
  const _WsChip({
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
