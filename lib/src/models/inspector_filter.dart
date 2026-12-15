import 'package:flutter/foundation.dart';

import 'api_event.dart';

/// Broad status filter options available in the Inspector UI.
enum StatusFilterGroup {
  all,
  success,
  failed,
  pending,
  clientError4xx,
  serverError5xx,
}

extension StatusFilterGroupX on StatusFilterGroup {
  String get label {
    switch (this) {
      case StatusFilterGroup.all:
        return 'All';
      case StatusFilterGroup.success:
        return 'Success';
      case StatusFilterGroup.failed:
        return 'Failed';
      case StatusFilterGroup.pending:
        return 'Pending';
      case StatusFilterGroup.clientError4xx:
        return '4xx';
      case StatusFilterGroup.serverError5xx:
        return '5xx';
    }
  }
}

/// Filter criteria for searching and slicing captured [ApiEvent] history.
@immutable
class InspectorFilter {
  const InspectorFilter({
    this.searchQuery = '',
    this.screenName,
    this.callerClassName,
    this.methods = const <String>{},
    this.statusGroup = StatusFilterGroup.all,
    this.statusCode,
    this.onlySlow = false,
    this.onlyDuplicates = false,
    this.onlyGraphQl = false,
    this.minDuration,
    this.fromTime,
    this.toTime,
  });

  final String searchQuery;
  final String? screenName;
  final String? callerClassName;
  final Set<String> methods;
  final StatusFilterGroup statusGroup;
  final int? statusCode;
  final bool onlySlow;
  final bool onlyDuplicates;
  final bool onlyGraphQl;
  final Duration? minDuration;
  final DateTime? fromTime;
  final DateTime? toTime;

  bool get hasActiveFilters =>
      searchQuery.trim().isNotEmpty ||
      (screenName != null && screenName!.isNotEmpty) ||
      (callerClassName != null && callerClassName!.isNotEmpty) ||
      methods.isNotEmpty ||
      statusGroup != StatusFilterGroup.all ||
      statusCode != null ||
      onlySlow ||
      onlyDuplicates ||
      onlyGraphQl ||
      minDuration != null ||
      fromTime != null ||
      toTime != null;

  bool matches(
    ApiEvent event, {
    Duration slowThreshold = const Duration(milliseconds: 1000),
  }) {
    if (screenName != null &&
        screenName!.isNotEmpty &&
        event.screenName != screenName) {
      return false;
    }

    if (callerClassName != null && callerClassName!.isNotEmpty) {
      final eventCls = event.caller?.primary.cleanClassName ?? '';
      if (eventCls != callerClassName) {
        return false;
      }
    }

    if (methods.isNotEmpty && !methods.contains(event.method.toUpperCase())) {
      return false;
    }

    if (statusCode != null && event.statusCode != statusCode) {
      return false;
    }

    switch (statusGroup) {
      case StatusFilterGroup.all:
        break;
      case StatusFilterGroup.success:
        if (!event.isSuccess) return false;
      case StatusFilterGroup.failed:
        if (!event.isError && !event.isCancelled) return false;
      case StatusFilterGroup.pending:
        if (!event.isPending) return false;
      case StatusFilterGroup.clientError4xx:
        final code = event.statusCode;
        if (code == null || code < 400 || code >= 500) return false;
      case StatusFilterGroup.serverError5xx:
        final code = event.statusCode;
        if (code == null || code < 500 || code >= 600) return false;
    }

    if (onlySlow && !event.isSlow(slowThreshold)) {
      return false;
    }

    if (onlyDuplicates && !event.isDuplicate) {
      return false;
    }

    if (onlyGraphQl && !event.isGraphQl) {
      return false;
    }

    if (minDuration != null) {
      final d = event.duration;
      if (d == null || d < minDuration!) return false;
    }

    if (fromTime != null && event.timestamp.isBefore(fromTime!)) {
      return false;
    }
    if (toTime != null && event.timestamp.isAfter(toTime!)) {
      return false;
    }

    final query = searchQuery.trim().toLowerCase();
    if (query.isNotEmpty) {
      final matchesUrl = event.url.toLowerCase().contains(query);
      final matchesMethod = event.method.toLowerCase().contains(query);
      final matchesScreen = event.screenName.toLowerCase().contains(query);
      final matchesStatus =
          (event.statusCode?.toString() ?? '').contains(query);
      final matchesError =
          (event.errorMessage?.toLowerCase() ?? '').contains(query);
      final matchesDuplicate = event.isDuplicate &&
          (event.duplicateInfo!.badgeLabel.toLowerCase().contains(query) ||
              'duplicate'.contains(query));
      final matchesReplayed = event.isReplayed && 'replayed'.contains(query);
      final gql = event.graphQl;
      final matchesGraphQl = gql != null &&
          ('graphql'.contains(query) ||
              gql.displayTitle.toLowerCase().contains(query) ||
              (gql.operationName?.toLowerCase().contains(query) ?? false) ||
              gql.batchOperationNames
                  .any((n) => n.toLowerCase().contains(query)));
      final caller = event.caller;
      final matchesCaller = caller != null &&
          (caller.displayLabel.toLowerCase().contains(query) ||
              (caller.uiDisplayLabel?.toLowerCase().contains(query) ?? false) ||
              (caller.serviceDisplayLabel?.toLowerCase().contains(query) ??
                  false) ||
              caller.ideLocation.toLowerCase().contains(query) ||
              caller.callChain.any(
                (f) =>
                    f.displayMember.toLowerCase().contains(query) ||
                    f.fileName.toLowerCase().contains(query),
              ));
      if (!matchesUrl &&
          !matchesMethod &&
          !matchesScreen &&
          !matchesStatus &&
          !matchesError &&
          !matchesDuplicate &&
          !matchesReplayed &&
          !matchesGraphQl &&
          !matchesCaller) {
        return false;
      }
    }

    return true;
  }

  InspectorFilter copyWith({
    String? searchQuery,
    String? screenName,
    bool clearScreenName = false,
    String? callerClassName,
    bool clearCallerClassName = false,
    Set<String>? methods,
    StatusFilterGroup? statusGroup,
    int? statusCode,
    bool clearStatusCode = false,
    bool? onlySlow,
    bool? onlyDuplicates,
    bool? onlyGraphQl,
    Duration? minDuration,
    bool clearMinDuration = false,
    DateTime? fromTime,
    bool clearFromTime = false,
    DateTime? toTime,
    bool clearToTime = false,
  }) {
    return InspectorFilter(
      searchQuery: searchQuery ?? this.searchQuery,
      screenName: clearScreenName ? null : (screenName ?? this.screenName),
      callerClassName: clearCallerClassName
          ? null
          : (callerClassName ?? this.callerClassName),
      methods: methods ?? this.methods,
      statusGroup: statusGroup ?? this.statusGroup,
      statusCode: clearStatusCode ? null : (statusCode ?? this.statusCode),
      onlySlow: onlySlow ?? this.onlySlow,
      onlyDuplicates: onlyDuplicates ?? this.onlyDuplicates,
      onlyGraphQl: onlyGraphQl ?? this.onlyGraphQl,
      minDuration: clearMinDuration ? null : (minDuration ?? this.minDuration),
      fromTime: clearFromTime ? null : (fromTime ?? this.fromTime),
      toTime: clearToTime ? null : (toTime ?? this.toTime),
    );
  }

  InspectorFilter reset() => const InspectorFilter();
}
