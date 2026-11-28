import 'package:flutter/foundation.dart';

import 'route_context.dart';

/// Tracks the currently visible Flutter screen across navigation events,
/// nested navigators, and manual tab/shell switches.
class ScreenTracker {
  ScreenTracker({String defaultScreenName = 'UnknownScreen'})
      : _defaultScreenName = defaultScreenName,
        currentScreenNotifier = ValueNotifier<String>(defaultScreenName);

  String _defaultScreenName;
  final List<RouteContext> _stack = <RouteContext>[];
  RouteContext? _manualOverride;

  /// Reactive notifier emitting the latest active screen name.
  final ValueNotifier<String> currentScreenNotifier;

  /// Active screen name.
  String get currentScreen => currentScreenNotifier.value;

  /// True once at least one navigation event or manual screen name has been observed.
  bool get hasObservedScreen => _stack.isNotEmpty || _manualOverride != null;

  /// Active route path if known.
  String? get currentRoutePath {
    if (_manualOverride != null) return _manualOverride!.routePath;
    if (_stack.isNotEmpty) return _stack.last.routePath;
    return null;
  }

  /// Unmodifiable view of the tracked screen stack.
  List<RouteContext> get routeStack => List<RouteContext>.unmodifiable(_stack);

  /// Updates the default fallback name used when the stack is empty.
  void setDefaultScreenName(String name) {
    _defaultScreenName = name.trim().isEmpty ? 'UnknownScreen' : name.trim();
    if (_stack.isEmpty && _manualOverride == null) {
      currentScreenNotifier.value = _defaultScreenName;
    }
  }

  /// Records a route push onto the tracked navigation stack.
  void pushScreen(
    String screenName, {
    String? routePath,
    String? navigatorName,
  }) {
    final cleaned = _normalizeName(screenName);
    _manualOverride = null;
    final ctx = RouteContext(
      screenName: cleaned,
      routePath: routePath,
      navigatorName: navigatorName,
      capturedAt: DateTime.now(),
    );
    _stack.add(ctx);
    currentScreenNotifier.value = cleaned;
  }

  /// Records a route pop, restoring the previous screen on the stack.
  void popScreen({
    String? previousScreenName,
    String? previousRoutePath,
    String? navigatorName,
  }) {
    _manualOverride = null;
    if (_stack.isNotEmpty) {
      _stack.removeLast();
    }
    if (previousScreenName != null && previousScreenName.trim().isNotEmpty) {
      final cleaned = _normalizeName(previousScreenName);
      if (_stack.isEmpty || _stack.last.screenName != cleaned) {
        _stack.add(
          RouteContext(
            screenName: cleaned,
            routePath: previousRoutePath,
            navigatorName: navigatorName,
            capturedAt: DateTime.now(),
          ),
        );
      }
      currentScreenNotifier.value = cleaned;
      return;
    }
    currentScreenNotifier.value =
        _stack.isNotEmpty ? _stack.last.screenName : _defaultScreenName;
  }

  /// Records a route replacement (`pushReplacement`).
  void replaceScreen(
    String screenName, {
    String? routePath,
    String? navigatorName,
  }) {
    final cleaned = _normalizeName(screenName);
    _manualOverride = null;
    if (_stack.isNotEmpty) {
      _stack.removeLast();
    }
    _stack.add(
      RouteContext(
        screenName: cleaned,
        routePath: routePath,
        navigatorName: navigatorName,
        capturedAt: DateTime.now(),
      ),
    );
    currentScreenNotifier.value = cleaned;
  }

  /// Records removal of a route from the stack.
  void removeScreen({String? topScreenName, String? topRoutePath}) {
    _manualOverride = null;
    if (_stack.isNotEmpty) {
      _stack.removeLast();
    }
    if (topScreenName != null && topScreenName.trim().isNotEmpty) {
      final cleaned = _normalizeName(topScreenName);
      currentScreenNotifier.value = cleaned;
      if (_stack.isEmpty || _stack.last.screenName != cleaned) {
        _stack.add(
          RouteContext(
            screenName: cleaned,
            routePath: topRoutePath,
            capturedAt: DateTime.now(),
          ),
        );
      }
      return;
    }
    currentScreenNotifier.value =
        _stack.isNotEmpty ? _stack.last.screenName : _defaultScreenName;
  }

  /// Explicitly sets the active screen name. Ideal for `IndexedStack`,
  /// `TabBarView`, `BottomNavigationBar`, or `StatefulShellRoute` tabs where
  /// switching tabs does not push a new Flutter [Route].
  void setCurrentScreen(String screenName, {String? routePath}) {
    final cleaned = _normalizeName(screenName);
    _manualOverride = RouteContext(
      screenName: cleaned,
      routePath: routePath,
      capturedAt: DateTime.now(),
    );
    currentScreenNotifier.value = cleaned;
  }

  /// Captures an immutable [RouteContext] snapshot for an outgoing API call.
  RouteContext captureContext() {
    if (_manualOverride != null) {
      return RouteContext(
        screenName: _manualOverride!.screenName,
        routePath: _manualOverride!.routePath,
        navigatorName: _manualOverride!.navigatorName,
        capturedAt: DateTime.now(),
      );
    }
    if (_stack.isNotEmpty) {
      final top = _stack.last;
      return RouteContext(
        screenName: top.screenName,
        routePath: top.routePath,
        navigatorName: top.navigatorName,
        capturedAt: DateTime.now(),
      );
    }
    return RouteContext(
      screenName: _defaultScreenName,
      capturedAt: DateTime.now(),
    );
  }

  /// Clears the navigation history back to [defaultScreenName].
  void reset({String? defaultScreenName}) {
    if (defaultScreenName != null) {
      _defaultScreenName = defaultScreenName;
    }
    _stack.clear();
    _manualOverride = null;
    currentScreenNotifier.value = _defaultScreenName;
  }

  String _normalizeName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return _defaultScreenName;
    return trimmed;
  }
}
