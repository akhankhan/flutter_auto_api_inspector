import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/api_inspector.dart';
import '../models/api_event.dart';
import '../models/mock_rule.dart';
import '../utils/duration_formatter.dart';
import '../utils/json_formatter.dart';
import 'inspector_theme.dart';

/// Management panel for In-App **API Mocking & Chaos Mode** rules (`401`,
/// `500`, `Offline`, `Delay`, and `Custom JSON`).
class InspectorMockRulesPanel extends StatelessWidget {
  const InspectorMockRulesPanel({
    super.key,
    required this.palette,
  });

  final InspectorPalette palette;

  void _openEditor(BuildContext context, {MockRule? existing}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => InspectorMockRuleEditor(
          palette: palette,
          existingRule: existing,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final service = ApiInspector.mockService;
    final rules = service.rules;
    final activeCount = service.activeRuleCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Top toolbar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.science_outlined,
                size: 17,
                color: activeCount > 0 ? p.purple : p.textMuted,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'API Mocking & Chaos Mode',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      activeCount > 0
                          ? '$activeCount active rule${activeCount == 1 ? '' : 's'} intercepting traffic'
                          : 'Simulate 401, 500, offline, slow delay, or mock JSON live',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              if (activeCount > 0) ...<Widget>[
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: p.warning,
                  ),
                  onPressed: service.disableAll,
                  child: const Text('Disable All'),
                ),
                const SizedBox(width: 4),
              ],
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: p.purple,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                onPressed: () => _openEditor(context),
                icon: const Icon(Icons.add, size: 15),
                label: const Text(
                  'New Rule',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: rules.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.science_outlined,
                          size: 42,
                          color: p.textMuted,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No Mock or Chaos rules yet',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Tap "New Rule" above — or open any captured request and tap "Mock" — to force 401/500 errors, simulate 3s latency, test offline mode, or return custom JSON without touching your backend.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: rules.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final rule = rules[index];
                    final badgeColor = rule.mode == MockRuleMode.forceOffline ||
                            (rule.mode == MockRuleMode.customResponse &&
                                rule.statusCode >= 400)
                        ? p.error
                        : rule.mode == MockRuleMode.delayOnly
                            ? p.warning
                            : p.purple;
                    return Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: rule.enabled
                              ? badgeColor.withValues(alpha: 0.55)
                              : p.border,
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: InkWell(
                              onTap: () => _openEditor(context, existing: rule),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: <Widget>[
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: badgeColor.withValues(
                                              alpha: 0.18),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          rule.summaryBadge,
                                          style: InspectorPalette.monoStyle
                                              .copyWith(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: badgeColor,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        rule.method ?? 'ALL',
                                        style:
                                            InspectorPalette.monoStyle.copyWith(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.accent,
                                        ),
                                      ),
                                      Text(
                                        rule.name,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: rule.enabled
                                              ? p.textPrimary
                                              : p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    rule.urlPattern,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: InspectorPalette.monoStyle.copyWith(
                                      fontSize: 11.5,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  if (rule.delay > Duration.zero) ...<Widget>[
                                    const SizedBox(height: 3),
                                    Text(
                                      'Artificial delay: +${DurationFormatter.formatDuration(rule.delay)}',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: p.warning,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          Switch(
                            value: rule.enabled,
                            onChanged: (_) => service.toggleRule(rule.id),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Delete rule',
                            icon: Icon(
                              Icons.delete_outline,
                              size: 18,
                              color: p.textMuted,
                            ),
                            onPressed: () => service.removeRule(rule.id),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Interactive editor for creating or editing a [MockRule] with 1-tap Chaos
/// presets (`Force 401`, `Force 500`, `Force 404`, `Delay +3s`, `Offline`,
/// `Custom JSON`).
class InspectorMockRuleEditor extends StatefulWidget {
  const InspectorMockRuleEditor({
    super.key,
    required this.palette,
    this.existingRule,
    this.seedEvent,
  });

  final InspectorPalette palette;
  final MockRule? existingRule;
  final ApiEvent? seedEvent;

  @override
  State<InspectorMockRuleEditor> createState() =>
      _InspectorMockRuleEditorState();
}

class _InspectorMockRuleEditorState extends State<InspectorMockRuleEditor> {
  static const List<String> _methods = <String>[
    'ALL',
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE',
  ];

  late final TextEditingController _nameController;
  late final TextEditingController _patternController;
  late final TextEditingController _statusController;
  late final TextEditingController _bodyController;

  late String _method;
  late MockRuleMode _mode;
  late int _delayMs;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingRule;
    final seed = widget.seedEvent;

    final initialPattern =
        existing?.urlPattern ?? seed?.request.path ?? '/api/';
    _method = existing?.method ?? seed?.method.toUpperCase() ?? 'ALL';
    if (!_methods.contains(_method)) _method = 'ALL';
    _mode = existing?.mode ?? MockRuleMode.customResponse;
    _delayMs = existing?.delay.inMilliseconds ?? 0;

    _nameController = TextEditingController(
      text: existing?.name ?? 'Mock $initialPattern',
    );
    _patternController = TextEditingController(text: initialPattern);
    _statusController = TextEditingController(
      text: '${existing?.statusCode ?? 200}',
    );

    String initialBody = '';
    final rawBody = existing?.responseBody ?? seed?.responseBody;
    if (rawBody != null) {
      initialBody = (rawBody is Map || rawBody is List)
          ? JsonFormatter.prettyPrint(rawBody)
          : '$rawBody';
    } else {
      initialBody = const JsonEncoder.withIndent('  ').convert(
        <String, dynamic>{'mocked': true, 'data': <dynamic>[]},
      );
    }
    _bodyController = TextEditingController(text: initialBody);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _patternController.dispose();
    _statusController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  void _applyPreset(String preset) {
    final pat = _patternController.text.trim().isEmpty
        ? '/api/'
        : _patternController.text.trim();
    setState(() {
      _errorText = null;
      switch (preset) {
        case '401':
          _mode = MockRuleMode.customResponse;
          _statusController.text = '401';
          _delayMs = 0;
          _nameController.text = 'Force 401 on $pat';
          _bodyController.text = const JsonEncoder.withIndent('  ').convert(
            <String, dynamic>{
              'error': 'unauthorized',
              'message': 'Simulated expired token (401 Chaos Mode)',
            },
          );
        case '500':
          _mode = MockRuleMode.customResponse;
          _statusController.text = '500';
          _delayMs = 0;
          _nameController.text = 'Force 500 on $pat';
          _bodyController.text = const JsonEncoder.withIndent('  ').convert(
            <String, dynamic>{
              'error': 'internal_server_error',
              'message': 'Simulated 500 server crash (Chaos Mode)',
            },
          );
        case '404':
          _mode = MockRuleMode.customResponse;
          _statusController.text = '404';
          _delayMs = 0;
          _nameController.text = 'Force 404 on $pat';
          _bodyController.text = const JsonEncoder.withIndent('  ').convert(
            <String, dynamic>{
              'error': 'not_found',
              'message': 'Resource not found (404 Chaos Mode)',
            },
          );
        case 'delay':
          _mode = MockRuleMode.delayOnly;
          _delayMs = 3000;
          _nameController.text = 'Slow +3s Delay on $pat';
        case 'offline':
          _mode = MockRuleMode.forceOffline;
          _delayMs = 0;
          _nameController.text = 'Force Offline on $pat';
        case 'json':
          _mode = MockRuleMode.customResponse;
          _statusController.text = '200';
          _delayMs = 0;
          _nameController.text = 'Custom Mock JSON on $pat';
          _bodyController.text = const JsonEncoder.withIndent('  ').convert(
            <String, dynamic>{
              'success': true,
              'mocked': true,
              'items': <dynamic>[],
            },
          );
      }
    });
  }

  void _saveRule() {
    final pattern = _patternController.text.trim();
    if (pattern.isEmpty) {
      setState(() => _errorText = 'Please enter a URL path or pattern.');
      return;
    }

    var statusCode = 200;
    if (_mode == MockRuleMode.customResponse) {
      final parsed = int.tryParse(_statusController.text.trim());
      if (parsed == null || parsed < 100 || parsed > 599) {
        setState(
          () => _errorText = 'HTTP status code must be between 100 and 599.',
        );
        return;
      }
      statusCode = parsed;
    }

    dynamic parsedBody;
    if (_mode == MockRuleMode.customResponse) {
      final raw = _bodyController.text.trim();
      if (raw.isNotEmpty) {
        if (raw.startsWith('{') || raw.startsWith('[')) {
          try {
            parsedBody = jsonDecode(raw);
          } catch (e) {
            setState(() => _errorText = 'Invalid JSON body: $e');
            return;
          }
        } else {
          parsedBody = raw;
        }
      }
    }

    final service = ApiInspector.mockService;
    final id = widget.existingRule?.id ?? service.nextRuleId();
    final name = _nameController.text.trim().isEmpty
        ? 'Mock $pattern'
        : _nameController.text.trim();

    final rule = MockRule(
      id: id,
      name: name,
      urlPattern: pattern,
      method: _method == 'ALL' ? null : _method,
      enabled: true,
      mode: _mode,
      statusCode: statusCode,
      delay: Duration(milliseconds: _delayMs),
      responseBody: parsedBody,
    );

    service.addRule(rule);
    Navigator.of(context).pop<MockRule>(rule);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Theme(
      data: p.toThemeData(),
      child: Material(
        color: p.background,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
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
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        widget.existingRule != null
                            ? 'Edit Mock / Chaos Rule'
                            : 'New Mock / Chaos Rule',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: p.purple,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _saveRule,
                      icon: const Icon(Icons.check, size: 15),
                      label: const Text(
                        'Save & Enable',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_errorText != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  color: p.error.withValues(alpha: 0.14),
                  child: Text(
                    _errorText!,
                    style: TextStyle(fontSize: 12, color: p.error),
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: <Widget>[
                    Text(
                      '1-TAP CHAOS & MOCK PRESETS',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: p.textMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        _PresetButton(
                          label: 'Force 401',
                          color: p.error,
                          palette: p,
                          onTap: () => _applyPreset('401'),
                        ),
                        _PresetButton(
                          label: 'Force 500',
                          color: p.error,
                          palette: p,
                          onTap: () => _applyPreset('500'),
                        ),
                        _PresetButton(
                          label: 'Force 404',
                          color: p.warning,
                          palette: p,
                          onTap: () => _applyPreset('404'),
                        ),
                        _PresetButton(
                          label: 'Delay +3s',
                          color: p.warning,
                          palette: p,
                          onTap: () => _applyPreset('delay'),
                        ),
                        _PresetButton(
                          label: 'Force Offline',
                          color: p.error,
                          palette: p,
                          onTap: () => _applyPreset('offline'),
                        ),
                        _PresetButton(
                          label: 'Custom JSON',
                          color: p.purple,
                          palette: p,
                          onTap: () => _applyPreset('json'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _nameController,
                      style: TextStyle(fontSize: 13, color: p.textPrimary),
                      decoration: const InputDecoration(
                        labelText: 'Rule Name',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.border),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _method,
                              dropdownColor: p.surface,
                              style: InspectorPalette.monoStyle.copyWith(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.accent,
                              ),
                              items: _methods
                                  .map(
                                    (m) => DropdownMenuItem<String>(
                                      value: m,
                                      child: Text(m),
                                    ),
                                  )
                                  .toList(growable: false),
                              onChanged: (v) {
                                if (v != null) setState(() => _method = v);
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _patternController,
                            style: InspectorPalette.monoStyle.copyWith(
                              fontSize: 12.5,
                              color: p.textPrimary,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'URL Pattern (* wildcard or regex:)',
                              hintText: '/api/orders',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Behavior Mode',
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<MockRuleMode>(
                                isExpanded: true,
                                isDense: true,
                                value: _mode,
                                dropdownColor: p.surface,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: p.textPrimary,
                                ),
                                items: MockRuleMode.values
                                    .map(
                                      (m) => DropdownMenuItem<MockRuleMode>(
                                        value: m,
                                        child: Text(m.label),
                                      ),
                                    )
                                    .toList(growable: false),
                                onChanged: (v) {
                                  if (v != null) setState(() => _mode = v);
                                },
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Artificial Delay',
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<int>(
                                isExpanded: true,
                                isDense: true,
                                value: <int>[0, 500, 1500, 3000, 5000]
                                        .contains(_delayMs)
                                    ? _delayMs
                                    : 0,
                                dropdownColor: p.surface,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: p.textPrimary,
                                ),
                                items: const <int>[0, 500, 1500, 3000, 5000]
                                    .map(
                                      (ms) => DropdownMenuItem<int>(
                                        value: ms,
                                        child: Text(
                                          ms == 0
                                              ? 'None (0ms)'
                                              : '+${ms >= 1000 ? '${ms / 1000}s' : '${ms}ms'}',
                                        ),
                                      ),
                                    )
                                    .toList(growable: false),
                                onChanged: (v) {
                                  if (v != null) setState(() => _delayMs = v);
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_mode == MockRuleMode.customResponse) ...<Widget>[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _statusController,
                        keyboardType: TextInputType.number,
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 13,
                          color: p.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'HTTP Status Code (e.g. 200, 401, 500)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'MOCK RESPONSE JSON BODY',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: p.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: 200,
                        decoration: BoxDecoration(
                          color: p.codeBackground,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: TextField(
                          controller: _bodyController,
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                          style: InspectorPalette.monoStyle.copyWith(
                            fontSize: 12,
                            height: 1.4,
                            color: p.textPrimary,
                          ),
                          decoration: const InputDecoration(
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.all(10),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetButton extends StatelessWidget {
  const _PresetButton({
    required this.label,
    required this.color,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final Color color;
  final InspectorPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );
  }
}
