// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/inspector_filter.dart';
import 'inspector_theme.dart';

/// Search bar and multi-criteria filter panel (screen, method, status, slow).
class InspectorFilterPanel extends StatefulWidget {
  const InspectorFilterPanel({
    super.key,
    required this.filter,
    required this.availableScreens,
    this.availableCallers = const <String>[],
    required this.palette,
    required this.onChanged,
  });

  final InspectorFilter filter;
  final List<String> availableScreens;
  final List<String> availableCallers;
  final InspectorPalette palette;
  final ValueChanged<InspectorFilter> onChanged;

  @override
  State<InspectorFilterPanel> createState() => _InspectorFilterPanelState();
}

class _InspectorFilterPanelState extends State<InspectorFilterPanel> {
  late final TextEditingController _searchController;
  static const List<String> _methods = <String>[
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE',
  ];

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.filter.searchQuery);
  }

  @override
  void didUpdateWidget(covariant InspectorFilterPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.filter.searchQuery != _searchController.text) {
      _searchController.text = widget.filter.searchQuery;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleMethod(String method) {
    final next = Set<String>.from(widget.filter.methods);
    if (next.contains(method)) {
      next.remove(method);
    } else {
      next.add(method);
    }
    widget.onChanged(widget.filter.copyWith(methods: next));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final filter = widget.filter;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    controller: _searchController,
                    style: TextStyle(color: p.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      hintText:
                          'Search URL, GraphQL op, screen, controller, file:line...',
                      prefixIcon:
                          Icon(Icons.search, size: 17, color: p.textMuted),
                      suffixIcon: filter.searchQuery.isNotEmpty
                          ? IconButton(
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                Icons.close,
                                size: 15,
                                color: p.textMuted,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                widget.onChanged(
                                  filter.copyWith(searchQuery: ''),
                                );
                              },
                            )
                          : null,
                    ),
                    onChanged: (value) =>
                        widget.onChanged(filter.copyWith(searchQuery: value)),
                  ),
                ),
              ),
              if (filter.hasActiveFilters) ...<Widget>[
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: p.error,
                  ),
                  onPressed: () {
                    _searchController.clear();
                    widget.onChanged(filter.reset());
                  },
                  child: const Text('Reset'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                // Screen selector dropdown
                if (widget.availableScreens.isNotEmpty) ...<Widget>[
                  Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: filter.screenName != null
                          ? p.purple.withValues(alpha: 0.16)
                          : p.surfaceElevated,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: filter.screenName != null ? p.purple : p.border,
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        value:
                            widget.availableScreens.contains(filter.screenName)
                                ? filter.screenName
                                : null,
                        dropdownColor: p.surface,
                        style: TextStyle(fontSize: 11, color: p.textPrimary),
                        iconSize: 16,
                        items: <DropdownMenuItem<String?>>[
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              'All Screens',
                              style: TextStyle(color: p.textSecondary),
                            ),
                          ),
                          ...widget.availableScreens.map(
                            (screen) => DropdownMenuItem<String?>(
                              value: screen,
                              child: Text(screen),
                            ),
                          ),
                        ],
                        onChanged: (value) => widget.onChanged(
                          value == null
                              ? filter.copyWith(clearScreenName: true)
                              : filter.copyWith(screenName: value),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                // Controller / Caller selector dropdown
                if (widget.availableCallers.isNotEmpty) ...<Widget>[
                  Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: filter.callerClassName != null
                          ? p.accent.withValues(alpha: 0.16)
                          : p.surfaceElevated,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: filter.callerClassName != null
                            ? p.accent
                            : p.border,
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        value: widget.availableCallers
                                .contains(filter.callerClassName)
                            ? filter.callerClassName
                            : null,
                        dropdownColor: p.surface,
                        style: TextStyle(fontSize: 11, color: p.textPrimary),
                        iconSize: 16,
                        items: <DropdownMenuItem<String?>>[
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              'All Controllers',
                              style: TextStyle(color: p.textSecondary),
                            ),
                          ),
                          ...widget.availableCallers.map(
                            (cls) => DropdownMenuItem<String?>(
                              value: cls,
                              child: Text(cls),
                            ),
                          ),
                        ],
                        onChanged: (value) => widget.onChanged(
                          value == null
                              ? filter.copyWith(clearCallerClassName: true)
                              : filter.copyWith(callerClassName: value),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                // Status chips
                for (final group in StatusFilterGroup.values) ...<Widget>[
                  _FilterChipButton(
                    label: group.label,
                    selected: filter.statusGroup == group,
                    color: group == StatusFilterGroup.failed ||
                            group == StatusFilterGroup.serverError5xx
                        ? p.error
                        : group == StatusFilterGroup.success
                            ? p.success
                            : p.accent,
                    palette: p,
                    onTap: () =>
                        widget.onChanged(filter.copyWith(statusGroup: group)),
                  ),
                  const SizedBox(width: 5),
                ],
                Container(
                  width: 1,
                  height: 18,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  color: p.border,
                ),
                // Slow only toggle
                _FilterChipButton(
                  label: 'Slow',
                  selected: filter.onlySlow,
                  color: p.warning,
                  palette: p,
                  onTap: () => widget.onChanged(
                    filter.copyWith(onlySlow: !filter.onlySlow),
                  ),
                ),
                const SizedBox(width: 5),
                // Duplicate calls only toggle
                _FilterChipButton(
                  label: 'Duplicates',
                  selected: filter.onlyDuplicates,
                  color: p.warning,
                  palette: p,
                  onTap: () => widget.onChanged(
                    filter.copyWith(onlyDuplicates: !filter.onlyDuplicates),
                  ),
                ),
                const SizedBox(width: 5),
                // GraphQL calls only toggle
                _FilterChipButton(
                  label: 'GraphQL',
                  selected: filter.onlyGraphQl,
                  color: p.purple,
                  palette: p,
                  onTap: () => widget.onChanged(
                    filter.copyWith(onlyGraphQl: !filter.onlyGraphQl),
                  ),
                ),
                const SizedBox(width: 6),
                // Method chips
                for (final method in _methods) ...<Widget>[
                  _FilterChipButton(
                    label: method,
                    selected: filter.methods.contains(method),
                    color: p.methodColor(method),
                    palette: p,
                    onTap: () => _toggleMethod(method),
                  ),
                  const SizedBox(width: 5),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.color,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final InspectorPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.18)
              : palette.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? color : palette.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? color : palette.textSecondary,
          ),
        ),
      ),
    );
  }
}
