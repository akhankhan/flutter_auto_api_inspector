import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../models/api_event.dart';
import '../models/console_log_entry.dart';
import '../models/websocket_event.dart';
import 'performance_monitor.dart';

/// Bounded, in-memory storage for API events and In-App Debug Console entries.
///
/// Performance optimizations:
/// - **Split listenables**: `RequestStorage` notifies ONLY on API event changes;
///   [consoleNotifier] notifies ONLY on console log additions, so `debugPrint`
///   bursts never rebuild the floating button or API request views!
/// - **Frame-safe coalesced notifications**: Never calls `notifyListeners()`
///   synchronously during Flutter's widget build/layout phase.
/// - **O(1) live counters & cached metrics**: Floating button reads precomputed
///   `eventCount`, `failedCount`, and `pendingCount` in O(1).
class RequestStorage extends ChangeNotifier {
  RequestStorage({
    int maxRequests = 500,
    int maxConsoleLogs = 500,
    int maxWebSocketEvents = 500,
  })  : _maxRequests = maxRequests,
        _maxConsoleLogs = maxConsoleLogs,
        _maxWebSocketEvents = maxWebSocketEvents;

  int _maxRequests;
  int _maxConsoleLogs;
  int _maxWebSocketEvents;

  final ListQueue<String> _eventOrder = ListQueue<String>();
  final Map<String, ApiEvent> _eventsById = <String, ApiEvent>{};
  final ListQueue<ConsoleLogEntry> _consoleLogs = ListQueue<ConsoleLogEntry>();
  final ListQueue<WebSocketFrameEvent> _webSocketEvents =
      ListQueue<WebSocketFrameEvent>();

  final _ManualNotifier _consoleNotifier = _ManualNotifier();
  final _ManualNotifier _webSocketNotifier = _ManualNotifier();

  /// Dedicated listenable for In-App Console tab listeners only.
  Listenable get consoleNotifier => _consoleNotifier;

  /// Dedicated listenable for WebSocket / Real-Time Traffic tab listeners.
  Listenable get webSocketNotifier => _webSocketNotifier;

  List<ApiEvent>? _cachedEvents;
  List<ConsoleLogEntry>? _cachedConsoleLogs;
  List<WebSocketFrameEvent>? _cachedWebSocketEvents;
  InspectorMetrics? _cachedMetrics;
  Duration? _cachedMetricsThreshold;

  int _failedCount = 0;
  int _pendingCount = 0;
  int _duplicateCount = 0;
  bool _eventNotifyScheduled = false;
  bool _consoleNotifyScheduled = false;
  bool _webSocketNotifyScheduled = false;
  bool _disposed = false;

  int get maxRequests => _maxRequests;
  int get maxConsoleLogs => _maxConsoleLogs;
  int get maxWebSocketEvents => _maxWebSocketEvents;

  /// O(1) counters for zero-overhead floating button rendering.
  int get eventCount => _eventsById.length;
  int get failedCount => _failedCount;
  int get pendingCount => _pendingCount;
  int get duplicateCount => _duplicateCount;
  int get consoleLogCount => _consoleLogs.length;
  int get webSocketEventCount => _webSocketEvents.length;

  /// All captured API events, newest first (cached until next event mutation).
  List<ApiEvent> get events {
    if (_cachedEvents != null) return _cachedEvents!;
    final ordered = <ApiEvent>[];
    for (final id in _eventOrder) {
      final event = _eventsById[id];
      if (event != null) {
        ordered.add(event);
      }
    }
    _cachedEvents = List<ApiEvent>.unmodifiable(ordered.reversed);
    return _cachedEvents!;
  }

  /// Cached dashboard metrics recomputed only when API events actually change.
  InspectorMetrics metricsFor({
    Duration slowThreshold = const Duration(milliseconds: 1000),
  }) {
    if (_cachedMetrics != null && _cachedMetricsThreshold == slowThreshold) {
      return _cachedMetrics!;
    }
    _cachedMetricsThreshold = slowThreshold;
    _cachedMetrics = PerformanceMonitor.compute(
      events,
      slowThreshold: slowThreshold,
    );
    return _cachedMetrics!;
  }

  /// All captured console log entries, oldest-to-newest (terminal order).
  List<ConsoleLogEntry> get consoleLogs {
    _cachedConsoleLogs ??= List<ConsoleLogEntry>.unmodifiable(_consoleLogs);
    return _cachedConsoleLogs!;
  }

  /// All captured WebSocket / real-time traffic frames, newest first.
  List<WebSocketFrameEvent> get webSocketEvents {
    _cachedWebSocketEvents ??= List<WebSocketFrameEvent>.unmodifiable(
      _webSocketEvents.toList(growable: false).reversed,
    );
    return _cachedWebSocketEvents!;
  }

