import 'package:flutter/foundation.dart';

/// Immutable snapshot of the active Flutter screen at the exact instant an
/// API request starts. Storing this snapshot prevents late responses from being
/// misattributed if the user navigates to another screen before completion.
@immutable
class RouteContext {
  const RouteContext({
    required this.screenName,
    required this.capturedAt,
    this.routePath,
    this.navigatorName,
  });

  /// Human-readable Flutter screen name (e.g. `HomeScreen`, `ProfileScreen`).
  final String screenName;

  /// Raw route path if available (e.g. `/products/42`).
  final String? routePath;

  /// Optional identifier when using nested navigators or shell tabs.
  final String? navigatorName;

  /// Exact timestamp when the route context was snapshotted.
  final DateTime capturedAt;

  @override
  String toString() =>
      'RouteContext(screenName: $screenName, routePath: $routePath)';
}
