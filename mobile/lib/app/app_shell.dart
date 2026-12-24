import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  int get _selectedIndex => location == '/me'
      ? 3
      : location == '/history' || location.endsWith('/history')
      ? 2
      : location.startsWith('/family') || location.startsWith('/prescriptions')
      ? 1
      : 0;

  bool get _showBottomNavigation {
    if (location.endsWith('/edit') ||
        location.endsWith('/routine') ||
        location.contains('/routines/') ||
        location.endsWith('/reminders') ||
        location.endsWith('/correct') ||
        location.contains('/medications/new')) {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      body: child,
      bottomNavigationBar: _showBottomNavigation
          ? DecoratedBox(
              decoration: const BoxDecoration(
                color: FamilyMedColors.surface,
                border: Border(top: BorderSide(color: FamilyMedColors.border)),
              ),
              child: NavigationBar(
                selectedIndex: _selectedIndex,
                onDestinationSelected: (index) {
                  final target = [
                    '/today',
                    '/family',
                    '/history',
                    '/me',
                  ][index];
                  if (location != target) {
                    context.go(target);
                  }
                },
                destinations: [
                  NavigationDestination(
                    key: const Key('todayTab'),
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: const Icon(Icons.home_rounded),
                    label: l10n.todayTitle,
                  ),
                  NavigationDestination(
                    key: const Key('familyTab'),
                    icon: const Icon(Icons.people_outline_rounded),
                    selectedIcon: const Icon(Icons.people_rounded),
                    label: l10n.familyTab,
                  ),
                  NavigationDestination(
                    key: const Key('historyTab'),
                    icon: const Icon(Icons.history_rounded),
                    selectedIcon: const Icon(Icons.history_rounded),
                    label: l10n.historyTitle,
                  ),
                  NavigationDestination(
                    key: const Key('meTab'),
                    icon: const Icon(Icons.person_outline_rounded),
                    selectedIcon: const Icon(Icons.person_rounded),
                    label: l10n.meTab,
                  ),
                ],
              ),
            )
          : null,
    );
  }
}
