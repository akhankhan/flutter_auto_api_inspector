import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/inspector_config.dart';
import '../models/api_event.dart';
import '../models/console_log_entry.dart';
import '../services/request_storage.dart';
import '../tracking/screen_tracker.dart';
import '../utils/json_formatter.dart';
import 'log_formatter.dart';

/// Writes structured API logs to the IDE Debug Console and mirrors them (plus
/// optional app `print`/`debugPrint`/`FlutterError` logs) into the In-App
/// Debug Console storage without causing rebuild storms.
class ConsoleLogger {
  ConsoleLogger({
    required RequestStorage storage,
    required ScreenTracker screenTracker,
    required ApiInspectorConfig Function() getConfig,
    void Function(String message)? outputSink,
  })  : _storage = storage,
        _screenTracker = screenTracker,
        _getConfig = getConfig,
        _customOutputSink = outputSink;

  final RequestStorage _storage;
  final ScreenTracker _screenTracker;
  final ApiInspectorConfig Function() _getConfig;
  final void Function(String message)? _customOutputSink;

  int _logCounter = 0;
  bool _isWritingInternal = false;

  /// Kept as safe lifecycle hooks (Zone-based [runWithPrintCapture] handles
  /// `print()` capture without mutating global `foundation.debugPrint`, keeping
  /// host framework/plugin debug output zero-overhead and `testWidgets`-safe).
  void installAppConsoleHooks() {}

  /// Restores any installed console hooks.
  void uninstallAppConsoleHooks() {}

  /// Runs [body] inside a custom [Zone] so plain `print(...)` calls are also
  /// captured in the In-App Debug Console while still printing to the IDE console.
  R runWithPrintCapture<R>(R Function() body) {
    return runZoned<R>(
      body,
      zoneSpecification: ZoneSpecification(
        print: (Zone self, ZoneDelegate parent, Zone zone, String line) {
          parent.print(zone, line);
          if (!_isWritingInternal &&
              _getConfig().enabled &&
              _getConfig().captureAppConsoleLogs) {
            final capped = line.length > 2000
                ? '${line.substring(0, 2000)}... [truncated]'
                : line;
            addCustomLog(
              capped,
              level: ConsoleLogLevel.info,
              tag: 'PRINT',
              echoToIdeConsole: false,
            );
          }
        },
      ),
    );
  }

  /// Logs an outgoing API request (computes body preview once).
  void logRequest(ApiEvent event) {
    final config = _getConfig();
    if (!config.enabled || !config.showConsoleLogs) return;

    final bodyPreview = (config.showRequest &&
            config.showRequestBody &&
            event.requestBody != null)
        ? JsonFormatter.previewPrint(event.requestBody, maxChars: 500)
        : null;

    final plain = LogFormatter.formatRequest(
      event,
      config,
      allowAnsi: false,
      precomputedBodyPreview: bodyPreview,
    );
    final colored = config.useColoredConsoleLogs
        ? LogFormatter.formatRequest(
            event,
            config,
            allowAnsi: true,
            precomputedBodyPreview: bodyPreview,
          )
        : plain;

    _writeToIdeConsole(colored);
    _recordEntry(
      level: ConsoleLogLevel.api,
      tag: 'REQUEST',
      message: plain,
      screenName: event.screenName,
      relatedEventId: event.id,
    );
  }

  /// Logs a completed or failed API event (computes body preview once).
  void logCompletion(ApiEvent event) {
    final config = _getConfig();
    if (!config.enabled || !config.showConsoleLogs) return;

    final bodyPreview = (config.showResponse &&
            config.showResponseBody &&
            event.response?.body != null)
        ? JsonFormatter.previewPrint(event.response!.body, maxChars: 600)
        : null;

    final plain = LogFormatter.formatCompletion(
      event,
      config,
      allowAnsi: false,
      precomputedBodyPreview: bodyPreview,
    );
    final colored = config.useColoredConsoleLogs
        ? LogFormatter.formatCompletion(
            event,
            config,
            allowAnsi: true,
            precomputedBodyPreview: bodyPreview,
          )
        : plain;

    _writeToIdeConsole(colored);
    _recordEntry(
      level: event.isError
          ? ConsoleLogLevel.error
          : event.isCancelled
              ? ConsoleLogLevel.warning
              : ConsoleLogLevel.api,
      tag: event.isError ? 'API ERROR' : 'RESPONSE',
      message: plain,
      screenName: event.screenName,
      relatedEventId: event.id,
      stackTrace: event.error?.stackTrace,
    );
  }

  /// Logs a screen navigation event into the In-App Console.
  void logNavigation(String screenName, String? routePath) {
    final config = _getConfig();
    if (!config.enabled || !config.captureAppConsoleLogs) return;
    final pathInfo =
        routePath != null && routePath.isNotEmpty ? ' ($routePath)' : '';
    _recordEntry(
      level: ConsoleLogLevel.info,
      tag: 'SCREEN',
      message: 'Navigated to $screenName$pathInfo',
      screenName: screenName,
    );
  }

  /// Writes a custom log message from user code into the In-App Debug Console
  /// (and optionally IDE Debug Console).
  void addCustomLog(
    String message, {
    ConsoleLogLevel level = ConsoleLogLevel.info,
    String tag = 'APP',
    String? screenName,
    String? stackTrace,
    bool echoToIdeConsole = true,
  }) {
    final config = _getConfig();
    if (!config.enabled) return;

    final resolvedScreen = screenName ?? _screenTracker.currentScreen;
    if (echoToIdeConsole && config.showConsoleLogs) {
      _writeToIdeConsole('[$tag] ($resolvedScreen) $message');
    }
    _recordEntry(
      level: level,
      tag: tag,
      message: message,
      screenName: resolvedScreen,
      stackTrace: stackTrace,
    );
  }

  void _recordEntry({
    required ConsoleLogLevel level,
    required String tag,
    required String message,
    String? screenName,
    String? relatedEventId,
    String? stackTrace,
  }) {
    _logCounter++;
    _storage.addConsoleLog(
      ConsoleLogEntry(
        id: 'log_$_logCounter',
        timestamp: DateTime.now(),
        level: level,
        tag: tag,
        message: message,
        screenName: screenName,
        relatedEventId: relatedEventId,
        stackTrace: stackTrace,
      ),
    );
  }

  void _writeToIdeConsole(String text) {
    _isWritingInternal = true;
    try {
      if (_customOutputSink != null) {
        _customOutputSink(text);
        return;
      }
      debugPrint(text);
    } catch (_) {
      // Never allow console printing failures to impact the app.
    } finally {
      _isWritingInternal = false;
    }
  }
}
