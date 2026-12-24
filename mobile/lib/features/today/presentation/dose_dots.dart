import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// One small capsule per dose of the day, in time order.
class DoseDots extends StatelessWidget {
  const DoseDots(this.person, {super.key});

  final PersonDay person;

  /// More would push the name off the row.
  static const _most = 7;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final doses = person.doses;
    if (doses.isEmpty) return const SizedBox.shrink();
    final taken = person.taken.length;
    return Semantics(
      label: l10n.dosesTakenToday('$taken', '${doses.length}'),
      child: ExcludeSemantics(
        child: doses.length > _most
            ? Text(
                Localizations.localeOf(context).languageCode == 'bn'
                    ? banglaDigits('$taken/${doses.length}')
                    : '$taken/${doses.length}',
                style: Theme.of(context).textTheme.bodySmall,
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  for (final dose in doses) _Dot(person.momentOf(dose)),
                ],
              ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.moment);

  final DoseMoment moment;

  @override
  Widget build(BuildContext context) {
    final (color, border) = switch (moment) {
      DoseMoment.taken => (FamilyMedColors.primary, null),
      DoseMoment.due || DoseMoment.late => (FamilyMedColors.coral, null),
      DoseMoment.missed => (null, const Color(0xFF9B5A45)),
      DoseMoment.later => (const Color(0xFFD3DEDB), null),
    };
    return Container(
      width: 10,
      height: 18,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(5),
        border: border == null ? null : Border.all(color: border, width: 1.5),
      ),
    );
  }
}
