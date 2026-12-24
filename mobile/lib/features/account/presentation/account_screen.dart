import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/api/api_config.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/notifications/reminder_check_card.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/account/presentation/about_card.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/features/account/data/account_deletion_repository.dart';
import 'package:familymed/features/account/data/account_repository.dart';
import 'package:familymed/features/auth/data/google_identity_service.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:url_launcher/url_launcher.dart';

class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late String _language;
  bool _saving = false;
  bool _deleting = false;
  String? _error;
  // Shown beside the account buttons; the form error is far above them.
  String? _accountError;

  @override
  void initState() {
    super.initState();
    final user = ref.read(authControllerProvider).user;
    _name = TextEditingController(text: user?.name ?? '');
    _language = user?.preferredLanguage ?? 'en';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final user = await ref
          .read(accountRepositoryProvider)
          .update(name: _name.text, language: _language);
      if (!mounted) return;
      ref.read(authControllerProvider.notifier).updateCurrentUser(user);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).accountSaved)),
      );
    } on Object {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).networkError);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openLegalPage(String path) async {
    try {
      final destination = Uri.parse(
        apiBaseUrl,
      ).replace(path: path, query: null);
      if (!await launchUrl(destination, mode: LaunchMode.externalApplication)) {
        throw StateError('Could not open legal information');
      }
    } on Object {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).networkError);
      }
    }
  }

  Future<void> _linkGoogle() async {
    if (_saving || _deleting) return;
    setState(() {
      _saving = true;
      _accountError = null;
    });
    try {
      final token = await ref.read(googleIdentityServiceProvider).getIdToken();
      await ref.read(authRepositoryProvider).linkGoogle(idToken: token);
      final updated = await ref.read(authRepositoryProvider).me();
      ref.read(authControllerProvider.notifier).updateCurrentUser(updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).googleAccountLinked),
          ),
        );
      }
    } on GoogleSignInException catch (error) {
      if (mounted && error.code != GoogleSignInExceptionCode.canceled) {
        setState(
          () => _accountError = AppLocalizations.of(context).googleSignInFailed,
        );
      }
    } on Object {
      if (mounted) {
        setState(
          () => _accountError = AppLocalizations.of(context).googleSignInFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteAccount() async {
    if (_saving || _deleting) return;
    final l10n = AppLocalizations.of(context);
    final googleOnly =
        ref.read(authControllerProvider).user?.hasPassword == false;
    if (googleOnly && !ref.read(googleSignInEnabledProvider)) {
      // This build cannot obtain a Google token, so do not start a deletion
      // that is bound to fail. Point the user to the public deletion help.
      setState(() => _accountError = l10n.ctGoogleOnlyDeleteUnavailable);
      try {
        final destination = Uri.parse(
          apiBaseUrl,
        ).replace(path: '/account-deletion', query: null);
        await launchUrl(destination, mode: LaunchMode.externalApplication);
      } on Object {
        // The explanation above already tells the user what to do.
      }
      return;
    }
    String? password;
    if (googleOnly) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(l10n.deleteAccountTitle),
          content: Text(l10n.googleDeleteConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.deleteAccountConfirm),
            ),
          ],
        ),
      );
      if (!mounted || approved != true) return;
    } else {
      password = await showDialog<String>(
        context: context,
        builder: (_) => const _DeleteAccountConfirmationDialog(),
      );
      if (!mounted || password == null) return;
    }
    setState(() {
      _deleting = true;
      _accountError = null;
    });
    try {
      final googleToken = googleOnly
          ? await ref.read(googleIdentityServiceProvider).getIdToken()
          : null;
      final userId = ref.read(authControllerProvider).user?.id;
      await ref
          .read(accountDeletionRepositoryProvider)
          .deleteAccount(password: password, googleIdToken: googleToken);
      try {
        if (userId != null) {
          final db = ref.read(appDatabaseProvider);
          await db.transaction(() async {
            await db.customStatement(
              'DELETE FROM sync_operations WHERE user_id = ?',
              [userId],
            );
            await db.customStatement(
              'DELETE FROM cached_doses WHERE user_id = ?',
              [userId],
            );
            await db.customStatement(
              'DELETE FROM cached_today_members WHERE user_id = ?',
              [userId],
            );
          });
        }
        await ref.read(reminderCoordinatorProvider).clear();
      } finally {
        await ref.read(authControllerProvider.notifier).logout();
        try {
          await ref.read(googleIdentityServiceProvider).signOut();
        } on Object {
          // FamilyMed's own session has already been cleared.
        }
      }
    } on Object {
      if (mounted) setState(() => _accountError = l10n.deleteAccountFailed);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final user = ref.watch(authControllerProvider).user;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.meTab)),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              FamilyMedSoftCard(
                child: Row(
                  children: [
                    FamilyMedAvatar(
                      name: user?.name ?? '',
                      size: 52,
                      onSoftCard: true,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user?.name ?? '',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            user?.email ?? '',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              TextFormField(
                key: const Key('accountName'),
                controller: _name,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: l10n.nameLabel,
                  counterText: '',
                ),
                maxLength: 120,
                validator: (value) => value == null || value.trim().isEmpty
                    ? l10n.requiredFieldError
                    : null,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: const Key('accountLanguage'),
                initialValue: _language,
                decoration: InputDecoration(labelText: l10n.preferredLanguage),
                items: const [
                  DropdownMenuItem(value: 'en', child: Text('English')),
                  DropdownMenuItem(value: 'bn', child: Text('বাংলা')),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _language = value!),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(l10n.saveAccount),
              ),
              const SizedBox(height: 20),
              const ReminderCheckCard(),
              const SizedBox(height: 20),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: Text(l10n.familyCareSettings),
                  subtitle: Text(l10n.familyCareSettingsBody),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/family'),
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                key: const Key('accountSignOut'),
                onPressed: _saving
                    ? null
                    : () async {
                        try {
                          await ref
                              .read(authControllerProvider.notifier)
                              .logout();
                          try {
                            await ref
                                .read(googleIdentityServiceProvider)
                                .signOut();
                          } on Object {
                            // FamilyMed's session has already been cleared.
                          }
                        } on Object {
                          if (mounted) {
                            setState(() => _accountError = l10n.networkError);
                          }
                        }
                      },
                icon: const Icon(Icons.logout),
                label: Text(l10n.signOut),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('privacyPolicyButton'),
                onPressed: _deleting ? null : () => _openLegalPage('/privacy'),
                icon: const Icon(Icons.privacy_tip_outlined),
                label: Text(l10n.privacyPolicy),
              ),
              const SizedBox(height: 12),
              const AboutCard(),
              TextButton(
                key: const Key('accountDeletionHelpButton'),
                onPressed: _deleting
                    ? null
                    : () => _openLegalPage('/account-deletion'),
                child: Text(l10n.accountDeletionHelp),
              ),
              const SizedBox(height: 12),
              if (_accountError != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _accountError!,
                    key: const Key('accountActionError'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              TextButton.icon(
                key: const Key('deleteAccountButton'),
                onPressed: _saving || _deleting ? null : _deleteAccount,
                icon: const Icon(Icons.delete_forever_outlined),
                label: Text(l10n.deleteAccountTitle),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
              ),
              const SizedBox(height: 12),
              if (ref.watch(googleSignInEnabledProvider) &&
                  user?.googleLinked == false)
                OutlinedButton.icon(
                  key: const Key('linkGoogleButton'),
                  onPressed: _saving || _deleting ? null : _linkGoogle,
                  icon: const Icon(Icons.account_circle_outlined),
                  label: Text(l10n.linkGoogle),
                )
              else if (user?.googleLinked == true)
                ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text(l10n.googleLinked),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteAccountConfirmationDialog extends StatefulWidget {
  const _DeleteAccountConfirmationDialog();

  @override
  State<_DeleteAccountConfirmationDialog> createState() =>
      _DeleteAccountConfirmationDialogState();
}

class _DeleteAccountConfirmationDialogState
    extends State<_DeleteAccountConfirmationDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.deleteAccountTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.deleteAccountWarning),
          const SizedBox(height: 12),
          TextField(
            key: const Key('deleteAccountPassword'),
            controller: _password,
            obscureText: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l10n.passwordLabel),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _password.text.length < 8
              ? null
              : () => Navigator.of(context).pop(_password.text),
          child: Text(l10n.deleteAccountConfirm),
        ),
      ],
    );
  }
}
