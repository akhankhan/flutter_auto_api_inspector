// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_inspector.dart';
import '../models/api_error.dart';
import '../models/api_event.dart';
import '../models/caller_info.dart';
import '../utils/duration_formatter.dart';
import '../utils/json_formatter.dart';
import 'inspector_theme.dart';
import 'response_viewer.dart';

/// Detailed request/response inspection screen with Overview, Request,
/// Response, Headers, Query Parameters, and Error tabs + Copy cURL/JSON actions.
class InspectorRequestDetails extends StatefulWidget {
  const InspectorRequestDetails({
    super.key,
    required this.event,
    required this.palette,
    required this.slowThreshold,
    this.onBack,
  });

  final ApiEvent event;
  final InspectorPalette palette;
  final Duration slowThreshold;
  final VoidCallback? onBack;

  @override
  State<InspectorRequestDetails> createState() =>
      _InspectorRequestDetailsState();
}

class _InspectorRequestDetailsState extends State<InspectorRequestDetails>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String? _feedbackLabel;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _copyWithFeedback(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _feedbackLabel = label);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _feedbackLabel == label) {
        setState(() => _feedbackLabel = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final event = widget.event;
    final statusColor = p.statusColor(event);
    final methodColor = p.methodColor(event.method);
    final isSlow = event.isSlow(widget.slowThreshold);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Top Detail Header
        Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  if (widget.onBack != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Back to list',
                      icon: Icon(Icons.arrow_back,
                          size: 18, color: p.textPrimary),
                      onPressed: widget.onBack,
                    ),
                  _Badge(
                    text: event.method,
                    color: methodColor,
                  ),
                  _Badge(
                    text: event.isPending
                        ? 'PENDING'
                        : event.isCancelled
                            ? 'CANCELLED'
                            : (event.statusCode?.toString() ?? 'ERROR'),
                    color: statusColor,
                  ),
                  _Badge(
                    text: DurationFormatter.formatDuration(event.duration),
                    color: isSlow ? p.warning : p.textMuted,
                    icon: isSlow ? Icons.speed : null,
                  ),
                  _ActionChip(
                    icon: _feedbackLabel == 'cURL'
                        ? Icons.check
                        : Icons.terminal_rounded,
                    label: _feedbackLabel == 'cURL' ? 'Copied cURL' : 'cURL',
                    palette: p,
                    onTap: () => _copyWithFeedback(event.toCurl(), 'cURL'),
                  ),
                  _ActionChip(
                    icon: _feedbackLabel == 'JSON'
                        ? Icons.check
                        : Icons.data_object,
                    label: _feedbackLabel == 'JSON' ? 'Copied JSON' : 'Export',
                    palette: p,
                    onTap: () => _copyWithFeedback(
                      ApiInspector.eventManager.exportEventAsJson(event),
                      'JSON',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SelectableText(
                event.url,
                style: InspectorPalette.monoStyle.copyWith(
                  fontSize: 12,
                  color: p.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  _MetaChip(
                    icon: Icons.layers_outlined,
                    text: event.screenName,
                    color: p.purple,
                    palette: p,
                  ),
                  if (event.isPrefetched)
                    _MetaChip(
                      icon: Icons.bolt,
                      text: 'Prefetched from ${event.triggeredFromScreen}',
                      color: p.teal,
                      palette: p,
                    ),
                  if (event.caller != null)
                    _MetaChip(
                      icon: Icons.code_rounded,
                      text: event.caller!.displayLabel,
                      color: p.accent,
                      palette: p,
                    ),
                  if (event.caller?.uiDisplayLabel != null &&
                      event.caller!.uiDisplayLabel !=
                          event.caller!.displayLabel)
                    _MetaChip(
                      icon: Icons.widgets_outlined,
                      text: 'UI: ${event.caller!.uiDisplayLabel}',
                      color: p.purple,
                      palette: p,
                    ),
                  _MetaChip(
                    icon: Icons.http,
                    text: event.request.clientType,
                    color: p.accent,
                    palette: p,
                  ),
                  _MetaChip(
                    icon: Icons.access_time,
                    text: DurationFormatter.formatTime(event.timestamp),
                    color: p.textMuted,
                    palette: p,
                  ),
                  if (event.response?.sizeBytes != null)
                    _MetaChip(
                      icon: Icons.data_usage,
                      text:
                          JsonFormatter.formatBytes(event.response!.sizeBytes),
                      color: p.teal,
                      palette: p,
                    ),
                ],
              ),
            ],
          ),
        ),
        // Tabs
        Container(
          color: p.surface,
          child: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: p.accent,
            unselectedLabelColor: p.textMuted,
            indicatorColor: p.accent,
            dividerColor: p.border,
            labelStyle:
                const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            tabs: <Widget>[
              const Tab(text: 'Overview'),
              const Tab(text: 'Request'),
              const Tab(text: 'Response'),
              Tab(
                text:
                    'Headers (${event.requestHeaders.length + event.responseHeaders.length})',
              ),
              Tab(text: 'Query (${event.queryParameters.length})'),
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Text('Error'),
                    if (event.error != null) ...<Widget>[
                      const SizedBox(width: 4),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: p.error,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: <Widget>[
              _buildOverviewTab(event, p),
              InspectorBodyViewer(
                body: event.requestBody,
                palette: p,
                isTruncated: event.request.isTruncated,
                isMultipart: event.request.isMultipart,
                files: event.request.files,
                emptyMessage: 'No request body sent',
              ),
              event.isPending
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: p.accent,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Waiting for server response...',
                            style: TextStyle(color: p.textMuted, fontSize: 13),
                          ),
                        ],
                      ),
                    )
                  : InspectorBodyViewer(
                      body: event.responseBody,
                      palette: p,
                      isTruncated: event.response?.isTruncated ?? false,
                      isStream: event.response?.isStream ?? false,
                      emptyMessage: 'No response body received',
                    ),
              _buildHeadersTab(event, p),
              _buildQueryTab(event, p),
              _buildErrorTab(event, p),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOverviewTab(ApiEvent event, InspectorPalette p) {
    final isSlow = event.isSlow(widget.slowThreshold);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (event.error != null) ...<Widget>[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: p.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.error.withValues(alpha: 0.4)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.error_outline, color: p.error, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          event.error!.category.label,
                          style: TextStyle(
                            color: p.error,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          event.error!.message,
                          style: TextStyle(color: p.textPrimary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (event.caller != null) ...<Widget>[
            _buildCallerOriginCard(event, p),
            const SizedBox(height: 12),
          ],
          _InfoSection(
            title: 'REQUEST SUMMARY',
            palette: p,
            rows: <MapEntry<String, String>>[
              MapEntry<String, String>('Request ID', event.id),
              MapEntry<String, String>('Screen Name', event.screenName),
              if (event.isPrefetched)
                MapEntry<String, String>(
                  'Triggered From',
                  '${event.triggeredFromScreen} (Prefetched)',
                ),
              MapEntry<String, String>(
                'Screen Resolution',
                event.screenSource.label,
              ),
              if (event.routePath != null)
                MapEntry<String, String>('Route Path', event.routePath!),
              MapEntry<String, String>('Method', event.method),
              MapEntry<String, String>('URL', event.url),
              MapEntry<String, String>(
                  'Client Adapter', event.request.clientType),
              MapEntry<String, String>(
                'Started At',
                DurationFormatter.formatDateTime(event.timestamp),
              ),
              if (event.request.contentType != null)
                MapEntry<String, String>(
                  'Request Content-Type',
                  event.request.contentType!,
                ),
              MapEntry<String, String>(
                'Request Size',
                JsonFormatter.formatBytes(event.request.sizeBytes),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _InfoSection(
            title: 'RESPONSE & PERFORMANCE',
            palette: p,
            rows: <MapEntry<String, String>>[
              MapEntry<String, String>(
                  'Status', event.status.name.toUpperCase()),
              MapEntry<String, String>(
                'HTTP Status Code',
                event.statusCode != null
                    ? '${event.statusCode} ${event.response?.statusMessage ?? ''}'
                        .trim()
                    : '-',
              ),
              MapEntry<String, String>(
                'Duration',
                '${DurationFormatter.formatDuration(event.duration)}${isSlow ? ' (Slow)' : ''}',
              ),
              if (event.response?.contentType != null)
                MapEntry<String, String>(
                  'Response Content-Type',
                  event.response!.contentType!,
                ),
              MapEntry<String, String>(
                'Response Size',
                JsonFormatter.formatBytes(event.response?.sizeBytes),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCallerOriginCard(ApiEvent event, InspectorPalette p) {
    final caller = event.caller!;
    final rows = <MapEntry<String, String>>[
      MapEntry<String, String>(
        caller.controllerFrame != null
            ? 'Controller / Logic'
            : 'Primary Caller',
        caller.displayLabel,
      ),
      if (caller.uiFrame != null)
        MapEntry<String, String>(
          'UI Widget Trigger',
          '${caller.uiFrame!.displayMember}'
              '${caller.uiFrame!.shortLocation.isNotEmpty ? ' (${caller.uiFrame!.shortLocation})' : ''}',
        )
      else
        MapEntry<String, String>('Active UI Screen', event.screenName),
      if (caller.serviceFrame != null)
        MapEntry<String, String>(
          'API Service / Wrapper',
          '${caller.serviceFrame!.displayMember}'
              '${caller.serviceFrame!.shortLocation.isNotEmpty ? ' (${caller.serviceFrame!.shortLocation})' : ''}',
        ),
      if (caller.ideLocation.isNotEmpty)
        MapEntry<String, String>('Source File & Line', caller.ideLocation),
    ];

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 10, 8),
            child: Row(
              children: <Widget>[
                Icon(Icons.code_rounded, size: 15, color: p.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'CALLER & UI ORIGIN',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: p.accent,
                    ),
                  ),
                ),
                if (caller.ideLocation.isNotEmpty)
                  _ActionChip(
                    icon: _feedbackLabel == 'Location'
                        ? Icons.check
                        : Icons.copy_rounded,
                    label: _feedbackLabel == 'Location'
                        ? 'Copied Path'
                        : 'Copy File:Line',
                    palette: p,
                    onTap: () =>
                        _copyWithFeedback(caller.ideLocation, 'Location'),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: p.border),
          ...rows.map(
            (row) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: 132,
                    child: Text(
                      row.key,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: p.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Expanded(
                    child: SelectableText(
                      row.value,
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 11.5,
                        color: p.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (caller.callChain.length > 1) ...<Widget>[
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Call Chain (UI → Controller → API)',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: p.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...caller.callChain.asMap().entries.map((entry) {
                    final idx = entry.key + 1;
                    final frame = entry.value;
                    final roleColor = switch (frame.role) {
                      CallerRole.uiWidget => p.purple,
                      CallerRole.controller => p.accent,
                      CallerRole.service => p.teal,
                      CallerRole.other => p.textSecondary,
                    };
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            '$idx.',
                            style: InspectorPalette.monoStyle.copyWith(
                              fontSize: 10.5,
                              color: p.textMuted,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: roleColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              frame.role.label,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: roleColor,
                              ),
                            ),
                          ),
                          Text(
                            frame.displayMember,
                            style: InspectorPalette.monoStyle.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                          if (frame.shortLocation.isNotEmpty)
                            Text(
                              '(${frame.shortLocation})',
                              style: InspectorPalette.monoStyle.copyWith(
                                fontSize: 10.5,
                                color: p.textMuted,
                              ),
                            ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHeadersTab(ApiEvent event, InspectorPalette p) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _KeyValueCard(
          title: 'REQUEST HEADERS (${event.requestHeaders.length})',
          data: event.requestHeaders,
          palette: p,
          emptyText: 'No request headers captured',
        ),
        const SizedBox(height: 12),
        _KeyValueCard(
          title: 'RESPONSE HEADERS (${event.responseHeaders.length})',
          data: event.responseHeaders,
          palette: p,
          emptyText: 'No response headers captured',
        ),
      ],
    );
  }

  Widget _buildQueryTab(ApiEvent event, InspectorPalette p) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _KeyValueCard(
          title: 'QUERY PARAMETERS (${event.queryParameters.length})',
          data: event.queryParameters,
          palette: p,
          emptyText: 'No query parameters on this request',
        ),
      ],
    );
  }

  Widget _buildErrorTab(ApiEvent event, InspectorPalette p) {
    final err = event.error;
    if (err == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.check_circle_outline, size: 36, color: p.success),
            const SizedBox(height: 8),
            Text(
              'No errors recorded for this request',
              style: TextStyle(color: p.textMuted, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        _InfoSection(
          title: 'ERROR CLASSIFICATION',
          palette: p,
          rows: <MapEntry<String, String>>[
            MapEntry<String, String>('Category', err.category.label),
            MapEntry<String, String>(
              'Kind',
              err.category.isHttpError
                  ? 'Non-2xx HTTP Response'
                  : err.category == ApiErrorCategory.cancelled
                      ? 'Cancelled Request'
                      : 'Network / Transport Exception',
            ),
            if (err.statusCode != null)
              MapEntry<String, String>('HTTP Status', '${err.statusCode}'),
            if (err.errorType != null)
              MapEntry<String, String>('Exception Type', err.errorType!),
            MapEntry<String, String>('Message', err.message),
            MapEntry<String, String>(
              'Occurred At',
              DurationFormatter.formatDateTime(err.timestamp),
            ),
          ],
        ),
        if (err.stackTrace != null && err.stackTrace!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.codeBackground,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      'STACK TRACE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.error,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: p.accent,
                      ),
                      onPressed: () =>
                          _copyWithFeedback(err.stackTrace!, 'StackTrace'),
                      icon: const Icon(Icons.copy, size: 14),
                      label: const Text('Copy'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SelectableText(
                  err.stackTrace!,
                  style: InspectorPalette.monoStyle.copyWith(
                    fontSize: 11,
                    height: 1.45,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _InfoSection extends StatelessWidget {
  const _InfoSection({
    required this.title,
    required this.palette,
    required this.rows,
  });

  final String title;
  final InspectorPalette palette;
  final List<MapEntry<String, String>> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: palette.textMuted,
              ),
            ),
          ),
          Divider(height: 1, color: palette.border),
          for (var i = 0; i < rows.length; i++) ...<Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: 135,
                    child: Text(
                      rows[i].key,
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () => Clipboard.setData(
                        ClipboardData(text: rows[i].value),
                      ),
                      child: Text(
                        rows[i].value,
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 12,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (i < rows.length - 1)
              Divider(height: 1, color: palette.border.withValues(alpha: 0.5)),
          ],
        ],
      ),
    );
  }
}

class _KeyValueCard extends StatelessWidget {
  const _KeyValueCard({
    required this.title,
    required this.data,
    required this.palette,
    required this.emptyText,
  });

  final String title;
  final Map<String, dynamic> data;
  final InspectorPalette palette;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: palette.textMuted,
              ),
            ),
          ),
          Divider(height: 1, color: palette.border),
          if (data.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                emptyText,
                style: TextStyle(fontSize: 12, color: palette.textMuted),
              ),
            )
          else
            ...data.entries.map((entry) {
              final valStr = '${entry.value}';
              final isMasked = valStr.contains('MASKED');
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: palette.border.withValues(alpha: 0.4),
                    ),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 140,
                      child: Text(
                        entry.key,
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 12,
                          color: palette.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () => Clipboard.setData(
                          ClipboardData(text: '${entry.key}: $valStr'),
                        ),
                        child: Text(
                          valStr,
                          style: InspectorPalette.monoStyle.copyWith(
                            fontSize: 12,
                            color: isMasked
                                ? palette.warning
                                : palette.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.text,
    required this.color,
    this.icon,
  });

  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: InspectorPalette.monoStyle.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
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
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: palette.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 13, color: palette.accent),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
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