  /// Distinct WebSocket URLs observed in memory, most recent first.
  List<String> get webSocketUrls {
    final seen = <String>{};
    final result = <String>[];
    for (final frame in webSocketEvents) {
      if (seen.add(frame.url)) {
        result.add(frame.url);
      }
    }
    return List<String>.unmodifiable(result);
  }

  /// Looks up a single event by its unique [id].
  ApiEvent? getEventById(String id) => _eventsById[id];

  /// Inserts a new [ApiEvent] or updates an existing record with the same ID.
  void upsertEvent(ApiEvent event) {
    final previous = _eventsById[event.id];
    if (previous != null) {
      _adjustCounters(previous, delta: -1);
    } else {
      _eventOrder.addLast(event.id);
    }
    _eventsById[event.id] = event;
    _adjustCounters(event, delta: 1);

    if (previous == null) {
      _enforceEventLimit();
    }
    _invalidateEventsCache();
    _scheduleEventNotify();
  }

  /// Appends a new [ConsoleLogEntry], evicting the oldest when over capacity.
  void addConsoleLog(ConsoleLogEntry entry) {
    _consoleLogs.addLast(entry);
    _enforceConsoleLimit();
    _cachedConsoleLogs = null;
    _scheduleConsoleNotify();
  }

  /// Appends a new [WebSocketFrameEvent], evicting the oldest when over capacity.
  void addWebSocketEvent(WebSocketFrameEvent event) {
    _webSocketEvents.addLast(event);
    _enforceWebSocketLimit();
    _cachedWebSocketEvents = null;
    _scheduleWebSocketNotify();
  }

  /// Groups all stored events by their originating Flutter screen name,
  /// preserving most-recently-active screen order.
  Map<String, List<ApiEvent>> eventsGroupedByScreen() {
    final grouped = <String, List<ApiEvent>>{};
    for (final event in events) {
      grouped.putIfAbsent(event.screenName, () => <ApiEvent>[]).add(event);
    }
    return grouped;
  }

  /// Distinct screen names observed in memory, most recent first.
  List<String> get screenNames {
    final seen = <String>{};
    final result = <String>[];
    for (final event in events) {
      if (seen.add(event.screenName)) {
        result.add(event.screenName);
      }
    }
    return List<String>.unmodifiable(result);
  }

  /// Distinct Controller / Caller class names observed in memory, most recent first.
  List<String> get callerClassNames {
    final seen = <String>{};
    final result = <String>[];
    for (final event in events) {
      final cls = event.caller?.primary.cleanClassName ?? '';
      if (cls.isNotEmpty && seen.add(cls)) {
        result.add(cls);
      }
    }
    return List<String>.unmodifiable(result);
  }

  /// Dynamically updates retention limits and evicts overflow immediately.
  void updateLimits({
    int? maxRequests,
    int? maxConsoleLogs,
    int? maxWebSocketEvents,
  }) {
    var eventsChanged = false;
    var logsChanged = false;
    var socketsChanged = false;
    if (maxRequests != null && maxRequests > 0 && maxRequests != _maxRequests) {
      _maxRequests = maxRequests;
      _enforceEventLimit();
      _invalidateEventsCache();
      eventsChanged = true;
    }
    if (maxConsoleLogs != null &&
        maxConsoleLogs > 0 &&
        maxConsoleLogs != _maxConsoleLogs) {
      _maxConsoleLogs = maxConsoleLogs;
      _enforceConsoleLimit();
      _cachedConsoleLogs = null;
      logsChanged = true;
    }
    if (maxWebSocketEvents != null &&
        maxWebSocketEvents > 0 &&
        maxWebSocketEvents != _maxWebSocketEvents) {
      _maxWebSocketEvents = maxWebSocketEvents;
      _enforceWebSocketLimit();
      _cachedWebSocketEvents = null;
      socketsChanged = true;
    }
    if (eventsChanged) _scheduleEventNotify();
    if (logsChanged) _scheduleConsoleNotify();
    if (socketsChanged) _scheduleWebSocketNotify();
  }

  /// Removes all API events while keeping console logs intact.
  void clearEvents() {
    if (_eventsById.isEmpty) return;
    _eventOrder.clear();
    _eventsById.clear();
    _failedCount = 0;
    _pendingCount = 0;
    _duplicateCount = 0;
    _invalidateEventsCache();
    _scheduleEventNotify();
  }

  /// Removes all console log entries while keeping API events intact.
  void clearConsoleLogs() {
    if (_consoleLogs.isEmpty) return;
    _consoleLogs.clear();
    _cachedConsoleLogs = null;
    _scheduleConsoleNotify();
  }

