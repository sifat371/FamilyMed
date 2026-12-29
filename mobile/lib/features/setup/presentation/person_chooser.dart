import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/widgets/pick_chip.dart';
import 'package:familymed/core/widgets/timezone_field.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/setup/data/setup_controller.dart';
import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// "Who is it for?" One tap for most families. A person is created only when
/// their first medicine arrives, so a wrong tap leaves nothing behind.
class PersonChooser extends ConsumerWidget {
  const PersonChooser({super.key, this.missing = false});

  /// The user went on without choosing.
  final bool missing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final person = ref.watch(setupProvider.select((state) => state.person));
    final members = [
      for (final member
          in ref.watch(familyMembersProvider).valueOrNull ??
              const <FamilyMember>[])
        if (ref.watch(canChangeProvider(member.id))) member,
    ];
    final controller = ref.read(setupProvider.notifier);
    final accountName =
        ref.watch(authControllerProvider).user?.name.trim() ?? '';
    final userName = accountName.isEmpty ? l10n.relMe : accountName;
    bool has(String relationship) => members.any(
      (member) => relationship == 'myself'
          ? isSelfRelationship(member.relationship)
          : member.relationship == relationship,
    );
    final fresh = person?.member == null ? person : null;
    // Most families here share one clock. Ask only when this phone is on
    // another one: the reminders must follow the person, not the phone.
    final asksClock = fresh != null && asksForClock(fresh.timezone);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.whoIsItFor,
          key: const Key('whoIsItFor'),
          style: missing
              ? text.titleMedium?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                )
              : text.titleMedium,
        ),
        const SizedBox(height: 8),
        PickChips(
          children: [
            for (final member in members)
              PickChip(
                key: Key('for-${member.id}'),
                label: member.name,
                selected: person?.member?.id == member.id,
                onTap: () => controller.choosePerson(SetupPerson.known(member)),
              ),
            for (final (relationship, label, name) in [
              ('mother', l10n.relMother, l10n.nameMother),
              ('father', l10n.relFather, l10n.nameFather),
              ('myself', l10n.relMe, userName),
              ('other', l10n.relOther, ''),
            ])
              if (relationship == 'other' || !has(relationship))
                PickChip(
                  key: Key('for-$relationship'),
                  label: label,
                  selected: fresh?.relationship == relationship,
                  onTap: () => controller.choosePerson(
                    SetupPerson.newOne(relationship: relationship, name: name),
                  ),
                ),
          ],
        ),
        if (fresh != null && fresh.relationship == 'other') ...[
          const SizedBox(height: 14),
          TextFormField(
            key: const Key('newPersonName'),
            initialValue: fresh.name,
            maxLength: 120,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: l10n.theirName,
              hintText: l10n.theirNameHint,
              counterText: '',
            ),
            onChanged: (value) => controller.choosePerson(
              SetupPerson.newOne(
                relationship: fresh.relationship,
                name: value,
                timezone: fresh.timezone,
              ),
            ),
          ),
        ],
        if (asksClock) ...[
          const SizedBox(height: 14),
          TimezoneField(
            value: fresh.timezone,
            onChanged: (zone) => controller.choosePerson(
              SetupPerson.newOne(
                relationship: fresh.relationship,
                name: fresh.name,
                timezone: zone,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(l10n.whereTheyLive, style: text.bodySmall),
        ],
      ],
    );
  }
}
