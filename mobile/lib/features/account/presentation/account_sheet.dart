import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/account/data/account_repository.dart';
import 'package:familymed/features/auth/data/google_identity_service.dart';
import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

final _takesMedicineProvider = Provider<bool>(
  (ref) =>
      ref
          .watch(todayProvider)
          .valueOrNull
          ?.groups
          .any(
            (group) =>
                group.myRole == 'self' ||
                isSelfRelationship(group.relationship),
          ) ??
      false,
);

/// The few things about the account anyone ever needs.
Future<void> showAccountSheet(BuildContext context) =>
    showFamilyMedSheet<void>(context, builder: (_) => const _AccountSheet());

class _AccountSheet extends ConsumerStatefulWidget {
  const _AccountSheet();

  @override
  ConsumerState<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends ConsumerState<_AccountSheet> {
  bool _working = false;
  bool _failed = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_working) return;
    setState(() {
      _working = true;
      _failed = false;
    });
    try {
      await action();
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _switchLanguage() => _run(() async {
    final auth = ref.read(authControllerProvider.notifier);
    final user = ref.read(authControllerProvider).user!;
    final updated = await ref
        .read(accountRepositoryProvider)
        .update(
          name: user.name,
          language: user.preferredLanguage == 'bn' ? 'en' : 'bn',
        );
    auth.updateCurrentUser(updated);
  });

  Future<void> _signOut() => _run(() async {
    final google = ref.read(googleIdentityServiceProvider);
    final navigator = Navigator.of(context);
    await ref.read(authControllerProvider.notifier).logout();
    if (mounted) navigator.pop();
    try {
      await google.signOut();
    } on Object {
      // FamilyMed's own session has already been cleared.
    }
  });

  void _go(String location) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push(location);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final user = ref.watch(authControllerProvider).user;
    final simple = ref.watch(simpleScreenProvider);
    final soft = FilledButton.styleFrom(
      backgroundColor: FamilyMedColors.primarySoft,
      foregroundColor: FamilyMedColors.textPrimary,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          children: [
            FamilyMedAvatar(name: user?.name ?? ''),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(user?.name ?? '', style: text.titleLarge),
                  Text(user?.email ?? '', style: text.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        FilledButton(
          key: const Key('switchLanguage'),
          style: soft,
          onPressed: _working ? null : _switchLanguage,
          child: Text(l10n.languageSwitch),
        ),
        // Offered to those who take medicine themselves on this phone.
        if (simple || ref.watch(_takesMedicineProvider))
          FilledButton(
            key: const Key('switchScreen'),
            style: soft,
            onPressed: _working
                ? null
                : () => _run(() async {
                    final navigator = Navigator.of(context);
                    await chooseScreen(ref, simple: !simple);
                    navigator.pop();
                  }),
            child: Text(
              simple ? l10n.simpleOff : l10n.simpleOn,
              textAlign: TextAlign.center,
            ),
          ),
        FilledButton(
          key: const Key('reminderHelp'),
          style: soft,
          onPressed: _working ? null : () => _go('/reminder-help'),
          child: Text(l10n.remindersNotRinging, textAlign: TextAlign.center),
        ),
        FilledButton(
          key: const Key('openAccountPage'),
          style: soft,
          onPressed: _working ? null : () => _go('/account'),
          child: Text(l10n.aboutPrivacy, textAlign: TextAlign.center),
        ),
        if (_failed)
          Text(
            l10n.networkError,
            key: const Key('accountSheetError'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        TextButton(
          key: const Key('accountSignOut'),
          onPressed: _working ? null : _signOut,
          child: Text(l10n.signOut),
        ),
      ],
    );
  }
}
