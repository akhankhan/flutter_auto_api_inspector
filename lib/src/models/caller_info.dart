import 'package:flutter/foundation.dart';

/// Architectural layer inferred for an application stack frame.
enum CallerRole {
  /// State management / business logic class (`Controller`, `Bloc`, `Cubit`,
  /// `Notifier`, `ViewModel`, `Store`, `Presenter`, `UseCase`).
  controller,

  /// Flutter UI layer (`Widget`, `Screen`, `Page`, `View`, `State<T>`).
  uiWidget,

  /// Networking / data-layer wrapper (`ApiProvider`, `Repository`, `Service`,
  /// `DataSource`, `ApiClient`).
  service,

  /// General application function or helper class.
  other,
}

extension CallerRoleX on CallerRole {
  String get label {
    switch (this) {
      case CallerRole.controller:
        return 'Controller / Logic';
      case CallerRole.uiWidget:
        return 'UI Widget';
      case CallerRole.service:
        return 'Service / Repository';
      case CallerRole.other:
        return 'App Caller';
    }
  }
}

/// Represents a single parsed application call-stack frame.
@immutable
class CallerFrame {
  const CallerFrame({
    required this.rawMember,
    required this.cleanClassName,
    required this.methodName,
    required this.uri,
    required this.fileName,
    required this.role,
    this.line,
    this.column,
  });

  /// Original symbol from stack trace (e.g. `_HomeScreenState._loadData`).
  final String rawMember;

  /// Normalized class name (e.g. `_HomeScreenState` -> `HomeScreen`), or empty
  /// for top-level functions.
  final String cleanClassName;

  /// Normalized method or function name (closures stripped).
  final String methodName;

  /// Source URI (e.g. `package:my_app/controllers/home_controller.dart`).
  final String uri;

  /// Short basename of [uri] (e.g. `home_controller.dart`).
  final String fileName;

  /// 1-based source line number if available.
  final int? line;

  /// 1-based source column number if available.
  final int? column;

  /// Inferred architectural role of this frame.
  final CallerRole role;

  /// Concise `ClassName.methodName` or `functionName` label.
  String get displayMember {
    if (cleanClassName.isEmpty) {
      return methodName.isEmpty ? rawMember : methodName;
    }
    if (methodName.isEmpty) return cleanClassName;
    return '$cleanClassName.$methodName';
  }

  /// Short `file.dart:line` label for compact badges.
  String get shortLocation {
    if (fileName.isEmpty) return uri;
    if (line == null) return fileName;
    return '$fileName:$line';
  }

  /// Full IDE-clickable location (`package:app/path/file.dart:line:col`) that
  /// VS Code and Android Studio turn into a 1-click editor jump link.
  String get ideLocation {
    if (uri.isEmpty) return '';
    if (line == null) return uri;
    if (column == null) return '$uri:$line';
    return '$uri:$line:$column';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'member': displayMember,
        'rawMember': rawMember,
        if (cleanClassName.isNotEmpty) 'className': cleanClassName,
        if (methodName.isNotEmpty) 'methodName': methodName,
        'role': role.name,
        'uri': uri,
        'fileName': fileName,
        if (line != null) 'line': line,
        if (column != null) 'column': column,
        'ideLocation': ideLocation,
      };
}

/// Complete resolved origin metadata for an [ApiEvent], linking both the
/// **Controller / Business Logic caller** and the **UI Widget trigger** that
/// initiated the HTTP call.
@immutable
class CallerInfo {
  const CallerInfo({
    required this.primary,
    this.controllerFrame,
    this.uiFrame,
    this.serviceFrame,
    this.callChain = const <CallerFrame>[],
    this.isManualOverride = false,
  });

  /// Best-match primary caller frame (prefers [controllerFrame], then non-wrapper
  /// app frame, then [serviceFrame]).
  final CallerFrame primary;

  /// Detected Controller / Bloc / Cubit / ViewModel / Notifier frame, if present.
  final CallerFrame? controllerFrame;

  /// Detected Flutter Widget / State / Screen UI frame in the call stack, if present.
  final CallerFrame? uiFrame;

  /// Detected Repository / ApiProvider / Service wrapper frame, if separate from [primary].
  final CallerFrame? serviceFrame;

  /// Deduplicated application call chain ordered from outermost UI trigger
  /// down to the innermost service/API call site.
  final List<CallerFrame> callChain;

  /// True when set explicitly via `ApiInspector.withCaller(...)`.
  final bool isManualOverride;

  /// Concise primary label (e.g. `PunchListController.getPunchLists`).
  String get displayLabel => primary.displayMember;

  /// Compact badge text combining caller + short file:line
  /// (e.g. `PunchListController.getPunchLists • punchlist_controller.dart:112`).
  String get badgeLabel {
    final loc = primary.shortLocation;
    if (loc.isEmpty) return displayLabel;
    return '$displayLabel • $loc';
  }

  /// UI Widget trigger label when available (e.g. `PunchListScreen.initState`).
  String? get uiDisplayLabel => uiFrame?.displayMember;

  /// Controller / Logic label when available (e.g. `PunchListController.load`).
  String? get controllerDisplayLabel => controllerFrame?.displayMember;

  /// Service / Repository wrapper label when available (e.g. `ApiProvider.get`).
  String? get serviceDisplayLabel => serviceFrame?.displayMember;

  /// Short `file.dart:line` of [primary].
  String get shortLocation => primary.shortLocation;

  /// Full IDE-clickable URI (`package:.../file.dart:112:24`) of [primary].
  String get ideLocation => primary.ideLocation;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'caller': displayLabel,
        'location': ideLocation,
        'shortLocation': shortLocation,
        'isManualOverride': isManualOverride,
        if (controllerFrame != null) 'controller': controllerFrame!.toJson(),
        if (uiFrame != null) 'uiTrigger': uiFrame!.toJson(),
        if (serviceFrame != null) 'serviceWrapper': serviceFrame!.toJson(),
        'primary': primary.toJson(),
        if (callChain.isNotEmpty)
          'callChain': callChain.map((f) => f.toJson()).toList(growable: false),
      };
}
