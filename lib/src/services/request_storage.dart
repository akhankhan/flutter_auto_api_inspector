import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../models/api_event.dart';
import '../models/console_log_entry.dart';

/// Bounded, in-memory storage for API events and In-App Debug Console entries.
///
/// Never persists sensitive network payloads to disk by default.
class RequestStorage extends ChangeNotifier {
  RequestStorage({
    int maxRequests = 500,
    int maxConsoleLogs = 1000,
  })  : _maxRequests = maxRequests,
        _maxConsoleLogs = maxConsoleLogs;

  int _maxRequests;
  int _maxConsoleLogs;

  final ListQueue<String> _eventOrder = ListQueue<String>();
  final Map<String, ApiEvent> _eventsById = <String, ApiEvent>{};
  final ListQueue<ConsoleLogEntry> _consoleLogs = ListQueue<ConsoleLogEntry>();

  List<ApiEvent>? _cachedEvents;
  List<ConsoleLogEntry>? _cachedConsoleLogs;

  int get maxRequests => _maxRequests;
  int get maxConsoleLogs => _maxConsoleLogs;

  /// All captured API events, newest first.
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

  /// All captured console log entries, oldest-to-newest (terminal order).
  List<ConsoleLogEntry> get consoleLogs {
    _cachedConsoleLogs ??= List<ConsoleLogEntry>.unmodifiable(_consoleLogs);
    return _cachedConsoleLogs!;
  }

  int get eventCount => _eventsById.length;
  int get consoleLogCount => _consoleLogs.length;

  /// Looks up a single event by its unique [id].
  ApiEvent? getEventById(String id) => _eventsById[id];

  /// Inserts a new [ApiEvent] or updates an existing record with the same ID.
  void upsertEvent(ApiEvent event) {
    final isNew = !_eventsById.containsKey(event.id);
    _eventsById[event.id] = event;
    if (isNew) {
      _eventOrder.addLast(event.id);
      _enforceEventLimit();
    }
    _cachedEvents = null;
    notifyListeners();
  }

  /// Appends a new [ConsoleLogEntry], evicting the oldest when over capacity.
  void addConsoleLog(ConsoleLogEntry entry) {
    _consoleLogs.addLast(entry);
    _enforceConsoleLimit();
    _cachedConsoleLogs = null;
    notifyListeners();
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

  /// Dynamically updates retention limits and evicts overflow immediately.
  void updateLimits({int? maxRequests, int? maxConsoleLogs}) {
    var changed = false;
    if (maxRequests != null && maxRequests > 0 && maxRequests != _maxRequests) {
      _maxRequests = maxRequests;
      _enforceEventLimit();
      _cachedEvents = null;
      changed = true;
    }
    if (maxConsoleLogs != null &&
        maxConsoleLogs > 0 &&
        maxConsoleLogs != _maxConsoleLogs) {
      _maxConsoleLogs = maxConsoleLogs;
      _enforceConsoleLimit();
      _cachedConsoleLogs = null;
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// Removes all API events while keeping console logs intact.
  void clearEvents() {
    if (_eventsById.isEmpty) return;
    _eventOrder.clear();
    _eventsById.clear();
    _cachedEvents = null;
    notifyListeners();
  }

  /// Removes all console log entries while keeping API events intact.
  void clearConsoleLogs() {
    if (_consoleLogs.isEmpty) return;
    _consoleLogs.clear();
    _cachedConsoleLogs = null;
    notifyListeners();
  }

  /// Clears both API events and console log entries.
  void clearAll() {
    if (_eventsById.isEmpty && _consoleLogs.isEmpty) return;
    _eventOrder.clear();
    _eventsById.clear();
    _consoleLogs.clear();
    _cachedEvents = null;
    _cachedConsoleLogs = null;
    notifyListeners();
  }

  void _enforceEventLimit() {
    while (_eventOrder.length > _maxRequests) {
      final oldestId = _eventOrder.removeFirst();
      _eventsById.remove(oldestId);
    }
  }

  void _enforceConsoleLimit() {
    while (_consoleLogs.length > _maxConsoleLogs) {
      _consoleLogs.removeFirst();
    }
  }
}
