import 'package:flutter/foundation.dart';

/// Operating mode for an in-app [MockRule] (API Mocking & Chaos Testing).
enum MockRuleMode {
  /// Short-circuits the real HTTP call and returns a custom status code,
  /// headers, and JSON/text response body (optionally after [MockRule.delay]).
  customResponse,

  /// Adds an artificial network latency [MockRule.delay] before letting the
  /// real backend call proceed (ideal for testing loaders, shimmers, and timeouts).
  delayOnly,

  /// Simulates an offline / connection failure without disabling device Wi-Fi.
  forceOffline,
}

extension MockRuleModeX on MockRuleMode {
  String get label {
    switch (this) {
      case MockRuleMode.customResponse:
        return 'Custom Response';
      case MockRuleMode.delayOnly:
        return 'Latency Delay';
      case MockRuleMode.forceOffline:
        return 'Force Offline';
    }
  }
}

/// Declarative in-app API Mock or Chaos Testing rule evaluated before outgoing
/// Dio or `package:http` requests hit the network.
///
/// Always inactive when `ApiInspectorConfig.enabled == false` (release builds).
@immutable
class MockRule {
  const MockRule({
    required this.id,
    required this.name,
    required this.urlPattern,
    this.method,
    this.enabled = true,
    this.mode = MockRuleMode.customResponse,
    this.statusCode = 200,
    this.delay = Duration.zero,
    this.responseHeaders = const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
    this.responseBody,
    this.offlineErrorMessage =
        'Simulated offline / network failure (API Inspector Chaos Mode)',
  });

  /// Preset for forcing an HTTP error/status code (e.g. `401`, `404`, `429`, `500`).
  factory MockRule.forceStatus({
    required String id,
    required String urlPattern,
    required int statusCode,
    String? method,
    Duration delay = Duration.zero,
    dynamic body,
    String? name,
  }) {
    final defaultBody = body ??
        <String, dynamic>{
          'error': 'simulated_http_$statusCode',
          'statusCode': statusCode,
          'message': 'Simulated HTTP $statusCode from API Inspector Chaos Mode',
        };
    return MockRule(
      id: id,
      name: name ?? 'Force $statusCode on $urlPattern',
      urlPattern: urlPattern,
      method: method,
      mode: MockRuleMode.customResponse,
      statusCode: statusCode,
      delay: delay,
      responseBody: defaultBody,
    );
  }

  /// Preset for injecting artificial latency onto a live endpoint.
  factory MockRule.delay({
    required String id,
    required String urlPattern,
    required Duration delay,
    String? method,
    String? name,
  }) {
    final secs = (delay.inMilliseconds / 1000).toStringAsFixed(1);
    return MockRule(
      id: id,
      name: name ?? 'Delay +${secs}s on $urlPattern',
      urlPattern: urlPattern,
      method: method,
      mode: MockRuleMode.delayOnly,
      delay: delay,
    );
  }

  /// Preset for simulating an offline / connection error on a specific endpoint.
  factory MockRule.offline({
    required String id,
    required String urlPattern,
    String? method,
    Duration delay = Duration.zero,
    String? name,
  }) {
    return MockRule(
      id: id,
      name: name ?? 'Force Offline on $urlPattern',
      urlPattern: urlPattern,
      method: method,
      mode: MockRuleMode.forceOffline,
      delay: delay,
    );
  }

  /// Preset for returning a custom mock JSON response payload.
  factory MockRule.json({
    required String id,
    required String urlPattern,
    required dynamic body,
    int statusCode = 200,
    String? method,
    Duration delay = Duration.zero,
    String? name,
  }) {
    return MockRule(
      id: id,
      name: name ?? 'Mock $statusCode on $urlPattern',
      urlPattern: urlPattern,
      method: method,
      mode: MockRuleMode.customResponse,
      statusCode: statusCode,
      delay: delay,
      responseBody: body,
    );
  }

  final String id;
  final String name;

  /// Substring (e.g. `'/api/orders'`), `*` wildcard (e.g. `'/api/orders/*'`),
  /// or `regex:<pattern>` matched against the request URL/path.
  final String urlPattern;

  /// Optional HTTP method filter (`GET`, `POST`, etc.). `null` or `'ALL'` matches all methods.
  final String? method;

