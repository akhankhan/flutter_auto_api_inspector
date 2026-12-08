import 'package:flutter/foundation.dart';

/// Metadata attached to an [ApiEvent] when an identical request (same HTTP
/// method, normalized URL/query parameters, and request body) was fired again
/// within the configured duplicate detection window.
@immutable
class DuplicateInfo {
  const DuplicateInfo({
    required this.signature,
    required this.occurrenceCount,
    required this.firstEventId,
    required this.previousEventId,
    required this.deltaFromPrevious,
    required this.window,
  });

  /// Canonical request fingerprint used to match duplicate calls.
  final String signature;

  /// Number of matching calls observed inside [window], including this event
  /// (e.g. `2` for the 2nd identical call, `3` for the 3rd, etc.).
  final int occurrenceCount;

  /// ID of the first (originating) [ApiEvent] in this duplicate burst.
  final String firstEventId;

  /// ID of the immediately preceding matching [ApiEvent].
  final String previousEventId;

  /// Elapsed time between [previousEventId] and this duplicate call.
  final Duration deltaFromPrevious;

  /// Duplicate detection sliding window active when this call was flagged.
  final Duration window;

  /// Short human-readable badge label (e.g. `2x Duplicate`, `3x Duplicate`).
  String get badgeLabel => '${occurrenceCount}x Duplicate';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'occurrenceCount': occurrenceCount,
        'firstEventId': firstEventId,
        'previousEventId': previousEventId,
        'deltaFromPreviousMs': deltaFromPrevious.inMilliseconds,
        'windowMs': window.inMilliseconds,
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DuplicateInfo &&
        other.signature == signature &&
        other.occurrenceCount == occurrenceCount &&
        other.firstEventId == firstEventId &&
        other.previousEventId == previousEventId &&
        other.deltaFromPrevious == deltaFromPrevious &&
        other.window == window;
  }

  @override
  int get hashCode => Object.hash(
        signature,
        occurrenceCount,
        firstEventId,
        previousEventId,
        deltaFromPrevious,
        window,
      );
}
