import 'package:flutter/material.dart';

/// Categories of commands rendered in grouped sections within the palette.
enum CommandCategory {
  contextual('Active Context & Actions', 0),
  patient('Patients & Directory', 1),
  navigation('Navigation & Workspaces', 2),
  system('System & Preferences', 3);

  final String label;
  final int order;
  const CommandCategory(this.label, this.order);
}

/// Represents an executable command or search result in the Command Palette.
class CommandItem {
  final String id;
  final String title;
  final String? subtitle;
  final IconData icon;
  final CommandCategory category;
  final List<String> keywords;
  final String? shortcut;
  final String? trailingBadge;
  final Color? badgeColor;
  final VoidCallback onExecute;

  const CommandItem({
    required this.id,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.category,
    this.keywords = const [],
    this.shortcut,
    this.trailingBadge,
    this.badgeColor,
    required this.onExecute,
  });

  /// Checks if this command matches the given search query string.
  bool matches(String query) {
    if (query.isEmpty) return true;
    final lower = query.toLowerCase();
    if (title.toLowerCase().contains(lower)) return true;
    if (subtitle != null && subtitle!.toLowerCase().contains(lower)) return true;
    if (trailingBadge != null && trailingBadge!.toLowerCase().contains(lower)) return true;
    for (final kw in keywords) {
      if (kw.toLowerCase().contains(lower)) return true;
    }
    return false;
  }
}
