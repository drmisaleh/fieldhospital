import 'package:get/get.dart';

/// Central configuration and feature toggle for the Command Palette (⌘K / Ctrl+K).
/// Allows enabling/disabling the feature dynamically with zero runtime overhead when disabled.
class CommandPaletteConfig {
  /// Master toggle to enable or disable the entire Command Palette feature.
  /// When `false`, shortcuts are ignored, trigger buttons are hidden,
  /// and no search services or controllers are instantiated.
  static final RxBool isEnabled = true.obs;

  /// Whether to show the top search trigger button in the dashboard/portal headers.
  static final RxBool showHeaderButton = true.obs;

  /// Maximum number of patient results to display in search dropdown.
  static const int maxPatientSearchResults = 8;

  /// Maximum number of recent commands to keep in quick memory.
  static const int maxRecentCommands = 5;

  /// Programmatic helper to toggle or set the state.
  static void setEnabled(bool enabled) {
    isEnabled.value = enabled;
  }

  static void setShowHeaderButton(bool show) {
    showHeaderButton.value = show;
  }
}
