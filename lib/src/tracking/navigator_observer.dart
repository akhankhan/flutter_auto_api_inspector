import 'package:flutter/widgets.dart';

import '../core/inspector_config.dart';
import 'screen_tracker.dart';

/// [NavigatorObserver] that automatically tracks Flutter screen transitions
/// and reports them to [ScreenTracker].
///
/// Works with `MaterialApp`, `CupertinoApp`, `GoRouter`, `AutoRoute`, and
/// nested `Navigator` widgets.
class ApiInspectorNavigatorObserver extends NavigatorObserver {
  ApiInspectorNavigatorObserver({
    required ScreenTracker tracker,
    RouteNameExtractor? routeNameExtractor,
    bool Function()? isEnabled,
    bool Function()? trackPopupRoutes,
    this.navigatorName,
    this.onScreenChanged,
  })  : _tracker = tracker,
        _routeNameExtractor = routeNameExtractor,
        _isEnabled = isEnabled,
        _trackPopupRoutes = trackPopupRoutes;

  final ScreenTracker _tracker;
  final RouteNameExtractor? _routeNameExtractor;
  final bool Function()? _isEnabled;
  final bool Function()? _trackPopupRoutes;

  /// Optional identifier when attaching separate observers to nested navigators.
  final String? navigatorName;

  /// Optional hook invoked whenever the resolved active screen changes.
  final void Function(String screenName, String? routePath)? onScreenChanged;

  bool get _enabled => _isEnabled?.call() ?? true;
  bool get _shouldTrackPopups => _trackPopupRoutes?.call() ?? false;

  bool _shouldTrackRoute(Route<dynamic>? route) {
    if (!_enabled || route == null) return false;
    if (route is PopupRoute && !_shouldTrackPopups) {
      return false;
    }
    return true;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (!_shouldTrackRoute(route)) return;
    final name = extractScreenName(route);
    final path = route.settings.name;
    _tracker.pushScreen(
      name,
      routePath: path,
      navigatorName: navigatorName,
    );
    onScreenChanged?.call(name, path);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (!_shouldTrackRoute(route)) return;
    final prevName = previousRoute != null && _shouldTrackRoute(previousRoute)
        ? extractScreenName(previousRoute)
        : null;
    final prevPath = previousRoute?.settings.name;
    _tracker.popScreen(
      previousScreenName: prevName,
      previousRoutePath: prevPath,
      navigatorName: navigatorName,
    );
    onScreenChanged?.call(_tracker.currentScreen, prevPath);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (!_shouldTrackRoute(newRoute)) return;
    final name = extractScreenName(newRoute!);
    final path = newRoute.settings.name;
    _tracker.replaceScreen(
      name,
      routePath: path,
      navigatorName: navigatorName,
    );
    onScreenChanged?.call(name, path);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    if (!_shouldTrackRoute(route)) return;
    final topName = previousRoute != null && _shouldTrackRoute(previousRoute)
        ? extractScreenName(previousRoute)
        : null;
    _tracker.removeScreen(
      topScreenName: topName,
      topRoutePath: previousRoute?.settings.name,
    );
    onScreenChanged?.call(_tracker.currentScreen, previousRoute?.settings.name);
  }

  /// Resolves a readable screen name from a Flutter [Route].
  String extractScreenName(Route<dynamic> route) {
    final custom = _routeNameExtractor?.call(route);
    if (custom != null && custom.trim().isNotEmpty) {
      return custom.trim();
    }

    final settingsName = route.settings.name;
    if (settingsName != null && settingsName.trim().isNotEmpty) {
      return formatRouteName(settingsName);
    }

    // Fallback for unnamed routes such as MaterialPageRoute without settings.name.
    final routeType = route.runtimeType.toString();
    final cleanedType = routeType.replaceAll(RegExp(r'<.*>'), '');
    if (navigatorName != null && navigatorName!.isNotEmpty) {
      return '$navigatorName/$cleanedType';
    }
    return cleanedType.isEmpty ? 'UnnamedScreen' : cleanedType;
  }

  /// Normalizes paths like `/`, `/products`, `/user_profile/42` into readable
  /// screen labels while preserving already-named routes like `HomeScreen`.
  static String formatRouteName(String rawName) {
    final trimmed = rawName.trim();
    if (trimmed == '/' || trimmed.isEmpty) {
      return 'HomeScreen';
    }

    // If the developer already named it like `ProfileScreen` or `OrderDetails`,
    // keep it intact without leading slashes.
    if (!trimmed.contains('/') && !trimmed.contains('?')) {
      return trimmed;
    }

    final uri = Uri.tryParse(trimmed);
    final segments = (uri?.pathSegments ?? trimmed.split('/'))
        .where((s) => s.trim().isNotEmpty)
        .toList();

    if (segments.isEmpty) {
      return 'HomeScreen';
    }

    // Ignore trailing numeric/UUID path IDs when naming the screen
    // (e.g. `/orders/123` -> `OrdersDetailScreen` or `/products` -> `ProductsScreen`).
    final nonIdSegments = <String>[];
    var hasDynamicId = false;
    for (final segment in segments) {
      if (_looksLikeId(segment)) {
        hasDynamicId = true;
      } else {
        nonIdSegments.add(segment);
      }
    }

    final base = nonIdSegments.isEmpty ? segments.first : nonIdSegments.last;
    final pascal = base
        .split(RegExp(r'[-_\s]+'))
        .where((part) => part.isNotEmpty)
        .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
        .join();

    if (pascal.isEmpty) return trimmed;
    if (pascal.toLowerCase().endsWith('screen') ||
        pascal.toLowerCase().endsWith('page') ||
        pascal.toLowerCase().endsWith('view')) {
      return pascal;
    }
    return hasDynamicId ? '${pascal}DetailScreen' : '${pascal}Screen';
  }

  static bool _looksLikeId(String segment) {
    if (RegExp(r'^\d+$').hasMatch(segment)) return true;
    if (RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(segment)) {
      return true;
    }
    return false;
  }
}
