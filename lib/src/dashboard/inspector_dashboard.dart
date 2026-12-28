// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_inspector.dart';
import '../core/inspector_controller.dart';
import '../models/api_event.dart';
import '../services/performance_monitor.dart';
import '../utils/duration_formatter.dart';
import '../utils/json_formatter.dart';
import '../utils/platform_utils.dart';
import 'console_viewer.dart';
import 'filter_panel.dart';
import 'inspector_theme.dart';
import 'mock_rules_panel.dart';
import 'request_details.dart';
import 'request_list.dart';
import 'waterfall_timeline.dart';
import 'websocket_viewer.dart';

/// Complete responsive In-App API Inspector Dashboard.
///
/// Adapts smoothly between desktop/web side-panel/split-view and mobile
/// full-screen inspection workflows.
class InspectorDashboard extends StatefulWidget {
  const InspectorDashboard({
    super.key,
    this.onClose,
    this.onMinimize,
    this.isExpandedFullScreen,
    this.onToggleExpandFullScreen,
  });

  final VoidCallback? onClose;
  final VoidCallback? onMinimize;
  final bool? isExpandedFullScreen;
  final VoidCallback? onToggleExpandFullScreen;

  @override
  State<InspectorDashboard> createState() => _InspectorDashboardState();
}

class _InspectorDashboardState extends State<InspectorDashboard> {
  String? _exportedJsonPreview;
  bool _exportCopied = false;
  bool _harCopied = false;

  late final Listenable _combinedListenable;

  @override
  void initState() {
    super.initState();
    _combinedListenable = Listenable.merge(<Listenable>[
      ApiInspector.storage,
      ApiInspector.storage.webSocketNotifier,
      ApiInspector.mockService,
      ApiInspector.controller,
      ApiInspector.isPausedNotifier,
      ApiInspector.screenTracker.currentScreenNotifier,
    ]);
  }