  /// Removes all WebSocket / real-time frame events.
  void clearWebSocketEvents() {
    if (_webSocketEvents.isEmpty) return;
    _webSocketEvents.clear();
    _cachedWebSocketEvents = null;
    _scheduleWebSocketNotify();
  }

  /// Clears API events, console logs, and WebSocket traffic.
  void clearAll() {
    final hadEvents = _eventsById.isNotEmpty;
    final hadLogs = _consoleLogs.isNotEmpty;
    final hadSockets = _webSocketEvents.isNotEmpty;
    if (!hadEvents && !hadLogs && !hadSockets) return;
    _eventOrder.clear();
    _eventsById.clear();
    _consoleLogs.clear();
    _webSocketEvents.clear();
    _failedCount = 0;
    _pendingCount = 0;
    _duplicateCount = 0;
    _invalidateEventsCache();
    _cachedConsoleLogs = null;
    _cachedWebSocketEvents = null;
    if (hadEvents) _scheduleEventNotify();
    if (hadLogs) _scheduleConsoleNotify();
    if (hadSockets) _scheduleWebSocketNotify();
  }

  @override
  void dispose() {
    _disposed = true;
    _consoleNotifier.dispose();
    _webSocketNotifier.dispose();
    super.dispose();
  }

  void _invalidateEventsCache() {
    _cachedEvents = null;
    _cachedMetrics = null;
  }

  void _adjustCounters(ApiEvent event, {required int delta}) {
    if (event.isError) {
      _failedCount = (_failedCount + delta).clamp(0, 1 << 30);
    }
    if (event.isPending) {
      _pendingCount = (_pendingCount + delta).clamp(0, 1 << 30);
    }
    if (event.isDuplicate) {
      _duplicateCount = (_duplicateCount + delta).clamp(0, 1 << 30);
    }
  }

  void _enforceEventLimit() {
    while (_eventOrder.length > _maxRequests) {
      final oldestId = _eventOrder.removeFirst();
      final removed = _eventsById.remove(oldestId);
      if (removed != null) {
        _adjustCounters(removed, delta: -1);
      }
    }
  }

  void _enforceConsoleLimit() {
    while (_consoleLogs.length > _maxConsoleLogs) {
      _consoleLogs.removeFirst();
    }
  }

  void _enforceWebSocketLimit() {
    while (_webSocketEvents.length > _maxWebSocketEvents) {
      _webSocketEvents.removeFirst();
    }
  }

  void _scheduleEventNotify() {
    if (_disposed || !hasListeners) return;
    if (_isBuildingPhase) {
      if (_eventNotifyScheduled) return;
      _eventNotifyScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _eventNotifyScheduled = false;
        if (!_disposed && hasListeners) {
          notifyListeners();
        }
      });
      return;
    }
    if (_eventNotifyScheduled) return;
    _eventNotifyScheduled = true;
    Future<void>.microtask(() {
      _eventNotifyScheduled = false;
      if (!_disposed && hasListeners) {
        notifyListeners();
      }
    });
  }

  void _scheduleConsoleNotify() {
    if (_disposed || !_consoleNotifier.hasListeners) return;
    if (_consoleNotifyScheduled) return;
    _consoleNotifyScheduled = true;
    if (_isBuildingPhase) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _consoleNotifyScheduled = false;
        if (!_disposed) _consoleNotifier.notify();
      });
      return;
    }
    Future<void>.microtask(() {
      _consoleNotifyScheduled = false;
      if (!_disposed) _consoleNotifier.notify();
    });
  }

  void _scheduleWebSocketNotify() {
    if (_disposed || !_webSocketNotifier.hasListeners) return;
    if (_webSocketNotifyScheduled) return;
    _webSocketNotifyScheduled = true;
    if (_isBuildingPhase) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _webSocketNotifyScheduled = false;
        if (!_disposed) _webSocketNotifier.notify();
      });
      return;
    }
    Future<void>.microtask(() {
      _webSocketNotifyScheduled = false;
      if (!_disposed) _webSocketNotifier.notify();
    });
  }

  bool get _isBuildingPhase {
    try {
      final phase = SchedulerBinding.instance.schedulerPhase;
      return phase == SchedulerPhase.persistentCallbacks ||
          phase == SchedulerPhase.midFrameMicrotasks;
    } catch (_) {
      return false;
    }
  }
}

class _ManualNotifier extends ChangeNotifier {
  bool _isDisposed = false;

  @override
  bool get hasListeners => !_isDisposed && super.hasListeners;

  void notify() {
    if (!_isDisposed && super.hasListeners) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
