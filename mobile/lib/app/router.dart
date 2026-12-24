import 'dart:async';

import 'package:familymed/features/account/presentation/account_screen.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/auth_state.dart';
import 'package:familymed/features/auth/presentation/login_screen.dart';
import 'package:familymed/features/auth/presentation/register_screen.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/presentation/edit_family_member_screen.dart';
import 'package:familymed/features/history/data/history_repository.dart';
import 'package:familymed/features/history/presentation/correct_record_screen.dart';
import 'package:familymed/features/history/presentation/member_history_screen.dart';
import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_detail_screen.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_list_screen.dart';
import 'package:familymed/features/account/presentation/reminder_help_screen.dart';
import 'package:familymed/features/family/presentation/person_screen.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/setup/presentation/add_medicine_screen.dart';
import 'package:familymed/features/setup/presentation/check_screen.dart';
import 'package:familymed/features/today/presentation/today_screen.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/welcome/presentation/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  // Leftover prescription photo copies from an earlier session. Best effort.
  unawaited(ref.read(prescriptionTempStoreProvider).clearStale());
  final refreshNotifier = _RouterRefreshNotifier();
  ref.onDispose(refreshNotifier.dispose);
  ref.listen<AuthState>(authControllerProvider, (_, _) {
    refreshNotifier.refresh();
  });

  final router = GoRouter(
    initialLocation: '/welcome',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final path = state.uri.path;

      if (auth.status == AuthStatus.loading) {
        return path == '/splash' ? null : '/splash';
      }

      if (auth.status == AuthStatus.unauthenticated) {
        if (path == '/splash') return '/welcome';
        if (_isProtected(path)) return '/welcome';
        return null;
      }

      if (path == '/welcome' || path == '/splash') {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const _SplashScreen(),
      ),
      GoRoute(
        path: '/welcome',
        builder: (context, state) =>
            const WelcomeScreen(),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/home',
        builder: (context, state) => const _LandingScreen(),
      ),
      GoRoute(
        path: '/today',
        builder: (context, state) =>
            TodayScreen(focusDoseId: state.uri.queryParameters['dose']),
      ),
      GoRoute(
        path: '/add',
        builder: (context, state) =>
            AddMedicineScreen(memberId: state.uri.queryParameters['person']),
        routes: [
          GoRoute(
            path: 'check',
            builder: (context, state) => const CheckScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/account',
        builder: (context, state) => const AccountScreen(),
      ),
      GoRoute(
        path: '/reminder-help',
        builder: (context, state) => const ReminderHelpScreen(),
      ),
      GoRoute(
        path: '/doses/:doseId/correct',
        builder: (context, state) => CorrectRecordScreen(
          doseId: state.pathParameters['doseId']!,
          repository: ref.read(doseRepositoryProvider),
          initialStatus: state.uri.queryParameters['status'] ?? 'missed',
          historyDose: state.extra is DoseProjection
              ? state.extra as DoseProjection
              : null,
        ),
      ),
      GoRoute(
        path: '/family/:memberId',
        builder: (context, state) => PersonScreen(
          memberId: state.pathParameters['memberId']!,
          medicationId: state.uri.queryParameters['medicine'],
        ),
      ),
      GoRoute(
        path: '/family/:memberId/edit',
        builder: (context, state) => EditFamilyMemberScreen(
          memberId: state.pathParameters['memberId']!,
        ),
      ),
      GoRoute(
        path: '/family/:memberId/history',
        builder: (context, state) => MemberHistoryScreen(
          memberId: state.pathParameters['memberId']!,
          repository: ref.read(historyRepositoryProvider),
        ),
      ),
      GoRoute(
        path: '/family/:memberId/prescriptions',
        builder: (context, state) => PrescriptionListScreen(
          memberId: state.pathParameters['memberId']!,
        ),
      ),
      GoRoute(
        path: '/prescriptions/:prescriptionId',
        builder: (context, state) => PrescriptionDetailScreen(
          prescriptionId: state.pathParameters['prescriptionId']!,
        ),
      ),
      GoRoute(
        path: '/prescriptions/:prescriptionId/review',
        builder: (context, state) => CheckScreen(
          prescriptionId: state.pathParameters['prescriptionId']!,
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Everything but the way in needs an account.
bool _isProtected(String path) =>
    !const {'/welcome', '/login', '/register', '/splash'}.contains(path);

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

/// Decides between the first photo and the home screen after sign-in.
class _LandingScreen extends ConsumerStatefulWidget {
  const _LandingScreen();

  @override
  ConsumerState<_LandingScreen> createState() => _LandingScreenState();
}

class _LandingScreenState extends ConsumerState<_LandingScreen> {
  /// Home can wait for a slow server with something on screen; this cannot.
  static const _wait = Duration(seconds: 6);

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    // Android may close the app while the camera is open, and keep the photo.
    final lost = await ref
        .read(prescriptionImagePickerProvider)
        .retrieveLostPath()
        .timeout(const Duration(seconds: 2), onTimeout: () => null);
    if (!mounted) return;
    if (lost != null) {
      ref.read(lostPhotoProvider.notifier).state = lost;
      context.go('/add');
      return;
    }
    var isNew = false;
    try {
      // With reminders on this phone there is nothing to ask the server first.
      final known = await ref
          .read(todayRepositoryProvider)
          .cachedReminderDoses()
          .timeout(_wait);
      if (!mounted) return;
      if (known.isNotEmpty) {
        context.go('/today');
        return;
      }
      final members = await ref
          .read(familyRepositoryProvider)
          .listMembers()
          .timeout(_wait);
      isNew = members.isEmpty;
    } on Object {
      // Home shows the saved day, or offers to try again.
    }
    if (mounted) context.go(isNew ? '/add' : '/today');
  }

  @override
  Widget build(BuildContext context) => const _SplashScreen();
}
