import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/widgets/pick_chip.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/data/sharing_repository.dart';
import 'package:familymed/features/family/domain/family_circle.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String waitLabel(AppLocalizations l10n, int minutes) => minutes % 60 == 0
    ? l10n.waitHours(minutes ~/ 60)
    : l10n.waitMinutes(minutes);

/// Who hears it when a medicine is not marked, and after how long.
Future<void> showAlertSheet(
  BuildContext context, {
  required FamilyCircle circle,
  required FamilyMember member,
}) => showFamilyMedSheet<void>(
  context,
  builder: (_) => _AlertSheet(circle: circle, member: member),
);

class _AlertSheet extends ConsumerStatefulWidget {
  const _AlertSheet({required this.circle, required this.member});

  final FamilyCircle circle;
  final FamilyMember member;

  @override
  ConsumerState<_AlertSheet> createState() => _AlertSheetState();
}

class _AlertSheetState extends ConsumerState<_AlertSheet> {
  static const _waits = [30, 60, 120, 180];

  /// Those who can see these records, except the person themselves.
  late final _people = widget.circle.people
      .where(
        (person) =>
            person.role != 'self' &&
            person.userId != widget.member.linkedUserId,
      )
      .toList();
  late String? _who = widget.member.alertAfterMinutes == null
      ? null
      : widget.member.alertUserId ??
            _people.where((p) => p.role == 'owner').firstOrNull?.userId;
  late int _wait = widget.member.alertAfterMinutes ?? 60;
  bool _saving = false;
  bool _failed = false;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await ref
          .read(sharingRepositoryProvider)
          .setAlert(
            widget.member.id,
            userId: _who,
            afterMinutes: _who == null ? null : _wait,
          );
      if (!mounted) return;
      ref.invalidate(familyMembersProvider);
      Navigator.of(context).pop();
    } on ApiError {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.member.name, style: text.titleLarge),
        const SizedBox(height: 14),
        Text(l10n.alertWho, style: text.titleMedium),
        const SizedBox(height: 8),
        PickChips(
          children: [
            for (final person in _people)
              PickChip(
                key: Key('tell-${person.userId}'),
                label: person.name,
                selected: _who == person.userId,
                onTap: () => setState(() => _who = person.userId),
              ),
            PickChip(
              key: const Key('tell-nobody'),
              label: l10n.alertNobody,
              selected: _who == null,
              onTap: () => setState(() => _who = null),
            ),
          ],
        ),
        if (_who != null) ...[
          const SizedBox(height: 18),
          Text(l10n.alertWhen, style: text.titleMedium),
          const SizedBox(height: 8),
          PickChips(
            children: [
              for (final wait in {..._waits, _wait}.toList()..sort())
                PickChip(
                  key: Key('wait-$wait'),
                  label: waitLabel(l10n, wait),
                  selected: _wait == wait,
                  onTap: () => setState(() => _wait = wait),
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        if (_failed) ...[
          Text(
            l10n.shareFailed,
            key: const Key('alertError'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: 8),
        ],
        FilledButton(
          key: const Key('saveAlert'),
          onPressed: _saving ? null : _save,
          child: Text(l10n.saveLabel),
        ),
      ],
    );
  }
}
