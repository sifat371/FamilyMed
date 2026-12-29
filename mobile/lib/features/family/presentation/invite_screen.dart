import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/formatters/bangla_grammar.dart';
import 'package:familymed/core/phone/phone_actions.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/data/sharing_repository.dart';
import 'package:familymed/features/family/domain/family_circle.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef _Choice = ({String role, String? memberId, String title, String hint});

/// Choose what the other person may do, then hand them a code.
class InviteScreen extends ConsumerStatefulWidget {
  const InviteScreen({super.key, required this.familyId});

  final String familyId;

  @override
  ConsumerState<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends ConsumerState<InviteScreen> {
  _Choice? _chosen;
  Invitation? _made;
  bool _working = false;
  String? _error;

  Future<void> _make() async {
    final l10n = AppLocalizations.of(context);
    final chosen = _chosen!;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final made = await ref
          .read(sharingRepositoryProvider)
          .invite(
            widget.familyId,
            role: chosen.role,
            memberId: chosen.memberId,
          );
      if (!mounted) return;
      ref.invalidate(circlesProvider);
      setState(() => _made = made);
    } on ApiError {
      if (mounted) setState(() => _error = l10n.shareFailed);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _send(String code) async {
    final l10n = AppLocalizations.of(context);
    try {
      await ref.read(phoneActionsProvider).sendText(l10n.codeMessage(code));
    } on Object {
      // The code is on the screen, large enough to read out.
      if (mounted) setState(() => _error = l10n.shareFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final members = ref.watch(familyMembersProvider).valueOrNull ?? const [];
    final choices = <_Choice>[
      for (final member in members)
        if (member.familyId == widget.familyId &&
            member.linkedUserId == null &&
            // The one who set this up already has it on this phone.
            !isSelfRelationship(member.relationship))
          (
            role: 'self',
            memberId: member.id,
            title: l10n.inviteOwn(member.name, banglaPossessive(member.name)),
            hint: l10n.inviteOwnHint,
          ),
      (
        role: 'caregiver',
        memberId: null,
        title: l10n.inviteCaregiver,
        hint: l10n.inviteCaregiverHint,
      ),
      (
        role: 'viewer',
        memberId: null,
        title: l10n.inviteViewer,
        hint: l10n.inviteViewerHint,
      ),
    ];
    final code = _made?.code;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.inviteTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (code == null)
              for (final choice in choices)
                _ChoiceCard(
                  key: Key('invite-${choice.memberId ?? choice.role}'),
                  choice: choice,
                  selected:
                      _chosen?.role == choice.role &&
                      _chosen?.memberId == choice.memberId,
                  onTap: () => setState(() => _chosen = choice),
                )
            else ...[
              Text(
                _chosen!.title,
                textAlign: TextAlign.center,
                style: text.titleLarge,
              ),
              const SizedBox(height: 18),
              Semantics(
                // Letter by letter, not as a word.
                label: code.split('').join(' '),
                excludeSemantics: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    code,
                    key: const Key('inviteCode'),
                    style: text.headlineLarge?.copyWith(
                      fontSize: 44,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(l10n.codeHint, textAlign: TextAlign.center),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
      // Always in reach, however long the choices are.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),
              if (_error != null) ...[
                Text(
                  _error!,
                  key: const Key('inviteError'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 10),
              ],
              if (code == null)
                FilledButton(
                  key: const Key('makeCode'),
                  onPressed: _chosen == null || _working ? null : _make,
                  child: Text(l10n.makeCode),
                )
              else
                FilledButton.icon(
                  key: const Key('sendCode'),
                  onPressed: () => _send(code),
                  icon: const Icon(Icons.send_rounded),
                  label: Text(l10n.sendCode),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    super.key,
    required this.choice,
    required this.selected,
    required this.onTap,
  });

  final _Choice choice;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: selected ? FamilyMedColors.primarySoft : null,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                width: 2,
                color: selected
                    ? FamilyMedColors.primary
                    : FamilyMedColors.border,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(choice.title, style: text.titleMedium),
                      const SizedBox(height: 2),
                      Text(choice.hint, style: text.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  color: selected
                      ? FamilyMedColors.primary
                      : FamilyMedColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