  Future<void> _exportJson({bool includeConsole = false}) async {
    final json = ApiInspector.exportHistoryAsJson(
      includeConsoleLogs: includeConsole,
    );
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    setState(() {
      _exportedJsonPreview = json;
      _exportCopied = true;
      _harCopied = false;
    });
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _exportCopied = false);
      }
    });
  }

  Future<void> _exportHar() async {
    final har = ApiInspector.exportHistoryAsHar();
    await Clipboard.setData(ClipboardData(text: har));
    if (!mounted) return;
    setState(() {
      _exportedJsonPreview = har;
      _harCopied = true;
      _exportCopied = false;
    });
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _harCopied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _combinedListenable,
      builder: (context, _) {
        final controller = ApiInspector.controller;
        final config = ApiInspector.config;
        final p = InspectorPalette.of(controller.darkMode);
        final events = ApiInspector.events;
        final metrics = ApiInspector.storage.metricsFor(
          slowThreshold: config.slowRequestThreshold,
        );
        final isPaused = ApiInspector.isPaused;
        final currentScreen = ApiInspector.currentScreen;

        return Theme(
          data: p.toThemeData(),
          child: Material(
            color: p.background,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 780;
                final selectedEvent = controller.selectedEventId != null
                    ? ApiInspector.storage
                        .getEventById(controller.selectedEventId!)
                    : null;

                return SafeArea(
                  child: Column(
                    children: <Widget>[
                      _buildHeader(
                        p: p,
                        currentScreen: currentScreen,
                        isPaused: isPaused,
                        controller: controller,
                      ),
                      if (isPaused)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          color: p.warning.withValues(alpha: 0.16),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.pause_circle_outline,
                                size: 15,
                                color: p.warning,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Monitoring is paused. New API requests are not being captured.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.warning,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: p.warning,
                                ),
                                onPressed: ApiInspector.resume,
                                child: const Text('Resume'),
                              ),
                            ],
                          ),
                        ),
                      if (ApiInspector.mockService.hasActiveRules)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          color: p.purple.withValues(alpha: 0.16),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.science_outlined,
                                size: 15,
                                color: p.purple,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${ApiInspector.mockService.activeRuleCount} Mock / Chaos rule${ApiInspector.mockService.activeRuleCount == 1 ? '' : 's'} active',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.purple,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: p.purple,
                                ),
                                onPressed: () =>
                                    controller.selectTab(InspectorTab.mocks),
                                child: const Text('Manage'),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: p.warning,
                                ),
                                onPressed: ApiInspector.disableAllMockRules,
                                child: const Text('Disable All'),
                              ),
                            ],
                          ),
                        ),
                      if (!isWide)
                        _buildHorizontalNav(
                          p: p,
                          controller: controller,
                          metrics: metrics,
                          consoleCount: ApiInspector.storage.consoleLogCount,
                        ),
                      Expanded(
                        child: Row(
                          children: <Widget>[
                            if (isWide)
                              _buildSideNav(
                                p: p,
                                controller: controller,
                                metrics: metrics,
                                consoleCount:
                                    ApiInspector.storage.consoleLogCount,
                              ),
                            Expanded(
                              child: _buildActiveSection(
                                p: p,
                                isWide: isWide,
                                controller: controller,
                                events: events,
                                metrics: metrics,
                                selectedEvent: selectedEvent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader({
    required InspectorPalette p,
    required String currentScreen,
    required bool isPaused,
    required InspectorController controller,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: p.accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.radar, size: 17, color: p.accent),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'API Inspector',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                Row(
                  children: <Widget>[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: isPaused ? p.warning : p.success,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        '$currentScreen • ${PlatformUtils.platformLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: isPaused ? 'Resume monitoring' : 'Pause monitoring',
            icon: Icon(
              isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              size: 19,
              color: isPaused ? p.warning : p.textSecondary,
            ),
            onPressed: isPaused ? ApiInspector.resume : ApiInspector.pause,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Clear API history',
            icon: Icon(Icons.delete_sweep_outlined,
                size: 19, color: p.textSecondary),
            onPressed: ApiInspector.events.isEmpty
                ? null
                : () {
                    ApiInspector.clearHistory();
                    controller.clearSelectedEvent();
                  },
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: controller.darkMode ? 'Light theme' : 'Dark theme',
            icon: Icon(
              controller.darkMode
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              size: 18,
              color: p.textSecondary,
            ),
            onPressed: controller.toggleDarkMode,
          ),
          if (widget.onToggleExpandFullScreen != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: (widget.isExpandedFullScreen ?? false)
                  ? 'Dock as side panel'
                  : 'Expand full screen',
              icon: Icon(
                (widget.isExpandedFullScreen ?? false)
                    ? Icons.close_fullscreen
                    : Icons.open_in_full,
                size: 17,
                color: p.textSecondary,
              ),
              onPressed: widget.onToggleExpandFullScreen,
            ),
          if (widget.onMinimize != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Minimize',
              icon: Icon(Icons.minimize_rounded,
                  size: 19, color: p.textSecondary),
              onPressed: widget.onMinimize,
            ),
          if (widget.onClose != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Close Inspector',
              icon: Icon(Icons.close, size: 19, color: p.textSecondary),
              onPressed: widget.onClose,
            ),
        ],
      ),
    );
  }

  Widget _buildSideNav({
    required InspectorPalette p,
    required InspectorController controller,
    required InspectorMetrics metrics,
    required int consoleCount,
  }) {
    return Container(
      width: 170,
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(right: BorderSide(color: p.border)),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        children: InspectorTab.values.map((tab) {
          final selected = controller.activeTab == tab;
          final badge = _tabBadge(tab, metrics, consoleCount);
          return Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: InkWell(
              onTap: () => controller.selectTab(tab),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: selected
                      ? p.accent.withValues(alpha: 0.16)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      _tabIcon(tab),
                      size: 17,
                      color: selected ? p.accent : p.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tab.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? p.accent : p.textSecondary,
                        ),
                      ),
                    ),
                    if (badge != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: _tabBadgeColor(tab, p).withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: _tabBadgeColor(tab, p),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }

  Widget _buildHorizontalNav({
    required InspectorPalette p,
    required InspectorController controller,
    required InspectorMetrics metrics,
    required int consoleCount,
  }) {
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: InspectorTab.values.map((tab) {
          final selected = controller.activeTab == tab;
          final badge = _tabBadge(tab, metrics, consoleCount);
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: InkWell(
              onTap: () => controller.selectTab(tab),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: selected
                      ? p.accent.withValues(alpha: 0.16)
                      : p.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: selected ? p.accent : p.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      _tabIcon(tab),
                      size: 14,
                      color: selected ? p.accent : p.textMuted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      tab.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? p.accent : p.textSecondary,
                      ),
                    ),
                    if (badge != null) ...<Widget>[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: _tabBadgeColor(tab, p).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: _tabBadgeColor(tab, p),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }

  Widget _buildActiveSection({
    required InspectorPalette p,
    required bool isWide,
    required InspectorController controller,
    required List<ApiEvent> events,
    required InspectorMetrics metrics,
    required ApiEvent? selectedEvent,
  }) {
    final slowThreshold = ApiInspector.config.slowRequestThreshold;

    // On narrow screens, selecting an event opens the full details pane.
    if (!isWide && selectedEvent != null) {
      return InspectorRequestDetails(
        event: selectedEvent,
        palette: p,
        slowThreshold: slowThreshold,
        onBack: controller.clearSelectedEvent,
        onSelectEvent: controller.selectEvent,
      );
    }

    switch (controller.activeTab) {
      case InspectorTab.dashboard:
        return _buildDashboardOverview(
          p: p,
          metrics: metrics,
          events: events,
          controller: controller,
        );
      case InspectorTab.allRequests:
        final filtered = events
            .where((e) => controller.filter.matches(
                  e,
                  slowThreshold: slowThreshold,
                ))
            .toList(growable: false);
        return _buildMasterDetail(
          isWide: isWide,
          p: p,
          selectedEvent: selectedEvent,
          slowThreshold: slowThreshold,
          controller: controller,
          master: Column(
            children: <Widget>[
              InspectorFilterPanel(
                filter: controller.filter,
                availableScreens: ApiInspector.storage.screenNames,
                availableCallers: ApiInspector.storage.callerClassNames,
                palette: p,
                onChanged: controller.updateFilter,
              ),
              Expanded(
                child: InspectorRequestList(
                  events: filtered,
                  palette: p,
                  slowThreshold: slowThreshold,
                  selectedEventId: selectedEvent?.id,
                  emptyTitle:
                      controller.filter.hasActiveFilters && events.isNotEmpty
                          ? 'No requests match active filters'
                          : 'No API requests captured yet',
                  emptySubtitle: controller.filter.hasActiveFilters &&
                          events.isNotEmpty
                      ? 'Tap "Reset" above to show all ${events.length} captured requests.'
                      : 'Navigate screens and trigger network calls to inspect them live.',
                  onSelect: (e) => controller.selectEvent(e.id),
                ),
              ),
            ],
          ),
        );
      case InspectorTab.screens:
        return _buildScreensView(
          p: p,
          isWide: isWide,
          metrics: metrics,
          controller: controller,
          selectedEvent: selectedEvent,
          slowThreshold: slowThreshold,
        );
      case InspectorTab.timeline:
        return _buildMasterDetail(
          isWide: isWide,
          p: p,
          selectedEvent: selectedEvent,
          slowThreshold: slowThreshold,
          controller: controller,
          master: InspectorWaterfallTimeline(
            events: events,
            availableScreens: ApiInspector.storage.screenNames,
            palette: p,
            slowThreshold: slowThreshold,
            selectedEventId: selectedEvent?.id,
            onSelect: (e) => controller.selectEvent(e.id),
          ),
        );
      case InspectorTab.sockets:
        return ListenableBuilder(
          listenable: ApiInspector.storage.webSocketNotifier,
          builder: (context, _) => InspectorWebSocketViewer(
            events: ApiInspector.webSocketEvents,
            urls: ApiInspector.storage.webSocketUrls,
            palette: p,
            onClear: ApiInspector.clearWebSocketEvents,
          ),
        );
      case InspectorTab.mocks:
        return InspectorMockRulesPanel(palette: p);
      case InspectorTab.failed:
        final failed = events
            .where((e) => e.isError || e.isCancelled)
            .toList(growable: false);
        return _buildMasterDetail(
          isWide: isWide,
          p: p,
          selectedEvent: selectedEvent,
          slowThreshold: slowThreshold,
          controller: controller,
          master: InspectorRequestList(
            events: failed,
            palette: p,
            slowThreshold: slowThreshold,
            selectedEventId: selectedEvent?.id,
            emptyTitle: 'No failed requests',
            emptySubtitle: 'All monitored API calls are currently healthy.',
            onSelect: (e) => controller.selectEvent(e.id),
          ),
        );
      case InspectorTab.slow:
        final slow =
            events.where((e) => e.isSlow(slowThreshold)).toList(growable: false)
              ..sort(
                (a, b) => (b.duration ?? Duration.zero)
                    .compareTo(a.duration ?? Duration.zero),
              );
        return _buildMasterDetail(
          isWide: isWide,
          p: p,
          selectedEvent: selectedEvent,
          slowThreshold: slowThreshold,
          controller: controller,
          master: Column(
            children: <Widget>[
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(bottom: BorderSide(color: p.border)),
                ),
                child: Text(
                  'Threshold: >= ${DurationFormatter.formatDuration(slowThreshold)} (sorted slowest first)',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ),
              Expanded(
                child: InspectorRequestList(
                  events: slow,
                  palette: p,
                  slowThreshold: slowThreshold,
                  selectedEventId: selectedEvent?.id,
                  emptyTitle: 'No slow requests detected',
                  emptySubtitle:
                      'Requests slower than ${DurationFormatter.formatDuration(slowThreshold)} will appear here.',
                  onSelect: (e) => controller.selectEvent(e.id),
                ),
              ),
            ],
          ),
        );
      case InspectorTab.console:
        return ListenableBuilder(
          listenable: ApiInspector.storage.consoleNotifier,
          builder: (context, _) => InspectorConsoleViewer(
            logs: ApiInspector.consoleLogs,
            palette: p,
            searchQuery: controller.consoleSearchQuery,
            levelFilter: controller.consoleLevelFilter,
            autoScroll: controller.consoleAutoScroll,
            onSearchChanged: controller.setConsoleSearchQuery,
            onLevelFilterChanged: controller.setConsoleLevelFilter,
            onToggleAutoScroll: controller.toggleConsoleAutoScroll,
            onClear: ApiInspector.clearConsoleLogs,
            onInspectEvent: (eventId) {
              controller.selectTab(InspectorTab.allRequests);
              controller.selectEvent(eventId);
            },
          ),
        );
      case InspectorTab.settings:
        return _buildSettingsView(p, controller);
    }
  }

  Widget _buildMasterDetail({
    required bool isWide,
    required InspectorPalette p,
    required Widget master,
    required ApiEvent? selectedEvent,
    required Duration slowThreshold,
    required InspectorController controller,
  }) {
    if (!isWide || selectedEvent == null) {
      return master;
    }
    return Row(
      children: <Widget>[
        Expanded(flex: 5, child: master),
        VerticalDivider(width: 1, color: p.border),
        Expanded(
          flex: 6,
          child: InspectorRequestDetails(
            event: selectedEvent,
            palette: p,
            slowThreshold: slowThreshold,
            onBack: controller.clearSelectedEvent,
            onSelectEvent: controller.selectEvent,
          ),
        ),
      ],
    );
  }

  Widget _buildDashboardOverview({
    required InspectorPalette p,
    required InspectorMetrics metrics,
    required List<ApiEvent> events,
    required InspectorController controller,
  }) {
    final config = ApiInspector.config;
    final slowThreshold = config.slowRequestThreshold;
    final duplicateEvents =
        events.where((e) => e.isDuplicate).take(4).toList(growable: false);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            _StatCard(
              label: 'Total Requests',
              value: '${metrics.total}',
              icon: Icons.swap_vert,
              color: p.accent,
              palette: p,
              onTap: () => controller.selectTab(InspectorTab.allRequests),
            ),
            _StatCard(
              label: 'Successful',
              value: '${metrics.success}',
              icon: Icons.check_circle_outline,
              color: p.success,
              palette: p,
            ),
            _StatCard(
              label: 'Failed',
              value: '${metrics.failed}',
              icon: Icons.error_outline,
              color: p.error,
              palette: p,
              onTap: () => controller.selectTab(InspectorTab.failed),
            ),
            _StatCard(
              label: 'Duplicates',
              value: '${metrics.duplicates}',
              subtitle: metrics.duplicates > 0
                  ? 'Window: ${DurationFormatter.formatDuration(config.duplicateWindow)}'
                  : 'None detected',
              icon: Icons.content_copy_rounded,
              color: metrics.duplicates > 0 ? p.warning : p.textMuted,
              palette: p,
              onTap: controller.openDuplicateRequests,
            ),
            _StatCard(
              label: 'Pending',
              value: '${metrics.pending}',
              icon: Icons.hourglass_top,
              color: p.teal,
              palette: p,
            ),
            _StatCard(
              label: 'Avg Response',
              value: DurationFormatter.formatDuration(metrics.averageDuration),
              subtitle: metrics.p95Duration != null
                  ? 'P95: ${DurationFormatter.formatDuration(metrics.p95Duration)}'
                  : null,
              icon: Icons.timer_outlined,
              color: p.purple,
              palette: p,
            ),
            _StatCard(
              label: 'Slow Calls',
              value: '${metrics.slow}',
              subtitle: JsonFormatter.formatBytes(metrics.totalBytesReceived),
              icon: Icons.speed,
              color: p.warning,
              palette: p,
              onTap: () => controller.selectTab(InspectorTab.slow),
            ),
          ],
        ),
        if (duplicateEvents.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(
              color: p.warning.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.warning.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 9, 8, 8),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.content_copy_rounded,
                        size: 15,
                        color: p.warning,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'DUPLICATE API CALLS DETECTED (${metrics.duplicates})',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                            color: p.warning,
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: p.warning,
                        ),
                        onPressed: controller.openDuplicateRequests,
                        child: const Text('Inspect all'),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.warning.withValues(alpha: 0.3)),
                for (var i = 0; i < duplicateEvents.length; i++) ...<Widget>[
                  InkWell(
                    onTap: () {
                      controller.selectTab(InspectorTab.allRequests);
                      controller.selectEvent(duplicateEvents[i].id);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: <Widget>[
                          _MiniPill(
                            text: duplicateEvents[i].duplicateInfo!.badgeLabel,
                            color: p.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '${duplicateEvents[i].method} ${duplicateEvents[i].displayTitle}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: InspectorPalette.monoStyle.copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${duplicateEvents[i].screenName}'
                                  '${duplicateEvents[i].caller != null ? ' › ${duplicateEvents[i].caller!.displayLabel}()' : ''}'
                                  ' • +${DurationFormatter.formatDuration(duplicateEvents[i].duplicateInfo!.deltaFromPrevious)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 16,
                            color: p.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (i < duplicateEvents.length - 1)
                    Divider(
                      height: 1,
                      color: p.warning.withValues(alpha: 0.2),
                    ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: <Widget>[
            Text(
              'API CALLS BY SCREEN',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: p.textMuted,
              ),
            ),
            const Spacer(),
            if (metrics.screenMetrics.isNotEmpty)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: p.accent,
                ),
                onPressed: () => controller.selectTab(InspectorTab.screens),
                child: const Text('View all'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (metrics.screenMetrics.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.border),
            ),
            child: Text(
              'Navigate through screens to see per-screen API groups.',
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: metrics.screenMetrics.take(8).map((sm) {
              return InkWell(
                onTap: () => controller.openScreenRequests(sm.screenName),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: sm.failed > 0
                          ? p.error.withValues(alpha: 0.45)
                          : p.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.layers_outlined, size: 15, color: p.purple),
                      const SizedBox(width: 6),
                      Text(
                        sm.screenName,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _MiniPill(text: '${sm.total}', color: p.accent),
                      if (sm.failed > 0) ...<Widget>[
                        const SizedBox(width: 4),
                        _MiniPill(text: '${sm.failed} err', color: p.error),
                      ],
                      if (sm.duplicates > 0) ...<Widget>[
                        const SizedBox(width: 4),
                        _MiniPill(
                            text: '${sm.duplicates} dup', color: p.warning),
                      ],
                    ],
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        const SizedBox(height: 16),
        Row(
          children: <Widget>[
            Text(
              'LATEST API CALLS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: p.textMuted,
              ),
            ),
            const Spacer(),
            if (events.isNotEmpty)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: p.accent,
                ),
                onPressed: () => controller.selectTab(InspectorTab.allRequests),
                child: const Text('All requests'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: events.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    'No requests captured yet.',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                )
              : Column(
                  children: events.take(10).map((event) {
                    return Column(
                      children: <Widget>[
                        InspectorRequestTile(
                          event: event,
                          palette: p,
                          slowThreshold: slowThreshold,
                          onTap: () {
                            controller.selectTab(InspectorTab.allRequests);
                            controller.selectEvent(event.id);
                          },
                        ),
                        Divider(
                          height: 1,
                          color: p.border.withValues(alpha: 0.4),
                        ),
                      ],
                    );
                  }).toList(growable: false),
                ),
        ),
      ],
    );
  }

  Widget _buildScreensView({
    required InspectorPalette p,
    required bool isWide,
    required InspectorMetrics metrics,
    required InspectorController controller,
    required ApiEvent? selectedEvent,
    required Duration slowThreshold,
  }) {
    final grouped = ApiInspector.storage.eventsGroupedByScreen();
    final screenList = metrics.screenMetrics;

    if (screenList.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.layers_clear_outlined, size: 38, color: p.textMuted),
              const SizedBox(height: 8),
              Text(
                'No screens recorded yet',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Attach ApiInspector.navigatorObserver to MaterialApp to group API calls automatically by screen.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
            ],
          ),
        ),
      );
    }

    final activeScreen = controller.selectedScreenName != null &&
            grouped.containsKey(controller.selectedScreenName)
        ? controller.selectedScreenName!
        : screenList.first.screenName;
    final screenEvents = grouped[activeScreen] ?? const <ApiEvent>[];

    final screenPicker = ListView.separated(
      padding: const EdgeInsets.all(10),
      itemCount: screenList.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final sm = screenList[index];
        final isSelected = sm.screenName == activeScreen;
        return InkWell(
          onTap: () => controller.selectScreen(sm.screenName),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isSelected ? p.purple.withValues(alpha: 0.14) : p.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected ? p.purple : p.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.layers_outlined, size: 15, color: p.purple),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        sm.screenName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      DurationFormatter.formatDuration(sm.averageDuration),
                      style: InspectorPalette.monoStyle.copyWith(
                        fontSize: 11,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: <Widget>[
                    _MiniPill(text: '${sm.total} total', color: p.accent),
                    _MiniPill(text: '${sm.success} ok', color: p.success),
                    if (sm.failed > 0)
                      _MiniPill(text: '${sm.failed} failed', color: p.error),
                    if (sm.slow > 0)
                      _MiniPill(text: '${sm.slow} slow', color: p.warning),
                    if (sm.duplicates > 0)
                      _MiniPill(text: '${sm.duplicates} dup', color: p.warning),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    final screenRequestsPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.layers, size: 16, color: p.purple),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$activeScreen (${screenEvents.length} requests)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: InspectorRequestList(
            events: screenEvents,
            palette: p,
            slowThreshold: slowThreshold,
            selectedEventId: selectedEvent?.id,
            showScreenBadge: false,
            onSelect: (e) => controller.selectEvent(e.id),
          ),
        ),
      ],
    );

    if (isWide) {
      return Row(
        children: <Widget>[
          SizedBox(width: 240, child: screenPicker),
          VerticalDivider(width: 1, color: p.border),
          Expanded(
            flex: 5,
            child: screenRequestsPane,
          ),
          if (selectedEvent != null) ...<Widget>[
            VerticalDivider(width: 1, color: p.border),
            Expanded(
              flex: 6,
              child: InspectorRequestDetails(
                event: selectedEvent,
                palette: p,
                slowThreshold: slowThreshold,
                onBack: controller.clearSelectedEvent,
                onSelectEvent: controller.selectEvent,
              ),
            ),
          ],
        ],
      );
    }

    // Mobile layout: horizontal screen chips + filtered list below.
    return Column(
      children: <Widget>[
        Container(
          height: 50,
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            itemCount: screenList.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final sm = screenList[index];
              final isSelected = sm.screenName == activeScreen;
              return InkWell(
                onTap: () => controller.selectScreen(sm.screenName),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? p.purple.withValues(alpha: 0.18)
                        : p.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSelected ? p.purple : p.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        sm.screenName,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected ? p.purple : p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _MiniPill(
                        text: '${sm.total}',
                        color: sm.failed > 0 ? p.error : p.accent,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(child: screenRequestsPane),
      ],
    );
  }

  Widget _buildSettingsView(
    InspectorPalette p,
    InspectorController controller,
  ) {
    final config = ApiInspector.config;
    final isPaused = ApiInspector.isPaused;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: <Widget>[
        _SettingsCard(
          title: 'MONITORING & LOGGING',
          palette: p,
          children: <Widget>[
            SwitchListTile(
              dense: true,
              title: const Text('Capture API Requests'),
              subtitle: const Text('Pause or resume live request recording'),
              value: !isPaused,
              onChanged: (val) =>
                  val ? ApiInspector.resume() : ApiInspector.pause(),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('IDE Debug Console Logs'),
              subtitle: const Text('Print formatted API logs to Debug Console'),
              value: config.showConsoleLogs,
              onChanged: (val) => ApiInspector.updateConfig(
                config.copyWith(showConsoleLogs: val),
              ),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Capture App Console Logs'),
              subtitle: const Text(
                'Show debugPrint() and Flutter errors inside Console tab',
              ),
              value: config.captureAppConsoleLogs,
              onChanged: (val) => ApiInspector.updateConfig(
                config.copyWith(captureAppConsoleLogs: val),
              ),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Show Headers in Console'),
              subtitle: const Text('Include masked headers in console logs'),
              value: config.showHeaders,
              onChanged: (val) => ApiInspector.updateConfig(
                config.copyWith(showHeaders: val),
              ),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Dark Theme'),
              subtitle:
                  const Text('Switch Inspector panel between Dark & Light'),
              value: controller.darkMode,
              onChanged: controller.setDarkMode,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _SettingsCard(
          title: 'THRESHOLDS & MEMORY LIMITS',
          palette: p,
          children: <Widget>[
            ListTile(
              dense: true,
              title: const Text('Slow Request Threshold'),
              subtitle: Text(
                'Currently ${DurationFormatter.formatDuration(config.slowRequestThreshold)}',
              ),
              trailing: DropdownButton<int>(
                value: <int>[300, 500, 1000, 2000, 5000]
                        .contains(config.slowRequestThreshold.inMilliseconds)
                    ? config.slowRequestThreshold.inMilliseconds
                    : 1000,
                dropdownColor: p.surface,
                items: const <int>[300, 500, 1000, 2000, 5000]
                    .map(
                      (ms) => DropdownMenuItem<int>(
                        value: ms,
                        child: Text('${ms}ms'),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (ms) {
                  if (ms != null) {
                    ApiInspector.updateConfig(
                      config.copyWith(
                        slowRequestThreshold: Duration(milliseconds: ms),
                      ),
                    );
                  }
                },
              ),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Detect Duplicate API Calls'),
              subtitle: const Text(
                'Flag identical requests fired repeatedly within the window',
              ),
              value: config.enableDuplicateDetection,
              onChanged: (val) => ApiInspector.updateConfig(
                config.copyWith(enableDuplicateDetection: val),
              ),
            ),
            if (config.enableDuplicateDetection)
              ListTile(
                dense: true,
                title: const Text('Duplicate Detection Window'),
                subtitle: Text(
                  'Flag identical calls within ${DurationFormatter.formatDuration(config.duplicateWindow)}',
                ),
                trailing: DropdownButton<int>(
                  value: <int>[1000, 2000, 3000, 5000, 10000]
                          .contains(config.duplicateWindow.inMilliseconds)
                      ? config.duplicateWindow.inMilliseconds
                      : 3000,
                  dropdownColor: p.surface,
                  items: const <int>[1000, 2000, 3000, 5000, 10000]
                      .map(
                        (ms) => DropdownMenuItem<int>(
                          value: ms,
                          child: Text('${ms ~/ 1000}s'),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (ms) {
                    if (ms != null) {
                      ApiInspector.updateConfig(
                        config.copyWith(
                          duplicateWindow: Duration(milliseconds: ms),
                        ),
                      );
                    }
                  },
                ),
              ),
            SwitchListTile(
              dense: true,
              title: const Text('Detect GraphQL Operations'),
              subtitle: const Text(
                'Display query/mutation operationName instead of POST /graphql',
              ),
              value: config.enableGraphQlDetection,
              onChanged: (val) => ApiInspector.updateConfig(
                config.copyWith(enableGraphQlDetection: val),
              ),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Enable API Mocking & Chaos Mode'),
              subtitle: const Text(
                'Allow active mock/chaos rules to intercept Dio & http calls',
              ),
              value: config.enableMocking,
              onChanged: (val) => ApiInspector.updateConfig(
                config.copyWith(enableMocking: val),
              ),
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Enable Request Replay & Editor'),
              subtitle: const Text(
                'Show 1-tap Replay and Edit & Replay (Mini Postman) actions',
              ),
              value: config.enableRequestReplay,
              onChanged: (val) => ApiInspector.updateConfig(
                config.copyWith(enableRequestReplay: val),
              ),
            ),
            ListTile(
              dense: true,
              title: const Text('Max Requests in Memory'),
              subtitle: Text(
                '${ApiInspector.storage.eventCount} / ${config.maxRequests} stored (FIFO eviction)',
              ),
              trailing: DropdownButton<int>(
                value: <int>[100, 250, 500, 1000].contains(config.maxRequests)
                    ? config.maxRequests
                    : 500,
                dropdownColor: p.surface,
                items: const <int>[100, 250, 500, 1000]
                    .map(
                      (count) => DropdownMenuItem<int>(
                        value: count,
                        child: Text('$count'),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (count) {
                  if (count != null) {
                    ApiInspector.updateConfig(
                      config.copyWith(maxRequests: count),
                    );
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _SettingsCard(
          title: 'SCREEN RESOLUTION & PREFETCH RULES',
          palette: p,
          children: <Widget>[
            SwitchListTile(
              dense: true,
              title: const Text('Track Controller & UI Caller Origin'),
              subtitle: const Text(
                'Captures Controller/Bloc + UI Widget stack chain & file:line',
              ),
              value: config.enableCallerTracking,
              onChanged: (v) => ApiInspector.updateConfig(
                config.copyWith(enableCallerTracking: v),
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Priority: 1) Per-request override (${config.screenExtraKey} / withScreen)  '
                    '→  2) URL screenRules (${config.screenRules.length})  '
                    '→  3) Active Route',
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                  if (config.screenRules.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    ...config.screenRules.entries.map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '• ${entry.key}  →  ${entry.value}',
                          style: InspectorPalette.monoStyle.copyWith(
                            fontSize: 11.5,
                            color: p.purple,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _SettingsCard(
          title: 'SECURITY MASKING RULES',
          palette: p,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Masked Headers: ${config.sensitiveHeaders.join(', ')}',
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Masked JSON Keys: ${config.sensitiveKeys.join(', ')}',
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Max Body Capture: ${JsonFormatter.formatBytes(config.maxBodyBytes)} • Local in-memory only (zero remote upload)',
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _SettingsCard(
          title: 'EXPORT & DATA MANAGEMENT',
          palette: p,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  ElevatedButton.icon(
                    onPressed: () => _exportJson(includeConsole: false),
                    icon: Icon(
                      _exportCopied ? Icons.check : Icons.download_rounded,
                      size: 16,
                    ),
                    label: Text(
                      _exportCopied
                          ? 'Masked JSON Copied!'
                          : 'Export History JSON',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _exportHar,
                    icon: Icon(
                      _harCopied ? Icons.check : Icons.archive_outlined,
                      size: 16,
                    ),
                    label: Text(
                      _harCopied ? 'HAR 1.2 Copied!' : 'Export HAR 1.2',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _exportJson(includeConsole: true),
                    icon: const Icon(Icons.terminal, size: 16),
                    label: const Text('Export + Console'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: p.error),
                    onPressed: () {
                      ApiInspector.clearAll();
                      setState(() => _exportedJsonPreview = null);
                    },
                    icon: const Icon(Icons.delete_forever_outlined, size: 16),
                    label: const Text('Clear All Data'),
                  ),
                ],
              ),
            ),
            if (_exportedJsonPreview != null)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                padding: const EdgeInsets.all(10),
                constraints: const BoxConstraints(maxHeight: 220),
                decoration: BoxDecoration(
                  color: p.codeBackground,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    _exportedJsonPreview!,
                    style: InspectorPalette.monoStyle.copyWith(
                      fontSize: 11,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  IconData _tabIcon(InspectorTab tab) {
    switch (tab) {
      case InspectorTab.dashboard:
        return Icons.dashboard_outlined;
      case InspectorTab.allRequests:
        return Icons.list_alt_rounded;
      case InspectorTab.screens:
        return Icons.layers_outlined;
      case InspectorTab.timeline:
        return Icons.view_timeline_outlined;
      case InspectorTab.sockets:
        return Icons.cable_rounded;
      case InspectorTab.mocks:
        return Icons.science_outlined;
      case InspectorTab.failed:
        return Icons.error_outline;
      case InspectorTab.slow:
        return Icons.speed;
      case InspectorTab.console:
        return Icons.terminal_rounded;
      case InspectorTab.settings:
        return Icons.tune_rounded;
    }
  }

  String? _tabBadge(
    InspectorTab tab,
    InspectorMetrics metrics,
    int consoleCount,
  ) {
    switch (tab) {
      case InspectorTab.dashboard:
        return null;
      case InspectorTab.allRequests:
        return metrics.total > 0 ? '${metrics.total}' : null;
      case InspectorTab.screens:
        return metrics.screenMetrics.isNotEmpty
            ? '${metrics.screenMetrics.length}'
            : null;
      case InspectorTab.timeline:
        return null;
      case InspectorTab.sockets:
        final wsCount = ApiInspector.storage.webSocketEventCount;
        return wsCount > 0 ? '$wsCount' : null;
      case InspectorTab.mocks:
        final activeMocks = ApiInspector.mockService.activeRuleCount;
        return activeMocks > 0 ? '$activeMocks' : null;
      case InspectorTab.failed:
        return metrics.failed > 0 ? '${metrics.failed}' : null;
      case InspectorTab.slow:
        return metrics.slow > 0 ? '${metrics.slow}' : null;
      case InspectorTab.console:
        return consoleCount > 0 ? '$consoleCount' : null;
      case InspectorTab.settings:
        return null;
    }
  }

  Color _tabBadgeColor(InspectorTab tab, InspectorPalette p) {
    switch (tab) {
      case InspectorTab.failed:
        return p.error;
      case InspectorTab.slow:
        return p.warning;
      case InspectorTab.screens:
      case InspectorTab.mocks:
        return p.purple;
      case InspectorTab.sockets:
      case InspectorTab.console:
        return p.teal;
      default:
        return p.accent;
    }
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.palette,
    this.subtitle,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final InspectorPalette palette;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 152,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 15, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.textMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: InspectorPalette.monoStyle.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                style: TextStyle(fontSize: 10.5, color: palette.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniPill extends StatelessWidget {
  const _MiniPill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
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

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.title,
    required this.palette,
    required this.children,
  });

  final String title;
  final InspectorPalette palette;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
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
          ...children,
        ],
      ),
    );
  }
}
