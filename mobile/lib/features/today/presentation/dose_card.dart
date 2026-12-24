import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

String doseMedicineName(DoseProjection dose) =>
    dose.strength == null || dose.strength!.isEmpty
    ? dose.medicationName
    : '${dose.medicationName} ${dose.strength}';

/// "1 tablet • After food". A meal rule nobody gave is left out.
String doseInstruction(BuildContext context, DoseProjection dose) {
  final l10n = AppLocalizations.of(context);
  final meal = switch (dose.mealRelation) {
    'after_food' => l10n.afterFood,
    'before_food' => l10n.beforeFood,
    'with_food' => l10n.withFood,
    _ => null,
  };
  return [
    doseAmount(
      dose.quantityText,
      dose.unit,
      Localizations.localeOf(context).languageCode,
    ),
    ?meal,
  ].join(' • ');
}

String doseStatusLabel(AppLocalizations l10n, String status) =>
    switch (status) {
      'taken' => l10n.takenStatus,
      'skipped' => l10n.skippedStatus,
      'missed' => l10n.missedStatus,
      'pending' => l10n.pendingStatus,
      _ => l10n.upcomingStatus,
    };

/// One dose of the day. Tapping it opens every choice for that dose.
class DoseCard extends StatelessWidget {
  const DoseCard({super.key, required this.dose, this.onTaken});

  final DoseProjection dose;

  /// Shows a check button that answers this dose without leaving the screen.
  final VoidCallback? onTaken;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final status = dose.statusAt(now);
    final look = doseStatusLook(status);
    final snoozed =
        status == 'pending' && (dose.snoozedUntil?.isAfter(now) ?? false);
    final note = snoozed
        ? l10n.snoozedUntil(
            formatInstantInTimezone12h(
              context,
              dose.snoozedUntil!,
              dose.timezone,
            ),
          )
        // Being open is said by where the card stands.
        : status == 'upcoming' || status == 'pending'
        ? null
        : doseStatusLabel(l10n, status);

    return Material(
      key: Key('doseCard-${dose.id}'),
      color: look.soft,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => context.push('/doses/${dose.id}'),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, onTaken == null ? 10 : 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${formatLocalTime12h(context, dose.scheduledLocalTime)}'
                      ' • ${doseMedicineName(dose)}',
                      style: text.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(doseInstruction(context, dose), style: text.bodySmall),
                    if (note != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        note,
                        style: text.bodySmall?.copyWith(
                          color: look.color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (onTaken == null)
                Icon(Icons.chevron_right, size: 22, color: look.color)
              else
                IconButton.outlined(
                  key: Key('takeDose-${dose.id}'),
                  tooltip: '${l10n.markAsTaken}: ${doseMedicineName(dose)}',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: FamilyMedColors.surface,
                    foregroundColor: FamilyMedColors.primary,
                    side: const BorderSide(
                      color: FamilyMedColors.primary,
                      width: 1.5,
                    ),
                  ),
                  onPressed: onTaken,
                  icon: const Icon(Icons.check_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Doses already taken, in one quiet block, so they never push down what is
/// still to do.
class TakenDoses extends StatefulWidget {
  const TakenDoses({super.key, required this.doses});

  final List<DoseProjection> doses;

  @override
  State<TakenDoses> createState() => _TakenDosesState();
}

class _TakenDosesState extends State<TakenDoses> {
  static const _shownWhenFolded = 2;
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: FamilyMedColors.success,
      fontWeight: FontWeight.w600,
    );
    final folds = widget.doses.length > _shownWhenFolded + 1;
    final shown = folds && !_open
        ? widget.doses.sublist(widget.doses.length - _shownWhenFolded)
        : widget.doses;
    return Material(
      color: FamilyMedColors.successSoft,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (folds)
            _line(
              key: const Key('showAllTaken'),
              icon: _open ? Icons.expand_less : Icons.expand_more,
              label: _open
                  ? l10n.showLess
                  : l10n.showEarlierTaken(widget.doses.length - shown.length),
              style: style,
              onTap: () => setState(() => _open = !_open),
            ),
          for (final dose in shown)
            _line(
              key: Key('doseCard-${dose.id}'),
              icon: Icons.check_rounded,
              label:
                  '${formatLocalTime12h(context, dose.scheduledLocalTime)}'
                  ' • ${doseMedicineName(dose)}',
              semantics: l10n.takenStatus,
              style: style,
              onTap: () => context.push('/doses/${dose.id}'),
            ),
        ],
      ),
    );
  }

  Widget _line({
    required Key key,
    required IconData icon,
    required String label,
    required TextStyle? style,
    required VoidCallback onTap,
    String? semantics,
  }) => InkWell(
    key: key,
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: FamilyMedColors.success,
              semanticLabel: semantics,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: style)),
          ],
        ),
      ),
    ),
  );
}
