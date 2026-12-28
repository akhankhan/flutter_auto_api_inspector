import 'package:flutter/foundation.dart';

import '../models/mock_rule.dart';

/// Reactive in-memory registry for API Mocking & Chaos Testing rules.
///
/// Evaluated strictly when `isEnabled()` returns `true` (automatically OFF in
/// release builds).
class MockInterceptorService extends ChangeNotifier {
  MockInterceptorService({
    required bool Function() isEnabled,
    List<MockRule> initialRules = const <MockRule>[],
  }) : _isEnabled = isEnabled {
    if (initialRules.isNotEmpty) {
      _rules.addAll(initialRules);
    }
  }

  final bool Function() _isEnabled;
  final List<MockRule> _rules = <MockRule>[];
  int _sequence = 0;

  /// All configured mock & chaos rules (newest first).
  List<MockRule> get rules => List<MockRule>.unmodifiable(_rules);

  /// Only currently enabled rules.
  List<MockRule> get activeRules =>
      _rules.where((r) => r.enabled).toList(growable: false);

  /// Count of currently active rules.
  int get activeRuleCount => _rules.where((r) => r.enabled).length;

  /// True when at least one mock/chaos rule is enabled and mocking is active.
  bool get hasActiveRules => _isEnabled() && activeRuleCount > 0;

  /// Generates a unique rule identifier.
  String nextRuleId() {
    _sequence++;
    return 'mock_$_sequence';
  }

  /// Finds the first enabled [MockRule] matching [url] and [method], or `null`
  /// when mocking is disabled or no rule matches.
  MockRule? match({required String url, required String method}) {
    if (!_isEnabled() || _rules.isEmpty) return null;
    for (final rule in _rules) {
      if (rule.matches(url: url, httpMethod: method)) {
        return rule;
      }
    }
    return null;
  }

  /// Adds a new rule (or replaces an existing rule with the same [MockRule.id]).
  void addRule(MockRule rule) {
    final index = _rules.indexWhere((r) => r.id == rule.id);
    if (index >= 0) {
      _rules[index] = rule;
    } else {
      _rules.insert(0, rule);
    }
    notifyListeners();
  }

  /// Updates an existing rule in place.
  void updateRule(MockRule rule) => addRule(rule);

  /// Toggles a rule's enabled state by [ruleId].
  void toggleRule(String ruleId) {
    final index = _rules.indexWhere((r) => r.id == ruleId);
    if (index < 0) return;
    _rules[index] = _rules[index].copyWith(enabled: !_rules[index].enabled);
    notifyListeners();
  }

  /// Deletes a single rule by [ruleId].
  void removeRule(String ruleId) {
    final before = _rules.length;
    _rules.removeWhere((r) => r.id == ruleId);
    if (_rules.length != before) {
      notifyListeners();
    }
  }

  /// Disables all active rules without deleting them.
  void disableAll() {
    var changed = false;
    for (var i = 0; i < _rules.length; i++) {
      if (_rules[i].enabled) {
        _rules[i] = _rules[i].copyWith(enabled: false);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  /// Removes all rules.
  void clear() {
    if (_rules.isEmpty) return;
    _rules.clear();
    notifyListeners();
  }
}
