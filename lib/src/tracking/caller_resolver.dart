import 'dart:async';

import '../core/inspector_config.dart';
import '../models/caller_info.dart';

/// Extracts the originating **Controller / Bloc / ViewModel** and **UI Widget**
/// call-stack frames when an HTTP request is initiated.
///
/// Supports both **Dart VM** (`Android`, `iOS`, `macOS`, `Windows`, `Linux`)
/// and **Flutter Web** (`dartdevc` / Chrome V8 debug stack traces) with bounded
/// line scanning (`O(maxFrames)`) so capturing adds `< 0.1ms` per request.
class CallerResolver {
  const CallerResolver._();

  static final Object _zoneCallerKey = Object();
  static final Object _zoneStackKey = Object();
  static String? _detectedHostPackage;

  /// Auto-detects the host application's Dart `package:<name>` from the call
  /// stack of `ApiInspector.initialize()` so all external pub.dev plugins are
  /// automatically excluded from caller badges.
  static void registerHostStackTrace(StackTrace stack) {
    final raw = stack.toString();
    // Do not lock host package during `flutter test` runs so multi-file/example
    // test suites can freely exercise any `package:` URI.
    if (raw.contains('package:flutter_test/') ||
        raw.contains('package:test_api/')) {
      return;
    }
    for (final line in raw.split('\n').take(25)) {
      final pkg = _extractPackageNameFromLine(line);
      if (pkg != null && !_isKnownExternalPackage(pkg)) {
        _detectedHostPackage = pkg;
        return;
      }
    }
  }

  /// Resets auto-detected host package (used in automated tests).
  static void resetDetectedHostPackage() {
    _detectedHostPackage = null;
  }

  /// Currently detected host application package name, if known.
  static String? get detectedHostPackage => _detectedHostPackage;

  /// Runs [body] inside a Zone that tags all HTTP requests started within it
  /// (including across `async`/`await`) with a custom [callerLabel].
  static R runWithCaller<R>(String callerLabel, R Function() body) {
    final trimmed = callerLabel.trim();
    if (trimmed.isEmpty) return body();
    return runZoned<R>(
      body,
      zoneValues: <Object, Object>{_zoneCallerKey: trimmed},
    );
  }

  /// Captures [StackTrace.current] synchronously before entering an async
  /// wrapper (e.g. an `ApiProvider` method that awaits connectivity or token
  /// checks before firing HTTP) and preserves it in a Zone across `await`
  /// boundaries — ensuring upstream Controller & UI frames remain intact even
  /// on Flutter Web.
  static R preserveCallerStack<R>(R Function() body) {
    final existing = currentZonePreservedStack;
    final captured = StackTrace.current;
    return runZoned<R>(
      body,
      zoneValues: <Object, Object>{
        _zoneStackKey: existing ?? captured,
      },
    );
  }

  /// Active Zone caller override if set via [runWithCaller].
  static String? get currentZoneCallerOverride {
    final val = Zone.current[_zoneCallerKey];
    return val is String && val.trim().isNotEmpty ? val.trim() : null;
  }

  /// Synchronous caller stack preserved via [preserveCallerStack], if active.
  static StackTrace? get currentZonePreservedStack {
    final val = Zone.current[_zoneStackKey];
    return val is StackTrace ? val : null;
  }

  // Dart VM format:
  // #3      PunchListController.getLists (package:app/controllers/punchlist.dart:112:24)
  static final RegExp _vmFrameRegex = RegExp(
    r'^#\d+\s+(.+?)\s+\((.+?)(?::(\d+)(?::(\d+))?)?\)\s*$',
  );

  // Flutter Web DDC mapped format (both `packages/app/...` and Flutter 3.50+
  // canary `package:app/...` formats):
  // package:app/controllers/punchlist.dart 112:24   getLists
  static final RegExp _ddcFrameRegex = RegExp(
    r'^\s*((?:package:|packages/|dart-sdk/)\S+?\.dart(?:\.lib\.js)?)\s+(\d+):(\d+)\s+(.+?)\s*$',
  );

  // Browser V8 / JS format:
  // at Object.PunchListController.getLists (http://localhost:52242/packages/app/controllers/punchlist.dart.lib.js:112:24)
  static final RegExp _v8FrameRegex = RegExp(
    r'^\s*at\s+(.+?)\s+\((https?://[^)]+?)(?::(\d+):(\d+))?\)\s*$',
  );

