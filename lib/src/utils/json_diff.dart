import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/api_event.dart';
import 'json_formatter.dart';

/// Classification of a single field difference between two JSON payloads.
enum JsonDiffKind {
  added,
  removed,
  changed,
  unchanged,
}

extension JsonDiffKindX on JsonDiffKind {
  String get symbol {
    switch (this) {
      case JsonDiffKind.added:
        return '+';
      case JsonDiffKind.removed:
        return '-';
      case JsonDiffKind.changed:
        return '~';
      case JsonDiffKind.unchanged:
        return '=';
    }
  }

  String get label {
    switch (this) {
      case JsonDiffKind.added:
        return 'Added';
      case JsonDiffKind.removed:
        return 'Removed';
      case JsonDiffKind.changed:
        return 'Changed';
      case JsonDiffKind.unchanged:
        return 'Unchanged';
    }
  }
}

/// Single JSON path comparison entry produced by [JsonDiffEngine].
@immutable
class JsonDiffEntry {
  const JsonDiffEntry({
    required this.path,
    required this.kind,
    required this.depth,
    this.beforeValue,
    this.afterValue,
  });

  /// JSONPath-style location (e.g. `$.orders[0].status`).
  final String path;

  /// Whether this field was added, removed, changed, or unchanged.
  final JsonDiffKind kind;

  /// Nesting depth of [path] (root = `0`).
  final int depth;

  /// Value in the baseline (Before / A) response.
  final dynamic beforeValue;

  /// Value in the target (After / B) response.
  final dynamic afterValue;
}

/// Aggregated result of comparing two API response payloads.
@immutable
class JsonDiffResult {
  const JsonDiffResult({
    required this.entries,
    required this.addedCount,
    required this.removedCount,
    required this.changedCount,
    required this.unchangedCount,
    this.isTruncated = false,
  });

  final List<JsonDiffEntry> entries;
  final int addedCount;
  final int removedCount;
  final int changedCount;
  final int unchangedCount;
  final bool isTruncated;

  /// Total number of fields that were added, removed, or modified.
  int get totalChanges => addedCount + removedCount + changedCount;

  /// True when both payloads matched with zero differences.
  bool get isIdentical => totalChanges == 0;
}

/// Fast, bounded recursive JSON diff engine that compares two API responses
/// (Maps, Lists, JSON Strings, primitives, or nulls) and produces color-ready
/// Added / Removed / Changed / Unchanged entries without blocking the UI thread.
class JsonDiffEngine {
  const JsonDiffEngine._();

  /// Computes a structured diff between [before] (baseline) and [after] (target).
  static JsonDiffResult compare(
    dynamic before,
    dynamic after, {
    int maxEntries = 3000,
    int maxDepth = 20,
  }) {
    final decodedBefore = _decodeIfJson(before);
    final decodedAfter = _decodeIfJson(after);

    final state = _DiffAccumulator(maxEntries: maxEntries, maxDepth: maxDepth);
    _walk(
      path: r'$',
      before: decodedBefore,
      after: decodedAfter,
      depth: 0,
      state: state,
    );

    return JsonDiffResult(
      entries: List<JsonDiffEntry>.unmodifiable(state.entries),
      addedCount: state.added,
      removedCount: state.removed,
      changedCount: state.changed,
      unchangedCount: state.unchanged,
      isTruncated: state.truncated,
    );
  }

  /// Formats a single value concisely for display inside the diff viewer.
  static String formatValue(dynamic value, {int maxChars = 220}) {
    if (value == null) return 'null';
    if (value is String) {
      final escaped = jsonEncode(value);
      return _truncate(escaped, maxChars);
    }
    if (value is num || value is bool) {
      return '$value';
    }
    try {
      return _truncate(jsonEncode(value), maxChars);
    } catch (_) {
      return _truncate('$value', maxChars);
    }
  }

