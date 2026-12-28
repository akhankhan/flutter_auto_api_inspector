import 'package:flutter/foundation.dart';

import '../models/console_log_entry.dart';
import '../models/inspector_filter.dart';

/// Top-level sections inside the In-App API Inspector Dashboard.
enum InspectorTab {
  dashboard,
  allRequests,
  screens,
  timeline,
  sockets,
  mocks,
  failed,
  slow,
  console,
  settings,
}

extension InspectorTabX on InspectorTab {
  String get label {
    switch (this) {
      case InspectorTab.dashboard:
        return 'Dashboard';
      case InspectorTab.allRequests:
        return 'Requests';
      case InspectorTab.screens:
        return 'Screens';
      case InspectorTab.timeline:
        return 'Timeline';
      case InspectorTab.sockets:
        return 'Sockets';
      case InspectorTab.mocks:
        return 'Mocks';
      case InspectorTab.failed:
        return 'Failed';
      case InspectorTab.slow:
        return 'Slow';
      case InspectorTab.console:
        return 'Console';
      case InspectorTab.settings:
        return 'Settings';
    }
  }
}

/// UI state controller for the In-App API Inspector Dashboard & Overlay.
class InspectorController extends ChangeNotifier {
  InspectorController({bool darkMode = true}) : _darkMode = darkMode;

  bool _isOpen = false;
  bool _isMinimized = false;
  InspectorTab _activeTab = InspectorTab.dashboard;
  String? _selectedEventId;
  String? _selectedScreenName;
  InspectorFilter _filter = const InspectorFilter();
  String _consoleSearchQuery = '';
  ConsoleLogLevel? _consoleLevelFilter;
  bool _consoleAutoScroll = true;
  bool _darkMode;

  bool get isOpen => _isOpen;
  bool get isMinimized => _isMinimized;
  InspectorTab get activeTab => _activeTab;
  String? get selectedEventId => _selectedEventId;
  String? get selectedScreenName => _selectedScreenName;
  InspectorFilter get filter => _filter;
  String get consoleSearchQuery => _consoleSearchQuery;
  ConsoleLogLevel? get consoleLevelFilter => _consoleLevelFilter;
  bool get consoleAutoScroll => _consoleAutoScroll;
  bool get darkMode => _darkMode;

  void open({InspectorTab? tab}) {
    if (tab != null) {
      _activeTab = tab;
    }
    _isOpen = true;
    _isMinimized = false;
    notifyListeners();
  }

  void close() {
    if (!_isOpen && !_isMinimized) return;
    _isOpen = false;
    _isMinimized = false;
    notifyListeners();
  }

  void toggle() {
    if (_isOpen && !_isMinimized) {
      close();
    } else {
      open();
    }
  }

  void minimize() {
    if (!_isOpen) return;
    _isMinimized = true;
    notifyListeners();
  }

  void restore() {
    _isOpen = true;
    _isMinimized = false;
    notifyListeners();
  }

  void selectTab(InspectorTab tab) {
    if (_activeTab == tab && _selectedEventId == null) return;
    _activeTab = tab;
    _selectedEventId = null;
    notifyListeners();
  }

  void selectEvent(String eventId) {
    _selectedEventId = eventId;
    notifyListeners();
  }

  void clearSelectedEvent() {
    if (_selectedEventId == null) return;
    _selectedEventId = null;
    notifyListeners();
  }

  void selectScreen(String? screenName) {
    _selectedScreenName = screenName;
    _selectedEventId = null;
    notifyListeners();
  }

  void openScreenRequests(String screenName) {
    _activeTab = InspectorTab.screens;
    _selectedScreenName = screenName;
    _selectedEventId = null;
    notifyListeners();
  }

  /// Switches to the Requests tab filtered exclusively to flagged duplicate
  /// API calls.
  void openDuplicateRequests() {
    _activeTab = InspectorTab.allRequests;
    _filter = const InspectorFilter(onlyDuplicates: true);
    _selectedEventId = null;
    notifyListeners();
  }

  void updateFilter(InspectorFilter newFilter) {
    _filter = newFilter;
    notifyListeners();
  }

  void resetFilter() {
    _filter = const InspectorFilter();
    notifyListeners();
  }

  void setConsoleSearchQuery(String query) {
    if (_consoleSearchQuery == query) return;
    _consoleSearchQuery = query;
    notifyListeners();
  }

  void setConsoleLevelFilter(ConsoleLogLevel? level) {
    if (_consoleLevelFilter == level) return;
    _consoleLevelFilter = level;
    notifyListeners();
  }

  void toggleConsoleAutoScroll() {
    _consoleAutoScroll = !_consoleAutoScroll;
    notifyListeners();
  }

  void setDarkMode(bool value) {
    if (_darkMode == value) return;
    _darkMode = value;
    notifyListeners();
  }

  void toggleDarkMode() => setDarkMode(!_darkMode);

  void reset({bool darkMode = true}) {
    _isOpen = false;
    _isMinimized = false;
    _activeTab = InspectorTab.dashboard;
    _selectedEventId = null;
    _selectedScreenName = null;
    _filter = const InspectorFilter();
    _consoleSearchQuery = '';
    _consoleLevelFilter = null;
    _consoleAutoScroll = true;
    _darkMode = darkMode;
    notifyListeners();
  }
}
