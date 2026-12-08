import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/api_inspector.dart';
import '../models/api_event.dart';
import '../models/replay_request.dart';
import '../utils/json_formatter.dart';
import 'inspector_theme.dart';

/// In-app Mini Postman editor allowing developers and QA engineers to edit
/// an intercepted request's HTTP method, URL, query parameters, headers, and
/// body, then resend it immediately without leaving the running Flutter app.
class InspectorReplayEditor extends StatefulWidget {
  const InspectorReplayEditor({
    super.key,
    required this.originalEvent,
    required this.palette,
  });

  final ApiEvent originalEvent;
  final InspectorPalette palette;

  @override
  State<InspectorReplayEditor> createState() => _InspectorReplayEditorState();
}

class _InspectorReplayEditorState extends State<InspectorReplayEditor>
    with SingleTickerProviderStateMixin {
  static const List<String> _httpMethods = <String>[
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE',
    'HEAD',
    'OPTIONS',
  ];

  late final TabController _tabController;
  late final TextEditingController _urlController;
  late final TextEditingController _bodyController;
  late String _method;
  late final List<_EditablePair> _queryRows;
  late final List<_EditablePair> _headerRows;
  String? _contentType;

  bool _isSending = false;
  String? _errorBanner;
  bool? _bodyJsonValid;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);

    final spec = ApiInspector.replayService.buildEditableSpec(
      widget.originalEvent,
    );
    _method = _httpMethods.contains(spec.method) ? spec.method : 'GET';
    _contentType = spec.contentType;
    _urlController = TextEditingController(text: spec.url);
    _bodyController = TextEditingController(
      text: spec.body is String ? spec.body as String : '',
    );

    _queryRows = spec.queryParameters.entries
        .map((e) => _EditablePair(key: e.key, value: e.value))
        .toList();
    _headerRows = spec.headers.entries
        .map((e) => _EditablePair(key: e.key, value: e.value))
        .toList();

    _bodyController.addListener(_revalidateBodyJson);
    _revalidateBodyJson();
  }

  @override
  void dispose() {
    _bodyController.removeListener(_revalidateBodyJson);
    _tabController.dispose();
    _urlController.dispose();
    _bodyController.dispose();
    for (final row in _queryRows) {
      row.dispose();
    }
    for (final row in _headerRows) {
      row.dispose();
    }
    super.dispose();
  }

  void _revalidateBodyJson() {
    final trimmed = _bodyController.text.trim();
    bool? nextValid;
    if (trimmed.isEmpty) {
      nextValid = null;
    } else if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        jsonDecode(trimmed);
        nextValid = true;
      } catch (_) {
        nextValid = false;
      }
    } else {
      nextValid = null;
    }
    if (nextValid != _bodyJsonValid && mounted) {
      setState(() => _bodyJsonValid = nextValid);
    }
  }

  void _formatBodyJson() {
    final trimmed = _bodyController.text.trim();
    if (trimmed.isEmpty) return;
    try {
      final decoded = jsonDecode(trimmed);
      final pretty = JsonFormatter.prettyPrint(decoded);
      _bodyController.text = pretty;
      setState(() {
        _bodyJsonValid = true;
        _errorBanner = null;
      });
    } catch (e) {
      setState(() {
        _bodyJsonValid = false;
        _errorBanner = 'Invalid JSON body: $e';
      });
    }
  }

  Future<void> _sendRequest() async {
    if (_isSending) return;
    final url = _urlController.text.trim();
    final parsed = Uri.tryParse(url);
    if (parsed == null ||
        (!parsed.isScheme('http') && !parsed.isScheme('https')) ||
        parsed.host.isEmpty) {
      setState(() {
        _errorBanner =
            'Please enter a valid URL starting with http:// or https://';
      });
      return;
    }

    setState(() {
      _isSending = true;
      _errorBanner = null;
    });

    final headers = <String, String>{};
    for (final row in _headerRows) {
      final k = row.keyController.text.trim();
      if (k.isNotEmpty) {
        headers[k] = row.valueController.text;
      }
    }

    final queryParams = <String, String>{};
    for (final row in _queryRows) {
      final k = row.keyController.text.trim();
      if (k.isNotEmpty) {
        queryParams[k] = row.valueController.text;
      }
    }

    final rawBody = _bodyController.text;
    final overrideSpec = ReplayRequestSpec(
      method: _method,
      url: url,
      headers: headers,
      queryParameters: queryParams,
      body: rawBody.trim().isEmpty ? null : rawBody,
      contentType: _contentType,
    );

    final result = await ApiInspector.replayEvent(
      widget.originalEvent,
      overrideSpec: overrideSpec,
    );

    if (!mounted) return;

    if (result.eventId != null) {
      Navigator.of(context).pop<ReplayResult>(result);
      return;
    }

    setState(() {
      _isSending = false;
      _errorBanner = result.errorMessage ?? 'Unable to send replayed request.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final mask = ApiInspector.config.maskPlaceholder;
    final methodColor = p.methodColor(_method);
    final hasMaskedHeader = _headerRows.any(
      (r) => r.valueController.text == mask,
    );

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
                      tooltip: 'Cancel',
                      icon: Icon(Icons.close, size: 19, color: p.textSecondary),
                      onPressed: _isSending
                          ? null
                          : () => Navigator.of(context).pop<ReplayResult>(),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Edit & Replay Request',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            'From ${widget.originalEvent.id} • ${widget.originalEvent.screenName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor:
                            p.isDark ? const Color(0xFF0D1117) : Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _isSending ? null : _sendRequest,
                      icon: _isSending
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: p.isDark
                                    ? const Color(0xFF0D1117)
                                    : Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded, size: 15),
                      label: Text(
                        _isSending ? 'Sending...' : 'Send',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Method + URL bar
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(bottom: BorderSide(color: p.border)),
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: methodColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: methodColor.withValues(alpha: 0.5),
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _method,
                          dropdownColor: p.surface,
                          iconSize: 18,
                          style: InspectorPalette.monoStyle.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: methodColor,
                          ),
                          items: _httpMethods
                              .map(
                                (m) => DropdownMenuItem<String>(
                                  value: m,
                                  child: Text(
                                    m,
                                    style: InspectorPalette.monoStyle.copyWith(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: p.methodColor(m),
                                    ),
                                  ),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _method = value);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _urlController,
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 12,
                          color: p.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'https://api.example.com/endpoint',
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              if (_errorBanner != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  color: p.error.withValues(alpha: 0.14),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.error_outline, size: 15, color: p.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorBanner!,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.error,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Editor Tabs
              Container(
                color: p.surface,
                child: TabBar(
                  controller: _tabController,
                  labelColor: p.accent,
                  unselectedLabelColor: p.textMuted,
                  indicatorColor: p.accent,
                  dividerColor: p.border,
                  labelStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  tabs: <Widget>[
                    Tab(text: 'Params (${_queryRows.length})'),
                    Tab(text: 'Headers (${_headerRows.length})'),
                    const Tab(text: 'Body'),
                  ],
                ),
              ),

              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: <Widget>[
                    _buildKeyValueEditor(
                      rows: _queryRows,
                      keyHint: 'Param key',
                      valueHint: 'Value',
                      addLabel: 'Add Query Parameter',
                      emptyText: 'No query parameters. Tap below to add one.',
                      mask: mask,
                      palette: p,
                      showMaskedHint:
                          _queryRows.any((r) => r.valueController.text == mask),
                    ),
                    _buildKeyValueEditor(
                      rows: _headerRows,
                      keyHint: 'Header name',
                      valueHint: 'Header value',
                      addLabel: 'Add Header',
                      emptyText:
                          'No headers. Tap below to add a custom header.',
                      mask: mask,
                      palette: p,
                      showMaskedHint: hasMaskedHeader,
                    ),
                    _buildBodyEditor(p),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKeyValueEditor({
    required List<_EditablePair> rows,
    required String keyHint,
    required String valueHint,
    required String addLabel,
    required String emptyText,
    required String mask,
    required InspectorPalette palette,
    required bool showMaskedHint,
  }) {
    final p = palette;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        if (showMaskedHint)
          Container(
            padding: const EdgeInsets.all(9),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: p.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.warning.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.lock_outline, size: 15, color: p.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Values left as $mask reuse your original in-memory session value on send. Edit a field to override.',
                    style: TextStyle(fontSize: 11, color: p.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              emptyText,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
          ),
        for (var i = 0; i < rows.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  flex: 4,
                  child: TextField(
                    controller: rows[i].keyController,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 12,
                      color: p.accent,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(hintText: keyHint),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 5,
                  child: TextField(
                    controller: rows[i].valueController,
                    onChanged: (_) => setState(() {}),
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 12,
                      color: rows[i].valueController.text == mask
                          ? p.warning
                          : p.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: valueHint,
                      suffixIcon: rows[i].valueController.text == mask
                          ? Tooltip(
                              message:
                                  'Uses original session secret unless edited',
                              child: Icon(
                                Icons.lock_outline,
                                size: 14,
                                color: p.warning,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Remove row',
                  icon: Icon(
                    Icons.delete_outline,
                    size: 17,
                    color: p.textMuted,
                  ),
                  onPressed: () {
                    setState(() {
                      final removed = rows.removeAt(i);
                      removed.dispose();
                    });
                  },
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: p.accent,
              side: BorderSide(color: p.border),
            ),
            onPressed: () {
              setState(() => rows.add(_EditablePair()));
            },
            icon: const Icon(Icons.add, size: 15),
            label: Text(addLabel, style: const TextStyle(fontSize: 12)),
          ),
        ),
      ],
    );
  }

  Widget _buildBodyEditor(InspectorPalette p) {
    final isGetLike = _method == 'GET' || _method == 'HEAD';
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.originalEvent.request.isMultipart)
            Container(
              padding: const EdgeInsets.all(9),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: p.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.warning.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.attach_file, size: 15, color: p.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Multipart file binaries are not retained in memory. You can still edit and replay text/JSON fields below.',
                      style: TextStyle(fontSize: 11, color: p.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          if (isGetLike)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Note: $_method requests ignore request body payloads. Switch method to POST/PUT/PATCH to send a body.',
                style: TextStyle(fontSize: 11, color: p.textMuted),
              ),
            ),
          Row(
            children: <Widget>[
              if (_bodyJsonValid == true)
                _StatusPill(text: 'Valid JSON', color: p.success)
              else if (_bodyJsonValid == false)
                _StatusPill(text: 'Invalid JSON', color: p.error)
              else
                _StatusPill(text: 'Raw / Empty', color: p.textMuted),
              const Spacer(),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: p.accent,
                ),
                onPressed: _formatBodyJson,
                icon: const Icon(Icons.auto_fix_high, size: 14),
                label:
                    const Text('Format JSON', style: TextStyle(fontSize: 11.5)),
              ),
              if (_bodyController.text.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: p.textMuted,
                  ),
                  onPressed: () {
                    _bodyController.clear();
                    setState(() => _bodyJsonValid = null);
                  },
                  child: const Text('Clear', style: TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: p.codeBackground,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _bodyJsonValid == false ? p.error : p.border,
                ),
              ),
              child: TextField(
                controller: _bodyController,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                style: InspectorPalette.monoStyle.copyWith(
                  fontSize: 12,
                  height: 1.45,
                  color: p.textPrimary,
                ),
                decoration: InputDecoration(
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.all(10),
                  hintText: '{\n  "key": "value"\n}',
                  hintStyle: InspectorPalette.monoStyle.copyWith(
                    fontSize: 12,
                    color: p.textMuted,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EditablePair {
  _EditablePair({String key = '', String value = ''})
      : keyController = TextEditingController(text: key),
        valueController = TextEditingController(text: value);

  final TextEditingController keyController;
  final TextEditingController valueController;

  void dispose() {
    keyController.dispose();
    valueController.dispose();
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
