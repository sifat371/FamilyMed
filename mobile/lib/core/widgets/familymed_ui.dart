import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

class FamilyMedPill extends StatelessWidget {
  const FamilyMedPill({
    super.key,
    required this.label,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String label;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor ?? FamilyMedColors.primarySoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: foregroundColor ?? FamilyMedColors.primary,
          ),
        ),
      ),
    );
  }
}

class FamilyMedSoftCard extends StatelessWidget {
  const FamilyMedSoftCard({
    super.key,
    required this.child,
    this.color = FamilyMedColors.primarySoft,
    this.padding = const EdgeInsets.all(17),
    this.borderColor,
  });

  final Widget child;
  final Color color;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor ?? FamilyMedColors.border),
      ),
      child: child,
    );
  }
}

class FamilyMedSectionLabel extends StatelessWidget {
  const FamilyMedSectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(
        context,
      ).textTheme.labelLarge?.copyWith(color: FamilyMedColors.textSecondary),
    );
  }
}

/// A person's first letter on a colour that stays theirs on every screen.
class FamilyMedAvatar extends StatelessWidget {
  const FamilyMedAvatar({
    super.key,
    required this.name,
    this.size = 44,
    this.onSoftCard = false,
  });

  final String name;
  final double size;

  /// White, as in the design, where the card behind is already coloured.
  final bool onSoftCard;

  static const _tints = [
    (Color(0xFFDDEFEA), FamilyMedColors.primary),
    (Color(0xFFFCE9E2), FamilyMedColors.warning),
    (Color(0xFFF5EACF), Color(0xFF755312)),
    (Color(0xFFE1EAF4), Color(0xFF2F557C)),
  ];

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final seed = trimmed.codeUnits.fold(
      7,
      (hash, unit) => (hash * 31 + unit) & 0xffffff,
    );
    final (background, foreground) = _tints[(seed >> 4) % _tints.length];
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: onSoftCard ? FamilyMedColors.surface : background,
          shape: BoxShape.circle,
        ),
        child: trimmed.isEmpty
            ? Icon(Icons.person_outline, color: foreground, size: size * .5)
            : Text(
                trimmed.characters.first.toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: size * .42,
                  height: 1.2,
                  color: onSoftCard ? FamilyMedColors.primary : foreground,
                ),
              ),
      ),
    );
  }
}

/// What to show when something could not be loaded.
class FamilyMedLoadError extends StatelessWidget {
  const FamilyMedLoadError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_outlined,
              size: 40,
              color: FamilyMedColors.textSecondary,
            ),
            const SizedBox(height: 12),
            Text(
              l10n.networkError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }
}

/// The icon and colours of a dose status, the same on every screen.
({IconData icon, Color color, Color soft}) doseStatusLook(String status) =>
    switch (status) {
      'taken' => (
        icon: Icons.check_rounded,
        color: FamilyMedColors.success,
        soft: FamilyMedColors.successSoft,
      ),
      'skipped' => (
        icon: Icons.remove_rounded,
        color: FamilyMedColors.warning,
        soft: FamilyMedColors.warningSoft,
      ),
      'missed' => (
        icon: Icons.priority_high_rounded,
        color: FamilyMedColors.warning,
        soft: FamilyMedColors.warningSoft,
      ),
      _ => (
        icon: Icons.schedule_rounded,
        color: FamilyMedColors.primary,
        soft: FamilyMedColors.primarySoft,
      ),
    };

class DoseStatusIcon extends StatelessWidget {
  const DoseStatusIcon(this.status, {super.key, this.size = 36});

  final String status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final look = doseStatusLook(status);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: look.soft, shape: BoxShape.circle),
      child: Icon(look.icon, color: look.color, size: size * .56),
    );
  }
}
