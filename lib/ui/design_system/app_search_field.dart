import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// A search box: the search icon (16), a hint, and a clear button once
/// something is typed. Dense, filled, in the theme's field shape.
///
/// It has no fixed height - the 42px boxes the portals put around their
/// search fields clipped the text at large sizes. Give it a width if the
/// layout needs one; its height follows the text.
class AppSearchField extends StatefulWidget {
  final TextEditingController? controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final FocusNode? focusNode;

  const AppSearchField({
    super.key,
    this.controller,
    this.hintText = 'Search',
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.focusNode,
  });

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  late final TextEditingController _controller =
      widget.controller ?? TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onText);
  }

  void _onText() => setState(() {});

  @override
  void dispose() {
    _controller.removeListener(_onText);
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return TextField(
      controller: _controller,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      textInputAction: TextInputAction.search,
      style: AppTypography.body.copyWith(color: colors.textPrimary),
      decoration: InputDecoration(
        hintText: widget.hintText,
        isDense: true,
        contentPadding: AppInsets.field,
        prefixIcon: Icon(
          Icons.search,
          size: AppDimensions.iconSm,
          color: colors.textMuted,
        ),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: Icon(
                  Icons.close,
                  size: AppDimensions.iconSm,
                  color: colors.textMuted,
                ),
                onPressed: () {
                  _controller.clear();
                  widget.onChanged?.call('');
                },
              ),
      ),
    );
  }
}
