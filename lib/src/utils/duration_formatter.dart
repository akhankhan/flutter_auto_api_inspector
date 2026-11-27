/// Formatting utilities for durations and timestamps.
class DurationFormatter {
  const DurationFormatter._();

  /// Formats a [Duration] into readable milliseconds or seconds.
  static String formatDuration(Duration? duration) {
    if (duration == null) return '...';
    final ms = duration.inMilliseconds;
    if (ms < 1000) {
      return '${ms}ms';
    }
    if (ms < 60000) {
      return '${(ms / 1000).toStringAsFixed(2)}s';
    }
    final minutes = duration.inMinutes;
    final remainingSeconds = (ms % 60000) / 1000;
    return '${minutes}m ${remainingSeconds.toStringAsFixed(1)}s';
  }

  /// Formats a [DateTime] into `HH:mm:ss.SSS`.
  static String formatTime(DateTime dateTime) {
    final h = dateTime.hour.toString().padLeft(2, '0');
    final m = dateTime.minute.toString().padLeft(2, '0');
    final s = dateTime.second.toString().padLeft(2, '0');
    final ms = dateTime.millisecond.toString().padLeft(3, '0');
    return '$h:$m:$s.$ms';
  }

  /// Formats a [DateTime] into `YYYY-MM-DD HH:mm:ss`.
  static String formatDateTime(DateTime dateTime) {
    final y = dateTime.year.toString().padLeft(4, '0');
    final mo = dateTime.month.toString().padLeft(2, '0');
    final d = dateTime.day.toString().padLeft(2, '0');
    final h = dateTime.hour.toString().padLeft(2, '0');
    final m = dateTime.minute.toString().padLeft(2, '0');
    final s = dateTime.second.toString().padLeft(2, '0');
    return '$y-$mo-$d $h:$m:$s';
  }
}
