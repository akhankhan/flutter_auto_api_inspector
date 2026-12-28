import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_inspector.dart';
import '../models/api_error.dart';
import '../models/api_event.dart';
import '../models/graphql_info.dart';
import '../models/mock_rule.dart';
import '../models/replay_request.dart';
import '../utils/duration_formatter.dart';
import '../utils/json_formatter.dart';
import 'inspector_theme.dart';
import 'mock_rules_panel.dart';
import 'request_replay_editor.dart';
import 'response_diff_viewer.dart';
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
    this.onSelectEvent,
  });

  final ApiEvent event;
  final InspectorPalette palette;
  final Duration slowThreshold;
  final VoidCallback? onBack;
  final ValueChanged<String>? onSelectEvent;

  @override
  State<InspectorRequestDetails> createState() =>
      _InspectorRequestDetailsState();
}

class _InspectorRequestDetailsState extends State<InspectorRequestDetails>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String? _feedbackLabel;
  Timer? _feedbackTimer;
  bool _isReplaying = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
  }

  @override
  void didUpdateWidget(covariant InspectorRequestDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event.id != widget.event.id) {
      _isReplaying = false;
    }
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  void _showTransientFeedback(String label) {
    if (!mounted) return;
    _feedbackTimer?.cancel();
    setState(() => _feedbackLabel = label);
    _feedbackTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _feedbackLabel == label) {
        setState(() => _feedbackLabel = null);
      }
    });
  }

  Future<void> _copyWithFeedback(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    _showTransientFeedback(label);
  }

  Future<void> _replayImmediately() async {
    if (_isReplaying) return;
    setState(() => _isReplaying = true);
    final result = await ApiInspector.replayEvent(widget.event);
    if (!mounted) return;
    setState(() => _isReplaying = false);

    if (result.eventId != null) {
      widget.onSelectEvent?.call(result.eventId!);
      _showTransientFeedback(
        result.statusCode != null
            ? 'Replayed (${result.statusCode})'
            : 'Replayed',
      );
    } else {
      _showTransientFeedback('Replay failed');
    }
  }

  Future<void> _openReplayEditor() async {
    final result = await Navigator.of(context).push<ReplayResult>(
      MaterialPageRoute<ReplayResult>(
        builder: (_) => InspectorReplayEditor(
          originalEvent: widget.event,
          palette: widget.palette,
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (result.eventId != null) {
      widget.onSelectEvent?.call(result.eventId!);
      _showTransientFeedback(
        result.statusCode != null
            ? 'Replayed (${result.statusCode})'
            : 'Replayed',
      );
    }
  }

  Future<void> _openResponseDiff() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => InspectorResponseDiffViewer(
          initialEvent: widget.event,
          allEvents: ApiInspector.events,
          palette: widget.palette,
        ),
      ),
    );
  }

  Future<void> _openMockRuleCreator() async {
    final created = await Navigator.of(context).push<MockRule>(
      MaterialPageRoute<MockRule>(
        builder: (_) => InspectorMockRuleEditor(
          palette: widget.palette,
          seedEvent: widget.event,
        ),
      ),
    );
    if (!mounted || created == null) return;
    _showTransientFeedback('Mock Active');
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
              // Row 1: Back + Method + Status + Duration + Duplicate/Replay badges
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    if (widget.onBack != null) ...<Widget>[
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        tooltip: 'Back to list',
                        icon: Icon(Icons.arrow_back,
                            size: 18, color: p.textPrimary),
                        onPressed: widget.onBack,
                      ),
                      const SizedBox(width: 4),
                    ],
                    _Badge(
                      text: event.method,
                      color: methodColor,
                    ),
                    const SizedBox(width: 6),
                    _Badge(
                      text: event.isPending
                          ? 'PENDING'
                          : event.isCancelled
                              ? 'CANCELLED'
                              : (event.statusCode?.toString() ?? 'ERROR'),
                      color: statusColor,
                    ),
                    const SizedBox(width: 6),
                    _Badge(
                      text: DurationFormatter.formatDuration(event.duration),
                      color: isSlow ? p.warning : p.textMuted,
                      icon: isSlow ? Icons.speed : null,
                    ),
                    if (event.isMocked) ...<Widget>[
                      const SizedBox(width: 6),
                      _Badge(
                        text: event.mockInfo!.summaryBadge,
                        color: p.purple,
                        icon: Icons.science_outlined,
                      ),
                    ],
                    if (event.isDuplicate) ...<Widget>[
                      const SizedBox(width: 6),
                      _Badge(
                        text: event.duplicateInfo!.badgeLabel,
                        color: p.warning,
                        icon: Icons.content_copy_rounded,
                      ),
                    ],
                    if (event.isReplayed) ...<Widget>[
                      const SizedBox(width: 6),
                      _Badge(
                        text: 'REPLAYED',
                        color: p.accent,
                        icon: Icons.replay_rounded,
                      ),
                    ],
                    if (event.isGraphQl) ...<Widget>[
                      const SizedBox(width: 6),
                      _Badge(
                        text: event.graphQl!.operationType.shortBadge,
                        color: event.graphQl!.operationType ==
                                GraphQlOperationType.mutation
                            ? p.purple
                            : p.teal,
                        icon: Icons.hub_outlined,
                      ),
                    ],
                    if (event.isGraphQl &&
                        event.graphQl!.hasErrors) ...<Widget>[
                      const SizedBox(width: 6),
                      _Badge(
                        text: 'GQL ERR',
                        color: p.error,
                        icon: Icons.error_outline,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 6),
              // Row 2: Compact action toolbar (Replay, Edit & Replay, cURL, Export)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    if (ApiInspector.config.enableRequestReplay) ...<Widget>[
                      _ActionChip(
                        icon: _isReplaying
                            ? Icons.hourglass_top_rounded
                            : Icons.replay_rounded,
                        label: _isReplaying
                            ? 'Replaying...'
                            : (_feedbackLabel != null &&
                                    _feedbackLabel!.startsWith('Replayed')
                                ? _feedbackLabel!
                                : 'Replay'),
                        palette: p,
                        highlight: true,
                        onTap: _isReplaying ? () {} : _replayImmediately,
                      ),
                      const SizedBox(width: 5),
                      _ActionChip(
                        icon: Icons.edit_outlined,
                        label: 'Edit & Replay',
                        palette: p,
                        onTap: _openReplayEditor,
                      ),
                      const SizedBox(width: 5),
                    ],
                    _ActionChip(
                      icon: _feedbackLabel == 'cURL'
                          ? Icons.check
                          : Icons.terminal_rounded,
                      label: _feedbackLabel == 'cURL' ? 'Copied cURL' : 'cURL',
                      palette: p,
                      onTap: () => _copyWithFeedback(event.toCurl(), 'cURL'),
                    ),
                    const SizedBox(width: 5),
                    _ActionChip(
                      icon: Icons.compare_arrows_rounded,
                      label: 'Diff',
                      palette: p,
                      onTap: _openResponseDiff,
                    ),
                    const SizedBox(width: 5),
                    if (ApiInspector.config.enableMocking) ...<Widget>[
                      _ActionChip(
                        icon: Icons.science_outlined,
                        label: _feedbackLabel == 'Mock Active'
                            ? 'Mock Active'
                            : 'Mock',
                        palette: p,
                        onTap: _openMockRuleCreator,
                      ),
                      const SizedBox(width: 5),
                    ],
                    _ActionChip(
                      icon: _feedbackLabel == 'Report'
                          ? Icons.check
                          : Icons.bug_report_outlined,
                      label: _feedbackLabel == 'Report'
                          ? 'Copied Report'
                          : 'Bug Report',
                      palette: p,
                      onTap: () => _copyWithFeedback(
                        ApiInspector.generateBugReport(event),
                        'Report',
                      ),
                    ),
                    const SizedBox(width: 5),
                    _ActionChip(
                      icon: _feedbackLabel == 'JSON'
                          ? Icons.check
                          : Icons.data_object,
                      label:
                          _feedbackLabel == 'JSON' ? 'Copied JSON' : 'Export',
                      palette: p,
                      onTap: () => _copyWithFeedback(
                        ApiInspector.eventManager.exportEventAsJson(event),
                        'JSON',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              SelectableText(
                event.isGraphQl
                    ? '${event.graphQl!.displayTitle}  •  ${event.url}'
                    : event.url,
                maxLines: 2,
                style: InspectorPalette.monoStyle.copyWith(
                  fontSize: 12,
                  color: p.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    _MetaChip(
                      icon: Icons.layers_outlined,
                      text: event.screenName,
                      color: p.purple,
                      palette: p,
                    ),
                    if (event.isPrefetched) ...<Widget>[
                      const SizedBox(width: 6),
                      _MetaChip(
                        icon: Icons.bolt,
                        text: 'Prefetched from ${event.triggeredFromScreen}',
                        color: p.teal,
                        palette: p,
                      ),
                    ],
                    if (event.caller != null) ...<Widget>[
                      const SizedBox(width: 6),
                      _MetaChip(
                        icon: Icons.code_rounded,
                        text: event.caller!.displayLabel,
                        color: p.accent,
                        palette: p,
                      ),
                    ],
                    if (event.caller?.uiDisplayLabel != null &&
                        event.caller!.uiDisplayLabel !=
                            event.caller!.displayLabel) ...<Widget>[
                      const SizedBox(width: 6),
                      _MetaChip(
                        icon: Icons.widgets_outlined,
                        text: 'UI: ${event.caller!.uiDisplayLabel}',
                        color: p.purple,
                        palette: p,
                      ),
                    ],
                    const SizedBox(width: 6),
                    _MetaChip(
                      icon: Icons.http,
                      text: event.request.clientType,
                      color: p.accent,
                      palette: p,
                    ),
                    const SizedBox(width: 6),
                    _MetaChip(
                      icon: Icons.access_time,
                      text: DurationFormatter.formatTime(event.timestamp),
                      color: p.textMuted,
                      palette: p,
                    ),
                    if (event.response?.sizeBytes != null) ...<Widget>[
                      const SizedBox(width: 6),
                      _MetaChip(
                        icon: Icons.data_usage,
                        text: JsonFormatter.formatBytes(
                          event.response!.sizeBytes,
                        ),
                        color: p.teal,
                        palette: p,
                      ),
                    ],
                  ],
                ),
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
          if (event.isMocked) ...<Widget>[
            Container(
              padding: const EdgeInsets.all(11),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: p.purple.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.purple.withValues(alpha: 0.45)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.science_outlined, color: p.purple, size: 17),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'MOCK / CHAOS RULE APPLIED (${event.mockInfo!.summaryBadge})',
                          style: TextStyle(
                            color: p.purple,
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          event.mockInfo!.ruleName,
                          style: TextStyle(color: p.textPrimary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (event.isDuplicate) ...<Widget>[
            _buildDuplicateWarningCard(event, p),
            const SizedBox(height: 12),
          ],
          if (event.isGraphQl) ...<Widget>[
            _buildGraphQlCard(event, p),
            const SizedBox(height: 12),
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
              if (event.isReplayed)
                MapEntry<String, String>(
                  'Replayed From',
                  '${event.replayedFromEventId} (Inspector Replay)',
                ),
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

  Widget _buildGraphQlCard(ApiEvent event, InspectorPalette p) {
    final gql = event.graphQl!;
    final badgeColor = gql.operationType == GraphQlOperationType.mutation
        ? p.purple
        : gql.operationType == GraphQlOperationType.subscription
            ? p.warning
            : p.teal;

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (gql.hasErrors ? p.error : badgeColor).withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 9),
            child: Row(
              children: <Widget>[
                Icon(Icons.hub_outlined, size: 16, color: badgeColor),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'GRAPHQL OPERATION',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: badgeColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      SelectableText(
                        gql.displayTitle,
                        style: InspectorPalette.monoStyle.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (gql.query != null && gql.query!.isNotEmpty)
                  _ActionChip(
                    icon: _feedbackLabel == 'GQL'
                        ? Icons.check
                        : Icons.copy_rounded,
                    label:
                        _feedbackLabel == 'GQL' ? 'Copied Query' : 'Copy Query',
                    palette: p,
                    onTap: () => _copyWithFeedback(gql.query!, 'GQL'),
                  ),
              ],
            ),
          ),
          if (gql.hasErrors) ...<Widget>[
            Divider(height: 1, color: p.border),
            Container(
              padding: const EdgeInsets.all(10),
              color: p.error.withValues(alpha: 0.1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'GRAPHQL ERRORS (${gql.graphQlErrors.length})',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: p.error,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final msg in gql.graphQlErrors)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: SelectableText(
                        '• $msg',
                        style: TextStyle(fontSize: 12, color: p.textPrimary),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (gql.isBatched && gql.batchOperationNames.length > 1) ...<Widget>[
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                'Batched operations: ${gql.batchOperationNames.join(', ')}',
                style: InspectorPalette.monoStyle.copyWith(
                  fontSize: 11.5,
                  color: p.textSecondary,
                ),
              ),
            ),
          ],
          if (gql.query != null && gql.query!.isNotEmpty) ...<Widget>[
            Divider(height: 1, color: p.border),
            Container(
              padding: const EdgeInsets.all(10),
              constraints: const BoxConstraints(maxHeight: 160),
              decoration: BoxDecoration(
                color: p.codeBackground,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(9),
                ),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  gql.query!,
                  style: InspectorPalette.monoStyle.copyWith(
                    fontSize: 11.5,
                    height: 1.4,
                    color: p.textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDuplicateWarningCard(ApiEvent event, InspectorPalette p) {
    final dup = event.duplicateInfo!;
    final callerHint = event.caller != null
        ? ' • Triggered by ${event.caller!.displayLabel}'
        : '';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.warning.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.warning.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.content_copy_rounded, color: p.warning, size: 18),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'DUPLICATE API CALL DETECTED (${dup.badgeLabel})',
                  style: TextStyle(
                    color: p.warning,
                    fontWeight: FontWeight.w700,
                    fontSize: 11.5,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Identical request fired ${dup.occurrenceCount}x within '
                  '${DurationFormatter.formatDuration(dup.window)} '
                  '(+${DurationFormatter.formatDuration(dup.deltaFromPrevious)} '
                  'after ${dup.previousEventId})$callerHint.',
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
                if (widget.onSelectEvent != null &&
                    ApiInspector.storage.getEventById(dup.firstEventId) !=
                        null) ...<Widget>[
                  const SizedBox(height: 8),
                  _ActionChip(
                    icon: Icons.open_in_new_rounded,
                    label: 'View Original (${dup.firstEventId})',
                    palette: p,
                    constrainText: true,
                    onTap: () => widget.onSelectEvent!(dup.firstEventId),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCallerOriginCard(ApiEvent event, InspectorPalette p) {
    final caller = event.caller!;
    final isStartup = event.screenName == 'AppStartup';

    final steps = <_FlowStepData>[
      if (caller.uiFrame != null)
        _FlowStepData(
          badge: 'UI SCREEN / WIDGET',
          title: caller.uiFrame!.methodName.isNotEmpty
              ? '${caller.uiFrame!.displayMember}()'
              : caller.uiFrame!.displayMember,
          subtitle: caller.uiFrame!.shortLocation.isNotEmpty
              ? 'Screen: ${event.screenName}  •  ${caller.uiFrame!.shortLocation}'
              : 'Screen: ${event.screenName}',
          icon: Icons.phone_iphone_rounded,
          color: p.purple,
        )
      else
        _FlowStepData(
          badge: isStartup ? 'APP INITIALIZATION' : 'ACTIVE UI SCREEN',
          title: event.screenName,
          subtitle: isStartup
              ? 'Triggered in main() / onInit() before first screen push'
              : (event.isPrefetched
                  ? 'Prefetched while on ${event.triggeredFromScreen}'
                  : 'Active route when request started'),
          icon: isStartup
              ? Icons.rocket_launch_outlined
              : Icons.phone_iphone_rounded,
          color: isStartup ? p.teal : p.purple,
        ),
      if (caller.uiFrame == null ||
          caller.primary.displayMember != caller.uiFrame!.displayMember)
        _FlowStepData(
          badge: caller.controllerFrame != null
              ? 'CONTROLLER / LOGIC'
              : 'CALLER FUNCTION',
          title: caller.primary.methodName.isNotEmpty
              ? '${caller.displayLabel}()'
              : caller.displayLabel,
          subtitle: caller.ideLocation.isNotEmpty
              ? caller.ideLocation
              : caller.shortLocation,
          icon: Icons.bolt_rounded,
          color: p.accent,
        ),
      if (caller.serviceFrame != null)
        _FlowStepData(
          badge: 'API SERVICE / CLIENT',
          title: caller.serviceFrame!.methodName.isNotEmpty
              ? '${caller.serviceFrame!.displayMember}()'
              : caller.serviceFrame!.displayMember,
          subtitle: caller.serviceFrame!.shortLocation,
          icon: Icons.cloud_sync_outlined,
          color: p.teal,
        ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 9),
            child: Row(
              children: <Widget>[
                Icon(Icons.account_tree_outlined, size: 16, color: p.accent),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'CALLER & UI ORIGIN',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: p.accent,
                        ),
                      ),
                      Text(
                        'Call Chain (UI → Controller → API)',
                        style: TextStyle(fontSize: 10.5, color: p.textMuted),
                      ),
                    ],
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
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Column(
              children: <Widget>[
                for (int i = 0; i < steps.length; i++)
                  _buildFlowStepRow(
                    step: steps[i],
                    isLast: i == steps.length - 1,
                    palette: p,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFlowStepRow({
    required _FlowStepData step,
    required bool isLast,
    required InspectorPalette palette,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 26,
            child: Column(
              children: <Widget>[
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: step.color.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: step.color.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Icon(step.icon, size: 13, color: step.color),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: palette.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 2 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    step.badge,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: step.color,
                    ),
                  ),
                  const SizedBox(height: 2),
                  SelectableText(
                    step.title,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                  if (step.subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    SelectableText(
                      step.subtitle,
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 10.5,
                        color: palette.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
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

class _FlowStepData {
  const _FlowStepData({
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  final String badge;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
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
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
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
    this.highlight = false,
    this.constrainText = false,
  });

  final IconData icon;
  final String label;
  final InspectorPalette palette;
  final VoidCallback onTap;
  final bool highlight;
  final bool constrainText;

  @override
  Widget build(BuildContext context) {
    final textWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: highlight ? palette.accent : palette.textPrimary,
      ),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: highlight
              ? palette.accent.withValues(alpha: 0.16)
              : palette.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: highlight ? palette.accent : palette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 12.5, color: palette.accent),
            const SizedBox(width: 4),
            if (constrainText) Flexible(child: textWidget) else textWidget,
          ],
        ),
      ),
    );
  }
}
