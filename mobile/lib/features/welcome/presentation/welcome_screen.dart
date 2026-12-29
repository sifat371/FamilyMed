import 'package:familymed/app/chosen_language.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/green_head.dart';
import 'package:familymed/features/auth/data/google_identity_service.dart';
import 'package:familymed/features/auth/presentation/google_sign_in_action.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _google() async {
    if (_busy) return;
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
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final google = ref.watch(googleSignInEnabledProvider);
    final quiet = TextButton.styleFrom(foregroundColor: Colors.white);
    return Scaffold(
      backgroundColor: FamilyMedColors.primary,
      body: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: IntrinsicHeight(
              child: GreenHead(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  12 + MediaQuery.paddingOf(context).bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        key: const Key('welcomeLanguage'),
                        style: quiet,
                        onPressed: () =>
                            ref.read(chosenLanguageProvider.notifier).state =
                                l10n.localeName == 'bn' ? 'en' : 'bn',
                        child: Text(l10n.languageSwitch),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Image.asset(
                            'assets/brand/logo_mark.png',
                            width: 168,
                            semanticLabel: l10n.appName,
                          ),
                        ),
                      ),
                    ),
                    Text(
                      l10n.welcomeTitle,
                      style: text.headlineLarge?.copyWith(color: Colors.white),
                    ),
                    const SizedBox(height: 20),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        key: const Key('authError'),
                        style: const TextStyle(color: Colors.white),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (google) ...[
                      FilledButton(
                        key: const Key('welcomeGoogle'),
                        style: whiteButtonStyle(),
                        onPressed: _busy ? null : _google,
                        child: Text(l10n.continueWithGoogle),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        key: const Key('welcomeEmail'),
                        style: quiet,
                        onPressed: _busy
                            ? null
                            : () => context.push('/register'),
                        child: Text(l10n.useEmail),
                      ),
                    ] else
                      FilledButton(
                        key: const Key('welcomeStart'),
                        style: whiteButtonStyle(),
                        onPressed: () => context.push('/register'),
                        child: Text(l10n.getStarted),
                      ),
                    const SizedBox(height: 6),
                    TextButton(
                      key: const Key('welcomeLogin'),
                      style: quiet,
                      onPressed: _busy ? null : () => context.push('/login'),
                      child: Text(l10n.alreadyHaveAccount),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