  static const List<String> _ignoredUriPrefixes = <String>[
    'dart:',
    'dart-sdk/',
    'package:flutter/',
    'package:flutter_test/',
    'package:dio/',
    'package:dio_web_adapter/',
    'package:http/',
    'package:http_parser/',
    'package:flutter_auto_api_inspector/',
    'package:async/',
    'package:stack_trace/',
    'package:meta/',
    'package:collection/',
    'package:bloc/',
    'package:flutter_bloc/',
    'package:riverpod/',
    'package:flutter_riverpod/',
    'package:provider/',
    'package:get/',
    'package:go_router/',
  ];

  /// Resolves [CallerInfo] from [primaryStack] (and optional [fallbackStack]).
  static CallerInfo? resolve({
    required ApiInspectorConfig config,
    StackTrace? primaryStack,
    StackTrace? fallbackStack,
    String? explicitCallerOverride,
    int maxLinesToScan = 45,
    int maxChainDepth = 6,
  }) {
    if (!config.enabled || !config.enableCallerTracking) return null;

    final manualOverride = explicitCallerOverride?.trim().isNotEmpty == true
        ? explicitCallerOverride!.trim()
        : currentZoneCallerOverride;

    final appFrames = <CallerFrame>[];
    final seenLocations = <String>{};
    final ignoredClassesLower = config.ignoredCallerClasses
        .map((c) => c.trim().toLowerCase())
        .where((c) => c.isNotEmpty)
        .toSet();
    final effectiveHostPkg = (config.hostPackageName?.trim().isNotEmpty == true)
        ? config.hostPackageName!.trim()
        : _detectedHostPackage;

    void collectFrom(StackTrace? trace) {
      if (trace == null || appFrames.length >= maxChainDepth) return;
      final raw = trace.toString();
      if (raw.isEmpty) return;

      var scanned = 0;
      for (final line in raw.split('\n')) {
        if (line.isEmpty) continue;
        scanned++;
        if (scanned > maxLinesToScan) break;
        if (line.contains('<asynchronous suspension>')) continue;

        final frame = parseFrame(
          line,
          ignoredClassesLower: ignoredClassesLower,
          hostPackageName: effectiveHostPkg,
        );
        if (frame == null) continue;

        // Skip anonymous async-generator body frames (`<fn>` -> empty methodName)
        // when we already have or later collect a named frame from the same file,
        // or deduplicate at most one frame per (uri, displayMember).
        final dedupeKey = frame.methodName.isEmpty
            ? '${frame.uri}#anon'
            : '${frame.displayMember}@${frame.uri}';
        if (seenLocations.add(dedupeKey)) {
          appFrames.add(frame);
          if (appFrames.length >= maxChainDepth) break;
        }
      }
    }

    collectFrom(primaryStack);
    if (appFrames.length < 3 && fallbackStack != null) {
      collectFrom(fallbackStack);
    }
    final preserved = currentZonePreservedStack;
    if (preserved != null && appFrames.length < maxChainDepth) {
      collectFrom(preserved);
    }

    // Remove synthetic anonymous async-body frames (`methodName.isEmpty`) when
    // a real named method from the same file URI is already present.
    final urisWithNamedMethod = appFrames
        .where((f) => f.methodName.isNotEmpty)
        .map((f) => f.uri)
        .toSet();
    appFrames.removeWhere(
      (f) => f.methodName.isEmpty && urisWithNamedMethod.contains(f.uri),
    );

    if (manualOverride != null) {
      final dotIdx = manualOverride.indexOf('.');
      final cls = dotIdx > 0 ? manualOverride.substring(0, dotIdx) : '';
      final method =
          dotIdx > 0 ? manualOverride.substring(dotIdx + 1) : manualOverride;
      final firstReal = appFrames.isNotEmpty ? appFrames.first : null;
      final manualFrame = CallerFrame(
        rawMember: manualOverride,
        cleanClassName: cls,
        methodName: method,
        uri: firstReal?.uri ?? '',
        fileName: firstReal?.fileName ?? '',
        line: firstReal?.line,
        column: firstReal?.column,
        role: CallerRole.controller,
      );
      return CallerInfo(
        primary: manualFrame,
        controllerFrame: manualFrame,
        uiFrame: _firstOfRole(appFrames, CallerRole.uiWidget),
        serviceFrame: _firstOfRole(appFrames, CallerRole.service),
        callChain: appFrames.reversed.toList(growable: false),
        isManualOverride: true,
      );
    }

    if (appFrames.isEmpty) return null;

    final controllerFrame = _firstOfRole(appFrames, CallerRole.controller);
    final uiFrame = _firstOfRole(appFrames, CallerRole.uiWidget);
    final serviceFrame = _firstOfRole(appFrames, CallerRole.service);
    final otherFrame = _firstOfRole(appFrames, CallerRole.other);

    // Prefer Controller/Bloc/ViewModel -> general app function/class -> UI Widget -> Service wrapper.
    final primary = controllerFrame ??
        otherFrame ??
        uiFrame ??
        serviceFrame ??
        appFrames.first;

    // Order chain from outermost trigger (UI) -> Controller -> Service wrapper.
    final orderedChain = appFrames.reversed.toList(growable: false);

    return CallerInfo(
      primary: primary,
      controllerFrame: controllerFrame,
      uiFrame: uiFrame,
      serviceFrame: (serviceFrame != null &&
              serviceFrame.displayMember != primary.displayMember)
          ? serviceFrame
          : null,
      callChain: orderedChain,
    );
  }

