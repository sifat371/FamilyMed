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

/// The first letters of a name on a colour that stays theirs on every screen.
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
    (Color(0xFFFFD9CC), Color(0xFF6D2813)),
    (Color(0xFFCFE8E0), Color(0xFF0B4D45)),
    (Color(0xFFFFE5AB), Color(0xFF5B3F00)),
    (Color(0xFFDBE4F7), Color(0xFF26406F)),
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
                initials(trimmed),
                textScaler: TextScaler.noScaling,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: size * .4,
                  height: 1.2,
                  color: onSoftCard ? FamilyMedColors.primary : foreground,
                ),
              ),
      ),
    );
  }
}

/// Two letters, so that Amma and Abba do not look the same: "Am" and "Ab",
/// "আম" and "আব". A Bangla vowel sign stays with its letter, and a joined
/// letter is never cut in half.
String initials(String name) {
  const hasanta = 0x09CD;
  final runes = name.trim().runes.take(3).toList();
  if (runes.isEmpty) return '';
  final second = runes.length > 1 ? runes[1] : null;
  final single =
      second == null || second == hasanta || String.fromCharCode(second).trim().isEmpty;
  final text = String.fromCharCodes(single ? runes.take(1) : runes.take(2));
  return text[0].toUpperCase() + text.substring(1);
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

/// A section title with the one thing you can add to it.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.action,
    this.actionKey,
    this.onAction,
  });

  final String title;
  final String? action;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      if (action != null)
        TextButton.icon(
          key: actionKey,
          onPressed: onAction,
          icon: const Icon(Icons.add_rounded, size: 20),
          label: Text(action!),
        ),
    ],
  );
}
