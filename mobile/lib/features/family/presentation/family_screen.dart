import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/family/data/family_changes.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/data/sharing_repository.dart';
import 'package:familymed/features/family/domain/family_circle.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/family/presentation/alert_sheet.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

String roleLabel(AppLocalizations l10n, String role) => switch (role) {
  'owner' => l10n.roleOwner,
  'caregiver' => l10n.roleCaregiver,
  'self' => l10n.roleSelf,
  _ => l10n.roleViewer,
};

/// Who can see the medicines, and who hears it when one is not marked.
class FamilyScreen extends ConsumerWidget {
  const FamilyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final circles = ref.watch(circlesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.familyTab)),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(circlesProvider)
            ..invalidate(familyMembersProvider);
          try {
            await ref.read(circlesProvider.future);
          } on Object {
            // Shown on the page.
          }
        },
        child: circles.when(
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => ListView(
            children: [
              FamilyMedLoadError(
                onRetry: () => ref.invalidate(circlesProvider),
              ),
            ],
          ),
          data: (all) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              if (all.isEmpty)
                Text(l10n.circleNeedsPerson, key: const Key('noFamily')),
              for (final circle in _shown(ref, all))
                _Circle(circle, named: _shown(ref, all).length > 1),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('haveCode'),
                onPressed: () => context.push('/join'),
                child: Text(l10n.haveCode, textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Everyone starts with a family of their own. For somebody who joined another
/// one and keeps nobody in their own, that empty one would only confuse.
List<FamilyCircle> _shown(WidgetRef ref, List<FamilyCircle> all) {
  if (all.length < 2) return all;
  final members = ref.watch(familyMembersProvider).valueOrNull;
  if (members == null) return all;
  final shown = [
    for (final circle in all)
      if (circle.isShared ||
          circle.invitations.isNotEmpty ||
          members.any((member) => member.familyId == circle.id))
        circle,
  ];
  return shown.isEmpty ? all : shown;
}

class _Circle extends ConsumerWidget {
  const _Circle(this.circle, {required this.named});

  final FamilyCircle circle;

  /// With more than one family on the page, each says whose it is.
  final bool named;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final myId = ref.watch(authControllerProvider.select((a) => a.user?.id));
    final members =
        (ref.watch(familyMembersProvider).valueOrNull ?? const <FamilyMember>[])
            .where((member) => member.familyId == circle.id)
            .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (named)
          Text(
            circle.people
                    .where((person) => person.role == 'owner')
                    .firstOrNull
                    ?.name ??
                circle.name,
            style: text.titleLarge,
          ),
        Text(
          circle.isShared || !circle.isMine
              ? l10n.circleIntro
              : l10n.circleAlone,
          style: text.bodyMedium,
        ),
        const SizedBox(height: 8),
        for (final person in circle.people) ...[
          _PersonLine(
            person,
            name: person.userId == myId
                ? l10n.youLabel(person.name)
                : person.name,
            onTap: circle.isMine && person.userId != myId
                ? () => _change(context, ref, person)
                : null,
          ),
          const Divider(height: 1),
        ],
        for (final invitation in circle.invitations)
          _OpenInvitation(circle: circle, invitation: invitation),
        if (circle.isMine) ...[
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('invite'),
            onPressed: () => context.push('/families/${circle.id}/invite'),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: Text(l10n.inviteTitle),
          ),
        ],
        // One phone alone has nobody else to tell.
        if (circle.isShared && members.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(l10n.alertTitle, style: text.titleMedium),
          Text(l10n.alertOnce, style: text.bodySmall),
          for (final member in members)
            _AlertLine(circle: circle, member: member),
        ],
        if (!circle.isMine) ...[
          const SizedBox(height: 16),
          TextButton(
            key: const Key('leaveFamily'),
            style: TextButton.styleFrom(
              foregroundColor: FamilyMedColors.warning,
            ),
            onPressed: () => _confirm(
              context,
              ref,
              title: l10n.leaveFamily,
              body: l10n.leaveBody,
              change: (sharing) => sharing.removePerson(circle.id, myId!),
            ),
            child: Text(l10n.leaveFamily, textAlign: TextAlign.center),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  Future<void> _change(
    BuildContext context,
    WidgetRef ref,
    CirclePerson person,
  ) async {
    final l10n = AppLocalizations.of(context);
    final choice = await showFamilyMedSheet<String>(
      context,
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text(person.name, style: Theme.of(sheet).textTheme.titleLarge),
          Text(roleLabel(l10n, person.role)),
          // A person who sees only their own records cannot run the family.
          if (person.role != 'self')
            OutlinedButton(
              key: const Key('makeOwner'),
              onPressed: () => Navigator.of(sheet).pop('owner'),
              child: Text(
                l10n.makeOwner(person.name),
                textAlign: TextAlign.center,
              ),
            ),
          FilledButton(
            key: const Key('removePerson'),
            style: FilledButton.styleFrom(
              backgroundColor: FamilyMedColors.warningSoft,
              foregroundColor: FamilyMedColors.warning,
            ),
            onPressed: () => Navigator.of(sheet).pop('remove'),
            child: Text(
              l10n.removePerson(person.name),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    final owner = choice == 'owner';
    await _confirm(
      context,
      ref,
      title: owner
          ? l10n.makeOwner(person.name)
          : l10n.removePerson(person.name),
      body: owner
          ? l10n.makeOwnerBody(person.name)
          : l10n.removeBody(person.name),
      change: (sharing) => owner
          ? sharing.handOver(circle.id, person.userId)
          : sharing.removePerson(circle.id, person.userId),
    );
  }
}

/// Asks once more, makes the change, and reads everything again.
Future<void> _confirm(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required String body,
  required Future<void> Function(SharingRepository sharing) change,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final sharing = ref.read(sharingRepositoryProvider);
  final reminders = ref.read(reminderCoordinatorProvider);
  final sure = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('confirmFamilyChange'),
          style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(l10n.continueLabel),
        ),
      ],
    ),
  );
  if (sure != true) return;
  try {
    await change(sharing);
  } on ApiError {
    messenger.showSnackBar(SnackBar(content: Text(l10n.shareFailed)));
    return;
  }
  if (!context.mounted) return;
  reloadFamily(ref);
  try {
    // This phone may have to ring for somebody else now, or no longer.
    await reminders.refresh();
  } on Object {
    // Set again the next time the app opens.
  }
}

class _PersonLine extends StatelessWidget {
  const _PersonLine(this.person, {required this.name, this.onTap});

  final CirclePerson person;
  final String name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: InkWell(
        key: Key('account-${person.userId}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              FamilyMedAvatar(name: person.name, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: text.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      roleLabel(AppLocalizations.of(context), person.role),
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: FamilyMedColors.textSecondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OpenInvitation extends ConsumerWidget {
  const _OpenInvitation({required this.circle, required this.invitation});

  final FamilyCircle circle;
  final Invitation invitation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(l10n.codeWaiting),
          TextButton(
            key: Key('cancel-${invitation.id}'),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                await ref
                    .read(sharingRepositoryProvider)
                    .cancelInvitation(circle.id, invitation.id);
                if (context.mounted) ref.invalidate(circlesProvider);
              } on ApiError {
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.shareFailed)),
                );
              }
            },
            child: Text(l10n.cancelCode),
          ),
        ],
      ),
    );
  }
}

class _AlertLine extends StatelessWidget {
  const _AlertLine({required this.circle, required this.member});

  final FamilyCircle circle;
  final FamilyMember member;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final minutes = member.alertAfterMinutes;
    // Without a chosen person the one who runs the family hears it.
    final person =
        circle.people
            .where((item) => item.userId == member.alertUserId)
            .firstOrNull ??
        circle.people.where((item) => item.role == 'owner').firstOrNull;
    return InkWell(
      key: Key('alert-${member.id}'),
      onTap: circle.canChange
          ? () => showAlertSheet(context, circle: circle, member: member)
          : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            Expanded(
              child: Text(
                minutes == null || person == null
                    ? l10n.alertOff(member.name)
                    : l10n.alertOn(
                        member.name,
                        person.name,
                        waitLabel(l10n, minutes),
                      ),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
            if (circle.canChange)
              const Icon(
                Icons.chevron_right_rounded,
                color: FamilyMedColors.textSecondary,
              ),
          ],
        ),
      ),
    );
  }
}
