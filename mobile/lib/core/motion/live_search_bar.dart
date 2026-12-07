import 'package:flutter/material.dart';

import 'motion_physics.dart';

/// Live search input with focus-driven optical rim glow, animated match count
/// pill, and spring-smoothed clear action while preserving standard `TextField`.
class LiveSearchBar extends StatefulWidget {
  const LiveSearchBar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.query,
    required this.onChanged,
    required this.onClear,
    this.matchCount,
    this.matchCountLabel,
  });

  final TextEditingController controller;
  final String hintText;
  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final int? matchCount;
  final String? matchCountLabel;

  @override
  State<LiveSearchBar> createState() => _LiveSearchBarState();
}

class _LiveSearchBarState extends State<LiveSearchBar> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (mounted && _focusNode.hasFocus != _focused) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduced = MotionPreferences.reduceMotion(context);
    final duration =
        reduced ? Duration.zero : const Duration(milliseconds: 220);

    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: _focused
            ? [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ]
            : const [],
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        onChanged: widget.onChanged,
        decoration: InputDecoration(
          hintText: widget.hintText,
          prefixIcon: AnimatedScale(
            scale: _focused ? 1.08 : 1.0,
            duration: duration,
            child: Icon(
              Icons.search,
              color: _focused ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.query.isNotEmpty && widget.matchCountLabel != null)
                AnimatedSwitcher(
                  duration: duration,
                  child: Container(
                    key: ValueKey(widget.matchCount),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      widget.matchCountLabel!,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ),
              if (widget.query.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: widget.onClear,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
