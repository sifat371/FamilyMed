import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/features/family/data/family_changes.dart';
import 'package:familymed/features/family/data/sharing_repository.dart';
import 'package:familymed/features/family/domain/family_circle.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Type a code, read exactly what it means, then agree or not.
class JoinFamilyScreen extends ConsumerStatefulWidget {
  const JoinFamilyScreen({super.key});

  @override
  ConsumerState<JoinFamilyScreen> createState() => _JoinFamilyScreenState();
}

class _JoinFamilyScreenState extends ConsumerState<JoinFamilyScreen> {
  final _code = TextEditingController();
  InvitationPreview? _preview;
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(SharingRepository) action) async {
    if (_working) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await action(ref.read(sharingRepositoryProvider));
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(
        () => _error = switch (error.code) {
          'NETWORK_ERROR' => l10n.networkError,
          'ALREADY_IN_FAMILY' => l10n.alreadyInFamily,
          'TOO_MANY_ATTEMPTS' => l10n.tooManyAttempts,
          _ => l10n.codeWrong,
        },
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _look() => _run((sharing) async {
    final preview = await sharing.preview(_code.text);
    if (mounted) {
      FocusScope.of(context).unfocus();
      setState(() => _preview = preview);
    }
  });

  Future<void> _agree() => _run((sharing) async {
    final ownPhone = _preview!.isOwnPhone;
    await sharing.accept(_code.text);
    if (!mounted) return;
    reloadFamily(ref);
    if (ownPhone) {
      try {
        // This is the phone that must ring from now on.
        await turnOnReminders(ref);
        await ref.read(reminderCoordinatorProvider).refresh();
      } on Object {
        // Home says it when the phone keeps reminders quiet.
      }
    }
    if (mounted) context.go('/today');
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final preview = _preview;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          preview == null
              ? l10n.joinTitle
              : l10n.joinInvites(preview.invitedBy),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (preview == null) ...[
              Text(l10n.joinHint, style: text.bodyLarge),
              const SizedBox(height: 12),
              TextField(
                key: const Key('joinCode'),
                controller: _code,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                textAlign: TextAlign.center,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9 -]')),
                  LengthLimitingTextInputFormatter(16),
                ],
                style: text.headlineMedium?.copyWith(letterSpacing: 3),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _look(),
              ),
            ] else ...[
              Text(l10n.ifYouAgree, style: text.titleMedium),
              const SizedBox(height: 8),
              for (final line in _terms(l10n, preview))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.arrow_right_rounded,
                        color: FamilyMedColors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(line, style: text.bodyLarge)),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text(l10n.agreeStop, style: text.bodyMedium),
            ],
            const SizedBox(height: 18),
            if (_error != null) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: const Key('joinError'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (preview == null)
              FilledButton(
                key: const Key('lookAtInvitation'),
                onPressed: _working || _code.text.trim().isEmpty ? null : _look,
                child: Text(l10n.continueLabel),
              )
            else ...[
              FilledButton(
                key: const Key('agreeToJoin'),
                onPressed: _working ? null : _agree,
                child: Text(l10n.iAgree),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('refuseToJoin'),
                onPressed: _working
                    ? null
                    : () => context.canPop()
                          ? context.pop()
                          : context.go('/today'),
                child: Text(l10n.noThanks),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Everything that changes with a yes, in the order that matters to them.
  List<String> _terms(AppLocalizations l10n, InvitationPreview preview) =>
      preview.isOwnPhone
      ? [
          l10n.agreeRing,
          l10n.agreeSeenBy(preview.seenBy.join(', ')),
          l10n.agreeAlert(preview.invitedBy),
        ]
      : [
          l10n.agreeSee(preview.people.join(', ')),
          preview.role == 'caregiver' ? l10n.agreeChange : l10n.agreeLook,
        ];
}