  static CallerFrame? _firstOfRole(List<CallerFrame> frames, CallerRole role) {
    for (final f in frames) {
      if (f.role == role) return f;
    }
    return null;
  }

  /// Parses a single stack-trace line (VM, Flutter Web DDC, or V8 JS) into an
  /// application [CallerFrame], returning `null` for SDK/framework/library frames.
  static CallerFrame? parseFrame(
    String line, {
    Set<String> ignoredClassesLower = const <String>{},
    String? hostPackageName,
  }) {
    String? rawSymbol;
    String? rawUri;
    int? lineNo;
    int? colNo;

    final vmMatch = _vmFrameRegex.firstMatch(line);
    if (vmMatch != null) {
      rawSymbol = vmMatch.group(1)?.trim();
      rawUri = vmMatch.group(2)?.trim();
      lineNo = int.tryParse(vmMatch.group(3) ?? '');
      colNo = int.tryParse(vmMatch.group(4) ?? '');
    } else {
      final ddcMatch = _ddcFrameRegex.firstMatch(line);
      if (ddcMatch != null) {
        rawUri = _normalizeWebPackagesPath(ddcMatch.group(1)!.trim());
        lineNo = int.tryParse(ddcMatch.group(2) ?? '');
        colNo = int.tryParse(ddcMatch.group(3) ?? '');
        rawSymbol = ddcMatch.group(4)?.trim();
      } else {
        final v8Match = _v8FrameRegex.firstMatch(line);
        if (v8Match != null) {
          rawSymbol = v8Match.group(1)?.trim();
          final httpUrl = v8Match.group(2)!.trim();
          rawUri = _normalizeWebHttpUrl(httpUrl);
          lineNo = int.tryParse(v8Match.group(3) ?? '');
          colNo = int.tryParse(v8Match.group(4) ?? '');
        }
      }
    }

    if (rawSymbol == null || rawUri == null || rawUri.isEmpty) {
      return null;
    }

    if (_isIgnoredUri(rawUri, hostPackageName: hostPackageName)) {
      return null;
    }

    var (cleanClass, cleanMethod) = _normalizeSymbol(rawSymbol);
    final fileName = _extractFileName(rawUri);

    // On Flutter Web DDC, instance methods often omit the enclosing class name
    // (e.g. `packages/app/controller/GC_controller.dart 84:15  getDashboard`).
    // Infer a clean PascalCase class name from `fileName` when unambiguous.
    if (cleanClass.isEmpty &&
        fileName.endsWith('.dart') &&
        fileName != 'main.dart' &&
        !fileName.endsWith('_test.dart')) {
      final inferred = _pascalCaseFromFileName(fileName);
      if (inferred.isNotEmpty &&
          inferred.toLowerCase() != cleanMethod.toLowerCase()) {
        cleanClass = inferred;
      }
    }

    final role = _classifyRole(
      cleanClassName: cleanClass,
      methodName: cleanMethod,
      uri: rawUri,
      fileName: fileName,
      ignoredClassesLower: ignoredClassesLower,
    );

    return CallerFrame(
      rawMember: rawSymbol,
      cleanClassName: cleanClass,
      methodName: cleanMethod,
      uri: rawUri,
      fileName: fileName,
      line: lineNo,
      column: colNo,
      role: role,
    );
  }

  static String? _extractPackageNameFromLine(String line) {
    final pkgMatch =
        RegExp(r'(?:package:|packages/)([A-Za-z0-9_]+)/').firstMatch(line);
    return pkgMatch?.group(1);
  }

