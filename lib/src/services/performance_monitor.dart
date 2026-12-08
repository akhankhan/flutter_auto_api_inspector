import 'package:flutter/foundation.dart';

import '../models/api_event.dart';

/// Per-screen aggregated API statistics.
@immutable
class ScreenMetrics {
  const ScreenMetrics({
    required this.screenName,
    required this.total,
    required this.success,
    required this.failed,
    required this.pending,
    required this.slow,
    this.duplicates = 0,
    required this.averageDuration,
    required this.latestActivity,
  });

  final String screenName;
  final int total;
  final int success;
  final int failed;
  final int pending;
  final int slow;
  final int duplicates;
  final Duration? averageDuration;
  final DateTime latestActivity;
}

/// Overall performance and status metrics computed from stored [ApiEvent]s.
@immutable
class InspectorMetrics {
  const InspectorMetrics({
    required this.total,
    required this.success,
    required this.failed,
    required this.cancelled,
    required this.pending,
    required this.slow,
    this.duplicates = 0,
    required this.averageDuration,
    required this.minDuration,
    required this.maxDuration,
    required this.p95Duration,
    required this.totalBytesReceived,
    required this.screenMetrics,
  });

  final int total;
  final int success;
  final int failed;
  final int cancelled;
  final int pending;
  final int slow;
  final int duplicates;
  final Duration? averageDuration;
  final Duration? minDuration;
  final Duration? maxDuration;
  final Duration? p95Duration;
  final int totalBytesReceived;
  final List<ScreenMetrics> screenMetrics;
}

/// Computes live dashboard metrics and screen-level summaries.
class PerformanceMonitor {
  const PerformanceMonitor._();

  static InspectorMetrics compute(
    List<ApiEvent> events, {
    Duration slowThreshold = const Duration(milliseconds: 1000),
  }) {
    var success = 0;
    var failed = 0;
    var cancelled = 0;
    var pending = 0;
    var slow = 0;
    var duplicates = 0;
    var totalBytes = 0;
    final durationsMs = <int>[];
    final grouped = <String, List<ApiEvent>>{};

    for (final event in events) {
      switch (event.status) {
        case ApiEventStatus.success:
          success++;
        case ApiEventStatus.error:
          failed++;
        case ApiEventStatus.cancelled:
          cancelled++;
        case ApiEventStatus.pending:
          pending++;
      }

      if (event.isSlow(slowThreshold)) {
        slow++;
      }
      if (event.isDuplicate) {
        duplicates++;
      }
      if (event.duration != null) {
        durationsMs.add(event.duration!.inMilliseconds);
      }
      if (event.response?.sizeBytes != null) {
        totalBytes += event.response!.sizeBytes!;
      }

      grouped.putIfAbsent(event.screenName, () => <ApiEvent>[]).add(event);
    }

    durationsMs.sort();

    Duration? avg;
    Duration? min;
    Duration? max;
    Duration? p95;

    if (durationsMs.isNotEmpty) {
      final sum = durationsMs.reduce((a, b) => a + b);
      avg = Duration(milliseconds: (sum / durationsMs.length).round());
      min = Duration(milliseconds: durationsMs.first);
      max = Duration(milliseconds: durationsMs.last);
      final p95Index = ((durationsMs.length - 1) * 0.95).round();
      p95 = Duration(milliseconds: durationsMs[p95Index]);
    }

    final screenMetrics = grouped.entries.map((entry) {
      final list = entry.value;
      var sSuccess = 0;
      var sFailed = 0;
      var sPending = 0;
      var sSlow = 0;
      var sDuplicates = 0;
      var durSum = 0;
      var durCount = 0;
      var latest = list.first.timestamp;

      for (final e in list) {
        if (e.isSuccess) sSuccess++;
        if (e.isError || e.isCancelled) sFailed++;
        if (e.isPending) sPending++;
        if (e.isSlow(slowThreshold)) sSlow++;
        if (e.isDuplicate) sDuplicates++;
        if (e.duration != null) {
          durSum += e.duration!.inMilliseconds;
          durCount++;
        }
        if (e.timestamp.isAfter(latest)) {
          latest = e.timestamp;
        }
      }

      return ScreenMetrics(
        screenName: entry.key,
        total: list.length,
        success: sSuccess,
        failed: sFailed,
        pending: sPending,
        slow: sSlow,
        duplicates: sDuplicates,
        averageDuration: durCount > 0
            ? Duration(milliseconds: (durSum / durCount).round())
            : null,
        latestActivity: latest,
      );
    }).toList(growable: false);

    return InspectorMetrics(
      total: events.length,
      success: success,
      failed: failed,
      cancelled: cancelled,
      pending: pending,
      slow: slow,
      duplicates: duplicates,
      averageDuration: avg,
      minDuration: min,
      maxDuration: max,
      p95Duration: p95,
      totalBytesReceived: totalBytes,
      screenMetrics: screenMetrics,
    );
  }
}
