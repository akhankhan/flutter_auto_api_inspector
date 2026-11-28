import 'package:flutter/widgets.dart';

/// Manages draggable floating button positioning and edge-snapping state.
class OverlayController extends ChangeNotifier {
  OverlayController({Offset? initialPosition}) : _position = initialPosition;

  Offset? _position;
  bool _expandedFullScreen = false;

  Offset? get position => _position;
  bool get expandedFullScreen => _expandedFullScreen;

  /// Returns a valid clamped position within [bounds], defaulting to the
  /// bottom-right corner above navigation bars.
  Offset resolvePosition(Size bounds, {Size buttonSize = const Size(124, 42)}) {
    final pos = _position ??
        Offset(
          (bounds.width - buttonSize.width - 14).clamp(10.0, bounds.width),
          (bounds.height - buttonSize.height - 96).clamp(48.0, bounds.height),
        );
    return _clamp(pos, bounds, buttonSize);
  }

  void updatePosition(
    Offset delta,
    Size bounds, {
    Size buttonSize = const Size(124, 42),
  }) {
    final current = resolvePosition(bounds, buttonSize: buttonSize);
    _position = _clamp(current + delta, bounds, buttonSize);
    notifyListeners();
  }

  void snapToEdge(Size bounds, {Size buttonSize = const Size(124, 42)}) {
    final current = resolvePosition(bounds, buttonSize: buttonSize);
    final midX = bounds.width / 2;
    final snappedX = (current.dx + buttonSize.width / 2) < midX
        ? 12.0
        : (bounds.width - buttonSize.width - 12.0).clamp(12.0, bounds.width);
    _position = _clamp(Offset(snappedX, current.dy), bounds, buttonSize);
    notifyListeners();
  }

  void toggleExpandedFullScreen() {
    _expandedFullScreen = !_expandedFullScreen;
    notifyListeners();
  }

  Offset _clamp(Offset pos, Size bounds, Size buttonSize) {
    final maxX =
        (bounds.width - buttonSize.width - 8).clamp(8.0, double.infinity);
    final maxY =
        (bounds.height - buttonSize.height - 16).clamp(40.0, double.infinity);
    return Offset(
      pos.dx.clamp(8.0, maxX),
      pos.dy.clamp(40.0, maxY),
    );
  }
}