  static bool _isKnownExternalPackage(String pkg) {
    final p = pkg.toLowerCase();
    if (p == 'flutter_auto_api_inspector') return true;
    if (p == 'flutter' || p == 'flutter_test' || p == 'dio' || p == 'http') {
      return true;
    }
    if (p.endsWith('_plus') ||
        p.endsWith('_platform_interface') ||
        p.endsWith('_web') ||
        p.endsWith('_android') ||
        p.endsWith('_ios') ||
        p.startsWith('flutter_') && !p.endsWith('_example') ||
        p.startsWith('firebase_') ||
        p.startsWith('cloud_') ||
        p.startsWith('google_')) {
      return true;
    }
    const commonThirdParty = <String>{
      'async',
      'bloc',
      'cached_network_image',
      'collection',
      'connectivity_plus',
      'dio_web_adapter',
      'equatable',
      'geolocator',
      'get',
      'go_router',
      'http_parser',
      'image_picker',
      'intl',
      'meta',
      'package_info_plus',
      'path_provider',
      'permission_handler',
      'provider',
      'riverpod',
      'rxdart',
      'shared_preferences',
      'sizer',
      'sqflite',
      'stack_trace',
      'url_launcher',
      'webview_flutter',
    };
    return commonThirdParty.contains(p);
  }

  static bool _isIgnoredUri(String uri, {String? hostPackageName}) {
    final lower = uri.toLowerCase();
    for (final prefix in _ignoredUriPrefixes) {
      if (lower.startsWith(prefix)) return true;
    }
    if (lower.contains('/flutter/packages/flutter/') ||
        lower.contains('/flutter/packages/flutter_test/') ||
        lower.contains('/.pub-cache/')) {
      return true;
    }
    if (lower.endsWith('main.dart.js') || lower.endsWith('dart_sdk.js')) {
      return true;
    }
    // Check `package:<pkg>/...` frames against detected host package & known 3P plugins
    if (uri.startsWith('package:')) {
      final slash = uri.indexOf('/');
      if (slash > 'package:'.length) {
        final pkg = uri.substring('package:'.length, slash);
        if (_isKnownExternalPackage(pkg)) return true;
        if (hostPackageName != null &&
            hostPackageName.isNotEmpty &&
            pkg != hostPackageName) {
          return true;
        }
      }
    }
    return false;
  }

  static String _normalizeWebPackagesPath(String path) {
    var cleaned = path;
    if (cleaned.endsWith('.lib.js')) {
      cleaned = cleaned.substring(0, cleaned.length - '.lib.js'.length);
    }
    // Convert `packages/my_app/foo/bar.dart` -> `package:my_app/foo/bar.dart`
    if (cleaned.startsWith('packages/')) {
      return 'package:${cleaned.substring('packages/'.length)}';
    }
    return cleaned;
  }

  static String _normalizeWebHttpUrl(String url) {
    final parsed = Uri.tryParse(url);
    final path = parsed?.path ?? url;
    final pkgIdx = path.indexOf('/packages/');
    if (pkgIdx >= 0) {
      var sub = path.substring(pkgIdx + '/packages/'.length);
      if (sub.endsWith('.lib.js')) {
        sub = sub.substring(0, sub.length - '.lib.js'.length);
      }
      return 'package:$sub';
    }
    return url;
  }

  static String _extractFileName(String uri) {
    final slashIdx = uri.lastIndexOf('/');
    if (slashIdx >= 0 && slashIdx + 1 < uri.length) {
      return uri.substring(slashIdx + 1);
    }
    final colonIdx = uri.lastIndexOf(':');
    if (colonIdx >= 0 && colonIdx + 1 < uri.length) {
      return uri.substring(colonIdx + 1);
    }
    return uri;
  }

  /// Cleans Dart VM / DDC symbols:
  /// - `_HomeScreenState._fetch.<anonymous closure>` -> `('HomeScreen', '_fetch')`
  /// - `Object.PunchListController.prototype.getLists` -> `('PunchListController', 'getLists')`
  static (String, String) _normalizeSymbol(String raw) {
    var s = raw
        .replaceAll('<anonymous closure>', '')
        .replaceAll('<fn>', '')
        .replaceAll('[', '')
        .replaceAll(']', '')
        .replaceAll('new ', '')
        .trim();

    if (s.startsWith('Object.')) {
      s = s.substring('Object.'.length);
    }
    s = s.replaceAll('.prototype.', '.');

    while (s.endsWith('.')) {
      s = s.substring(0, s.length - 1);
    }

    // Strip DDC tear-off / JS arity suffixes like `getLists$0`
    s = s.replaceAll(RegExp(r'\$\d+$'), '');

    final parts = s.split('.').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return ('', '');
    if (parts.length == 1) {
      return ('', parts.first);
    }

    var className = parts.first;
    final methodName = parts[1];

    // Normalize Flutter State classes: `_ProfileScreenState` -> `ProfileScreen`
    if (className.startsWith('_') &&
        className.endsWith('State') &&
        className.length > 6) {
      className = className.substring(1, className.length - 'State'.length);
    }

    return (className, methodName);
  }

