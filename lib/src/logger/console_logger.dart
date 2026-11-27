import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/inspector_config.dart';
import '../models/api_event.dart';
import '../models/console_log_entry.dart';
import '../services/request_storage.dart';
import '../tracking/screen_tracker.dart';
import 'log_formatter.dart';

/// Writes structured API logs to the IDE Debug Console and mirrors them (plus
/// optional app `print`/`debugPrint`/`FlutterError` logs) into the In-App
/// Debug Console storage.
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
  DebugPrintCallback? _originalDebugPrint;
  FlutterExceptionHandler? _originalFlutterOnError;
  bool _hooksInstalled = false;
  bool _isWritingInternal = false;

  /// Installs non-destructive hooks on [debugPrint] and [FlutterError.onError]
  /// so regular app logs and Flutter errors appear inside the In-App Debug Console.
  void installAppConsoleHooks() {
    if (_hooksInstalled) return;
    _hooksInstalled = true;

    _originalDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      _originalDebugPrint?.call(message, wrapWidth: wrapWidth);
      if (!_isWritingInternal &&
          message != null &&
          message.isNotEmpty &&
          _getConfig().enabled &&
          _getConfig().captureAppConsoleLogs) {
        addCustomLog(
          message,
          level: ConsoleLogLevel.debug,
          tag: 'DEBUG',
          echoToIdeConsole: false,
        );
      }
    };

    _originalFlutterOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (_getConfig().enabled && _getConfig().captureAppConsoleLogs) {
        addCustomLog(
          details.exceptionAsString(),
          level: ConsoleLogLevel.error,
          tag: 'FLUTTER',
          stackTrace: details.stack?.toString(),
          echoToIdeConsole: false,
        );
      }
      _originalFlutterOnError?.call(details);
    };
  }

  /// Restores original [debugPrint] and [FlutterError.onError] callbacks.
  void uninstallAppConsoleHooks() {
    if (!_hooksInstalled) return;
    if (_originalDebugPrint != null) {
      debugPrint = _originalDebugPrint!;
      _originalDebugPrint = null;
    }
    if (_originalFlutterOnError != null) {
      FlutterError.onError = _originalFlutterOnError;
      _originalFlutterOnError = null;
    }
    _hooksInstalled = false;
  }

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
            addCustomLog(
              line,
              level: ConsoleLogLevel.info,
              tag: 'PRINT',
              echoToIdeConsole: false,
            );
          }
        },
      ),
    );
  }

  /// Logs an outgoing API request.
  void logRequest(ApiEvent event) {
    final config = _getConfig();
    if (!config.enabled || !config.showConsoleLogs) return;

    final plain = LogFormatter.formatRequest(event, config, allowAnsi: false);
    final colored = LogFormatter.formatRequest(event, config, allowAnsi: true);

    _writeToIdeConsole(colored);
    _recordEntry(
      level: ConsoleLogLevel.api,
      tag: 'REQUEST',
      message: plain,
      screenName: event.screenName,
      relatedEventId: event.id,
    );
  }

  /// Logs a completed or failed API event.
  void logCompletion(ApiEvent event) {
    final config = _getConfig();
    if (!config.enabled || !config.showConsoleLogs) return;

    final plain =
        LogFormatter.formatCompletion(event, config, allowAnsi: false);
    final colored =
        LogFormatter.formatCompletion(event, config, allowAnsi: true);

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
      final sink = _originalDebugPrint ?? debugPrint;
      sink(text);
    } catch (_) {
      // Never allow console printing failures to impact the app.
    } finally {
      _isWritingInternal = false;
    }
  }
}