  /// Renders a readable plain-text unified diff report ready to paste into
  /// Slack, Jira, or GitHub issues.
  static String formatAsText(
    JsonDiffResult diff, {
    ApiEvent? beforeEvent,
    ApiEvent? afterEvent,
    bool changesOnly = true,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('=== API Response Diff ===');
    if (beforeEvent != null) {
      buffer.writeln(
        'Before (A): ${beforeEvent.id} | ${beforeEvent.method} '
        '${beforeEvent.displayTitle} | Status: ${beforeEvent.statusCode ?? '-'}',
      );
    }
    if (afterEvent != null) {
      buffer.writeln(
        'After  (B): ${afterEvent.id} | ${afterEvent.method} '
        '${afterEvent.displayTitle} | Status: ${afterEvent.statusCode ?? '-'}',
      );
    }
    buffer.writeln(
      'Summary: +${diff.addedCount} added, -${diff.removedCount} removed, '
      '~${diff.changedCount} changed (${diff.unchangedCount} unchanged)',
    );
    buffer.writeln();

    final rows = changesOnly
        ? diff.entries.where((e) => e.kind != JsonDiffKind.unchanged)
        : diff.entries;

    if (rows.isEmpty) {
      buffer.writeln('No differences found (responses are identical).');
      return buffer.toString().trimRight();
    }

    for (final entry in rows) {
      switch (entry.kind) {
        case JsonDiffKind.added:
          buffer.writeln(
            '+ ${entry.path}: ${formatValue(entry.afterValue, maxChars: 500)}',
          );
        case JsonDiffKind.removed:
          buffer.writeln(
            '- ${entry.path}: ${formatValue(entry.beforeValue, maxChars: 500)}',
          );
        case JsonDiffKind.changed:
          buffer.writeln(
            '~ ${entry.path}: '
            '${formatValue(entry.beforeValue, maxChars: 300)}  ->  '
            '${formatValue(entry.afterValue, maxChars: 300)}',
          );
        case JsonDiffKind.unchanged:
          buffer.writeln(
            '= ${entry.path}: ${formatValue(entry.afterValue, maxChars: 300)}',
          );
      }
    }

    if (diff.isTruncated) {
      buffer.writeln('\n... [Diff truncated for performance]');
    }
    return buffer.toString().trimRight();
  }

  static dynamic _decodeIfJson(dynamic value) {
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return value;
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        return JsonFormatter.tryDecode(trimmed);
      }
    }
    return value;
  }

  static void _walk({
    required String path,
    required dynamic before,
    required dynamic after,
    required int depth,
    required _DiffAccumulator state,
  }) {
    if (state.isFull) {
      state.truncated = true;
      return;
    }

    if (depth >= state.maxDepth) {
      final same = _deepEquals(before, after, depth: 0);
      state.add(
        JsonDiffEntry(
          path: path,
          kind: same ? JsonDiffKind.unchanged : JsonDiffKind.changed,
          depth: depth,
          beforeValue: before,
          afterValue: after,
        ),
      );
      return;
    }

    // Both Maps
    if (before is Map && after is Map) {
      if (before.isEmpty && after.isEmpty) {
        state.add(
          JsonDiffEntry(
            path: path,
            kind: JsonDiffKind.unchanged,
            depth: depth,
            beforeValue: const <String, dynamic>{},
            afterValue: const <String, dynamic>{},
          ),
        );
        return;
      }

      final allKeys = <String>{
        ...before.keys.map((k) => k.toString()),
        ...after.keys.map((k) => k.toString()),
      }.toList()
        ..sort();

      final beforeMap = before.map((k, v) => MapEntry(k.toString(), v));
      final afterMap = after.map((k, v) => MapEntry(k.toString(), v));

      for (final key in allKeys) {
        if (state.isFull) {
          state.truncated = true;
          return;
        }
        final childPath = '$path.$key';
        final hasBefore = beforeMap.containsKey(key);
        final hasAfter = afterMap.containsKey(key);

        if (!hasBefore && hasAfter) {
          _emitSubtree(
            path: childPath,
            value: afterMap[key],
            kind: JsonDiffKind.added,
            depth: depth + 1,
            state: state,
          );
        } else if (hasBefore && !hasAfter) {
          _emitSubtree(
            path: childPath,
            value: beforeMap[key],
            kind: JsonDiffKind.removed,
            depth: depth + 1,
            state: state,
          );
        } else {
          _walk(
            path: childPath,
            before: beforeMap[key],
            after: afterMap[key],
            depth: depth + 1,
            state: state,
          );
        }
      }
      return;
    }

    // Both Lists
    if (before is List && after is List) {
      if (before.isEmpty && after.isEmpty) {
        state.add(
          JsonDiffEntry(
            path: path,
            kind: JsonDiffKind.unchanged,
            depth: depth,
            beforeValue: const <dynamic>[],
            afterValue: const <dynamic>[],
          ),
        );
        return;
      }

      final maxLen =
          before.length > after.length ? before.length : after.length;
      for (var i = 0; i < maxLen; i++) {
        if (state.isFull) {
          state.truncated = true;
          return;
        }
        final childPath = '$path[$i]';
        if (i >= before.length) {
          _emitSubtree(
            path: childPath,
            value: after[i],
            kind: JsonDiffKind.added,
            depth: depth + 1,
            state: state,
          );
        } else if (i >= after.length) {
          _emitSubtree(
            path: childPath,
            value: before[i],
            kind: JsonDiffKind.removed,
            depth: depth + 1,
            state: state,
          );
        } else {
          _walk(
            path: childPath,
            before: before[i],
            after: after[i],
            depth: depth + 1,
            state: state,
          );
        }
      }
      return;
    }

    // Primitives or mismatched types
    if (before == after) {
      state.add(
        JsonDiffEntry(
          path: path,
          kind: JsonDiffKind.unchanged,
          depth: depth,
          beforeValue: before,
          afterValue: after,
        ),
      );
    } else {
      state.add(
        JsonDiffEntry(
          path: path,
          kind: JsonDiffKind.changed,
          depth: depth,
          beforeValue: before,
          afterValue: after,
        ),
      );
    }
  }

  static void _emitSubtree({
    required String path,
    required dynamic value,
    required JsonDiffKind kind,
    required int depth,
    required _DiffAccumulator state,
  }) {
    if (state.isFull) {
      state.truncated = true;
      return;
    }

    if (depth < state.maxDepth && value is Map && value.isNotEmpty) {
      final sortedKeys = value.keys.map((k) => k.toString()).toList()..sort();
      final strMap = value.map((k, v) => MapEntry(k.toString(), v));
      for (final k in sortedKeys) {
        if (state.isFull) {
          state.truncated = true;
          return;
        }
        _emitSubtree(
          path: '$path.$k',
          value: strMap[k],
          kind: kind,
          depth: depth + 1,
          state: state,
        );
      }
      return;
    }

    if (depth < state.maxDepth && value is List && value.isNotEmpty) {
      for (var i = 0; i < value.length; i++) {
        if (state.isFull) {
          state.truncated = true;
          return;
        }
        _emitSubtree(
          path: '$path[$i]',
          value: value[i],
          kind: kind,
          depth: depth + 1,
          state: state,
        );
      }
      return;
    }

    state.add(
      JsonDiffEntry(
        path: path,
        kind: kind,
        depth: depth,
        beforeValue: kind == JsonDiffKind.removed ? value : null,
        afterValue: kind == JsonDiffKind.added ? value : null,
      ),
    );
  }

  static bool _deepEquals(dynamic a, dynamic b, {required int depth}) {
    if (identical(a, b)) return true;
    if (depth > 16) return '$a' == '$b';
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final entry in a.entries) {
        if (!b.containsKey(entry.key)) return false;
        if (!_deepEquals(entry.value, b[entry.key], depth: depth + 1)) {
          return false;
        }
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i], depth: depth + 1)) return false;
      }
      return true;
    }
    return a == b;
  }

  static String _truncate(String text, int maxChars) {
    if (text.length <= maxChars) return text;
    return '${text.substring(0, maxChars)}…';
  }
}

class _DiffAccumulator {
  _DiffAccumulator({
    required this.maxEntries,
    required this.maxDepth,
  });

  final int maxEntries;
  final int maxDepth;
  final List<JsonDiffEntry> entries = <JsonDiffEntry>[];

  int added = 0;
  int removed = 0;
  int changed = 0;
  int unchanged = 0;
  bool truncated = false;

  bool get isFull => entries.length >= maxEntries;

  void add(JsonDiffEntry entry) {
    if (isFull) {
      truncated = true;
      return;
    }
    entries.add(entry);
    switch (entry.kind) {
      case JsonDiffKind.added:
        added++;
      case JsonDiffKind.removed:
        removed++;
      case JsonDiffKind.changed:
        changed++;
      case JsonDiffKind.unchanged:
        unchanged++;
    }
  }
}