  static String _pascalCaseFromFileName(String fileName) {
    final stem = fileName.endsWith('.dart')
        ? fileName.substring(0, fileName.length - '.dart'.length)
        : fileName;
    final parts = stem.split(RegExp(r'[_\-]+')).where((p) => p.isNotEmpty);
    final buf = StringBuffer();
    for (final p in parts) {
      if (p.length == 1) {
        buf.write(p.toUpperCase());
      } else {
        buf.write(p[0].toUpperCase());
        buf.write(p.substring(1));
      }
    }
    return buf.toString();
  }

  static CallerRole _classifyRole({
    required String cleanClassName,
    required String methodName,
    required String uri,
    required String fileName,
    required Set<String> ignoredClassesLower,
  }) {
    final clsLower = cleanClassName.toLowerCase();
    final uriLower = uri.toLowerCase();
    final fileLower = fileName.toLowerCase();

    // Explicit wrapper classes configured by the developer (e.g. ApiProvider)
    if (clsLower.isNotEmpty && ignoredClassesLower.contains(clsLower)) {
      return CallerRole.service;
    }

    // 1. Check networking/service/repository wrappers first so `ApiProvider`
    // is classified as service rather than a Riverpod/Provider controller!
    const serviceClassTokens = <String>[
      'apiprovider',
      'apiclient',
      'apiservice',
      'httpservice',
      'httpclient',
      'networkservice',
      'networkclient',
      'dioclient',
      'restclient',
      'graphqlclient',
      'repository',
      'datasource',
    ];
    for (final token in serviceClassTokens) {
      if (clsLower.contains(token) || fileLower.contains(token)) {
        return CallerRole.service;
      }
    }
    if (clsLower.endsWith('service') ||
        clsLower.endsWith('repo') ||
        uriLower.contains('/services/') ||
        uriLower.contains('/repositories/') ||
        uriLower.contains('/repository/') ||
        uriLower.contains('/datasource/') ||
        uriLower.contains('/datasources/') ||
        uriLower.contains('/network/')) {
      return CallerRole.service;
    }

    // 2. Controller / Bloc / Cubit / ViewModel / Notifier / Store / UseCase
    const controllerTokens = <String>[
      'controller',
      'cubit',
      'bloc',
      'viewmodel',
      'notifier',
      'presenter',
      'interactor',
      'usecase',
      'store',
    ];
    for (final token in controllerTokens) {
      if (clsLower.contains(token) || fileLower.contains(token)) {
        return CallerRole.controller;
      }
    }
    if (clsLower.endsWith('provider') ||
        uriLower.contains('/controllers/') ||
        uriLower.contains('/controller/') ||
        uriLower.contains('/bloc/') ||
        uriLower.contains('/blocs/') ||
        uriLower.contains('/cubit/') ||
        uriLower.contains('/cubits/') ||
        uriLower.contains('/viewmodel/') ||
        uriLower.contains('/viewmodels/') ||
        uriLower.contains('/providers/')) {
      return CallerRole.controller;
    }

    // 3. UI Widget / Screen / Page / View / State lifecycle
    const uiSuffixes = <String>[
      'screen',
      'page',
      'view',
      'widget',
      'dialog',
      'sheet',
      'card',
      'tile',
      'tab',
    ];
    for (final suffix in uiSuffixes) {
      if (clsLower.endsWith(suffix)) {
        return CallerRole.uiWidget;
      }
    }
    const lifecycleMethods = <String>{
      'initstate',
      'didchangedependencies',
      'didupdatewidget',
      'build',
    };
    if (lifecycleMethods.contains(methodName.toLowerCase()) ||
        uriLower.contains('/screens/') ||
        uriLower.contains('/screen/') ||
        uriLower.contains('/views/') ||
        uriLower.contains('/view/') ||
        uriLower.contains('/pages/') ||
        uriLower.contains('/widgets/') ||
        uriLower.contains('/ui/')) {
      return CallerRole.uiWidget;
    }

    return CallerRole.other;
  }
}
