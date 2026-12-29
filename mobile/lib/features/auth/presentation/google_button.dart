import 'package:familymed/features/auth/data/google_identity_service.dart';
import 'package:familymed/features/auth/presentation/google_sign_in_action.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Google as the other way in, on the email pages. Absent until configured.
class GoogleButton extends ConsumerStatefulWidget {
  const GoogleButton({super.key, required this.enabled});

  /// False while the email form is being sent.
  final bool enabled;

  @override
  ConsumerState<GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends ConsumerState<GoogleButton> {
  bool _busy = false;
  String? _error;

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await signInWithGoogle(ref, AppLocalizations.of(context));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = problem == '' ? null : problem;
    });
    if (problem == null) context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(googleSignInEnabledProvider)) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        OutlinedButton(
          key: const Key('authGoogle'),
          onPressed: _busy || !widget.enabled ? null : _signIn,
          child: Text(AppLocalizations.of(context).continueWithGoogle),
        ),
        if (_error case final error?) ...[
          const SizedBox(height: 10),
          Text(
            error,
            key: const Key('googleError'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    );
  }
}
