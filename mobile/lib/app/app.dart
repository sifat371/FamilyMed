import 'dart:async';

import 'package:familymed/app/chosen_language.dart';
import 'package:familymed/app/router.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/auth_state.dart';
import 'package:familymed/core/notifications/flutter_notification_scheduler.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/reminder_background.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/core/notifications/reminder_plan.dart';
import 'package:familymed/core/sync/sync_coordinator.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/features/family/data/care_inbox.dart';
import 'package:familymed/features/family/data/family_changes.dart';
import 'package:familymed/features/family/data/sharing_repository.dart';
import 'package:familymed/features/family/domain/family_circle.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class FamilyMedApp extends ConsumerStatefulWidget {
  const FamilyMedApp({super.key, this.locale});

  final Locale? locale;

  @override
  ConsumerState<FamilyMedApp> createState() => _FamilyMedAppState();
}

class _FamilyMedAppState extends ConsumerState<FamilyMedApp>
    with WidgetsBindingObserver {
  bool _showSyncFailure = false;

  /// A reminder tap that launched the app arrives while the session is still
  /// being restored. Opening it then would be undone by the start-up redirects.
  String? _pendingDoseId;
  GoRouter? _router;
  late final ReminderAnswerListener _answers;

  Timer? _familyTimer;

  static const _startupPaths = {
    '/splash',
    '/welcome',
    '/home',
    '/login',
    '/register',
  };

  void _openPendingDose() {
    final doseId = _pendingDoseId;
    final router = _router;
    if (doseId == null || router == null || !mounted) return;
    final auth = ref.read(authControllerProvider).status;
    if (auth == AuthStatus.unauthenticated) {
      // Never open it for whoever signs in next.
      _pendingDoseId = null;
      return;
    }
    if (auth != AuthStatus.authenticated) return;
    final matches = router.routerDelegate.currentConfiguration;
    if (matches.isEmpty || _startupPaths.contains(matches.uri.path)) return;
    _pendingDoseId = null;
    // After this frame: the router may be reporting the change right now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (doseId == todayTapTarget) {
        router.go('/today');
      } else {
        router.go('/today?dose=$doseId');
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _attachRouter(GoRouter router) {
    if (identical(router, _router)) return;
    _router?.routerDelegate.removeListener(_openPendingDose);
    _router = router;
    router.routerDelegate.addListener(_openPendingDose);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startFamilyTimer();
    _answers = ReminderAnswerListener(() {
      if (mounted) ref.invalidate(todayProvider);
    });
    // Initialise notifications early so a tap that launched the app from a
    // reminder is captured before any sync or navigation runs.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scheduler = ref.read(notificationSchedulerProvider);
      if (scheduler is FlutterNotificationScheduler) {
        unawaited(scheduler.ensureReady().catchError((Object _) {}));
      }
    });
  }

  /// Only while the app is on the screen. Android looks by itself after that.
  void _startFamilyTimer() {
    _familyTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (ref.read(authControllerProvider).status == AuthStatus.authenticated) {
        unawaited(_lookForNews());
      }
    });
  }

  @override
  void dispose() {
    _familyTimer?.cancel();
    _answers.dispose();
    _router?.routerDelegate.removeListener(_openPendingDose);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _familyTimer?.cancel();
    if (state == AppLifecycleState.resumed) {
      _startFamilyTimer();
      // The user may be back from the phone's notification settings.
      ref.invalidate(reminderStatusProvider);
      unawaited(_syncAndRefreshReminders());
    }
  }

  Future<void> _syncAndRefreshReminders() async {
    final userId = ref.read(authControllerProvider).user?.id;
    if (ref.read(authControllerProvider).status != AuthStatus.authenticated) {
      return;
    }
    await ref.read(syncCoordinatorProvider).drain();
    if (!mounted || ref.read(authControllerProvider).user?.id != userId) return;
    // It refreshes the reminders itself when something changed elsewhere.
    if (await _lookForNews() || !mounted) return;
    try {
      await ref.read(reminderCoordinatorProvider).refresh();
    } on Object {
      // Reminder refresh is best-effort. The canonical routine remains active.
    }
  }

  /// What happened on the family's other phones. True when anything changed.
  Future<bool> _lookForNews() async {
    try {
      final changed = await ref.read(careInboxProvider)?.check() ?? false;
      if (changed && mounted) reloadFamily(ref);
      return changed;
    } on Object {
      return false; // The next look finds the same news.
    }
  }

  void _watchFamily(AsyncValue<List<FamilyCircle>> circles) {
    final value = circles.valueOrNull;
    if (value == null) return;
    unawaited(
      ref.read(watchFamilyProvider)(
        // Somebody who only looks can still be the one who hears it.
        on: value.any((circle) => circle.isShared),
      ),
    );
  }

  Future<void> _cancelSessionReminders() async {
    try {
      await ref.read(reminderCoordinatorProvider).clear();
    } on Object {
      // Session teardown should not be blocked by platform notification errors.
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    _attachRouter(router);
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if (previous?.user != null && previous?.user?.id != next.user?.id) {
        unawaited(_cancelSessionReminders());
      }
      final scheduler = ref.read(notificationSchedulerProvider);
      if (scheduler is FlutterNotificationScheduler) {
        scheduler.languageCode = next.user?.preferredLanguage ?? 'en';
      }
      if (next.status == AuthStatus.authenticated &&
          previous?.user?.id != next.user?.id) {
        unawaited(_syncAndRefreshReminders());
      }
    });
    ref.listen(circlesProvider, (_, next) => _watchFamily(next));
    ref.listen(authControllerProvider.select((auth) => auth.status), (_, next) {
      if (next != AuthStatus.unauthenticated) return;
      unawaited(ref.read(watchFamilyProvider)(on: false));
    });
    ref.listen<AsyncValue<SyncEvent>>(syncEventsProvider, (previous, next) {
      next.whenData((event) {
        if (event.kind == SyncEventKind.terminalFailure && mounted) {
          setState(() => _showSyncFailure = true);
        }
      });
    });
    ref.listen<AsyncValue<String>>(notificationDoseTapProvider, (
      previous,
      next,
    ) {
      next.whenData((doseId) {
        _pendingDoseId = doseId;
        _openPendingDose();
      });
    });

    final language =
        ref.watch(authControllerProvider).user?.preferredLanguage ??
        ref.watch(chosenLanguageProvider);
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context).appName,
      theme: FamilyMedTheme.light,
      locale: widget.locale ?? (language == null ? null : Locale(language)),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
      builder: (context, child) {
        if (!_showSyncFailure) return child ?? const SizedBox.shrink();
        final l10n = AppLocalizations.of(context);
        return Stack(
          fit: StackFit.expand,
          children: [
            child ?? const SizedBox.shrink(),
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              child: SafeArea(
                child: Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(12),
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                    child: Row(
                      children: [
                        Expanded(child: Text(l10n.answerSaveFailed)),
                        IconButton(
                          onPressed: () {
                            setState(() => _showSyncFailure = false);
                          },
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
