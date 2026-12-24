import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/core/notifications/reminder_settings.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// "Reminder check" for the Me screen: shows what the phone allows and offers
/// the fixes a caregiver can make themselves.
class ReminderCheckCard extends ConsumerWidget {
  const ReminderCheckCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diagnostics = ref.watch(reminderDiagnosticsProvider);
    if (diagnostics == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final status = ref.watch(reminderStatusProvider);
    final settings = ref.watch(reminderSettingsProvider).valueOrNull;

    return Card(
      key: const Key('reminderCheckCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.ctReminderCheckTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.ctReminderCheckBody,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            status.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, _) =>
                  Text(l10n.networkError, key: const Key('reminderCheckError')),
              data: (value) {
                if (value == null) return const SizedBox.shrink();
                return _StatusRows(
                  status: value,
                  onAllowNotifications: () async {
                    await ref
                        .read(notificationSchedulerProvider)
                        .requestPermission();
                    ref.invalidate(reminderStatusProvider);
                  },
                  onOpenExactSettings: () async {
                    await diagnostics.openExactAlarmSettings();
                    ref.invalidate(reminderStatusProvider);
                  },
                );
              },
            ),
            if (settings != null)
              SwitchListTile(
                key: const Key('repeatRemindersSwitch'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.repeatRemindersTitle),
                subtitle: Text(l10n.repeatRemindersBody),
                value: settings.repeatUntilAnswered,
                onChanged: (value) => _setRepeat(ref, value),
              ),
            const SizedBox(height: 8),
            Text(
              l10n.ctBatteryHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('sendTestReminderButton'),
              icon: const Icon(Icons.notifications_active_outlined),
              label: Text(l10n.ctSendTestReminder),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final sent = await _sendTest(ref, diagnostics, l10n);
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      sent
                          ? l10n.ctTestReminderSent
                          : l10n.ctTestReminderFailed,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setRepeat(WidgetRef ref, bool value) async {
    final reminders = ref.read(reminderCoordinatorProvider);
    await ref.read(reminderSettingsStoreProvider).setRepeatUntilAnswered(value);
    ref.invalidate(reminderSettingsProvider);
    await reminders.refreshFromCache();
  }

  Future<bool> _sendTest(
    WidgetRef ref,
    ReminderDiagnostics diagnostics,
    AppLocalizations l10n,
  ) async {
    try {
      return await diagnostics.sendTestReminder(
        title: l10n.ctTestReminderTitle,
        body: l10n.ctTestReminderBody,
      );
    } on Object {
      return false;
    }
  }
}

class _StatusRows extends StatelessWidget {
  const _StatusRows({
    required this.status,
    required this.onAllowNotifications,
    required this.onOpenExactSettings,
  });

  final ReminderStatus status;
  final Future<void> Function() onAllowNotifications;
  final Future<void> Function() onOpenExactSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _row(
          context,
          ok: status.notificationsEnabled,
          text: status.notificationsEnabled
              ? l10n.ctNotificationsOn
              : l10n.ctNotificationsOff,
          color: scheme,
          key: const Key('reminderNotificationsState'),
        ),
        if (!status.notificationsEnabled)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const Key('allowNotificationsButton'),
              onPressed: onAllowNotifications,
              child: Text(l10n.ctAllowNotifications),
            ),
          ),
        const SizedBox(height: 8),
        _row(
          context,
          ok: status.exactAlarmsAllowed,
          text: status.exactAlarmsAllowed ? l10n.ctExactOn : l10n.ctExactOff,
          color: scheme,
          key: const Key('reminderExactState'),
        ),
        if (!status.exactAlarmsAllowed)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const Key('openExactAlarmSettingsButton'),
              onPressed: onOpenExactSettings,
              child: Text(l10n.ctOpenExactSettings),
            ),
          ),
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required bool ok,
    required String text,
    required ColorScheme color,
    required Key key,
  }) {
    return Row(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          ok ? Icons.check_circle_outline : Icons.error_outline,
          size: 20,
          color: ok ? color.primary : color.error,
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    );
  }
}
