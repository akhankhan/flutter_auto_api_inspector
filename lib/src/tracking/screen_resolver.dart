import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/inspector_config.dart';
import '../models/api_event.dart';

/// Resolved screen ownership metadata for a single API request.
@immutable
class ScreenResolutionResult {
  const ScreenResolutionResult({
    required this.screenName,
    required this.triggeredFromScreen,
    required this.source,
  });

  /// Owning screen shown as the primary group in the Inspector.
  final String screenName;

  /// Active Flutter screen observed at the moment the call was fired.
  final String triggeredFromScreen;

  /// Priority level that produced [screenName].
  final ScreenResolutionSource source;

  bool get isPrefetched => triggeredFromScreen != screenName;
}

/// Resolves the owning screen for an outgoing API call using a deterministic
/// 3-level priority chain:
///
/// 1. **Per-request override** (`options.extra['inspector_screen']` or
///    `ApiInspector.withScreen('ProfileScreen', () => ...)`).
/// 2. **URL-to-Screen rules** (`config.screenResolver` / `config.screenRules`,
///    where the most specific matching rule wins).
/// 3. **Active screen** captured from `NavigatorObserver` / `setCurrentScreen`.
class ScreenResolver {
  const ScreenResolver._();

  /// Internal Zone key used by `ApiInspector.withScreen`.
  static const Object screenZoneKey = #_flutterAutoApiInspectorScreenOverride;

  /// Runs [body] with a scoped per-request screen override accessible to Dio,
  /// `package:http`, and `dart:io` calls made within [body] (including async).
  static R runWithScreen<R>(String screenName, R Function() body) {
    final trimmed = screenName.trim();
    if (trimmed.isEmpty) return body();
    return runZoned<R>(
      body,
      zoneValues: <Object?, Object?>{screenZoneKey: trimmed},
    );
  }

  /// Reads the active Zone screen override if inside [runWithScreen].
  static String? currentZoneScreenOverride() {
    final raw = Zone.current[screenZoneKey];
    if (raw is String && raw.trim().isNotEmpty) {
      return raw.trim();
    }
    return null;
  }

  /// Resolves the owning screen and resolution source for a request.
  static ScreenResolutionResult resolve({
    required ApiInspectorConfig config,
    required String url,
    required String method,
    required String activeScreen,
    String? explicitOverride,
  }) {
    final cleanActive = activeScreen.trim().isEmpty
        ? config.defaultScreenName
        : activeScreen.trim();

    // Priority 1: Explicit per-request override (Dio extra or Zone withScreen).
    final override =
        (explicitOverride != null && explicitOverride.trim().isNotEmpty)
            ? explicitOverride.trim()
            : currentZoneScreenOverride();
    if (override != null) {
      return ScreenResolutionResult(
        screenName: override,
        triggeredFromScreen: cleanActive,
        source: ScreenResolutionSource.requestOverride,
      );
    }

    // Priority 2a: Custom programmatic resolver callback.
    final customResolved = config.screenResolver?.call(
      url,
      method.trim().toUpperCase(),
      cleanActive,
    );
    if (customResolved != null && customResolved.trim().isNotEmpty) {
      return ScreenResolutionResult(
        screenName: customResolved.trim(),
        triggeredFromScreen: cleanActive,
        source: ScreenResolutionSource.urlRule,
      );
    }

    // Priority 2b: Declarative URL-to-Screen mapping rules (most specific wins).
    final ruleMatch = matchRule(url: url, rules: config.screenRules);
    if (ruleMatch != null) {
      return ScreenResolutionResult(
        screenName: ruleMatch,
        triggeredFromScreen: cleanActive,
        source: ScreenResolutionSource.urlRule,
      );
    }

    // Priority 3: Active screen observed by NavigatorObserver / setCurrentScreen.
    return ScreenResolutionResult(
      screenName: cleanActive,
      triggeredFromScreen: cleanActive,
      source: ScreenResolutionSource.activeRoute,
    );
  }

  /// Matches [url] (or its parsed URI path) against [rules].
  ///
  /// Supported rule formats:
  /// - Plain path/URL substring: `'/api/profile'`
  /// - Wildcard pattern: `'/api/orders/*/items'`
  /// - Regex pattern: `'regex:^/api/v\\d+/cart'`
  ///
  /// When multiple rules match, the longest (most specific) pattern wins.
  static String? matchRule({
    required String url,
    required Map<String, String> rules,
  }) {
    if (rules.isEmpty) return null;

    final uri = Uri.tryParse(url);
    final path = uri?.path ?? url;
    final lowerUrl = url.toLowerCase();
    final lowerPath = path.toLowerCase();

    String? bestScreen;
    var bestScore = -1;

    rules.forEach((rawPattern, rawScreen) {
      final pattern = rawPattern.trim();
      final screen = rawScreen.trim();
      if (pattern.isEmpty || screen.isEmpty) return;

      final matched = _matchesPattern(
        pattern: pattern,
        url: url,
        path: path,
        lowerUrl: lowerUrl,
        lowerPath: lowerPath,
      );
      if (matched) {
        final specificity = pattern.replaceAll('*', '').length;
        if (specificity > bestScore) {
          bestScore = specificity;
          bestScreen = screen;
        }
      }
    });

    return bestScreen;
  }

  static bool _matchesPattern({
    required String pattern,
    required String url,
    required String path,
    required String lowerUrl,
    required String lowerPath,
  }) {
    if (pattern.startsWith('regex:')) {
      final expr = pattern.substring('regex:'.length);
      try {
        final regex = RegExp(expr, caseSensitive: false);
        return regex.hasMatch(path) || regex.hasMatch(url);
      } catch (_) {
        return false;
      }
    }

    if (pattern.contains('*')) {
      final escaped = RegExp.escape(pattern).replaceAll(r'\*', '.*');
      final regex = RegExp(escaped, caseSensitive: false);
      return regex.hasMatch(path) || regex.hasMatch(url);
    }

    final lowerPattern = pattern.toLowerCase();
    return lowerPath.contains(lowerPattern) || lowerUrl.contains(lowerPattern);
  }
}