  final bool enabled;
  final MockRuleMode mode;
  final int statusCode;
  final Duration delay;
  final Map<String, String> responseHeaders;
  final dynamic responseBody;
  final String offlineErrorMessage;

  /// Short uppercase badge text (e.g. `CHAOS 401`, `OFFLINE`, `+3.0s DELAY`, `MOCK 200`).
  String get summaryBadge {
    switch (mode) {
      case MockRuleMode.forceOffline:
        return 'CHAOS OFFLINE';
      case MockRuleMode.delayOnly:
        final ms = delay.inMilliseconds;
        final label = ms >= 1000
            ? '+${(ms / 1000).toStringAsFixed(ms % 1000 == 0 ? 0 : 1)}s'
            : '+${ms}ms';
        return '$label DELAY';
      case MockRuleMode.customResponse:
        return statusCode >= 400 ? 'CHAOS $statusCode' : 'MOCK $statusCode';
    }
  }

  /// Returns true when this enabled rule matches [url] and [httpMethod].
  bool matches({required String url, required String httpMethod}) {
    if (!enabled) return false;
    final trimmedPattern = urlPattern.trim();
    if (trimmedPattern.isEmpty) return false;

    final methodFilter = method?.trim().toUpperCase();
    if (methodFilter != null &&
        methodFilter.isNotEmpty &&
        methodFilter != 'ALL' &&
        methodFilter != httpMethod.trim().toUpperCase()) {
      return false;
    }

    final uri = Uri.tryParse(url);
    final path = uri?.path ?? url;
    final fullLower = url.toLowerCase();
    final pathLower = path.toLowerCase();

    if (trimmedPattern.startsWith('regex:')) {
      final rawRegex = trimmedPattern.substring('regex:'.length);
      try {
        final rx = RegExp(rawRegex, caseSensitive: false);
        return rx.hasMatch(path) || rx.hasMatch(url);
      } catch (_) {
        return false;
      }
    }

    if (trimmedPattern.contains('*')) {
      final escaped =
          RegExp.escape(trimmedPattern.toLowerCase()).replaceAll(r'\*', '.*');
      try {
        final rx = RegExp(escaped, caseSensitive: false);
        return rx.hasMatch(pathLower) || rx.hasMatch(fullLower);
      } catch (_) {
        return false;
      }
    }

    final patternLower = trimmedPattern.toLowerCase();
    return pathLower.contains(patternLower) || fullLower.contains(patternLower);
  }

  MockRule copyWith({
    String? id,
    String? name,
    String? urlPattern,
    String? method,
    bool clearMethod = false,
    bool? enabled,
    MockRuleMode? mode,
    int? statusCode,
    Duration? delay,
    Map<String, String>? responseHeaders,
    dynamic responseBody,
    String? offlineErrorMessage,
  }) {
    return MockRule(
      id: id ?? this.id,
      name: name ?? this.name,
      urlPattern: urlPattern ?? this.urlPattern,
      method: clearMethod ? null : (method ?? this.method),
      enabled: enabled ?? this.enabled,
      mode: mode ?? this.mode,
      statusCode: statusCode ?? this.statusCode,
      delay: delay ?? this.delay,
      responseHeaders: responseHeaders ?? this.responseHeaders,
      responseBody: responseBody ?? this.responseBody,
      offlineErrorMessage: offlineErrorMessage ?? this.offlineErrorMessage,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'urlPattern': urlPattern,
        if (method != null) 'method': method,
        'enabled': enabled,
        'mode': mode.name,
        'statusCode': statusCode,
        'delayMs': delay.inMilliseconds,
      };
}

/// Metadata attached to an [ApiEvent] when intercepted by a [MockRule].
@immutable
class MockMatchInfo {
  const MockMatchInfo({
    required this.ruleId,
    required this.ruleName,
    required this.mode,
    required this.summaryBadge,
    this.injectedDelay = Duration.zero,
  });

  final String ruleId;
  final String ruleName;
  final MockRuleMode mode;
  final String summaryBadge;
  final Duration injectedDelay;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'ruleId': ruleId,
        'ruleName': ruleName,
        'mode': mode.name,
        'summaryBadge': summaryBadge,
        if (injectedDelay > Duration.zero)
          'injectedDelayMs': injectedDelay.inMilliseconds,
      };
}
