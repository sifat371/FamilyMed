import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Today, Medicines and Family, with "Add" always one tap away. The simple
/// screen has no tabs: there is only today.
class HomeTabs extends ConsumerWidget {
  const HomeTabs(this.shell, {super.key});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final groups = ref.watch(todayProvider).valueOrNull?.groups ?? const [];
    final mayAdd = groups.isEmpty || groups.any((group) => group.canChange);
    final simple = ref.watch(simpleScreenProvider) && shell.currentIndex == 0;
    return PopScope(
      // Back leads to Today before it leaves the app.
      canPop: shell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.goBranch(0);
      },
      child: Scaffold(
        body: shell,
        bottomNavigationBar: simple
            ? null
            : NavigationBar(
                selectedIndex: shell.currentIndex,
                onDestinationSelected: (index) {
                  if (index == 3) {
                    context.push('/add');
                  } else {
                    shell.goBranch(
                      index,
                      initialLocation: index == shell.currentIndex,
                    );
                  }
                },
                destinations: [
                  NavigationDestination(
                    key: const Key('tabToday'),
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: const Icon(Icons.home_rounded),
                    label: l10n.tabToday,
                  ),
                  NavigationDestination(
                    key: const Key('tabMedicines'),
                    icon: const Icon(Icons.medication_outlined),
                    selectedIcon: const Icon(Icons.medication_rounded),
                    label: l10n.tabMedicines,
                  ),
                  NavigationDestination(
                    key: const Key('tabFamily'),
                    icon: const Icon(Icons.group_outlined),
                    selectedIcon: const Icon(Icons.group_rounded),
                    label: l10n.familyTab,
                  ),
                  if (mayAdd)
                    NavigationDestination(
                      key: const Key('homeAddMedicine'),
                      icon: const Icon(Icons.add_circle_rounded),
                      label: l10n.tabAdd,
                    ),
                ],
              ),
      ),
    );
  }
}
