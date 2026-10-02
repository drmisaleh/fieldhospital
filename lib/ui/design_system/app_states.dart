import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import 'app_card.dart';

/// Nothing to show: a faint icon, a bold line saying what is missing, and
/// optionally why or what to do. Centred, wrapping.
///
/// [AppEmptyState.card] puts it in a card, as the portals' lists do when
/// they come back empty.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;

  /// A way out: "Clear filters", "Add the first one".
  final Widget? action;
  final bool _inCard;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  }) : _inCard = false;

  const AppEmptyState.card({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  }) : _inCard = true;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final body = Padding(
      padding: EdgeInsets.all(_inCard ? AppSpacing.xxl : AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppDimensions.iconHero, color: colors.iconFaint),
          const SizedBox(height: AppSpacing.lg),
          Text(
            title,
            textAlign: TextAlign.center,
            style: context.text.sectionTitle.copyWith(
              color: colors.textSecondary,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: context.text.pageSubtitle,
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: AppSpacing.lg),
            action!,
          ],
        ],
      ),
    );
    final centred = Center(child: body);
    return _inCard
        ? AppCard(padding: EdgeInsets.zero, child: centred)
        : centred;
  }
}

/// Waiting for data: a spinner in the accent, with an optional line saying
/// what is loading.
class AppLoadingState extends StatelessWidget {
  final String? message;
  const AppLoadingState({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            if (message != null) ...[
              const SizedBox(height: AppSpacing.lg),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: context.text.pageSubtitle,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Something could not be loaded: what failed, in the danger hue, and a way
/// to try again. For a failed action (a save), use `AppToast.error`.
class AppErrorState extends StatelessWidget {
  final String title;
  final String? message;
  final VoidCallback? onRetry;

  const AppErrorState({
    super.key,
    this.title = 'Could not load this',
    this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 40, color: colors.danger),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: context.text.sectionTitle,
            ),
            if (message != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: context.text.bodySmall,
              ),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: AppDimensions.iconSm),
                label: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
